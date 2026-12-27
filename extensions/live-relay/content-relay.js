// Minimal, resilient DOM observer for web:claude and web:chatgpt.
// Reports status transitions strictly to background.js -> 127.0.0.1:4040/api/live.
// If expected DOM structure disappears, emits honest "this site changed; update needed".
(() => {
  const host = location.hostname;
  const agent = host.includes("claude.ai") ? "web:claude" : host.includes("chatgpt.com") ? "web:chatgpt" : null;
  if (!agent) return;

  const sessionId = `${agent}:${location.pathname.split("/").filter(Boolean).pop() || "home"}`;
  let lastState = "";
  let reportedSchemaError = false;

  const emit = (kind, extra = {}) => {
    chrome.runtime.sendMessage({
      type: "NARADA_LIVE_EVENT",
      event: {
        agent,
        session_id: sessionId,
        project: null,
        ts: new Date().toISOString(),
        kind,
        tool: null,
        target: host,
        status: kind === "error" ? "failed" : "ok",
        duration_ms: null,
        plan: null,
        text: extra.text ?? null,
      },
    });
  };

  const detect = () => {
    const composer =
      agent === "web:claude"
        ? document.querySelector('[contenteditable="true"], textarea')
        : document.querySelector('#prompt-textarea, textarea');

    if (!composer) {
      if (!reportedSchemaError) {
        reportedSchemaError = true;
        emit("error", { text: "this site changed; update needed" });
      }
      return;
    }
    reportedSchemaError = false;

    const stopBtn =
      agent === "web:claude"
        ? document.querySelector('button[aria-label*="Stop"], button[data-testid*="stop"]')
        : document.querySelector('button[data-testid="stop-button"], button[aria-label*="Stop"]');

    const state = stopBtn ? "step_start" : "idle";
    if (state !== lastState) {
      lastState = state;
      emit(state);
    }
  };

  emit("session_start");
  const observer = new MutationObserver(() => detect());
  observer.observe(document.body, { childList: true, subtree: true });
  setTimeout(detect, 1500);
})();
