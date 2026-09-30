# Narada to 10/10: status review, reconciled verdict, and instruction package

**For:** Grok / Claude Code / any coding agent, working through subagents in isolated git worktrees.
**Repo:** `~/.config/narada` (github.com/harshabala/narada). Baseline commit: `00a294c` (PR #14 merged, CI green, 252 unit + 33 e2e).
**Read this whole file first.** Sections 1-2 are the audit (what is true today). Sections 3-8 are the work. Section 9 is the rules you must follow, learned the hard way on this project.

Evidence tags: **[V]** = verified on this machine this session (command run or file read). **[J]** = my judgment, not measured. Do not upgrade a [J] to a [V] without running something.

---

## 1. Status review: where Narada is today

Narada is no longer a Markdown viewer. On `main`:

- SQLite event log with leased task claims, audit log, token rotation, rate limits [V]
- 14 `narada_*` MCP tools over stdio and authenticated HTTP; Claude Code is connected to it right now [V: `claude mcp list` shows narada Connected]; Grok has it registered [V: `~/.grok/config.toml`]
- Deterministic supervisor (`narada supervise`) and real executors for Grok (ACP), Claude Code, `agy` [V: merged; Grok and agy ran a live smoke, Claude did not (CLI not logged in)]
- Store-generated markdown is the default projection [V]
- Menubar Hub window (timeline, claims, issues, goal, dispatch) [V: builds and CI passes; **never seen on screen by any agent**]

What is still true and hurts:

- **A human is still the trigger.** The primary button on every project card is a big red **Copy context** [V: screenshot `Narada/screenshots/2026-09-25...png`, and `ProjectCard.swift:67`]. Return now opens the Hub, but the card's hero action is still the clipboard.
- **Nothing runs unattended.** No LaunchAgent exists [V]. The bridge lives only while the menubar app lives. The supervisor only runs when a human runs `narada supervise` or clicks Dispatch in the Hub [V: `HubWindow.swift:113`].
- **No agent receives its context automatically.** Claude Code's configured hooks are `PreToolUse` only, none Narada's [V]. Codex and `agy` have no Narada MCP registration [V: `codex mcp list`, `agy mcp list` show none].
- **Obsidian is still the default and the branding.** The GitHub repo description reads "Local relay between coding agents and an Obsidian vault" [V]. The Hub footer says "Open vault in Obsidian" [V: `HubView.swift:236,275`]. `obsidian://` deep-links exist [V: `ProjectStore.swift:531`]. The vault path defaults to the iCloud Obsidian folder when it exists [V: `lib/paths.ts:12`].
- **Motion barely exists.** 5 animation call sites in the whole app, all 0.1 s hover/focus micro-transitions; `reduceMotion` is honoured in one file [V: grep]. No transition for any state change.
- **Empty states are one-liners.** `EmptyVault` and `EmptyFilter` exist; the Hub tabs show bare text ("No events yet for this project.") with no next action [V: `HubWindow.swift:263,318,364,446`].
- **Install requires a developer toolchain.** `scripts/install.sh` symlinks the CLI and builds the app with Swift; the app is ad-hoc signed, no Team ID [V]. Hardcoded `~/.bun/bin/bun` and `~/.local/bin/narada` appear in 7 places [V].

---

## 2. Reconciled verdict: Gemini's roast vs. reality

Gemini scored the old product 51/110 ("glorified clipboard utility"). Its scorecard was fair for that product. Here is each charge against the current code.

| Gemini charge | Now | Evidence / what remains |
|---|---|---|
| **Human as the IPC bus** | **Partly fixed** | Agents can call MCP tools and a supervisor exists [V]. But copy is still the hero CTA, nothing auto-injects context, nothing runs unattended, and the only approval path is "deny, then a human reruns" (§4.5). **Still the #1 gap.** |
| **Obsidian hostage** | **Mostly fixed in code, not in product** | SQLite is canonical, `narada init <dir>`, `discover`, export-dir fallback all exist [V]. Default still prefers iCloud Obsidian, UI/branding/README still say Obsidian (§6). |
| **Menubar-only glass ceiling** | **Fixed structurally, unverified visually** | Hub window exists and CI builds it [V]. No agent saw it render. Plain styling, no motion (§5). |
| Complexity worship / `fs.watch` daemon | **Answered** | Event log + leases + audit + idempotency + 10 MCP-era tools is not an `fs.watch` daemon [V]. The moat argument is now the *leased ledger*, still replicable by a vendor [J]. |
| Localhost trap | **Partly** | JSONL ingest lets CI push events [V]; no remote/team story (deliberately out of scope). |
| Phantom automation | **Partly** | Supervisor is real; it is not *automatic* (no daemon). Fixed by §4. |
| Popover dismissal | **Fixed** | Pin control [V per PR #10, unverified visually]. |
| Silent failure on path divergence | **Partly fixed** | Empty state names the path [agent-reported, unverified visually]; no guided onboarding (§5.2). |
| Return = copy | **Fixed** | Return opens Hub [V in code]. |
| Fix #1: MCP server | **Done, adoption gap** | 24 tools live; registration is manual, Codex/agy missing (§4.1). |
| Fix #2: path agnosticism | **Done in code** | See Obsidian row. |
| Fix #3: real store + API | **Done** | SQLite WAL, HTTP+SSE, MCP. |

### My re-estimate of the scorecard [J]

| Dimension | Gemini | Now | Why |
|---|---|---|---|
| Value proposition (x2) | 5 | 7 | Agents can really loop through it; human still triggers |
| Architectural necessity | 3 | 7 | Store is canonical; Obsidian is still default |
| Target user clarity | 5 | 5 | Unchanged; still "you" |
| First-time experience | 3 | 4 | No verified clean-machine flow; needs Swift + bun + manual MCP registration |
| Core loop | 4 | 6 | Loop exists end to end; not zero-touch |
| Competitive moat | 2 | 4 | Leases + audit + ingest; vendors can copy |
| Technical execution | 8 | 8 | Tests are real and verified; but Swift never run locally, 52 strict `tsc` errors, hub unseen |
| Naming & messaging | 6 | 6 | Repo description still says "Obsidian vault" |
| Monetization | 2 | 2 | Untouched (not code-gated) |
| Market timing | 8 | 8 | Unchanged |
| **Weighted total** | **51/110** | **~64/110** | |

The FTUE and target-user scores need a real clean-machine test I have not run. **The dimensions this package can move:** value prop, architecture, FTUE, core loop, execution. **It cannot honestly move:** moat, monetization, timing. Do not fake them (see §9).

---

## 3. The target: what "10/10" means, as tests

1. **The zero-touch test (headline).** From a clean `HOME`, with no human input after setup: (a) a new agent session in an adopted repo *receives the current handoff automatically*; (b) it claims a task, posts events, and finishes; (c) a handoff is written *automatically* on session end; (d) the supervisor *automatically dispatches the next session*; (e) a human is contacted **only** for a genuine decision (approval), and answering it takes one click or one command. Automated end-to-end test with fake vendor binaries; plus one live run per adapter that can authenticate.
2. **Clean-home install test.** `HOME=$(mktemp -d)`: install, `narada init <dir>`, `narada connect`, start daemon, complete the zero-touch test. No Obsidian, no iCloud, no menubar. Runs in CI on Linux.
3. **Obsidian is optional in every layer** (code, defaults, copy, icons, repo description) and still works perfectly when linked.
4. **Motion audit passes:** every state transition in §5.1 has a defined animation; `reduceMotion` degrades all of them; nothing over 250 ms.
5. **Empty-state matrix passes:** every state in §5.2 renders with a sentence and one primary action; screenshot matrix captured (light and dark).
6. **No hardcoded developer paths** (`~/.bun/bin/bun`, `~/.local/bin/narada`) in shipped code (§7, D-3).
7. Owner-level checks: CI green including a Linux clean-home job; `tsc --noEmit` clean; real-vault soak shows no content loss.

---

## 4. Workstream Z: make it truly human-free

**Principle:** the human should only ever make *decisions*, never do *plumbing*. Copy-paste, "start the bridge", "register the MCP", "tell the next agent what happened" are plumbing.

### Z-1. `narada connect` — register Narada in every installed agent
- Detect installed CLIs (`claude`, `codex`, `grok`, `agy`) and whether Narada is already registered. **Default is dry-run**; `--yes` applies. It edits the user's tool configs, so it must print exactly what it will change and back the file up first.
- Use the verified syntaxes: `claude mcp add --scope user narada -- narada mcp` (stdio) and `claude mcp add --transport http narada http://127.0.0.1:4040/mcp --header "Authorization: Bearer ..."`; `codex mcp add ...`; Grok via `~/.grok/config.toml` `[mcp_servers.narada]`; `agy mcp add`. **Read each vendor's `--help` before writing; do not guess flags.**
- Migrate Claude Code's current registration from the legacy `run.sh` to `narada mcp` (the entry is connected today, so verify it still connects after).
- `narada connect --status` prints a per-agent table: installed / authenticated / registered / last MCP call seen (from the audit log).

### Z-2. Automatic context at session start (kills "Copy context")
- **Claude Code:** a `SessionStart` hook that runs `narada hook session-start` and injects the current handoff packet (capped, 80 lines) as session context. Verify the exact hook input/output JSON contract from Claude Code's documentation (use the `claude-code-guide` agent or the `update-config` skill) before writing it; do not invent the schema.
- **Codex / Grok / agy:** if they support a session-start mechanism, use it (verify). Otherwise rely on the AGENTS.md instruction plus an MCP prompt, and clearly document that context is *pulled on first tool call*, not pushed.
- `narada adopt` installs/updates these hooks idempotently, using the same safety pattern as the git hooks: read project name via `git config --local`, never interpolate user data into a script.
- The injected packet is the same `buildPacket` output the supervisor uses (one source of truth).

### Z-3. Automatic handoff at session end
- **Deterministic first, no LLM:** a `Stop`/`SessionEnd` hook (verify names) runs `narada hook session-end`, which drafts a handoff from `git diff --stat`, commits since the session started, events posted, tasks touched, open issues, and the goal check result. It writes it via the existing `createHandoff` path as `from=<agent>` with `draft: true`.
- The agent may enrich it via `narada_write_handoff`; if it doesn't, the draft stands. **Every session ends with a handoff, or the daemon flags it.**

### Z-4. The daemon: nothing depends on the menubar being open
- `narada daemon install|uninstall|status|logs`: installs a per-user **LaunchAgent** (macOS) running the bridge and a supervisor scheduler; `KeepAlive`, log files under `~/Library/Logs/Narada/`, restart on crash. Provide a systemd user unit for Linux (untested here: mark it experimental unless you can test it).
- Supervisor scheduler: for each registered project with `[supervisor] autostart = true` in `.narada/project.toml` (add this key; validate it), run ticks on an interval. Respect all existing caps (`max_cycles`, `max_minutes`, `claim_ttl_s`), `needs_review`/`blocked` waits, and lease semantics. **Default `autostart = false`**; turning it on is an explicit human decision per project.
- Menubar becomes a pure client of the daemon (no bridge spawning logic beyond "start the LaunchAgent"). Login item behavior stays.

### Z-5. Approvals: the one legitimate human touch, made a single action
Today an executor's permission request under the default policy `deny` ends the run with `needs_review`, and a human must rerun it. Replace with a real approval flow:
- New event/tool: an executor that hits `session/request_permission` (ACP) or a Claude permission denial raises an **approval request** (`approval_id`, project, agent, action summary, expiry). The run **waits** (bounded, default 10 min) instead of failing.
- Resolution surfaces: menubar notification with Approve/Deny actions, Hub Approvals tab, `narada approve <id> [--deny]`, and `narada_resolve_approval` MCP tool (write, requires the *human* token scope: see below).
- Policy stays deny-by-default; approvals are per-action, audited (metadata only), and never persist as blanket permission unless the human chooses "allow for this project".
- **Security requirement:** an agent must not be able to approve its own request. Introduce a separate, human-only capability (a second token or a UI-only channel) and test that the agent token gets 403 on the resolve endpoint.

### Z-6. Demote Copy; make the card's hero action situational
Replace the fixed red "Copy context" with a **primary action state machine** (single source of truth, unit-tested):

| Project state | Primary action | Secondary |
|---|---|---|
| Approval pending | **Approve / Deny** | Open |
| Blocked / needs_review | **Open** (Hub, focused issue) | Copy context |
| Idle, handoff waiting, supervisor off | **Dispatch** | Copy context |
| Executor running | **Watch** (Hub timeline) | Stop |
| All clear | Open | ... menu |

`Copy context` moves into the overflow menu, labeled "Copy context (manual fallback)". Keep it working (offline / unsupported agents).

### Z acceptance
The §3.1 zero-touch test passes in CI with fake vendor binaries, and once live for every adapter that can authenticate. `Copy context` is never the primary control in any state.

---

## 5. Workstream M: animation states and empty states

Constraint from the existing design system (`menubar/DESIGN.md`): utility popover, fast and subtle, **no animation over 250 ms**, respect reduce-motion, light and dark. Use the design skills available to you (design-motion-principles, emil-design-eng, apple-design, impeccable) as references, but the spec below is authoritative.

### 5.1 Motion system
Create `Motion.swift` with tokens and one helper so no view hard-codes a duration:

| Token | Value | Use |
|---|---|---|
| `micro` | 100 ms ease-out | hover, focus, press |
| `state` | 180 ms ease-in-out | badge/status change, tab switch |
| `panel` | 240 ms spring (response ~0.28, damping ~0.85) | insert/remove/reorder, sheet, Hub open |
| `ambient` | 600-900 ms opacity fade only | "new event" highlight, allowed because it never moves layout or blocks input |

`Motion.reduce` collapses everything to a 0-80 ms opacity change. Add `NARADA_MOTION_SCALE` (debug only) so a reviewer can run at 5x slow motion.

**Transitions to implement (each needs a named test or a screenshot pair):**
1. Card insert / remove / **reorder** when attention changes (the list must not teleport).
2. Status badge cross-fade (`contentTransition`), attention rail slide-in.
3. Connection state: Live → Reconnecting → Offline, icon + label cross-fade, with a subtle pulse only while reconnecting.
4. New store event: timeline row enters from the top, batched (max one animation per 250 ms window so a burst of 200 events does not thrash).
5. Lease countdown: numeric text transition each second; colour shifts as the lease nears expiry (<60 s), no bounce.
6. Copy confirmation (exists) and every action button: idle → running → success/failure (Dispatch: idle → spinner → one-line result → idle).
7. Hub tab switch, project switch, popover pin toggle.
8. Skeleton/placeholder on first fetch (no flash of an empty state before data arrives).
9. Approval request arrival: a single attention pulse, then static.

**Rules:** interruptible (starting a new animation cancels the old one), no animation on values that update more than 2x/second, never animate layout during scrolling, reduce-motion honoured everywhere (currently 1 file).

### 5.2 Empty and error state catalogue (each: SF Symbol + one sentence + exactly one primary action)
Implement as one `StateView` component with a typed enum so copy lives in one file.

| State | Primary action |
|---|---|
| First run: no projects | 4-step checklist that reflects **real** state: bridge up, agent connected (any MCP call in audit log), first project, first event. Each step's action is a button (Start daemon / Connect agents / Init a folder / Send a test event) |
| No projects match filter | Clear filter |
| All clear (no attention) | shows last activity time; no action needed |
| Project with no events | "Log a test event" / show the MCP hint |
| No tasks | "Add task" (opens sheet) or, if a goal exists, "The supervisor will create the first task" |
| No issues | none |
| No goal check set | "Set a goal check" → copies the exact `.narada/project.toml` snippet |
| Bridge down | Start it / View log / Run doctor |
| Bridge up but auth failed | "Re-sync token" |
| Store integrity failed | "Rebuild from events" (with backup notice) |
| Vault/export dir missing or unwritable | Choose folder |
| Notifications denied | Open System Settings |
| Executor CLI missing / not logged in | shows the exact command (e.g. `claude /login`) |
| Loading (first paint) | skeleton rows |

Add an **Agents panel** (Hub): per agent: installed / authenticated / Narada registered / last seen. It is the same data as `narada connect --status`. This turns silent setup failure (which cost us a live-tested Claude executor) into a visible, fixable state.

### M acceptance
- A screenshot matrix for §5.2 (light and dark) and a before/after pair per §5.1 item, stored via `narada snapshot`.
- **Verification honesty:** `swift test` cannot run in this environment (Command Line Tools cannot build Swift Testing: confirmed with a trivial package) and no agent so far could screenshot (`osascript` UI automation timed out, no accessibility permission). So: unit-test the *logic* (state machine, timing tokens, reduce-motion mapping, event batching) in Swift with XCTest, not Swift Testing; let CI run it; and **have the human capture or approve the screenshots**. Grant Screen Recording/Accessibility once if you want an agent to capture them. Any visual claim not backed by an image is UNVERIFIED and must be reported as such.

---

## 6. Workstream O: reduce the Obsidian dependency

Goal: Narada is a local agent bus; Obsidian is an optional viewer. Today the store is already canonical; what remains is defaults, coupling, and messaging.

**O-1. Config file.** Add `~/.narada/config.toml` (validated, mode 0600) with `export_dir`, `projection`, `open_command`, `obsidian_vault` (optional). Precedence: env > config > default. Today it is env-only.
**O-2. Defaults.** New installs default to `~/.narada/export`, **not** iCloud/Obsidian. For this user, a one-time migration writes the existing iCloud path into `config.toml` so nothing moves. **Never relocate or delete the user's vault.** (Backup exists at `~/narada-vault-backup-20260929-084035`; take a fresh one before any migration.)
**O-3. Projection off switch.** `projection = "off"` (no markdown at all: pure store) alongside `store`; the Hub, MCP and CLI must work identically. Test with projection off.
**O-4. UI decoupling.** Replace the footer "Open vault in Obsidian" with "Open project folder" (Finder reveal); show an Obsidian-specific action **only** when `obsidian_vault` is configured or an Obsidian install is detected. Remove the diamond Obsidian icon from generic "Open".
**O-5. Naming.** Rename `OBSIDIAN_VAULT_PATH` → `NARADA_EXPORT_DIR` in docs and code paths (keep the old name as a documented alias for one release). Update: GitHub repo description ("Local agent bus: leases, events and handoffs for your coding agents"), README lead, `agentsSnippet()` ("...so the PM can see it in Obsidian" → neutral), `adopt`/`snapshot` messages, tool descriptions in `lib/tools.ts`, MCP server description.
**O-6. Search.** QMD currently indexes the iCloud vault. Make search operate on the store (SQLite FTS5 over events/handoffs); QMD becomes an optional semantic layer over the export dir. (Plan spike S4.)
**O-7. `narada export link <folder>`** to attach Obsidian (or any folder) later, with a dry-run and a diff of what will be written.
**O-8. Clean-home job.** A CI job (Linux) that runs the §3.2 clean-home test with **no Obsidian and no iCloud path**. This is the proof.

**Acceptance:** `grep -ri obsidian` over user-visible strings returns only the optional-integration code and docs for it; clean-home job green; the user's real vault still projects identically (soak on a copy, then verify with `listProjects` before/after: the same procedure that caught the last regression).

---

## 7. Dependency and issue register (everything we found)

Severity: **H** blocks 10/10, **M** hurts, **L** minor. "Task" = where this package fixes it.

**Environment / distribution**
| # | Item | Sev | Task |
|---|---|---|---|
| D-1 | Obsidian/iCloud is default path, branding, deep-links, QMD target | H | §6 |
| D-2 | Building the app needs Swift toolchain; app is ad-hoc signed, no Team ID: Gatekeeper on other Macs, no notarization | H (distribution) | Note: needs an Apple Developer ID (paid) or documented "build from source" only. Decide with the human; do not fake signing |
| D-3 | Hardcoded `~/.bun/bin/bun` and `~/.local/bin/narada` in 7 places (`Models.swift`, `vault.ts`, `run.sh`, `cli.ts`, `ingest.ts`) | M | Resolve via config/`which`; `narada doctor` reports what was found |
| D-4 | Requires Bun runtime; `bun:sqlite`, `Bun.TOML` (has escape bugs: `\t`, `\u`) | M | Document; keep the strict validator; pin Bun version in CI |
| D-5 | macOS-only pieces: menubar, `sips` image resize, notifications, `lsof` | M | Cross-platform CLI/daemon; image resize fallback; Linux unit for the daemon |
| D-6 | Port 4040 default, single machine, localhost only | L | Configurable already for the app; add to `config.toml` |
| D-7 | iCloud syncing a `.git` inside the vault | L | Off by default once export moves out of iCloud |

**Agents / protocols**
| # | Item | Sev | Task |
|---|---|---|---|
| A-1 | Codex and agy have no Narada registration; Claude uses legacy `run.sh` | H | Z-1 |
| A-2 | No automatic context injection at session start | H | Z-2 |
| A-3 | No automatic handoff at session end | H | Z-3 |
| A-4 | Nothing runs unattended (no LaunchAgent / scheduler) | H | Z-4 |
| A-5 | Approvals are deny-then-rerun; no in-flow approve | H | Z-5 |
| A-6 | Claude executor never run live (CLI not logged in); Grok ACP permission flow and `mcpServers` wiring never exercised live | M | Live smoke after `claude /login`; captured real ACP transcript as a fixture |
| A-7 | `agy` has no per-run MCP injection; it reports via stdout only | M | Track vendor; document |
| A-8 | Gemini CLI retired for this account; Cursor not installed | L | No executor built (correct) |
| A-9 | MCP SDK is v1 (legacy era); modern stateless era unsupported. Measured: Claude Code 2025-11-25, Codex 2025-06-18 | M | Re-run the shim quarterly; adopt v2 dual-era when a target client moves |
| A-10 | HTTP MCP verified with the SDK client and raw requests only, not with a real Claude Code/Codex over HTTP | M | Add to the live smoke |

**Quality / robustness**
| # | Item | Sev | Task |
|---|---|---|---|
| Q-1 | 52 strict-mode `tsc` errors on `main` (CI does not run `tsc`) | M | Fix and add `tsc --noEmit` to CI |
| Q-2 | `swift test` cannot run locally (CLT lacks Swift Testing macro plugin); relies on CI | M | Use XCTest for new tests; document |
| Q-3 | Hub window never seen on screen; no screenshot capability for agents | H (unverified UI) | §5 verification handshake |
| Q-4 | Audit log rotation can race across processes; rate limiter is in-memory (resets on restart); doctor has no warn state | L | Hardening follow-up |
| Q-5 | Projection re-renders the whole project on every append; no user-owned region in generated files (edits only survive as `.bak`); timestamp minute derived in renderer timezone when event has no stamp | M | Incremental projection; explicit "notes" region; fix TZ |
| Q-6 | Bridge-reported attention reasons have generic notification titles | L | Extend `reasonTitles` |
| Q-7 | Menubar token re-read after rotation not exercised | L | Live check |
| Q-8 | Real vault clutter: 13 `.bak` files, 3 leftover test projects (Alpha, Beta-2, Gamma Project), plus 5 archived `Notify-Probe*` | L | Human decides; archive, don't delete |
| Q-9 | GitHub plan has no branch protection: CI is not a merge gate | M | Merge only on green (script it); consider making the repo public or upgrading |
| Q-10 | Post-commit hook prints "progress log failed" noise when bridge/env missing | L | Quiet unless `NARADA_DEBUG` |

**Process** (root causes of real failures this session): PR #7 merged with red CI because the merge command did not gate on check status; an agent reported a `swift test` result that was impossible here; my soak masked a real-vault bug by running `narada import` first. The rules in §9 exist because of these.

---

## 8. Execution plan (subagents, worktrees, gated merges)

Create each worktree with `git worktree add -b feat/<x> ~/.config/narada-wt/<x> main` (the harness cannot isolate from a non-git session dir; do it manually). Each agent owns disjoint files. Merge one at a time: independently re-run tests, then PR, then merge **only when CI is green** (`gh pr checks --watch` and check the exit status, not just that the command ran).

| Wave | Agent | Owns | Depends on |
|---|---|---|---|
| **A** | **A1 config+paths** (O-1, O-2, D-3, D-6) | `lib/config.ts`, `lib/paths.ts`, doctor lines | nothing |
| A | **A2 daemon** (Z-4) | `cli-commands/daemon.ts`, `scripts/launchd/`, scheduler | A1 |
| A | **A3 connect** (Z-1, A-1, A-10) | `cli-commands/connect.ts`, agent detection | A1 |
| **B** | **B1 hooks** (Z-2, Z-3) | `cli-commands/hook.ts`, adopt changes, packet reuse | A3 |
| B | **B2 approvals** (Z-5) | store table + tools + executor changes + human-only token scope | A2 |
| **C** | **C1 motion** (§5.1) | `menubar/.../Motion.swift`, view modifiers | none (Swift) |
| C | **C2 states** (§5.2, Agents panel, Z-6) | `StateView`, card action state machine, onboarding | B2 for approvals UI |
| **D** | **D1 de-Obsidian** (O-3..O-8, D-1) | projection off, UI strings, naming, FTS5 search, CI clean-home job | A1 |
| **E** | **E1 verification** | the zero-touch e2e, live smokes, real-vault soak, screenshot matrix | all |

Notes: Wave A and C can run in parallel; C touches only `menubar/`. D1 and B2 both touch `lib/store.ts`: make the schema changes additive and serialize the migration numbers (agree on `schema_version` 3 = approvals, 4 = config-driven changes) to avoid conflicts. **Do not run two agents against the same file.**

Each agent's brief must include: exact owned files, the isolation env, the verification commands, the security invariants (loopback-only bind, `guardRequest` on every route, project-name validation, no shell-string interpolation, metadata-only audit), and the honesty rule (§9.1).

---

## 9. Rules for every agent (non-negotiable)

1. **Report only what you ran.** State the command and the real output. If you could not run something, say "unverified". One agent this session reported a specific `swift test` result that was impossible in this environment. That is a failure, and the integrator will re-run your claims.
2. **Isolation.** Never touch the user's real `~/.narada`, real vault, or port 4040 (the live app uses them). Every shell: `export NARADA_HOME=$(mktemp -d) NARADA_EXPORT_DIR=$(mktemp -d) NARADA_SKIP_VAULT_GIT=1` (and `OBSIDIAN_VAULT_PATH` while the alias exists). Use a distinct port per agent.
3. **Real-vault safety.** Any change that writes generated files: take a backup, soak on a copy **starting from an empty store without running `narada import` first** (the exact mistake that hid a bug), compare `listProjects` and every non-blank line before/after, and require a regression test that fails without your fix.
4. **CI conditions.** Test with `env -i PATH="$PATH" TMPDIR="$TMPDIR" HOME=$(mktemp -d) bun test lib/`, 3 consecutive runs, plus isolated e2e in each projection mode. `bunfig.toml` already preloads temp dirs.
5. **Merge gating.** Merge only after CI is green, by checking the check status explicitly.
6. **Security.** No token in logs, audit, or URLs. New routes go through `guardRequest`. The human-only approval capability must be tested against the agent token.
7. **UI honesty.** No visual claim without an image. `swift test` does not work here; use XCTest for logic and let CI run it.
8. **No fabricated outcome dimensions.** Moat, monetization, market timing are outcome-gated. Build honest scaffolding; do not manufacture urgency, users, or fake checkout.
9. **Report format (<=300 words):** branch and commits, what you built, deviations and why, real evidence (counts and commands), what is unverified, known gaps.

---

## 10. Definition of done for the whole package

- §3 tests 1-7 all pass, with the zero-touch and clean-home tests in CI.
- `Copy context` is never a primary control; every Claude/Codex/Grok/agy session in an adopted repo receives its context and ends with a handoff **without a human touching anything**.
- A human is contacted only for approvals and blockers, and each takes one action.
- No user-visible string calls Narada an Obsidian tool; Obsidian works as an optional export.
- Every §5 state has an animation or an empty-state, verified by images the human has approved.
- The register in §7 has no open **H** items, or each remaining one is explicitly accepted by the human with a reason.

**What this package cannot deliver:** a signed, notarized app that other people can double-click (needs a paid Apple Developer ID), team/multiplayer features, or revenue. Those are separate decisions.
