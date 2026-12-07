# Narada Product & Engineering Backlog

This backlog synthesizes all identified product gaps, user experience refinements, and architectural roadmap items resulting from the comprehensive flow-by-flow audit and review scales.

Items are prioritized into **P0** (Essential product completeness), **P1** (Core developer workflow enhancements), and **P2** (Ecosystem & polish).

---

## P0: Essential Product Completeness

| ID | Title | Description | Effort | Status |
|---|---|---|:---:|:---:|
| **B-01** | **Hub Inline Task & Goal Editor** | Inline task creation, task completion toggling, and goal check command editing/execution shipped in Hub Tasks & Goal tabs (PR #22, #26). Future polish: inline title editing and drag-to-reorder. | Done / Polish | **Shipped** (Core) |
| **B-02** | **First-Run Welcome Wizard** | Shipped: Implemented interactive 3-step onboarding modal sheet (`WelcomeWizardSheet`) stepping through Daemon/Bridge health check, Agent Discovery (`claude`, `codex`, `grok`, `agy`), and Git repo adoption (`initRepoProject`) / project creation, with "Welcome Tour…" in Help menu and automated first-run presentation. | Small (2d) | **Shipped** |
| **B-03** | **Interactive Notification Actions** | Shipped: Implemented `UNNotificationAction` and `UNNotificationCategory` for `com.apple.usernotifications`. Human-in-the-loop approval requests present "Approve" and "Deny" directly in the macOS notification banner, resolving approvals via bridge without foregrounding the app, with fallback to Hub Approvals tab on banner tap. | Medium (3d) | **Shipped** |
| **B-04** | **Live Real-Agent Zero-Touch Run** | Verified 2026-10-17 with Codex 0.163.0: two supervised cycles (claim -> edit -> MCP heartbeat/post_event -> done) in an isolated sandbox; see docs/executors.md. Claude Code and Grok live runs still need login. | Small (1d) | **Done** (Codex) |

---

## P1: Core Developer Workflow Enhancements

| ID | Title | Description | Effort | Suggested Owner |
|---|---|---|:---:|---|
| **B-05** | **Per-Project Supervisor Settings UI** | Shipped: Hub Settings tab (⌘8) backed by `GET /api/project/config` and `POST /api/project/supervisor`. Configures supervisor parameters (`autostart`, `executor`, `max_cycles`, `max_minutes`, `claim_ttl_s`), persisting directly to `.narada/project.toml`. | Medium (2d) | **Shipped** |
| **B-06** | **Menubar Popover State Parity** | Shipped: Ported live supervisor activity streaming, start time tracking, and `CardActionStateMachine` action states (.approveDeny, .openIssue, .dispatch, .watch, .open) into `ProjectCard.swift` with inline progress banner, click-to-timeline navigation, and EOF-safe background process monitoring. | Medium (3d) | **Shipped** |
| **B-07** | **Audit Log Visual Viewer** | Shipped 2026-10-17: Hub **Audit** tab (⌘7) backed by `GET /api/audit?project=`, newest first, with a failures-only filter. Rows are metadata only (tool, actor, transport, outcome, error code, duration). | Medium (2d) | Menubar / UI (**Done**) |
| **B-08** | **Captured Real Transcript Fixture** | Codex done 2026-10-17: a real `codex exec --json` success stream (`fixtures/codex-live-turn-completed.jsonl`) is replayed in `executors.test.ts`. Still open: an ACP (Grok) transcript, which needs `grok login`. | Small (1d) | Backend / Testing (Codex done) |
| **B-09** | **Linux Daemon (systemd) Hardware Validation** | The systemd user unit generator exists in `lib/daemon.ts`. Validate the service unit and scheduler loop on a native Ubuntu / Debian headless Linux machine. | Small (1d) | Systems / Linux |

---

## P2: Ecosystem, Packaging & Polish

| ID | Title | Description | Effort | Suggested Owner |
|---|---|---|:---:|---|
| **B-10** | **Apple Developer ID & Notarized Distribution** | ⚠️ **Requires Paid Apple Developer Account ($99/yr):** Configure code-signing identities, hardened runtime entitlements, and `xcrun notarytool` automation in GitHub Actions to produce double-clickable, Gatekeeper-approved universal `.dmg` / `.zip` releases. *(Must not be faked)*. | Medium (3d) | Release Engineering |
| **B-11** | **Automatic Update Mechanism** | Integrate native Sparkle 2 framework into `menubar/` (or auto-update CLI checker via GitHub Releases API) to notify users of new versions. | Medium (3d) | Release Engineering |
| **B-12** | **Data Export & Import Utility** | CLI shipped 2026-10-17: `narada backup` / `narada restore` (dry run by default; see README). Verified against the real store (185 events, 78 export files). Still open: a Hub action. | Small (2d) | Backend / CLI (CLI done) |
| **B-13** | **Documentation Site & Marketing README Overhaul** | Refresh `README.md` and build a static documentation site showcasing the local agent bus architecture, zero-touch session hooks, supported executors, and animated terminal GIFs. | Medium (2d) | Developer Relations |

---

## Backlog Grooming Notes
- **Moat & Strategy:** Narada's key advantage is privacy, zero cloud dependency, and local SQLite ownership. All future items should preserve loopback-only binding (`127.0.0.1`) and never introduce mandatory cloud accounts.
- **Apple Developer ID Requirement:** Documented explicitly as a prerequisite for external user distribution; local developers can continue building from source using `swift build` and `scripts/build-app.sh`.
