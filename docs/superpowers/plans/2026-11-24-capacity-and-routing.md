# Capacity and Routing (Plan 1 of 2) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make every agent start from a small, cache-stable brief, show how much of each plan's limit is left, and
suggest which agent should take a task now.

**Architecture:**
- Foundations first: the CLI brief, a live-version check, a stable brief prefix, Antigravity token parsing, and an
  AgentsView adapter.
- Then a `capacity` table fed live by Claude Code's status line and estimated for Grok and Antigravity from usage
  against `~/.narada/plans.toml`.
- Then `narada route`, which scores agents on headroom, capability rank and fit, and writes an assignment whose
  hand-off is the brief plus the task.

**Tech Stack:** Bun + TypeScript, `bun:sqlite`, `bun test`; SwiftUI and Swift Charts for the Hub (`menubar/`).

**Spec:** `docs/superpowers/specs/2026-11-24-agent-operations-design.md`. It covers phases 0–3. Plan 2 (provenance,
recipes, OpenTelemetry receiver, cache report) is written after this ships.

## Global Constraints

- Local only, no Docker, no new services.
- Never write under `~/.claude`, `~/.codex`, `~/.gemini` or `~/.grok`. Open other tools' SQLite with
  `?immutable=1`. Never open `auth.json`, `oauth_creds.json` or any token or credential file.
- Store no message, prompt or thinking text: only numbers, timestamps, tool names, model names and ids.
- An agent's own config is never changed by Narada. Print the exact snippet; the owner applies it.
- Agents in scope: `claude-code` (Pro), `grok` (basic), `antigravity` (free). Codex: history only, never routed.
- An estimate is always labelled `estimated`. Missing data is `unknown`, never `0`.
- Routing "cost" is the share of a plan window a task uses, never dollars.
- `bun test lib/` stays green (baseline 427 pass). Swift: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build && swift test` in `menubar/`.
- One commit per task, conventional messages, no attribution lines. Work on `agent/north-star`; never push to `main`.
- Schema changes go in `Store.migrate()` (`lib/store.ts:234`), and `SCHEMA_VERSION` (`lib/store.ts:186`) becomes 5.

## Review Focus

1. **AgentsView missing, or its daemon down.** Every view still renders from Narada's own parsers and says
   "AgentsView not running" once. No stack traces, no empty screens. (Task 5)
2. **The relay is down when Claude's status line fires.** The status-line script still prints its line within
   300 ms and exits 0. Claude's prompt is never delayed or polluted. (Task 7)
3. **Claude reports no `rate_limits`** (older version or API-key login). Capacity shows `unknown` for Claude, not 0%
   and not 100%. (Task 6)
4. **A capacity reading older than its reset time, or older than 30 minutes.** It shows as stale with its age, and
   routing treats it as unknown. (Task 6, Task 9)
5. **`plans.toml` missing or without an entry for an agent.** That agent's capacity is `unknown`, with the line
   "Add your plan to ~/.narada/plans.toml". Routing still works on fit alone and says so in its reason. (Task 8,
   Task 9)

---

### Task 1: `narada context` prints the brief by default

**Files:**
- Modify: `cli.ts` (`handleContext`, around line 544)
- Test: `lib/cli-context.test.ts` (new)

**Interfaces:**
- Consumes: `getBrief(project, store)` from `lib/brief.ts:355`.
- Produces: `narada context <name>` prints the brief; `narada context <name> --full` prints the old PRD, dashboard,
  handoff and timeline.

- [ ] **Step 1: Write the failing test.** Spawn `bun cli.ts context <seeded project>` against a temp `NARADA_HOME`
  with a registered repo fixture. Assert stdout starts with `# Project brief:`, contains `brief-id:`, and is under
  9000 bytes. With `--full`, assert stdout contains `Context for:`.
- [ ] **Step 2: Run it.** `bun test lib/cli-context.test.ts`. Expected: FAIL (stdout starts with `====`).
- [ ] **Step 3: Implement.** `handleContext(rawArgs)` calls `getBrief` unless `--full` is present. Update the help
  line to "narada context <name> [--full]   Print the project brief (or the full files with --full)".
- [ ] **Step 4: Run it again.** `bun test lib/cli-context.test.ts && bun test lib/`. Expected: PASS, with no
  regressions.
- [ ] **Step 5: Commit.** `feat(cli): context prints the brief by default`

### Task 2: Doctor warns when the live copy is behind, and Narada registers itself

**Files:**
- Modify: the doctor checks module (find the `bridge-lan` check with grep and add beside it), `lib/setup.ts`
- Test: `lib/doctor-live.test.ts` (new)

