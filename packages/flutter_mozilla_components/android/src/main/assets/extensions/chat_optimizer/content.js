// WebLibre chat optimizer.
//
// Long AI chat threads keep every historical turn in the DOM, so as a
// conversation grows the browser lays out and paints hundreds of heavy nodes
// on every scroll and every streamed token. This script collapses the turns
// far above the recent window once a conversation is long enough: layout and
// paint then only pay for the turns the user can actually see, and one tap on
// the reveal button brings everything back.
//
// It works at the DOM level only. No request is intercepted and no node is
// ever removed, so the site's own data model never sees it - the lesson from
// other browsers' copy extensions (Omni #87) is that touching events or
// payloads breaks the page, while touching only style.display does not.
//
// Once the user reveals the hidden turns in a page, collapsing stands down for
// that page's lifetime: re-hiding content the user explicitly asked to see
// would be the one surprise this must never produce.

(() => {
  "use strict";

  // A conversation is only touched once it grows past this many turns...
  const ENGAGE_ABOVE = 40;
  // ...and then this many most recent turns stay rendered.
  const KEEP_VISIBLE = 30;

  // Per-site message selectors, first rule whose host matches wins.
  const SITE_RULES = [
    { hosts: ["chatgpt.com", "chat.openai.com"], selector: '[data-testid^="conversation-turn-"]' },
    { hosts: ["claude.ai"], selector: '[data-testid="user-message"], .font-claude-message' },
    { hosts: ["gemini.google.com"], selector: "user-query, model-response" },
  ];

  // Reveal-button text per UI language - the fork's six locales with an
  // English fallback; the count is the hidden turn count.
  const REVEAL_LABELS = {
    en: (n) => `Show ${n} earlier messages`,
    es: (n) => `Mostrar ${n} mensajes anteriores`,
    de: (n) => `${n} ältere Nachrichten anzeigen`,
    id: (n) => `Tampilkan ${n} pesan sebelumnya`,
    ru: (n) => `Показать ещё ${n} сообщений`,
    zh: (n) => `显示更早的 ${n} 条消息`,
  };

  // The one reveal button this page shows, kept across reconciles so its
  // label can be updated in place instead of stacking a second button.
  let revealButton = null;

  // Set when the user revealed the hidden turns in this page; reconcile then
  // stands down for the page's lifetime (see the header note).
  let userRevealed = false;

  // Pending debounce timer for reconciles.
  let reconcileTimer = null;

  function siteRule() {
    const host = location.hostname;
    return SITE_RULES.find((rule) =>
      rule.hosts.some((h) => host === h || host.endsWith("." + h)),
    );
  }

  function uiLanguage() {
    const lang = (navigator.language || "en")
      .split(",")[0]
      .split("-")[0]
      .toLowerCase();
    return REVEAL_LABELS[lang] ? lang : "en";
  }

  // A live selection would lose its anchor the moment its node is hidden, so
  // reconcile stands down while one exists. Input fields keep their own
  // selection state and never appear here, so typing in the composer is not
  // a false positive.
  function selectionLive() {
    const sel = window.getSelection();
    return !!sel && !sel.isCollapsed;
  }

  // Moves the hidden window and the reveal button to match the current DOM.
  // Runs debounced after mutations and once at load; every step is a no-op
  // when the DOM already agrees, so an extra pass costs one querySelectorAll.
  function reconcile() {
    const rule = siteRule();
    if (!rule) {
      removeRevealButton();
      return;
    }

    const all = Array.from(document.querySelectorAll(rule.selector));
    const hiddenTarget =
      all.length > ENGAGE_ABOVE ? all.length - KEEP_VISIBLE : 0;

    for (let i = 0; i < all.length; i++) {
      const node = all[i];
      const shouldHide = i < hiddenTarget;
      if (shouldHide && node.style.display !== "none") {
        node.style.display = "none";
      } else if (!shouldHide && node.style.display === "none") {
        node.style.display = "";
      }
    }

    if (hiddenTarget > 0) {
      upsertRevealButton(all[hiddenTarget] || null, hiddenTarget);
    } else {
      removeRevealButton();
    }
  }

  function upsertRevealButton(firstKept, hiddenCount) {
    if (!firstKept) {
      removeRevealButton();
      return;
    }

    const label = REVEAL_LABELS[uiLanguage()](hiddenCount);

    if (!revealButton || !revealButton.isConnected) {
      const btn = document.createElement("button");
      btn.type = "button";
      // Inline styles only: this node lives in the page's tree, and a
      // stylesheet or class of ours could collide with the site's own.
      btn.style.cssText =
        "display:block;box-sizing:border-box;width:100%;" +
        "margin:8px 0;padding:10px 12px;border-radius:999px;" +
        "border:1px solid rgba(128,128,128,.4);background:transparent;" +
        "color:inherit;font:inherit;cursor:pointer;text-align:center";
      btn.addEventListener("click", () => {
        userRevealed = true;
        revealAll(siteRule());
      });
      revealButton = btn;
    }

    if (revealButton.textContent !== label) {
      revealButton.textContent = label;
    }

    // Right before the first kept turn: after the collapsed block, above the
    // recent window. Inserted before a live node, so a re-render that replaced
    // the whole list puts it back on the next reconcile.
    firstKept.parentNode.insertBefore(revealButton, firstKept);
  }

  function removeRevealButton() {
    if (revealButton) {
      revealButton.remove();
      revealButton = null;
    }
  }

  function revealAll(rule) {
    if (rule) {
      for (const node of document.querySelectorAll(rule.selector)) {
        if (node.style.display === "none") {
          node.style.display = "";
        }
      }
    }
    removeRevealButton();
  }

  function scheduleReconcile() {
    if (reconcileTimer) {
      return;
    }
    reconcileTimer = setTimeout(() => {
      reconcileTimer = null;
      if (!userRevealed && !selectionLive()) {
        reconcile();
      }
    }, 200);
  }

  // Covers SPA navigation and streaming growth; the initial injection point
  // is document_idle, which for these apps is usually still the shell.
  const observer = new MutationObserver(scheduleReconcile);
  observer.observe(document.documentElement, { childList: true, subtree: true });

  // A skipped pass because of a live selection would otherwise wait for the
  // next DOM mutation; this lets a finished selection settle the page sooner.
  document.addEventListener("selectionchange", scheduleReconcile);

  reconcile();
})();
