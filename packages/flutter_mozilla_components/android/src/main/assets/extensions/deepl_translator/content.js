// WebLibre DeepL page translator.
//
// One content script per top-level page. It connects a native port at
// document_idle (the readability-extract / chat_detector attribution
// pattern: the port is registered per engine session on the Kotlin side,
// so commands can target one exact tab), and then does exactly two
// things on command:
//
//   translate  - walk the page's visible text nodes, send them to the
//                DeepL API in batches (through the background fetch
//                relay), and swap each node's text for its translation,
//                keeping the originals in memory. Identical texts are
//                sent once. A batch that fails after retries stays
//                untranslated; batches already applied are kept, never
//                reverted.
//   restore    - swap the originals back.
//
// Scope is deliberately narrow and DOM-level, mirroring the lessons the
// fork's other extensions learned the hard way:
//
//   - Text nodes only, never attributes, and never SCRIPT/STYLE/CODE/PRE
//     or hidden elements - code blocks must not be translated, and what
//     the page hides (chat_optimizer's collapsed turns included) is not
//     worth a character of quota.
//   - No nodes are added or removed, so the site's own data model and
//     React rendering stay untouched. The trade is real and documented:
//     a site that re-renders a translated node reverts that node; the
//     "show original" button always works because originals live in this
//     script's memory, not in the page.
//   - A character budget caps every translation (60k chars), because the
//     DeepL free tier is 500k characters *per month* - one runaway
//     infinite-scroll page must not eat half of it.
//
// Events back to native: ready (port connected), start, progress, done,
// restored, busy, error. The API key arrives in the command and is used
// for this translation only; it is never stored and never touches the
// page's own JavaScript context (content scripts run in an isolated
// world).

const NATIVE_PORT = "weblibreDeeplTranslator";

// Hard cap on translated characters per page load. Protects the user's
// API quota; pages longer than this translate up to the cap and report
// `capped: true`.
const CHAR_BUDGET = 60000;

// Batch shape: DeepL accepts multiple `text` entries per request; 30
// items and ~25k characters per request stay comfortably inside the
// 128 KiB body limit with headroom for JSON overhead.
const BATCH_ITEMS = 30;
const BATCH_CHARS = 25000;

// Per-batch resilience: transient failures (network, timeout, 429, 5xx)
// are retried with backoff; a batch is never waited on forever.
const BATCH_MAX_RETRIES = 2;
const RETRY_DELAYS_MS = [1000, 3000];
const BATCH_TIMEOUT_MS = 30000;

// Elements whose text is not prose. Code especially: AI-chat answers
// are full of it, and translating code breaks it.
const SKIP_TAGS = new Set([
  "SCRIPT",
  "STYLE",
  "NOSCRIPT",
  "TEMPLATE",
  "TEXTAREA",
  "CODE",
  "PRE",
  "KBD",
  "SAMP",
  "SVG",
  "IFRAME",
  "OBJECT",
]);

let port = null;
let originals = []; // [{ node, value }]
let busy = false;
let translated = false;

function connect() {
  try {
    port = browser.runtime.connectNative(NATIVE_PORT);
    port.onMessage.addListener(onNativeMessage);
    port.onDisconnect.addListener(() => {
      port = null;
    });
  } catch (e) {
    port = null;
  }
}

function send(message) {
  if (!port) {
    connect();
  }
  if (port) {
    try {
      port.postMessage(message);
    } catch (e) {
      port = null;
    }
  }
}

function onNativeMessage(message) {
  if (!message || typeof message !== "object") {
    return;
  }
  if (busy) {
    send({ type: "busy" });
    return;
  }
  if (message.type === "translate") {
    translate(message);
  } else if (message.type === "restore") {
    restore(false);
  }
}

function collectNodes() {
  const nodes = [];
  let total = 0;

  const root = document.body || document.documentElement;
  if (!root) {
    return { nodes: nodes, capped: false };
  }

  const walker = document.createTreeWalker(
    root,
    NodeFilter.SHOW_TEXT,
    {
      acceptNode(node) {
        const parent = node.parentElement;
        if (!parent || SKIP_TAGS.has(parent.tagName)) {
          return NodeFilter.FILTER_REJECT;
        }
        if (!node.nodeValue || !node.nodeValue.trim()) {
          return NodeFilter.FILTER_REJECT;
        }
        // Hidden text is skipped twice over: it costs quota without the
        // user ever seeing it, and pages like long chats hide a lot.
        const style = window.getComputedStyle(parent);
        if (style.display === "none" || style.visibility === "hidden") {
          return NodeFilter.FILTER_REJECT;
        }
        return NodeFilter.FILTER_ACCEPT;
      },
    }
  );

  while (walker.nextNode()) {
    const node = walker.currentNode;
    const length = node.nodeValue.trim().length;
    if (length === 0) {
      continue;
    }
    nodes.push(node);
    total += length;
    if (total >= CHAR_BUDGET) {
      return { nodes: nodes, capped: true };
    }
  }

  return { nodes: nodes, capped: false };
}