**Interfaces:**
- Produces: `liveVersionCheck(liveDir: string): { ok: boolean; detail: string }`.
  - It compares `git -C liveDir rev-parse HEAD` with `git -C liveDir rev-parse origin/main` and counts the commits
    behind.
  - It never fetches; the network is the owner's call.
- Produces: setup and `narada doctor --fix` call `store.registerProject("Narada", liveDir)` when Narada is
  unregistered.

- [ ] **Step 1: Write the failing tests.**
  - On a temp git repo with a fake `origin/main` 3 commits ahead: `liveVersionCheck` returns `ok:false`, and
    `detail` contains "3 commits behind main".
  - When level: `ok:true`.
  - On a directory without git: `ok:true`, detail "not a git checkout".
- [ ] **Step 2: Run them.** Expected: FAIL (function not defined).
- [ ] **Step 3: Implement** `liveVersionCheck` with `Bun.spawnSync`, and add it to doctor as `live-version` with
  the fix text "cd ~/.config/narada && git pull --ff-only && launchctl kickstart -k
  gui/$(id -u)/com.harshabalakrishnan.narada.daemon". Register Narada as above.
- [ ] **Step 4: Run** `bun test lib/doctor-live.test.ts lib/`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(doctor): warn when the live Narada is behind main; register Narada itself`

### Task 3: The brief has a stable prefix

**Files:**
- Modify: `lib/brief.ts` (`buildBrief`, `SECTIONS`, `getBrief`)
- Test: `lib/brief.test.ts` (extend)

**Interfaces:**
- Produces: the brief ends with two lines, `prefix-id: <12 hex>` and then `brief-id: <12 hex>`.
  - The prefix holds Purpose, Layout map, References, How to build and test, Decisions and why, and Dead ends, in
    that order.
  - The tail holds In flight and Open questions.
  - `prefix-id` hashes only the prefix inputs.
- Produces: `getBrief(...)` returns `{ brief, tokens, budget, prefixId, briefId }`.

- [ ] **Step 1: Write the failing tests.**
  - `prefix is byte-identical when only in-flight changes`: build two briefs from inputs that differ only in
    `inFlight`. Assert the text before `## In flight` is identical, `prefixId` is equal, and `briefId` differs.
  - `prefix-id changes when decisions change`.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Hash `JSON.stringify` of the prefix inputs for `prefixId`, and of all inputs for `briefId`.
  - Keep the section order above. The budget scale must apply to the prefix and the tail independently, so tail
    growth never re-truncates the prefix.
