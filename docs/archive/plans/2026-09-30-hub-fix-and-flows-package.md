# Narada: fix the Hub, finish the flows, finish removing Obsidian (instruction package for Gemini)

**Read all of this before touching anything.** Sections 1-2 are what the user found and what I verified. 3-8 are the work. 9 is the rules. The previous package's work was merged and works in tests, but the user then *used the app* and found it does not work as a product. That gap is the subject of this package.

Evidence tags: **[V]** verified on this machine today (command + real output). **[J]** my judgment. Do not upgrade a [J] to [V] without running something.

Repo: `~/.config/narada` (github.com/harshabala/narada), `main` = `a01ef6a` (PR #15). Work in isolated git worktrees, open PRs, **merge only when CI is green** (see §9).

---

## 1. What the user reported (after actually using the app)

1. The **full Hub window** (not the menubar popover) "needs a lot of polish". Use the Hub as the main surface.
2. **Agents tab → "Connect agents"** only says "Connected"; the user thinks it does nothing.
3. **Selecting Claude and clicking Dispatch** appeared to do nothing.
4. The Hub shows **"Reconnecting"**.
5. **Settings and the UI still say Obsidian**, though we set out to remove that dependency.
6. Asked for: go **user flow by user flow**, write documents, run **all review scales**, and list **what is left to build**.

## 2. Root causes (all reproduced by me)

| # | Symptom | Root cause | Evidence |
|---|---|---|---|
| R1 | "Reconnecting" is permanent | The SSE stream to `/api/events` **closes after ~9-10 s of silence** (Bun's default `idleTimeout` is 10 s), so the app reconnects forever. The server's keepalive interval is 30 s, too slow, and it isn't an SSE comment. | [V] `curl -sN -H "Authorization: Bearer $(cat ~/.narada/token)" http://127.0.0.1:4040/api/events` stayed open **9 s**. [V] bridge log: `[Bun.serve]: request timed out after 10 seconds. Pass idleTimeout to configure.` [V] every REST endpoint the app uses returns 200, so auth is fine. |
| R2 | Agents panel says **"Auth Ready" for Claude** | `narada connect --status` reports `authenticated: true` for claude, but the CLI itself says it is **not logged in**. The status check does not measure auth. | [V] `narada connect --status --json` → claude `"authenticated": true`; `claude auth status` → `"loggedIn": false, "authMethod": "none"`. |
| R3 | "Connect agents" appears to do nothing | All four agents **are already registered** (that part worked). The button runs `narada connect --yes` silently and re-shows "Connected". There is no result, diff, or explanation. Worse, "Connected" only means *MCP registered*; **session hooks and the daemon (the zero-touch parts) are not installed** and the UI doesn't say so. | [V] `ProjectStore.connectAgents()` = `_ = runCLI(["connect","--yes"])`. [V] Claude Code hooks on this machine are `PreToolUse` only; no LaunchAgent. [V] `last_mcp_call` is `null` for **every** agent: nobody has actually used Narada's tools yet. |
| R4 | Dispatch "did nothing" | It ran and returned **`Beta-2: idle`**: the project has no open task and no goal check, so there was nothing to dispatch. The UI shows a truncated raw ISO line (`[2026-09-30T09:46:13.657Z] Beta-2:…`) with no meaning and no next step. Separately, with the **Claude** executor a real run fails with `cycle … failed: claude reported success: Not logged in · Please run /login`: a failure mislabeled as success, and Dispatch never warned the executor isn't logged in. | [V] `narada supervise Probe --executor fake --once` → `Probe: idle`. [V] `narada supervise Probe --executor claude --once` → `failed: claude reported success: Not logged in · Please run /login`. |
| R5 | Obsidian everywhere | The path migration (PR #15) wrote **both** `export_dir` and `obsidian_vault` into `~/.narada/config.toml`, so `isObsidianConfigured` is true and every "Open in Obsidian" affordance appears. The Swift app still passes `OBSIDIAN_VAULT_PATH` to the bridge. There is **no Storage section in Settings**, so the user cannot see or change any of this. 51 files still mention Obsidian. | [V] `~/.narada/config.toml` has `obsidian_vault`; `ProjectStore.swift:266,663`; `HubView.swift:290-301`; `ProjectCard.swift:90`; `AppDelegate.swift:117`. Settings sheet contains only login-item and notification toggles. |
| R6 | Hub doesn't feel like an app | The process is an **accessory app**: `LSUIElement=true` and `setActivationPolicy(.accessory)`. So the Hub has no Dock icon, no ⌘-Tab entry, no main menu, no ⌘, / ⌘W. | [V] `scripts/build-app.sh:46`, `NaradaApp.swift:13`, `AppDelegate.swift:13`. |
| R7 | Test junk in the sidebar | Real vault contains leftover test projects: Alpha, Gamma Project, Beta-2 (and 5 archived Notify-Probe*). The screenshot even had Beta-2 selected. | [V] `narada list` shows all three. |
| R8 | "Reconnecting" / errors are the only feedback | No loading, error, or "what do I do" states in the Hub tabs; empty tabs show a bare sentence. | [V] earlier audit of `HubWindow.swift` |

**Common process root cause:** a function was written and tested but never wired into a shipped path (`migrateLegacyVaultIfNeeded`, found last round); "Auth Ready" was reported without measuring auth; a button ran a command and discarded the result. **§9 rule 5 (wiring tests) exists to stop this class of bug.**

---

## 3. P0: fix what is broken (each is a separate PR; each needs the named test)

### F1. Make the live connection real (R1)
- Server: SSE must not be killed by the idle timeout. Use Bun's per-request timeout API or `idleTimeout` (verify against Bun's docs for the installed version; do not guess) and send an SSE **comment keepalive every 5 s** (`: keepalive\n\n`) plus a `heartbeat` event with a monotonic counter.
- App: connection state has three honest values: **Live** (heartbeat seen in the last 12 s), **Reconnecting** (with attempt count and time since last event), **Offline** (with the fix actions: Start bridge / View log / Run doctor). Never show Live before the first heartbeat. Backoff must not flicker the label: debounce state changes to ≥400 ms.
- **Test (automated, TypeScript):** open the stream with the bearer token, stay idle ≥ 35 s (use a shortened `NARADA_SSE_KEEPALIVE_MS` for CI speed but also run the real-time version once), assert the socket is still open and heartbeats arrived; then append an event from another process at t=25 s and assert delivery < 1 s.
- **Acceptance:** with the real app running for 2 minutes idle, "Live" never flips. Verify by reading the bridge log (no timeout lines) and a screenshot at t=0 and t=120 s.

### F2. Tell the truth about agent readiness (R2, and the "success: Not logged in" bug in R4)
- For each agent compute **real** auth, not presence: `claude auth status` (JSON `loggedIn`), and the equivalent for codex, grok, agy. **Read each CLI's `--help` and run it; record the exact commands in `docs/executors.md`.** If a vendor has no non-interactive auth check, the state is **"unknown"**, never "ready".
- States per agent: installed · authenticated (yes / no / unknown) · MCP registered · session hooks installed · last MCP call seen (from the audit log). Each non-ready state shows the exact fix (e.g. `claude /login`) with a Copy button.
- Executors: a run whose output is "Not logged in" (or an auth error) must return `ok:false` with a clear `needs_login` reason. Fix the "claude reported success: Not logged in" mislabel in `lib/executors/claude.ts` (check `is_error`/result parsing) and add the same guard for the others.
- Dispatch must be **disabled with an explanation** when the chosen executor is not authenticated.
- **Tests:** fake CLIs that print logged-in / logged-out / garbage; assert the panel state and the executor result; assert Claude "Not logged in" → `ok:false`. **Live check** on this machine: the panel must now show Claude as **not logged in** (it isn't).

### F3. "Connect agents" must be a visible, reversible, honest operation (R3)
Replace the silent button with a small **setup checklist** (one card in the Agents tab, also the first-run onboarding):
1. MCP registration per agent: shows `already registered (no change)`, `registered now`, or `failed: reason`.
2. **Session-start context hook** (Claude Code `SessionStart`; verify the hook contract from the docs first): state + `Enable` button.
3. **Session-end handoff hook**: same.
4. **Background daemon (LaunchAgent)**: state + `Install` / `Uninstall`.
5. Each step: **dry-run preview first** (exact file + diff + backup path), then **Apply**, then a result line, then **Undo**. Every change to a tool config (`~/.claude/settings.json`, `~/.codex/config.toml`, `~/.grok/config.toml`, agy) is backed up first.
6. **Consent:** these edit the user's other tools' configs and install a background service. The UI must ask, and you must **ask the user in chat before enabling any of it on the real machine** (last round `connect --yes` was run on the real system without an explicit ask; do not repeat).
- The button label reflects state: "Set up" → "Repair" → "All set". "Connected" alone is banned wording; it hid that hooks and daemon were missing.
- **Tests:** dry-run makes no writes; apply is idempotent; undo restores byte-identical files; failure of one agent doesn't block the others.

### F4. Make Dispatch understandable (R4)
- Before dispatch, show what will happen: **task to run** (or "no open task"), **executor**, **readiness** (from F2), **permission policy**.
- Handle each outcome with a human sentence and a next action:
  - `idle` → "Nothing to do: no open task and no goal check." Buttons: **Add a task**, **Set a goal check** (opens the snippet), **Learn more**.
  - running → live progress from the event stream (no spinner-only), a **Stop** button, elapsed time.
  - failed → the reason (needs login, executor missing, timeout) and the fix action.
  - needs approval → link to the Approvals tab (and the notification).
  - done → summary + "View in Timeline".
- Never print raw ISO timestamps or truncate the result to `[...]`; use relative time and wrap or expand. Keep a short **Dispatch history** list (last 10) per project.
- **Tests:** unit-test the state machine (idle/running/failed/approval/done) and each message; integration test dispatching a fake executor through the real CLI.

### F5. Clean the real vault of test junk (R7): with the user's consent
- Do **not** delete anything. Add an **Archive project** action in the Hub (uses `narada archive`), and in chat **ask the user** to approve archiving Alpha, Gamma Project, Beta-2. The 13+ `.bak` files stay until the user says otherwise.
- Prevent recurrence: tests already preload temp dirs; add a CI/lint check that fails if any test writes under the real `HOME`.

---

## 4. Make the Hub a real app (R6, R8)

Decide with the user, then implement: **Hub is the primary window; the menubar item is a shortcut to it.**
- **Activation policy:** switch to `.regular` while the Hub is open (Dock icon + ⌘-Tab + main menu), back to `.accessory` when it closes, unless the user chose "Show Narada in the Dock" (Settings). `LSUIElement` stays as the launch default; verify the Dock icon appears/disappears correctly.
- **Main menu:** Narada (About, Settings… ⌘,), File (New Project ⌘N, Close ⌘W), View (tab switching ⌘1-⌘6, Refresh ⌘R, Toggle Sidebar ⌥⌘S), Window, Help. All actions also reachable by keyboard.
- **Structure:** native `NavigationSplitView` with a real toolbar (project title, connection state, primary action); unified title bar (the screenshot shows a white title bar over grey content: pick one). Persist window frame and selected project/tab across launches. Sensible minimum size, full-screen support, dark/light.
- **First run:** open the Hub on first launch (a welcome/setup checklist per F3), not a silent menubar icon.
- **Sidebar:** attention dots need a legend/tooltip; sort by attention; show counts; a selected empty project must not leave a blank pane.
- **Accessibility:** every control labeled, focus order correct, VoiceOver pass, contrast ≥ 4.5:1 (the grey-on-grey chips in the Agents tab fail).

## 5. Settings and removing Obsidian for real (R5)

Create a real **Settings window (⌘,)** with these sections (this is the "update the settings" ask):
- **General:** open at login, show in Dock, notifications (with a link to System Settings when denied).
- **Storage:** show the current **Export folder** and *why* (env / config / default); **Choose folder…**; projection mode (Store / Off); a plain description "Narada stores everything in a local database. Markdown files are an optional export." A **Reveal in Finder** button.
- **Integrations:** *Obsidian is an optional integration, off by default.* A toggle "Open projects in Obsidian" appears only when a vault is detected; the setting is user-controlled, not silently enabled.
- **Agents & automation:** the F3 checklist, supervisor autostart default, daemon status.
- **Security & advanced:** port, rotate token, audit log location, `Run doctor` (shows the output), reset.

Code changes:
1. **Migration:** the legacy-vault migration must write only `export_dir` (the user's data location), **not** `obsidian_vault`. For this user, the existing `obsidian_vault` line can be cleared from Settings → Integrations; ask before changing their config.
2. Swift app: stop passing `OBSIDIAN_VAULT_PATH` to the bridge (use `NARADA_EXPORT_DIR`); rename `openVaultInObsidian`/`ObsidianShard`/theme colour; Obsidian buttons only when the integration toggle is on.
3. User-visible strings: `cli.ts:133` ("… in Obsidian"), `lib/vault.ts:1478-1480` doctor labels ("iCloud Obsidian folder" → "existing export folder"), README lines, tool descriptions, AGENTS snippet. Neutral wording everywhere.
4. **Categorize the 51 files** that mention Obsidian into: (a) the optional integration code (`cli-commands/export.ts`, `.obsidian` detection) which stays; (b) user-visible text which must be neutral; (c) tests/docs which are updated. Add `scripts/check-obsidian.ts` (run in CI) with an explicit allow-list; CI fails on a new mention outside it.
5. Rename the env var `OBSIDIAN_VAULT_PATH` → `NARADA_EXPORT_DIR` everywhere in code and docs (alias kept, documented as deprecated).
- **Acceptance:** searching every string the Hub, popover, Settings, CLI output, and README show finds "Obsidian" only inside Settings → Integrations and the integration docs.

## 6. Run the review scales and go flow by flow (the "documents")

### 6.1 Review scales (run them all; keep the scores in `docs/reviews/`)
Apply each to **the Hub window, the popover, and Settings**, before and after. Use these skills if you have them: `roast-my-product`, `product-review`, `apple-design`, `design-motion-principles`, `emil-design-eng`, `userinterface-wiki`, `impeccable`; otherwise apply the rubrics below by hand and say which you used.
1. **Roast rubric** (10 dimensions, value prop and JTBD weighted 2x, scored 1-10 with a one-line reason each): the same rubric used last time (baseline for the old product was 51/110; my estimate before this package [J] was ~64).
2. **Rams's 10 principles** (useful, understandable, unobtrusive, honest, long-lasting, thorough, minimal...).
3. **Nielsen's 10 heuristics** (visibility of system status: R1; error prevention/recovery: F3/F4; match the real world: R5).
4. **Accessibility checklist** (contrast, keyboard, VoiceOver, reduce-motion).
5. **Motion audit** (each transition against the tokens in `Motion.swift`, none over 250 ms, reduce-motion honoured).
Each review lists numbered findings with severity, a screenshot, and a link to the fixing PR. **Do not score yourself higher than the evidence supports; the user will re-score.**

### 6.2 User flows (one document per flow: `docs/flows/FLOW-NN-<name>.md`, plus `docs/flows/INDEX.md`)
For every flow: goal, preconditions, numbered steps, the **expected UI state at each step (empty / loading / success / error)**, what is currently ❌/⚠️/✅ (verified by you running it, not by reading code), screenshots, the fix PR, and an automated test where possible.

| Flow | Must cover |
|---|---|
| FLOW-01 First launch & setup checklist | fresh HOME, no agents connected, no Obsidian; app opens the Hub; each checklist step works |
| FLOW-02 Create a project from a folder | `New project` in Hub → folder picker → `.narada/project.toml` → appears in sidebar |
| FLOW-03 Connect agents | F3 end to end, dry-run/apply/undo, per-agent results |
| FLOW-04 Zero-touch session | adopted repo → new agent session gets context **without** a click → posts events → handoff drafted at end; verify the **real** hooks on this machine only after the user consents |
| FLOW-05 Dispatch a task | add task in UI → dispatch → live progress → result; every outcome in F4 |
| FLOW-06 Approval | agent requests permission → notification → approve/deny → run continues; human-token guard |
| FLOW-07 Blocked / needs attention | event → badge/notification → resolve |
| FLOW-08 Review history | timeline, claims, issues, goal tab with real data and with none |
| FLOW-09 Settings & storage | change export folder, projection off, link/unlink Obsidian (before/after diff of files) |
| FLOW-10 Archive & cleanup | archive a project, restore, junk removal |
| FLOW-11 Daemon | install → runs unattended → survives reboot/kill → uninstall |
| FLOW-12 Repair | bridge down, token rotated, store corrupted, offline; each shows the fix |
| FLOW-13 Upgrade/migration | existing vault machine keeps its data (regression for last round's bug) |

### 6.3 "What else is left to build": produce `docs/BACKLOG.md`
After the flow audit, list every gap as P0/P1/P2 with effort and owner. **Start from this list and add what you find:** task/goal editor inside the Hub (today only CLI); first-run wizard; notification actions (Approve/Deny in the banner); live real-agent zero-touch run once `claude /login` is done; captured real ACP transcript as a fixture; notarized build (needs a paid Apple Developer ID: **flag it, do not fake it**); update mechanism; Linux daemon (systemd) validated on real Linux; docs site/README overhaul; data export/import; per-project supervisor settings UI; audit-log viewer; menubar popover parity with Hub state machine.

---

## 7. How to actually see the UI (this decides whether your claims are believable)

No agent so far has been able to look at the app: `osascript` UI automation timed out (no accessibility permission), `swift test` with Swift Testing cannot run in this environment (Command Line Tools lack the macro plugin), and one agent claimed a `swift test` result that was impossible here. So:
1. **Preferred, needs no permissions:** add a debug entry point (e.g. `Narada --render-states <dir>`, or an XCTest) that uses SwiftUI `ImageRenderer` to render every view state to PNG (each empty/loading/error/success state from §5.2 of the previous package and every flow step), light and dark, at 1x and 2x. Caveat: `ImageRenderer` may not render AppKit-backed controls (segmented pickers etc.); **verify** and document which states it can't cover.
2. **Also try:** `screencapture -l <windowid>` of the real running Hub. It needs Screen Recording permission for the terminal running you; **ask the user to grant it once** and test early.
3. Check whether **XCTest** (not Swift Testing) runs locally with `swift test`; if so use it for logic tests. If not, say so and rely on CI.
4. Any visual claim without an image in the PR is "unverified". The user will open the app and judge; make their first minute good.

---

## 8. Execution plan (subagents, worktrees, one PR each)

Create worktrees with `git worktree add -b feat/<x> ~/.config/narada-wt/<x> main`; one agent per row; disjoint files; PRs, CI, then merge.

| Wave | Agent | Task | Owns |
|---|---|---|---|
| 1 | **H1 bridge** | F1 (SSE keepalive, idle timeout, heartbeat) + F2 auth truth + executor login guard | `http-server.ts`, `lib/executors/*`, `lib/connect.ts`, tests |
| 1 | **H2 setup flow** | F3 checklist + hooks/daemon apply/undo/dry-run (CLI side) | `cli-commands/connect.ts`, hook installers, daemon |
| 1 | **H3 storage/Obsidian** | §5 config, migration change, env rename, check script | `lib/config.ts`, `lib/paths.ts`, `scripts/check-obsidian.ts`, docs |
| 2 | **H4 Hub app shell** | §4 activation policy, main menu, NavigationSplitView, Settings window | `menubar/.../` app shell + Settings |
| 2 | **H5 Hub screens** | F4 dispatch UX, Agents/Approvals/Timeline states, connection state UI, archive action | `HubWindow.swift` + components |
| 3 | **H6 verification** | §7 render harness, screenshots matrix, run all flows, write flow docs + reviews + BACKLOG | `docs/flows`, `docs/reviews`, test harness |
Waves 1 can run in parallel; 2 depends on 1 (H1 defines the connection states H4/H5 display); 3 last. Serialize any `lib/store.ts` schema change (next `schema_version` is 4).

---

## 9. Rules (non-negotiable; each exists because of a real failure)

1. **Report only what you ran**, with the command and real output. Say "unverified" otherwise. (A prior agent reported an impossible `swift test` result; the previous "Auth Ready" was reported without measuring auth.)
2. **Isolation:** never touch the user's real `~/.narada`, real vault, `~/.claude/settings.json`, other tools' configs, LaunchAgents, or port 4040 without asking the user in chat first. Tests use `NARADA_HOME=$(mktemp -d) NARADA_EXPORT_DIR=$(mktemp -d)` and their own port. Do **not** relaunch the user's running app without telling them.
3. **CI gating:** open a PR for every change, run `gh pr checks --watch`, and merge **only on green**. Do **not** merge into a local `main` and leave it unpushed (last round: 18 commits merged locally with no CI). Never push to `main` directly.
4. **Real-vault safety:** take a backup before any change that writes generated files; soak on a copy **starting from an empty store without running `narada import` first** (the exact mistake that hid a data-loss bug); compare `listProjects` and every non-blank line; require a regression test that fails without your fix. The iCloud vault is slow to copy (evicted files): a verified backup exists at `~/narada-vault-backup-20260930-130347`.
5. **Wiring tests:** every new exported function must be exercised through a **real entry point** (CLI command, HTTP route, MCP tool, or app launch) in at least one test. Add `scripts/dead-exports.ts` (CI) that fails when an export is referenced only from tests. This is the cure for `migrateLegacyVaultIfNeeded`.
6. **CI-conditions testing:** `env -i PATH="$PATH" TMPDIR="$TMPDIR" HOME=$(mktemp -d) bun test lib/` three consecutive runs, isolated e2e in every projection mode, `bunx tsc --noEmit` clean, plus the new clean-home CI job.
7. **Security:** loopback-only bind, `guardRequest` on every route, project-name validation, no shell-string interpolation, metadata-only audit, human-only approval capability tested against the agent token, no tokens in logs.
8. **Honesty about outcomes:** moat, monetization, and market timing are not code-gated; do not fake them. A notarized, double-clickable build needs a paid Apple Developer ID: raise it, don't fake it.
9. **Ask, don't assume,** wherever the user's data or other tools' configs are involved (F3 enable, F5 archive, Obsidian setting change).
10. **Report (≤300 words) per agent:** branch and commits, what you built, deviations and why, real evidence (counts and commands), what is unverified, known gaps.

---

## 10. Definition of done

- The Hub stays **Live** for 10 minutes idle; no timeout lines in the bridge log (F1).
- The Agents tab tells the truth: Claude shows **not logged in** until it is (F2).
- "Set up" shows a per-step result, is reversible, and hooks + daemon status are visible (F3).
- Every Dispatch outcome explains itself and offers a next action; no raw timestamps (F4).
- The Hub is a real app (Dock, ⌘-Tab, menu, ⌘,, ⌘W, restores its window); Settings exists with a Storage section.
- "Obsidian" appears only under Settings → Integrations and its docs, enforced by CI.
- Every flow in §6.2 has a document, screenshots, and an automated test where possible; `docs/BACKLOG.md` exists; all review scores are recorded with evidence.
- CI green on every merged PR, `main` == `origin/main`, no unpushed work.
- The user opens the app, connects an agent, dispatches a task, and each step **visibly** works.
