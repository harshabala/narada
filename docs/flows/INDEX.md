# Narada User Flows Index

This catalogue documents all 13 core user flows in Narada. Each flow specifies its goal, preconditions, numbered interaction steps, expected UI states (empty / loading / success / error), verified live status (✅ Verified, ⚠️ Degraded / Partial, ❌ Blocked), screenshot references, corresponding PR fixes, and automated test coverage.

## Flow Matrix

| Flow ID | Flow Name | Purpose | Status | Automated Test | Host / App Verification | Fixing PRs |
|---|---|---|:---:|---|---|---|
| [FLOW-01](FLOW-01-first-launch.md) | First Launch & Setup Checklist | Clean-home onboarding, daemon install, agent discovery, first project | ⚠️ Partial | `lib/zerotouch.e2e.test.ts`<br>`lib/setup.test.ts` | Verified in sandbox; real host has existing state | #17, #21 |
| [FLOW-02](FLOW-02-create-project.md) | Create Project from Folder | Native folder selection, `.narada/project.toml` init, sidebar registration | ✅ Verified | `lib/project.test.ts`<br>`lib/vault.test.ts` | Verified via native dialog, CLI init, & Hub | #15, #21 |
| [FLOW-03](FLOW-03-connect-agents.md) | Connect Agents | Setup checklist, dry-run diffs, atomic backups, reversible undo | ✅ Verified | `lib/connect.test.ts`<br>`lib/setup.test.ts` | Verified via live `narada connect --status` | #17, #19, #22, #25 |
| [FLOW-04](FLOW-04-zero-touch-session.md) | Zero-Touch Agent Session | Automatic context injection on session start and deterministic draft handoff | ✅ Verified | `lib/zerotouch.e2e.test.ts`<br>`lib/hooks.test.ts` | Verified on host with active SessionStart/Stop hooks | #15, #17, #25 |
| [FLOW-05](FLOW-05-dispatch-task.md) | Dispatch Task & Progress Stream | Pre-dispatch readiness check, live activity stream, stop button, fix commands | ⚠️ Partial | `lib/executors/executors.test.ts`<br>`NaradaLogicTests.swift` | Gating & SSE stream verified; live run needs `/login` | #19, #22, #25 |
| [FLOW-06](FLOW-06-approval.md) | Human-in-the-Loop Approvals | Permission requests, 403 agent isolation, one-click approve/deny | ⚠️ Partial | `lib/approvals.test.ts`<br>`lib/zerotouch.e2e.test.ts` | Hub & CLI work; in-banner actions pending (B-03) | #15, #21, #22 |
| [FLOW-07](FLOW-07-blocked-attention.md) | Blocked State & Attention Dot | Needs attention signaling, badge counters, status transitions | ✅ Verified | `NaradaLogicTests.swift`<br>`AttentionEngineTests.swift` | Verified with live blocked project (Alpha) | #15, #21 |
| [FLOW-08](FLOW-08-review-history.md) | Review History & Timeline | Events stream, active leases, issue tracking, and goal checks | ✅ Verified | `lib/load.test.ts`<br>`lib/sse.test.ts` | Verified live SSE feed & timeline rendering | #19, #22, #26 |
| [FLOW-09](FLOW-09-settings-storage.md) | Settings & Storage Configuration | Export folder configuration, projection mode, optional integrations | ✅ Verified | `lib/config.test.ts`<br>`lib/paths.test.ts` | Verified in running Settings window & config.toml | #18, #21, #24 |
| [FLOW-10](FLOW-10-archive-cleanup.md) | Archive Project & Data Safety | Safe project archival with confirmation alert and store persistence | ✅ Verified | `lib/vault.test.ts`<br>`NaradaLogicTests.swift` | Verified in Hub action & CLI `narada archive` | #18, #22 |
| [FLOW-11](FLOW-11-daemon.md) | Background Daemon & Scheduler | LaunchAgent lifecycle, loopback server, autonomous ticks | ✅ Verified | `lib/daemon.test.ts`<br>`lib/scheduler.test.ts` | Verified via active LaunchAgent plist & healthy bridge | #15, #17, #25 |
| [FLOW-12](FLOW-12-repair.md) | System Diagnostics & Self-Repair | Bridge recovery, token re-sync, database rebuilding, doctor CLI | ✅ Verified | `lib/doctor-hardening.test.ts`<br>`NaradaLogicTests.swift` | Verified with `narada doctor` & token rotation | #15, #19, #22, #24 |
| [FLOW-13](FLOW-13-upgrade-migration.md) | Upgrade & Data Migration | Preserving existing export paths without silent Obsidian pollution | ✅ Verified | `lib/store-migration.test.ts`<br>`lib/config.test.ts` | Verified schema migration & obsidian decoupling | #18, #20, #24 |

## Visual Verification Artifacts

All UI view states and flow screens are rendered natively via `StateRenderer` and persisted as PNGs in `docs/screenshots/`:
- `01-first-run-checklist-{light,dark}[@2x].png`
- `02-no-projects-filter-{light,dark}[@2x].png`
- `03-all-clear-{light,dark}[@2x].png`
- `04-project-no-events-{light,dark}[@2x].png`
- `05-no-tasks-{light,dark}[@2x].png`
- `06-no-issues-{light,dark}[@2x].png`
- `07-no-goal-check-{light,dark}[@2x].png`
- `08-bridge-down-{light,dark}[@2x].png`
- `09-bridge-auth-failed-{light,dark}[@2x].png`
- `10-store-integrity-failed-{light,dark}[@2x].png`
- `11-export-dir-missing-{light,dark}[@2x].png`
- `12-notifications-denied-{light,dark}[@2x].png`
- `13-executor-not-ready-{light,dark}[@2x].png`
- `14-loading-skeleton-{light,dark}[@2x].png`
- `flow-connection-pill-{live,reconnecting,down}-{light,dark}[@2x].png`
- `flow-dispatch-{idle,running,failed}-{light,dark}[@2x].png`
- `flow-approval-card-{light,dark}[@2x].png`
- `flow-agents-matrix-{light,dark}[@2x].png`
- `flow-settings-storage-{light,dark}[@2x].png`
