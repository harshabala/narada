// Background service worker: forwards live session events strictly to loopback 127.0.0.1:4040.
const DEFAULT_PORT = 4040;

chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (!message || message.type !== "NARADA_LIVE_EVENT") return false;

  chrome.storage.local.get(["token", "port", "enabled", "sendText"], async (cfg) => {
    if (!cfg.enabled || !cfg.token) {
      sendResponse({ ok: false, skipped: true });
      return;
    }
    const port = Number.isInteger(cfg.port) ? cfg.port : DEFAULT_PORT;
    const payload = { ...message.event };
    if (!cfg.sendText && payload.kind !== "error") {
      payload.text = null;
    }
    try {
      const res = await fetch(`http://127.0.0.1:${port}/api/live`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${cfg.token}`,
        },
        body: JSON.stringify(payload),
      });
      sendResponse({ ok: res.ok, status: res.status });
    } catch {
      sendResponse({ ok: false, unreachable: true });
    }
  });
  return true;
});