- [ ] **Step 4: Run** `bun test lib/brief.test.ts lib/`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(brief): stable cacheable prefix with its own id`

### Task 4: Antigravity token parser

**Files:**
- Modify: `lib/tokens.ts` (`TokenAgent`, `scanSessions`), `docs/token-sources.md`
- Create: `lib/fixtures/antigravity/brain/conv-1/.system_generated/logs/transcript_full.jsonl` (redacted, 4 lines)
- Test: `lib/tokens.test.ts` (extend)

**Interfaces:**
- Produces: `TokenAgent = "claude-code" | "codex" | "grok" | "antigravity"`.
- Produces: `parseAntigravitySession(transcript: string, workspaceByConv: Map<string,string>, aliases?: Aliases):
  SessionTokens | null`.
  - It sums `PLANNER_RESPONSE` `input_tokens` (fresh), `cache_read_tokens` (cached) and `output_tokens`.
  - The first edit is the first `PLANNER_RESPONSE` whose `tool_calls[].name` is in `edit_file`, `write_file` or
    `replace_file_content`.
  - `granularity: "call"`.
- Produces: `loadAntigravityWorkspaces(home): Map<convId, cwd>`.
  - It reads `~/.gemini/antigravity/conversation_summaries.db` opened as `file:<path>?immutable=1`.
  - If the table or file is missing, it returns an empty Map.

- [ ] **Step 1: Write the failing tests.**
  - The fixture with 3 `PLANNER_RESPONSE` lines (input 100/200/300, cache 1000/0/0, output 10/20/30, an
    `edit_file` on line 2) gives:
    - `usage.fresh` = 600 + 60;
    - `usage.cached` = 1000;
    - `beforeFirstEdit.total` = 1330;
    - `agent` = "antigravity".
  - A transcript with no `PLANNER_RESPONSE` returns null.
  - An unknown workspace gives a folder-name project with `resolved:false`.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** Include it in `scanSessions` over `~/.gemini/antigravity/brain/*/`. Update
  `docs/token-sources.md`: Antigravity now has per-call figures in 144 of 147 conversations (checked 2026-11-24).
- [ ] **Step 4: Run** `bun test lib/tokens.test.ts lib/`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(tokens): parse Antigravity brain transcripts`

### Task 5: AgentsView adapter

**Files:**
- Create: `lib/agentsview.ts`, `docs/agentsview.md`
- Test: `lib/agentsview.test.ts` with a fake `agentsview` script on a temp `PATH`

**Interfaces:**
- Produces: `agentsviewStatus(): { installed: boolean; version: string | null; daemon: boolean }`.
- Produces: `agentsviewSessions(opts: { since: string; agent?: string; project?: string }): AvSession[] | null`.
  `null` means unavailable.
  - `AvSession = { id: string; agent: string; project: string | null; startedAt: string; endedAt: string | null;
    model: string | null; inputTokens: number; outputTokens: number; cacheReadTokens: number;
    cacheWriteTokens: number; toolCalls: number | null; url: string | null }`.
- Rule: shell out with `Bun.spawnSync` and a 10 s timeout, parse `--json`, never throw to callers.

- [ ] **Step 1: Investigate.** On the owner's machine, run `agentsview version`, `agentsview session list --json`
  and `agentsview daemon status`. Record the exact flags and JSON fields for v0.48.0 in `docs/agentsview.md`, with
  one redacted sample row.
- [ ] **Step 2: Write the failing tests.** Using the fake script that prints the recorded sample:
  - `agentsviewSessions` maps it to `AvSession` exactly.
  - Fake exit 1 → `null`.
  - Fake absent from `PATH` → `agentsviewStatus().installed === false`.
  - Fake sleeping 15 s → `null` within 11 s.
- [ ] **Step 3: Run them.** Expected: FAIL.
- [ ] **Step 4: Implement** to the recorded format.
- [ ] **Step 5: Run** `bun test lib/agentsview.test.ts lib/`. Expected: PASS.
- [ ] **Step 6: Commit.** `feat(agentsview): read sessions from AgentsView when present`

### Task 6: Capacity table and Claude live readings

**Files:**
- Modify: `lib/store.ts` (migration, `SCHEMA_VERSION = 5`)
- Create: `lib/capacity.ts`
- Test: `lib/capacity.test.ts`, extend `lib/store-migration.test.ts`

**Interfaces:**
- Produces: table `capacity(agent TEXT, window TEXT, used_pct REAL, resets_at TEXT, source TEXT CHECK(source IN
  ('live','estimated')), detail TEXT NOT NULL DEFAULT '', updated_ts TEXT NOT NULL, PRIMARY KEY(agent, window))`.
- Produces:
  - `recordClaudeStatus(store, status: unknown): void`. It reads `rate_limits.five_hour.used_percentage`,
    `rate_limits.five_hour.resets_at` (Unix seconds), and the same for `seven_day`. It writes rows `("claude-code",
    "5h")` and `("claude-code","7d")` with source `live`. If `rate_limits` is absent it writes nothing.
  - `getCapacity(store, now: number): CapacityView[]`, where `CapacityView = { agent: string; window: string;
    usedPct: number | null; resetsAt: string | null; source: "live" | "estimated" | "unknown"; stale: boolean;
    ageMinutes: number | null; note: string }`.
    - It always returns rows for `claude-code`, `grok` and `antigravity`. With no data a row is `unknown`, with
      note "No reading yet".
    - `stale` is true when `now > resets_at` or the age is over 30 minutes. A stale row reports `usedPct` null.

- [ ] **Step 1: Write the failing tests.**
  - A migration from v4 adds `capacity` and leaves the other tables' row counts unchanged.
  - `recordClaudeStatus` on `{rate_limits:{five_hour:{used_percentage:42,resets_at:<now+3600>},
    seven_day:{used_percentage:10,resets_at:<now+86400>}}}`, then `getCapacity`, returns claude-code 5h: 42,
    `live`, not stale.
  - The same reading 31 minutes later is stale, with `usedPct` null.
  - A status without `rate_limits` → claude-code shows `unknown`.
  - Grok and Antigravity show `unknown` with "No reading yet".
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `bun test lib/capacity.test.ts lib/store-migration.test.ts lib/`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(capacity): plan-window table with live Claude readings`

### Task 7: Claude status-line bridge and capacity endpoints

**Files:**
- Create: `scripts/narada-statusline.ts`
- Modify: `http-server.ts` (`GET_ROUTES`, POST handling), the doctor module
- Test: `lib/capacity-endpoint.test.ts`, `lib/statusline.test.ts`

**Interfaces:**
- Produces: `POST /api/capacity/claude`. Its body is the status-line JSON. It calls `recordClaudeStatus` and
  returns `{ok:true}`. It is audited like the other POST routes and rejects bodies over 64 KB with 413.
- Produces: `GET /api/capacity`, which returns `{ rows: CapacityView[] }`.
- Produces: `scripts/narada-statusline.ts`.
  - It reads stdin and fires a non-blocking POST to `http://127.0.0.1:4040/api/capacity/claude` with a 250 ms
    timeout, ignoring all errors.
  - It prints one line, `<model.display_name> · 5h <pct>% · 7d <pct>%`, or `<model> · limits unknown`, and exits 0.
- Produces: doctor check `claude-statusline`. When it is not configured, it prints the exact `statusLine` JSON
  snippet for `~/.claude/settings.json` and does not write it.

- [ ] **Step 1: Write the failing tests.**
  - The endpoint returns 200 for a valid body; a later GET shows claude-code 5h.
  - An oversize body → 413.
  - The status-line script with the relay closed prints its line and exits 0 in under 300 ms.
  - With malformed stdin it prints `Claude · limits unknown` and exits 0.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `bun test lib/capacity-endpoint.test.ts lib/statusline.test.ts lib/`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(capacity): Claude status-line bridge and capacity API`

### Task 8: Plans file and estimates for Grok and Antigravity

**Files:**
- Create: `lib/plans.ts`, `docs/plans-file.md`
- Modify: `lib/capacity.ts` (adds `refreshEstimates`), the daemon tick (call every 10 minutes)
- Test: `lib/plans.test.ts`

**Interfaces:**
- Produces: `readPlans(path = ~/.narada/plans.toml): Record<string, PlanSpec>`, where `PlanSpec = { plan: string;
  windowHours: number; allowanceTokens: number | null; capability: "heavy" | "standard" | "light"; strengths:
  string[] }`. A missing file gives `{}`, and a bad file gives `{}` plus a doctor warning.
- Produces: `refreshEstimates(store, plans, sessions: SessionTokens[], now)`.
  - For each of grok and antigravity with `allowanceTokens`, it sums `usage.total` of sessions started inside the
    last `windowHours`.
  - It writes `(agent, "<windowHours>h", usedPct = min(100, total / allowance × 100), resets_at = oldest session
    start in the window + windowHours, source "estimated")`.
  - Without an allowance it writes nothing, so the row stays `unknown`, with note "Add your plan to
    ~/.narada/plans.toml".
- **Seed:** `docs/plans-file.md` holds the owner's starting file. The agent writes nothing to `~/.narada` without
  the owner. Its content:
  - `claude-code`: plan "pro", windowHours 5, capability heavy, strengths [reasoning, review, design, specs];
    limits are live, so no allowance.
  - `grok`: plan "basic", windowHours 24, allowanceTokens unset, capability standard, strengths [implementation].
  - `antigravity`: plan "free", windowHours 24, allowanceTokens unset, capability standard, strengths [design
    polish, broad passes, light work].

- [ ] **Step 1: Write the failing tests.**
  - The TOML above parses to the specs.
  - Grok with allowance 1,000,000 and sessions totalling 250,000 in the last 24 h → 25%, `estimated`.
  - Grok without an allowance → `unknown`, with the note text exactly as above.
  - A malformed TOML → `{}`.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement** with `Bun.TOML.parse`.
- [ ] **Step 4: Run** `bun test lib/plans.test.ts lib/`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(capacity): owner plans file and usage-based estimates`

### Task 9: `narada route`

**Files:**
- Modify: `lib/store.ts` (migration: nullable `tasks.tier TEXT`, `tasks.paths TEXT` holding JSON)
- Create: `lib/route.ts`
- Modify: `cli.ts` (`route` command), `lib/tools.ts` (MCP tool `narada_route`, read-only annotations)
- Test: `lib/route.test.ts`

**Interfaces:**
- Consumes: `getCapacity`, `readPlans`, `getBrief`, `postAssignment` (`lib/assignments.ts:123`).
- Produces: `suggestRoute(input: { weight: "heavy" | "standard" | "light"; capacity: CapacityView[]; plans:
  Record<string, PlanSpec>; busyPaths: Record<string, string[]>; paths: string[] }): { agent: string | null;
  reason: string; ranked: { agent: string; score: number; why: string }[]; warnings: string[] }`.
  - Eligible agents: capability rank (heavy 3 > standard 2 > light 1) is at least the weight's rank. Codex is never
    eligible.
  - Score = headroom (100 − usedPct; `unknown` or stale counts as 50) × 0.6 + strength match (task words in
    `strengths`: 100, else 0) × 0.4. Weights live in `plans.toml` under `[routing]`.
  - Path conflict: an agent whose open claims share a path prefix with `paths` is skipped, with a warning naming
    the paths. With no `paths`, add the warning "No file scope given; parallel safety relies on claims only".
  - No eligible agent → `agent: null` and a reason naming why.
- Produces: `narada route "<task>" --project P [--weight heavy|standard|light] [--paths a,b] [--yes]`.
  - It prints the suggestion and its reason.
  - With `--yes` it creates the task (with tier and paths) and an assignment, and prints the hand-off: brief, then
    task, "Done when", and `Narada-Assignment: <id>`.
  - Without `--yes` it asks for y/n.
- Produces: the MCP tool `narada_route`, which returns the suggestion only and never creates anything.

- [ ] **Step 1: Write the failing tests.**
  - Heavy task, Claude live 90% used, Antigravity 10% estimated, Antigravity capability standard → Claude is the
    only eligible agent, and the reason says "heavy work: only claude-code is ranked heavy". Never a lower rank.
  - Standard task, Grok 80% used, Antigravity 20% → Antigravity first.
  - Standard task, Grok holding a claim on `src/ui/` and paths `src/ui/x.ts` → Grok skipped, with the warning.
  - Every agent `unknown` → route by strengths, and the reason contains "limits unknown".
  - A Codex entry present in plans → never in `ranked`.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement**, plus the migration test.
- [ ] **Step 4: Run** `bun test lib/route.test.ts lib/store-migration.test.ts lib/`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(route): suggest the agent with headroom and the right rank`

### Task 10: Capacity in the Hub and the CLI

**Files:**
- Modify: `menubar/Sources/Narada/HubWindow.swift` (`HubTab` add `.capacity`), `BridgeClient.swift` (fetch
  `/api/capacity`)
- Create: `menubar/Sources/Narada/CapacityTabView.swift`
- Modify: `cli.ts` (`narada capacity`)
- Test: `menubar/Tests/NaradaTests/CapacityTabTests.swift`, `lib/cli-capacity.test.ts`

**Interfaces:**
- Consumes: `GET /api/capacity` → `{ rows: CapacityView[] }`.
- Produces:
  - One card per agent: name and plan; a bar per window with the percentage, or "unknown" or "stale, 42 min old";
    "resets in 2 h 10 m"; and a source tag ("live" or "estimated").
  - A top line "Best for heavy work now: …" and "Best for standard work now: …" from `suggestRoute` with empty
    paths.
  - Follow `menubar/DESIGN.md`. Respect Reduce Motion.
- Produces: `narada capacity` prints the same as plain lines.

- [ ] **Step 1: Write the failing tests.**
  - Swift: decoding a fixture JSON with one live, one estimated and one unknown row renders three cards. The
    unknown card's text contains "unknown"; the stale row shows its age.
  - CLI: the output contains `claude-code`, `5h`, and `live` or `unknown`.
- [ ] **Step 2: Run them.** `cd menubar && SDKROOT=… swift test --filter CapacityTabTests` and
  `bun test lib/cli-capacity.test.ts`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the Swift build and test, `bun test lib/`, and an offscreen render through
  `StateRenderer --render-states` saved to `docs/screenshots/capacity-tab.png`. Expected: PASS, and the image shows
  three cards.
- [ ] **Step 5: Commit.** `feat(hub): Capacity tab and narada capacity`

### Task 11: Hand over for review and deploy

**Files:**
- Modify: `docs/plans/AGENT-LOG.md`, `docs/plans/2026-11-10-north-star.md` (status lines for 5b, and phases 0–3 of
  the spec)

- [ ] **Step 1: Run the full check.** `bun test lib/ && bun run test_suite.ts`, plus the Swift build and test with
  `SDKROOT`. Expected: all pass. Paste the counts into the log.
- [ ] **Step 2: Write the log entry.**
  - What is now true; how many tests were added.
  - The owner's two setup steps: paste the `statusLine` snippet from `narada doctor`, and copy
    `docs/plans-file.md` into `~/.narada/plans.toml` with Grok and Antigravity allowances if known.
  - What is not verified: the live Hub with real readings.
- [ ] **Step 3: Push** `agent/north-star` and report to Narada (`narada handoff --to owner`). The coordinator
  reviews and merges to `main`, then updates `~/.config/narada`. The agent never deploys.
