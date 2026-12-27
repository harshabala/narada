# Narada Live Relay (Optional Phase 3 Chrome Extension)

Local-only Manifest V3 extension that relays `web:claude` (`https://claude.ai/*`) and `web:chatgpt` (`https://chatgpt.com/*`) live activity strictly to `http://127.0.0.1:4040/api/live`.

## Privacy
- Zero external hosts or cloud telemetry.
- Bearer token is entered by the owner in the extension popup and stored only in `chrome.storage.local`.
- Prompt/reply text is omitted by default (RAM-only inside Narada even if enabled).
- If expected DOM selectors change on either site, the extension honestly emits `"this site changed; update needed"` as an error event.

## Manual Load (Not Auto-Installed)
1. Open `chrome://extensions` and enable **Developer mode**.
2. Click **Load unpacked** and select `~/.config/narada/extensions/live-relay`.
3. Open the popup, paste your local `~/.narada/token`, check **Enable local relay**, and click **Save**.
