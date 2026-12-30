// WebLibre DeepL translator: fetch relay.
//
// In Firefox, a content script's fetch runs under the page's CORS rules;
// host permissions do not follow it into the page. The background page,
// however, fetches with the extension's own permissions, so every DeepL
// API call made while translating a page goes through this relay.
//
// The API key never lives here: it travels per request, from the native
// command that started the translation, through the content script, and
// straight into this one fetch. Nothing is stored.

// A hung request must surface as a failure the content script can
// retry, not as a translation that never finishes.
const FETCH_TIMEOUT_MS = 20000;

browser.runtime.onMessage.addListener((message) => {
  if (!message || message.type !== "deepl-fetch" || !message.url) {
    return undefined;
  }

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), FETCH_TIMEOUT_MS);

  return fetch(message.url, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: "DeepL-Auth-Key " + String(message.key || ""),
    },
    body: JSON.stringify(message.body),
    signal: controller.signal,
  })
    .then(async (res) => {
      let json = null;
      try {
        json = await res.json();
      } catch (e) {
        json = null;
      }
      return { ok: res.ok, status: res.status, json: json };
    })
    .catch((e) => ({ ok: false, status: 0, json: null, message: String(e) }))
    .finally(() => clearTimeout(timer));
});
