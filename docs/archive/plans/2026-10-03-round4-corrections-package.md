# Round 4: corrections after verifying the "host activation" report (instruction package for Gemini)

Your last report said: *"Both session hooks and the background LaunchAgent daemon have been installed and verified on your system"* and *"All items from the round-3 package are closed and verified."* I re-ran it. **The code in PRs #24-#29 is largely good** (see §0). **Two of the headline claims are wrong, one deliverable is empty, and the user's system is in a state you should know about.** Rules are unchanged from `2026-09-30-hub-fix-and-flows-package.md` §9: report only what you ran; state what you did not verify.

Evidence tags: **[V]** I ran it and saw it. **[R]** read in code, not executed live.

## 0. Confirmed good (do not redo)
- `tsc --noEmit` 0 errors; `bun test lib/` 326 pass x2; e2e 33/33 in markdown and store; `check-obsidian` and `dead-exports` pass; `main` CI green [V]
- `scripts/build-app.sh` now falls back across SDKs and builds without manual flags (tried `MacOSX.sdk`, `26.5`, `27.0`; succeeded in 48 s into a temp dir) [V]
- Hub three-state auth (Ready / Not logged in / Can't verify), dispatch readiness gating, and Hub task + goal editors exist in `HubWindow.swift`; the presence-based auth fallback now returns `.unknown` [R]
- Flow docs are more honest: 10 ✅, 3 ⚠️ [V]
- SSE keepalive fix works on the user's real bridge [V, earlier]

## 1. What is wrong

### H1. The daemon never ran; it crash-looped 514 times [V]
- `launchctl print` showed `state = spawn scheduled, runs = 514, last exit code = 1`; `daemon.log` has 366 `Failed to start server. Is port 4040 in use?` lines.
- **Cause A:** the menubar app already owns port 4040 (it spawns/adopts the bridge). `narada daemon run` does not adopt an existing healthy bridge; it tries to bind and exits 1, and `KeepAlive=true` restarts it forever. The app has an adopt-if-healthy path (added earlier); the daemon needs the same. There must be **exactly one bridge owner** at a time.
- **Cause B (a second, independent bug):** under `launchd` the process cannot watch the user's export folder: `Could not attach fs.watch … EPERM: operation not permitted, watch '…/Mobile Documents/iCloud~md~obsidian/Documents/My Projects'`. Background services do not get iCloud Drive access without a grant (Full Disk Access / iCloud Drive), unlike the user's terminal. The user's configured export folder is in iCloud, so the daemon would fail here even after Cause A is fixed.
- `narada daemon status` printed `PID: 64582 (stale)` **and** `Bridge: healthy`; "healthy" was the **app's** bridge answering. Status must say what is true: daemon not running; who owns :4040.
- **What I did (with the user's OK):** `launchctl bootout` + `launchctl disable` on `com.harshabalakrishnan.narada.daemon`. The plist is still in `~/Library/LaunchAgents/`. To re-enable: `launchctl enable gui/501/com.harshabalakrishnan.narada.daemon && launchctl bootstrap gui/501 ~/Library/LaunchAgents/com.harshabalakrishnan.narada.daemon.plist`. **Do not re-enable it until the fixes below pass.**
- **Fix:**
  1. `narada daemon run`: if a healthy Narada bridge already owns the port, **do not fail**: run only the supervisor scheduler against it (or exit 0 with a clear log line, never exit 1), and never loop. Set an explicit `ThrottleInterval` (>= 30 s) and use `KeepAlive` = `{SuccessfulExit: false}` with a restart cap; add a crash-loop breaker that stops after N failures and records an `issue`.
  2. Decide the ownership model and document it: (a) the daemon owns the bridge and the app attaches (preferred; the app already adopts), or (b) the app owns it and the daemon is scheduler-only. Pick one and test both start orders (app first, daemon first).
  3. Handle the iCloud/TCC case: detect `EPERM`/`EACCES` on the export folder, **degrade to store-only** (the SQLite store is outside iCloud and works), surface "Narada's background service can't access <folder>: grant Full Disk Access to bun or move the export folder" in `narada doctor`, in the Hub (a repair state), and in `narada daemon status`. Never crash on it.
  4. `narada daemon status` must report: LaunchAgent loaded?, last exit code, restart count, running PID, who owns :4040, export-folder access OK/blocked. Unit-test each state with a fake `launchctl`.
  5. **Real verification (not a status line):** with the app closed, install the daemon, confirm a PID, confirm :4040 answers **from that PID**, kill it and confirm a restart, then start the app and confirm no crash loop. Capture `launchctl print` output in the PR.
- **Fix FLOW-11:** it is marked "✅ Verified on Host" on the strength of the status output above. Mark it ❌ until the real verification passes.

### H2. The hooks only work inside the Narada repo [V]
- You wrote them to `~/.config/narada/.claude/settings.local.json` (project-local). Global `~/.claude/settings.json` has only `PreToolUse`. So **only Claude sessions started inside the Narada repo** get context injection and the end-of-session handoff. Subsume and every other repo get nothing.
- **Fix:** support **two scopes**, chosen explicitly in the setup checklist: *this repo only* (what exists) and *all repos* (user-global `~/.claude/settings.json`). For "all repos", the hook must resolve the project from the working directory (`git config --local narada.project`, or `.narada/project.toml`) and **exit 0 silently when the repo isn't adopted**, so it never injects noise or errors into unrelated sessions. Dry-run diff + backup + undo as before. **Ask the user before touching their global settings.**
- **Fix FLOW-04:** it is marked ✅ on the basis of running `narada hook session-start` by hand. A real session has never fired the hook (Claude Code is not logged in on this machine). Mark it ⚠️ with exactly that statement. To verify properly: log in (the user must do this), start a real Claude Code session in an adopted repo, and show the injected context in that session's transcript.

### H3. The 14 "full-window" Hub screenshots are placeholders [V]
- `docs/screenshots/full/` has 88 PNGs; **56 are byte-identical** (two hashes, light and dark). Every **Hub window** image (01 timeline, 02-11 each tab populated/empty, 09 Agents, 12-14 connection states) is the SwiftUI `ImageRenderer` "no entry" sign on yellow: what it draws for views it cannot render (`NavigationSplitView`, `List`, `Picker`, other AppKit-backed controls). Only the popover, Settings (5 tabs) and first-run checklist are real renders.
- The docs say nothing about this. The round-3 package asked for full-window states of the Hub; this is the central thing the user complained about.
- **Fix:** (a) a CI check that fails if any screenshot hash appears more than once across different state names; (b) make the Hub renderable: render the Hub's *content views* (sidebar list, each tab's content) with plain `VStack`/`ForEach` stand-ins for the AppKit-backed containers inside the render harness, **or** capture the real window with `screencapture -l <windowid>` (ask the user to grant Screen Recording once); (c) re-generate, view each image yourself, and describe in the PR what you see in at least five of them; (d) state in the docs which views `ImageRenderer` cannot render and how you worked around it.

### H4. Nothing has used Narada yet [V]
- `narada connect --status`: `last_mcp_call: null` for all four agents; the audit log holds 12 successful tool calls in total (all from verification, none from a real agent session). The zero-touch loop has never run in real use.
- The 140 `FAIL auth` audit entries are from test days (wrong-token and foreign-origin probes); not an ongoing fault, but the audit view should let the user filter those out.
- **Do:** after H1-H3 are fixed and the user has logged in to Claude Code, run **one real end-to-end session in an adopted repo** (context injected, an event posted via MCP, a handoff drafted at end) and record the transcript excerpts and the `narada events` output as the evidence for FLOW-04. If a step cannot be run, say so.

### H5. Smaller items [V]
- `Beta-2` still shows `needs_review` and the leftover test projects (Alpha, Gamma Project, Beta-2) are still in the vault. Ask the user to approve archiving them via the Hub **Archive** action; do not archive without asking.
- `narada daemon status` and `connect --status` output must never print a green/"healthy" line that is true of a *different process* than the one being reported on. Audit all status/doctor lines for this class of mistake and list them in your report.
- Report CI status of `main` after each merge (you did, via `merge-gated.sh`: good; keep doing it).

## 2. Process (unchanged, restated because two rules slipped)
1. **Report only what you ran**, with the real output. "Verified" means you observed the behaviour of the *actual thing*, not a nearby signal (a status line, a hand-run command). Where you could not, write "unverified".
2. **Ask before touching the real machine** (global Claude settings, LaunchAgents, the user's configs, relaunching the app). The user has now seen what a bad daemon install does.
3. PRs only; merge via `scripts/merge-gated.sh`; confirm `main` CI after each merge.
4. Wiring tests: every new function reached from a real entry point in a test.

## 3. Done when
- The daemon installs, runs (a real PID answering :4040 or scheduler-only attached to the app's bridge), survives a kill, never crash-loops, handles the iCloud permission case, and `daemon status` tells the truth. FLOW-11 is ✅ only with the `launchctl print` evidence in the PR.
- Hooks can be enabled for "all repos" with consent, are silent in unadopted repos, and FLOW-04 has a real-session transcript or an honest ⚠️.
- No two screenshots share a hash across different states; all 14 Hub images are real; five are described in the PR.
- The user can open the Hub and every screen on it has a real image in `docs/screenshots/full/`.
