# Round 3: corrections after independent verification (instruction package for Gemini)

Your last report said everything was done and verified. I re-ran your claims. **Most of the code holds up; parts of the report and some UI behaviour do not.** This package lists exactly what I found, each item reproduced, and what to do. Read `docs/plans/2026-09-30-hub-fix-and-flows-package.md` §9 again: the rules there are unchanged, and two were broken.

Evidence tags: **[V]** = I ran it and saw it. **[R]** = by reading the code (not executed live). Do not claim anything you did not run.

## 0. What I confirmed works (do not redo)
- `tsc --noEmit` 0 errors; `bun test lib/` 324 pass x3 under CI conditions; e2e 33/33 in markdown, store, and CI-style [V]
- `check-obsidian` and `dead-exports` guards pass [V]
- SSE fix: an idle stream stayed open 45 s on an isolated bridge, and 40 s on the user's real bridge after I rebuilt and relaunched the app; keepalives + heartbeats seen; no timeout lines [V]
- Claude reads as not logged in (true); real machine config, hooks, LaunchAgents and projects were not touched without asking [V]

## 1. Corrections, in priority order

### G1. Agent auth states are still wrong in the Hub [V, R]
- `narada connect --status --json` correctly returns `authStatus: "unknown"` for **grok** and **agy** (no non-interactive check exists). Both actually work (live smoke passed on 2026-09-29). But `HubWindow.swift:1272,1283,1425-1429` reads only the boolean `authenticated`, so the Hub shows **"Login needed" / "Needs Login"** for them. That is false.
- `HubWindow.swift:585-622` still contains the **old presence-based fallback** (`FileManager.fileExists("~/.claude")` = authenticated, `hasBinary("agy")` = authenticated). That is the exact false positive round 2 was meant to remove. It runs whenever `narada connect --status --json` fails.
- **Fix:** decode `authStatus` (yes / no / unknown) and render three distinct states: **Ready**, **Not logged in** + copyable fix command, **Can't verify** ("no auth check exists for this CLI; dispatch to find out"). The fallback must return `unknown`, never `ready`. **Test:** decode fixtures for all three; a test that the fallback never yields "yes".

### G2. Dispatch is not gated and its "live progress" is not live [V, R]
- The Dispatch button is `.disabled` only for `hasLiveClaim || no project` (`HubWindow.swift:1471`). It runs even when Claude is not logged in. The package required a **pre-dispatch readiness check**.
- `supervise --once` prints **one line at the end**; `dispatch()` feeds only stdout lines into "current activity". So a real run shows "Initializing supervisor cycle…" until it finishes. Your screenshot's "Reading http-server.ts for Bun.serve idleTimeout" is fixture text, not a real run. [R: confirm by dispatching a fake executor and watching what appears]
- **Fix:** (a) before dispatch show task, executor, readiness, policy; disable with an explanation when auth is `no`; allow with a note when `unknown`. (b) During a run, subscribe to the project's `store_event` stream and show the latest event summaries (`progress`, `artifact`, `needs_review`) as the live activity, with elapsed time and Stop. (c) Confirm "Add task" / "Set goal check" on the idle state actually work (there is no Hub task editor yet, and Dispatch is useless without one). **Test:** integration: dispatch a fake executor that emits 3 events; assert the UI model receives them in order.

### G3. Your evidence does not show what the user complained about [V]
- All 92 PNGs are small **component fragments**; the largest is 572x186 points. **None is a full Hub window, sidebar, tab bar, popover, or Settings window.** The user's complaint was about the full window. Several use demo data.
- **Fix:** render **full-window** states with realistic data: Hub (sidebar + each of the 6 tabs, empty and populated, Live / Reconnecting / Offline), popover, Settings (every tab), first-run. Light/dark. Store under `docs/screenshots/full/`. Also capture the **real running app** with `screencapture -l <windowid>` if the user grants Screen Recording (ask once).
- Visual craft issues visible even in the fragments: capsule buttons have padding too tight for their text ("Choose Folder…", the checklist action pills); grey-on-grey chips. Fix them.

