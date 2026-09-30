# Narada Product & Engineering Backlog

This backlog synthesizes all identified product gaps, user experience refinements, and architectural roadmap items resulting from the comprehensive flow-by-flow audit and review scales.

Items are prioritized into **P0** (Essential product completeness), **P1** (Core developer workflow enhancements), and **P2** (Ecosystem & polish).

---

## P0: Essential Product Completeness

| ID | Title | Description | Effort | Suggested Owner |
|---|---|---|:---:|---|
| **B-01** | **Hub Inline Task & Goal Editor** | Today tasks and goal check commands are initialized or managed via CLI (`narada task`, `.narada/project.toml`). Provide inline task creation, editing, status toggling, and goal check configuration directly inside the Hub Tasks & Goal tab. | Medium (3d) | Menubar / UI |
| **B-02** | **First-Run Welcome Wizard** | Complement the empty state checklist with an interactive guided onboarding modal on very first launch that steps through Daemon setup, Agent discovery, and first repo adoption. | Small (2d) | Menubar / UI |
| **B-03** | **Interactive Notification Actions** | Implement `UNNotificationAction` for `com.apple.usernotifications` so approval requests display "Approve" and "Deny" buttons directly inside the macOS banner, resolving approvals without foregrounding the app. | Medium (3d) | macOS AppKit / Menubar |
| **B-04** | **Live Real-Agent Zero-Touch Run** | Once the developer authenticates Claude Code (`claude /login`) or Codex (`codex login`), perform an end-to-end live verification run with a real coding agent and record the full lifecycle. | Small (1d) | Integration / QA |

---

## P1: Core Developer Workflow Enhancements

| ID | Title | Description | Effort | Suggested Owner |
|---|---|---|:---:|---|
| **B-05** | **Per-Project Supervisor Settings UI** | Allow configuring supervisor parameters (`max_cycles`, `max_minutes`, `autostart`, `claim_ttl_s`, custom executor) via a dedicated project settings tab in the Hub, saving directly to `.narada/project.toml`. | Medium (2d) | Menubar / Bridge |
| **B-06** | **Menubar Popover State Parity** | Port the Hub's primary action state machine (`CardActionStateMachine`) and live dispatch streaming controls back into the compact menubar popover so quick actions share 100% parity with the Hub window. | Medium (3d) | Menubar / SwiftUI |
| **B-07** | **Audit Log Visual Viewer** | Add an Audit Log viewer tab in the Hub window that inspects `$NARADA_HOME/audit.jsonl` with filtering by project, actor, and tool call, providing visual auditability for all agent tool invocations. | Medium (2d) | Menubar / UI |
| **B-08** | **Captured Real ACP Transcript Fixture** | Capture an authentic multi-turn Agent Client Protocol (ACP) JSON-RPC conversation transcript from a live agent session and add it as a deterministic mock test fixture in `lib/executors/executors.test.ts`. | Small (1d) | Backend / Testing |
| **B-09** | **Linux Daemon (systemd) Hardware Validation** | The systemd user unit generator exists in `lib/daemon.ts`. Validate the service unit and scheduler loop on a native Ubuntu / Debian headless Linux machine. | Small (1d) | Systems / Linux |

---

## P2: Ecosystem, Packaging & Polish

| ID | Title | Description | Effort | Suggested Owner |
|---|---|---|:---:|---|
| **B-10** | **Apple Developer ID & Notarized Distribution** | ⚠️ **Requires Paid Apple Developer Account ($99/yr):** Configure code-signing identities, hardened runtime entitlements, and `xcrun notarytool` automation in GitHub Actions to produce double-clickable, Gatekeeper-approved universal `.dmg` / `.zip` releases. *(Must not be faked)*. | Medium (3d) | Release Engineering |
| **B-11** | **Automatic Update Mechanism** | Integrate native Sparkle 2 framework into `menubar/` (or auto-update CLI checker via GitHub Releases API) to notify users of new versions. | Medium (3d) | Release Engineering |
| **B-12** | **Data Export & Import Utility** | CLI and Hub action `narada export backup` / `narada import backup <tar.gz>` to create portable archives of SQLite store, audit logs, and configuration for seamless transfer between machines. | Small (2d) | Backend / CLI |
| **B-13** | **Documentation Site & Marketing README Overhaul** | Refresh `README.md` and build a static documentation site showcasing the local agent bus architecture, zero-touch session hooks, supported executors, and animated terminal GIFs. | Medium (2d) | Developer Relations |

---

## Backlog Grooming Notes
- **Moat & Strategy:** Narada's key advantage is privacy, zero cloud dependency, and local SQLite ownership. All future items should preserve loopback-only binding (`127.0.0.1`) and never introduce mandatory cloud accounts.
- **Apple Developer ID Requirement:** Documented explicitly as a prerequisite for external user distribution; local developers can continue building from source using `swift build` and `scripts/build-app.sh`.
