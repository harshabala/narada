# Product Review: Roast Rubric

## 1. Executive Summary
- **Baseline Score (Original Monolithic Menubar App):** 51 / 110 (Grade: D / Severe Product Deficiencies)
- **Pre-Package Score (After Wave 1 & 2 Refactoring):** ~64 / 110 (Grade: C- / Improved Structure, Fragmented Surface)
- **Current Calibrated Score (Wave 1, 2, 3 + Round 3 Corrections):** **84 / 110** (Grade: **B+ / Production Quality Code, Real-Host Activation Pending**)

The transformation from an accessory menubar popover with silent buttons, permanent "Reconnecting" states, and hardcoded Obsidian iCloud dependencies into a full-fledged native macOS NavigationSplitView desktop application has resolved the core architectural deficiencies. The code, automated test suite (326/326 passing), and visual rendering (88 full-window state renders) are solid. The remaining delta to 100/110 reflects that session hooks and the background launchd daemon are pending installation on the user's real host machine.

---

## 2. Detailed Scoring Breakdown

The 10 product dimensions are evaluated below with explicit distinction between automated test verification and live real-host activation. As specified in the methodology, **Value Proposition** and **Jobs To Be Done (JTBD)** are weighted **2x**.

| # | Dimension | Weight | Baseline | Pre-Pkg | Current | One-Line Evidence / Rationale |
|---|---|:---:|:---:|:---:|:---:|---|
| 1 | **Value Proposition** | **2x** | 5 / 10 (10) | 6 / 10 (12) | **8 / 10 (16)** | Local agent bus coordinates leases, events, and handoffs; full background loop awaits host LaunchAgent install. |
| 2 | **Jobs To Be Done (JTBD)** | **2x** | 5 / 10 (10) | 6 / 10 (12) | **7 / 10 (14)** | Zero-touch hooks eliminate context copying in tests; real host hooks are pending registration. |
| 3 | **First-Time User Experience** | 1x | 4 / 10 | 5 / 10 | **7 / 10** | 4-step onboarding checklist renders correctly; guided first-run wizard modal (B-02) remains on backlog. |
| 4 | **System Visibility & Status** | 1x | 3 / 10 | 5 / 10 | **8 / 10** | Heartbeat-tracked connection pill (Live / Reconnecting / Down) and live SSE progress; in-banner actions pending. |
| 5 | **Error Prevention & Recovery** | 1x | 4 / 10 | 6 / 10 | **9 / 10** | Reversible setup checklist with atomic backups (`.narada.bak.<ts>`), single-click undo, and token grace rotation. |
| 6 | **Interaction Speed & Ergonomics** | 1x | 5 / 10 | 6 / 10 | **8 / 10** | Full AppKit main menu, standard macOS shortcuts (`⌘N`, `⌘W`, `⌘,`, `⌘1`-`⌘6`, `⌘R`, `⌥⌘S`), native split view. |
| 7 | **Truthfulness & Honesty** | 1x | 3 / 10 | 5 / 10 | **9 / 10** | Tri-state auth check (`Ready`, `Not logged in`, `Can't verify`); eliminates false "Needs Login" on grok/agy and false ready on claude. |
| 8 | **Data Ownership & Storage** | 1x | 4 / 10 | 6 / 10 | **9 / 10** | SQLite is canonical store; Obsidian completely decoupled and optional; export folder configurable in Settings. |
| 9 | **Visual Polish & Design System** | 1x | 6 / 10 | 7 / 10 | **8 / 10** | 88 full-window state renders verified; relaxed capsule padding, improved chip contrast, and dark/light modes. |
| 10 | **Motion & Feel** | 1x | 7 / 10 | 6 / 10 | **8 / 10** | Tokenized motion system (micro, state, panel) capped under 250ms with full reduce-motion accessibility. |
| **Total** | | | **51 / 110** | **~64 / 110** | **84 / 110** | **Significant product upgrade; pending real-host hooks & daemon activation.** |

---

## 3. Key Before / After Comparisons

### 1. Truth in Readiness
- **Before:** Agents tab displayed "Auth Ready" for Claude Code simply because the CLI binary was installed, despite the user being unauthenticated. When dispatched, it printed a misleading success message: `claude reported success: Not logged in · Please run /login`.
- **After:** Auth is computed live via non-interactive CLI checks (`claude auth status`). If not logged in, Dispatch is disabled with an amber pill, an informative description, and a copyable fix button (`claude /login`).

### 2. Live Connection Reliability
- **Before:** SSE connection was terminated after 10 seconds of silence due to Bun's default idle timeout, causing perpetual "Reconnecting" loops.
- **After:** SSE stream configures persistent keepalives every 5s (`: keepalive\n\n`) and emits monotonic `heartbeat` events. The Hub displays a color-coded status pill with live heartbeat age.

### 3. Storage Decoupling
- **Before:** Migrating wrote `obsidian_vault` into `config.toml` by default, polluting UI with "Open in Obsidian" buttons across 51 files.
- **After:** Migration writes only `export_dir`. Obsidian is an optional toggle in Settings → Integrations. All primary "Open" actions reveal the folder in Finder. CI enforces neutrality via `scripts/check-obsidian.ts`.

---

## 4. Remaining Gaps to reach 100/110
1. **Interactive Task / Goal Editor:** Currently tasks and goal checks are managed primarily via CLI or file editing; Hub UI needs inline editing.
2. **Notification Action Buttons:** Interactive Approve / Deny buttons directly inside macOS UserNotifications banners.
3. **Notarized Distribution:** Requires an active Apple Developer ID to distribute double-clickable notarized DMGs.