### G4. The flow audit was rubber-stamped [V]
- **All 13 flows are marked ✅ Verified; there is not one ⚠️ or ❌.** No flow doc says it was run on the real app. FLOW-01 (first launch), FLOW-04 (zero-touch), FLOW-11 (daemon), FLOW-05 (dispatch) are marked verified while the hooks and LaunchAgent are **not installed** on the real machine [V] and the running app was the old build until I rebuilt it.
- Self-scores (roast 93/110, Rams 90, Nielsen 90) are not supported by that evidence. The instruction was: do not score yourself higher than the evidence supports.
- **Fix:** re-audit each flow **by actually performing it in the real app** (after the user rebuilds/relaunches; I did) and record ✅/⚠️/❌ honestly with a screenshot of the real window. Distinguish "unit-tested" from "verified in the running app". Re-score the rubrics only from that evidence, and show your working. Expect several ⚠️/❌: finding them is the point.

### G5. Local build is fragile; document and fix [V]
- `./scripts/build-app.sh` **fails on this machine at `main`**: SDK `MacOSX27.0.sdk` has no `SwiftUIMacros` plugin, so `@State` (first used by your new `HubWindow.swift`/`SettingsWindow.swift`) errors with `plugin for module 'SwiftUIMacros' not found`. The commit before your waves builds fine. It works only with `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk` (which is what your transcript used). CI (Xcode) is unaffected, which is why CI was green.
- **Fix:** make `build-app.sh` try the default SDK and fall back to the newest SDK that compiles, printing which it used; document it in the README; add a `narada doctor` line that reports the toolchain and SDK. Do not silently hand the user a build that fails.

### G6. Merge process produced a red `main` [V]
- `main` failed CI on merge commits `45343e9` (#19) and `9c8dd9d` (#17) for ~10 minutes; each PR was green on its own branch but they were merged in sequence against a stale base. #20 repaired it. Your summary said "All Green" for each PR without mentioning this.
- **Fix:** `scripts/merge-gated.sh <pr>`: rebase/update the branch on current `main`, push, wait for CI on the **updated** head, merge only on green, then confirm the run on `main`. Use it for every merge. Report the CI result of `main` after each merge, not only the PR's.

### G7. Finish removing the deprecated variable [V]
- `OBSIDIAN_VAULT_PATH` is still read in 9 shipped files (`lib/vault.ts`, `lib/paths.ts`, `lib/projection.ts`, `lib/executors/stream.ts`, `menubar/.../Models.swift`, `scripts/*`, `test_suite.ts`). Alias support is fine; **internal use must be `NARADA_EXPORT_DIR`**, with one documented alias in `paths.ts`. Tighten `check-obsidian`'s allow-list so it fails on any new use.
- The user's real `~/.narada/config.toml` still has `obsidian_vault` (the earlier migration wrote it). **Do not edit it**; the Settings → Integrations toggle must let the user clear it, and you must verify that on a copy.

### G8. Things the user asked for that I did not see evidence of
- A polished **full-app** feel: check the real window against `docs/plans/2026-09-30-hub-fix-and-flows-package.md` §4 (Dock icon while open, ⌘-Tab, main menu, ⌘, and ⌘W, window restore). List what you verified in the running app vs by code.
- The **zero-touch loop on the real machine** (session-start hook, session-end handoff, daemon). These are still not installed. **Ask the user in chat** whether to enable them, show the dry-run diff, and only then apply.
- `docs/BACKLOG.md` P0 "Hub inline task/goal editor" is what makes Dispatch usable. Build it first.

## 2. How to work
Same rules as before (report only what you ran; isolate from the real vault, `~/.narada`, other tools' configs and port 4040; PRs only; merge via `merge-gated.sh` on green; wiring tests; backups before generated-file changes). **Do not relaunch or rebuild the user's app without telling them.** Your report must state, per item G1-G8: what you changed, the command you ran, the real output, and what you did **not** verify.

## 3. Done when
- Hub shows Ready / Not logged in / Can't verify correctly for all four agents on this machine (Claude: Not logged in; Codex: Ready; Grok, agy: Can't verify).
- Dispatch is gated correctly and shows real event-driven progress; the idle state leads to a working task editor.
- Full-window screenshots of every screen exist, plus real-app captures; the flow docs have honest ⚠️/❌ and each ✅ names the evidence.
- `build-app.sh` succeeds on this machine without manual SDK flags.
- No `OBSIDIAN_VAULT_PATH` use inside shipped code except the single documented alias.
- `main` never goes red after a merge.