// Split a list of (already trimmed) texts into batches that respect
// both limits.
function batchesOfTexts(texts) {
  const batches = [];
  let current = [];
  let chars = 0;
  for (const text of texts) {
    if (current.length >= BATCH_ITEMS || (current.length > 0 && chars + text.length > BATCH_CHARS)) {
      batches.push(current);
      current = [];
      chars = 0;
    }
    current.push(text);
    chars += text.length;
  }
  if (current.length > 0) {
    batches.push(current);
  }
  return batches;
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

// Terminal errors fail identically for every later batch, so retrying
// them - or sending the remaining batches at all - only burns quota.
function isTerminalStatus(status) {
  return status === 401 || status === 403 || status === 456;
}

function errorKind(status) {
  return status === 403 || status === 401 ? "auth" : status === 456 ? "quota" : "api";
}

// One relay request with a hard timeout, so a hung background fetch can
// never stall the whole page translation.
function fetchBatch(url, apiKey, body) {
  let timer = null;
  const timeout = new Promise((resolve) => {
    timer = setTimeout(
      () => resolve({ ok: false, status: 0, json: null, message: "timeout" }),
      BATCH_TIMEOUT_MS
    );
  });
  const request = browser.runtime
    .sendMessage({ type: "deepl-fetch", url: url, key: apiKey, body: body })
    .catch((e) => ({ ok: false, status: 0, json: null, message: String(e) }));
  return Promise.race([request, timeout]).finally(() => clearTimeout(timer));
}

// Send one batch, retrying transient failures with backoff. Returns
// { translations } on success or { error: { status, detail } } once the
// retries are exhausted (or immediately, for a terminal status).
async function translateBatch(url, apiKey, body) {
  let lastError = { status: 0, detail: "" };
  for (let attempt = 0; attempt <= BATCH_MAX_RETRIES; attempt++) {
    if (attempt > 0) {
      await sleep(RETRY_DELAYS_MS[attempt - 1]);
    }
    const res = await fetchBatch(url, apiKey, body);
    const translations =
      res && res.ok && res.json && Array.isArray(res.json.translations)
        ? res.json.translations
        : null;
    if (translations) {
      return { translations: translations };
    }
    const status = res ? res.status : 0;
    const detail =
      res && res.json && res.json.message
        ? String(res.json.message)
        : res && res.message
          ? String(res.message)
          : "";
    lastError = { status: status, detail: detail };
    if (isTerminalStatus(status)) {
      break;
    }
  }
  return { error: lastError };
}

function restore(silent) {
  if (busy && !silent) {
    send({ type: "busy" });
    return;
  }
  for (const entry of originals) {
    if (entry.node.isConnected) {
      entry.node.nodeValue = entry.value;
    }
  }
  originals = [];
  translated = false;
  if (!silent) {
    send({ type: "restored", wasTranslated: true });
  }
}

async function translate(command) {
  const apiKey = String(command.apiKey || "");
  const target = String(command.targetLang || "").toUpperCase();
  const source = command.sourceLang
    ? String(command.sourceLang).toUpperCase()
    : null;

  if (!apiKey) {
    send({ type: "error", error: "no_key", message: "missing API key" });
    return;
  }
  if (!target) {
    send({ type: "error", error: "no_target", message: "missing target language" });
    return;
  }

  // Free-plan keys end in ":fx" and must talk to api-free.deepl.com; Pro
  // keys talk to api.deepl.com. This is the split DeepL documents.
  const base = apiKey.endsWith(":fx")
    ? "https://api-free.deepl.com"
    : "https://api.deepl.com";

  // Re-translating a translated page restores first, silently, so the
  // second pass collects the page's own text, not the first translation.
  if (translated) {
    restore(true);
  }

  busy = true;
  let collected = null;
  try {
    collected = collectNodes();
  } catch (e) {
    busy = false;
    send({ type: "error", error: "js", message: String(e && e.message ? e.message : e) });
    return;
  }

  const nodes = collected.nodes;
  if (nodes.length === 0) {
    busy = false;
    send({ type: "done", translated: 0, capped: false });
    return;
  }

  originals = nodes.map((node) => ({ node: node, value: node.nodeValue }));
  send({ type: "start", count: nodes.length });

  // Deduplicate: a text that appears in several nodes is sent once and
  // its translation applied to every node carrying it.
  const nodesByText = new Map();
  for (const node of nodes) {
    const text = node.nodeValue.trim();
    if (!nodesByText.has(text)) {
      nodesByText.set(text, []);
    }
    nodesByText.get(text).push(node);
  }
  const uniqueTexts = Array.from(nodesByText.keys());

  let done = 0;
  let failed = 0;
  try {
    for (const batch of batchesOfTexts(uniqueTexts)) {
      const body = { text: batch, target_lang: target };
      if (source) {
        body.source_lang = source;
      }

      const result = await translateBatch(base + "/v2/translate", apiKey, body);

      if (result.error) {
        failed += batch.reduce(
          (count, text) => count + nodesByText.get(text).length,
          0
        );
        if (isTerminalStatus(result.error.status)) {
          // Keep whatever was already applied; only report the error.
          busy = false;
          translated = done > 0;
          if (!translated) {
            originals = [];
          }
          send({
            type: "error",
            error: errorKind(result.error.status),
            message: result.error.detail || "HTTP " + String(result.error.status),
          });
          return;
        }
        // Partial application: this batch stays untranslated and the
        // remaining batches still run.
        continue;
      }

      for (let i = 0; i < batch.length; i++) {
        const t = result.translations[i];
        const carriers = nodesByText.get(batch[i]);
        if (t && typeof t.text === "string") {
          for (const node of carriers) {
            node.nodeValue = t.text;
          }
          done += carriers.length;
        } else {
          failed += carriers.length;
        }
      }
      send({ type: "progress", done: done, total: nodes.length });
    }

    busy = false;
    translated = done > 0;
    if (!translated) {
      originals = [];
    }
    const doneMessage = { type: "done", translated: done, capped: collected.capped };
    if (failed > 0) {
      doneMessage.failed = failed;
      doneMessage.partial = true;
    }
    send(doneMessage);
  } catch (e) {
    // Keep whatever was already applied instead of reverting the page.
    busy = false;
    translated = done > 0;
    if (!translated) {
      originals = [];
    }
    send({ type: "error", error: "js", message: String(e && e.message ? e.message : e) });
  }
}

connect();
send({ type: "ready" });
