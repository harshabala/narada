const tokenEl = document.getElementById("token");
const portEl = document.getElementById("port");
const enabledEl = document.getElementById("enabled");
const sendTextEl = document.getElementById("sendText");
const statusEl = document.getElementById("status");

chrome.storage.local.get(["token", "port", "enabled", "sendText"], (cfg) => {
  if (cfg.token) tokenEl.value = cfg.token;
  portEl.value = Number.isInteger(cfg.port) ? cfg.port : 4040;
  enabledEl.checked = Boolean(cfg.enabled);
  sendTextEl.checked = Boolean(cfg.sendText);
});

document.getElementById("save").addEventListener("click", () => {
  const port = Math.min(65535, Math.max(1, Number(portEl.value) || 4040));
  chrome.storage.local.set(
    {
      token: tokenEl.value.trim(),
      port,
      enabled: enabledEl.checked,
      sendText: sendTextEl.checked,
    },
    () => {
      statusEl.textContent = "Saved locally. Targets 127.0.0.1:" + port + " only.";
    },
  );
});
