# Round 4: H1-H5 Fixes & Real Verification Implementation Plan

> **For Claude / Gemini:** Adhere strictly to the Section 2 process rules:
> 1. Report only what you ran with real output. "Verified" means you observed the real thing's behaviour, not a status line.
> 2. Ask before touching the real machine (global Claude settings, LaunchAgents, relaunching app).
> 3. PRs only; merge via \`scripts/merge-gated.sh\`; confirm \`main\` CI after each merge.
> 4. Wiring tests: every new function reached from a real entry point in a test.

**Goal:** Fix the background daemon crash loop and port 4040 ownership conflict, implement iCloud/TCC permission degradation, add dual-scope (\`repo\` vs \`global\`) session hooks with silent exit on unadopted repos, make full-window Hub screenshots authentic with a duplicate-hash CI guard, audit all status output lines for process truthfulness, and calibrate FLOW-04 and FLOW-11.

**Architecture:**
- **Daemon & Bridge Ownership:** Daemon owns the port when started first; if an existing healthy bridge owns :4040, the daemon attaches in scheduler-only mode and never crash-loops. LaunchAgent plist specifies \`ThrottleInterval = 30\`, \`KeepAlive = { SuccessfulExit: false }\`, and a stateful crash-loop breaker.
- **TCC / iCloud Graceful Degradation:** When export directory throws \`EPERM\`/\`EACCES\`, Narada logs a warning and runs store-only without crashing; \`narada doctor\` and \`narada daemon status\` report the blocked status with actionable remediation.
- **Dual-Scope Hooks:** \`narada connect\` supports \`--scope repo\` (local) and \`--scope global\` (user-level \`~/.claude/settings.json\`). Global hooks check if current repo is adopted; if not, they exit 0 silently.
- **Hub Screenshots:** \`RenderableHubView\` provides an authentic \`HStack\`-based container for SwiftUI \`ImageRenderer\` (which fails on \`NavigationSplitView\` and \`VisualEffectView\`), backed by a new CI guard \`scripts/check-screenshots.ts\` that rejects duplicate screenshot hashes across states.

---

### Task 1: H1 - Fix Daemon Bridge Ownership, Crash-Loop Breaker & LaunchAgent Plist
**Files:**
- Modify: \`lib/daemon.ts\`
- Modify: \`lib/daemon.test.ts\`
- Modify: \`http-server.ts\`
- Modify: \`docs/flows/FLOW-11-daemon.md\`

**Steps:**
1. In \`renderLaunchAgentPlist\` (\`lib/daemon.ts\`):
   - Add \`<key>ThrottleInterval</key><integer>30</integer>\`.
   - Update \`KeepAlive\` to \`<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>\`.
2. In \`runDaemonForeground\` (\`lib/daemon.ts\`):
   - Before importing \`http-server.ts\`, probe \`http://127.0.0.1:${port}/health\`.
   - If bridge answers healthy with \`narada-bridge\`:
     - Check if token is valid. If valid, do NOT attempt to bind port 4040. Run in scheduler-only mode attached to the existing bridge. Log clearly: \`[daemon] Existing healthy Narada bridge detected on port ${port}; running supervisor scheduler attached to existing bridge.\`
   - Implement crash-loop breaker: read/write failure count in \`paths.statePath\` (\`daemon.json\`). If > 5 crashes within 120s, write issue to store, log error, and exit 0 (do not crash loop).
3. In \`http-server.ts\`:
   - In \`setupWatcher()\`, catch \`EPERM\`/\`EACCES\` without throwing, set \`exportFolderBlocked = true\`, and log: \`[narada] Export folder access restricted (EPERM). Running in store-only mode.\`
4. In \`getDaemonStatus\` (\`lib/daemon.ts\`):
   - Check if LaunchAgent is loaded via \`launchctl print gui/<uid>/com.harshabalakrishnan.narada.daemon\`.
   - Check who owns port 4040 (query \`/health\`, compare daemon PID with bridge response or \`lsof\`).
   - Check export folder accessibility.
   - Return detailed truth: \`launchctlLoaded\`, \`lastExitCode\`, \`runs\`, \`bridgeOwner\` (daemon | app | external | none), \`exportAccess\` (ok | blocked).
5. In \`docs/flows/FLOW-11-daemon.md\`:
   - Mark status: \`❌ Blocked / Under Repair\` until real multi-step verification passes.
6. Write tests in \`lib/daemon.test.ts\` verifying:
   - Plist includes \`ThrottleInterval\` and \`SuccessfulExit: false\`.
   - \`runDaemonForeground\` attaches to existing bridge without throwing or crashing.
   - \`getDaemonStatus\` distinguishes daemon PID vs another process owning :4040.
   - \`EPERM\` on export folder reports blocked status without crashing server.

---

### Task 2: H2 - Two-Scope Session Hooks (\`repo\` vs \`global\`) & Silent Unadopted Exit
**Files:**
- Modify: \`lib/hooks.ts\`
- Modify: \`lib/hooks.test.ts\`
- Modify: \`cli-commands/connect.ts\`
- Modify: \`cli-commands/hook.ts\`
- Modify: \`lib/setup.ts\`
- Modify: \`docs/flows/FLOW-04-zero-touch-session.md\`

**Steps:**
1. In \`lib/hooks.ts\`:
   - Add check in \`sessionStart\` and \`sessionEnd\`:
     - If repo is not adopted (no \`narada.project\` in git config, no \`.narada/project.toml\`, no matching project in registry):
     - Return \`{ ok: true, active: false, output: "" }\` and exit 0 silently without writing stdout/stderr.
2. In \`cli-commands/connect.ts\` and \`lib/setup.ts\`:
   - Support \`--scope <repo|global>\` (defaulting to \`repo\` for safety).
   - Document dry-run diff for global \`~/.claude/settings.json\` without modifying it without user consent.
3. In \`docs/flows/FLOW-04-zero-touch-session.md\`:
   - Mark status: \`⚠️ Partial (Automated Pass / Real Login Pending)\` stating clearly that a live Claude session has not yet fired the hook because Claude is not logged in.
4. Add tests in \`lib/hooks.test.ts\` verifying:
   - Silent exit 0 on unadopted repos.
   - Normal packet emission on adopted repos.
   - Local vs global scope configuration generation.

---

### Task 3: H3 - Renderable Full-Window Hub Screenshots & Duplicate Hash CI Guard
**Files:**
- Create: \`scripts/check-screenshots.ts\`
- Modify: \`menubar/Sources/Narada/StateRenderer.swift\`
- Modify: \`package.json\` (add script check:screenshots)
- Modify: \`.github/workflows/ci.yml\` (run check:screenshots in test job)

**Steps:**
1. Create \`scripts/check-screenshots.ts\`:
   - Reads \`docs/screenshots/full/\`.
   - Computes SHA-256 for all PNGs.
   - Groups by base state name (e.g. \`01-hub-timeline-populated\`).
   - Fails with exit 1 if any two different state names share the exact same hash (catching yellow "no entry" sign placeholders).
2. In \`StateRenderer.swift\`:
   - Implement \`RenderableHubWindowView\`:
     - Uses \`HStack(spacing: 0)\` layout with 240pt sidebar and detail pane.
     - Replaces \`NavigationSplitView\` and \`VisualEffect\` (which fail in \`ImageRenderer\`) with native SwiftUI parchment containers.
     - Renders sidebar project list, header toolbar, selected tab content (Timeline, Claims, Issues, Approvals, Agents, Goal), and connection pills.
3. Re-run \`Narada --render-states docs/screenshots\` to generate authentic screenshots.
4. Run \`bun scripts/check-screenshots.ts\` to verify 0 duplicate hashes across states.
5. In PR description, describe the visual appearance of at least 5 generated Hub images.

---

### Task 4: H5 - Audit Status & Doctor Lines & Clarify Project Archiving
**Files:**
- Modify: \`cli-commands/daemon.ts\`
- Modify: \`cli-commands/doctor.ts\`
- Modify: \`cli-commands/connect.ts\`

**Steps:**
1. Audit all status commands:
   - \`narada daemon status\`: ensure "Bridge: healthy" explicitly states \`(hosted by app PID <n>)\` or \`(hosted by daemon PID <n>)\`, never claiming the daemon is healthy if only the app is running.
   - \`narada connect --status\`: verify process claims.
   - \`narada doctor\`: report export folder TCC permission status and background service viability.
2. Solicit user confirmation in chat regarding archiving test projects (\`Alpha\`, \`Beta-2\`, \`Gamma Project\`).

---

### Task 5: Testing, PR & Gated Merge
**Steps:**
1. Run all checks locally: \`bunx tsc --noEmit\`, \`bun scripts/check-obsidian.ts\`, \`bun scripts/dead-exports.ts\`, \`bun scripts/check-screenshots.ts\`, \`bun test lib/\`.
2. Push branch, open PR, and merge via \`./scripts/merge-gated.sh <pr>\`.
3. Confirm green CI on \`main\`.
