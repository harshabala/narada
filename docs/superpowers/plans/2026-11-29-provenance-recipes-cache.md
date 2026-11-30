# Provenance, Recipes and Cache (Plan 2 of 2) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Answer "how was this built?" for a file, commit or feature; turn past work into repeatable recipes with
measured runs; and report each agent's cache-hit ratio and tokens before the first edit, including Narada's North Star
baseline: the median tokens before the first edit for sessions that received a Narada brief, against sessions that
did not, grouped by the brief's prefix id.

**Architecture:**
- Provenance joins AgentsView (`why`, sessions, transcript links) with Narada's own records (assignments, events,
  learnings, instruction packages).
- Recipes are Markdown files under `~/.narada/recipes/`. Each run is an assignment carrying a `Narada-Run:` marker,
  matched back to its session.
- The cache report and the North Star baseline read from Narada's own session parsers (`scanSessions` in
  `lib/tokens.ts`, which already reads per-call cache figures for Claude). The OpenTelemetry receiver is deferred
  (see Review decisions).

**Tech Stack:** Bun + TypeScript, `bun:sqlite`, `bun test`; SwiftUI for the Hub.

**Spec:** `docs/superpowers/specs/2026-11-24-agent-operations-design.md` (G1 Provenance, G4 Recipes, G5 Cache, owner
views; scope, non-goals and rejected approaches are in the spec's "Non-goals" and "Approaches considered"). Plan 1
(`docs/superpowers/plans/2026-11-24-capacity-and-routing.md`) is built, but not exactly as written: see "Plan 1 as
built".

## Global Constraints

- Plan 1's Global Constraints apply word for word (read them there). The only change: `SCHEMA_VERSION` becomes 6
  (`lib/store.ts:186`, migrations in `Store.migrate()`), bumped in Task 4.
- **Who owns the shared store (from the 2026-11-30 closed-store bug).** `openStore()` returns one shared `Store` per
  process.
  - Library functions take `store: Store` as a parameter and never call `openStore()` or `close()`.
  - Only CLI entry points (`cli.ts`, `cli-commands/*`) open and close, closing in `finally`.
  - The relay (`http-server.ts`), MCP tools (`lib/tools.ts`) and the scheduler tick call `openStore()` and never
    close.
  - Every new HTTP route and MCP tool gets a test: a store reference taken before the call still answers `SELECT 1`
    after it.
  - Hand-over check: `grep -n "close()" http-server.ts lib/tools.ts lib/scheduler.ts` shows no new hit.
- **One periodic loop.** New periodic work (`settleRuns`) runs in `runSchedulerTick` in `lib/scheduler.ts`, which
  runs in every daemon mode. It does not go in an `http-server.ts` interval.
- **Reports never scan sessions on the request thread.** They use the `tokenRowsNow` worker pattern
  (`lib/tokens.ts`).
- **AgentsView is optional.** Every feature degrades to Narada's own data with the line "AgentsView not running:
  showing Narada's records only".
- Recipe files are the owner's. Narada creates a draft only when asked (`recipe capture`) and never overwrites an
  existing recipe.

## Review Focus

1. **A file never touched by an agent** (hand-written, or older than the archive). `narada why` says "No agent
   session found for these lines; last commit by <author> on <date>" and does not invent a session. (Task 2)
2. **A commit with two `Agent-Session:` trailers** (amended from another session). Both sessions are shown, oldest
   first. (Task 2)
3. **A recipe run whose agent never reports back.** After 24 h the run shows "no report; matched by time" if a
   session matches, else "unfinished". It never counts as a success. (Task 4)
4. **A parser reads a session's first context result or first user turn** to find `prefix-id:` or `Narada-Run:`.
   Only the id is kept: a test feeds a fixture with surrounding text and asserts that no stored field contains any
   of it. (Tasks 4, 6)
5. **A week with no data for one agent.** The cache report shows that agent as "no sessions this week" and never as
   0% cache. (Task 6)

## Plan 1 as built (checked 2026-11-30)

- `suggestRoute` (`lib/route.ts`) is pure. `cli.ts` and `http-server.ts` pass `busyPaths: []`, so path safety is not
  enforced. That is a known gap and out of scope here.
- There are no `tasks.tier` or `tasks.paths` columns. `SCHEMA_VERSION` is 5.
- `narada route --yes` prints `Narada-Assignment: project → agent: task` with no assignment id and no brief. Task 4
  builds the recipe hand-off itself.
- The AgentsView adapter (`lib/agentsview.ts`) has `agentsviewStatus` and `agentsviewSessions` only. It has no
  search and no `why`, and `AvSession` has no title or first lines.

## Review decisions (EGM review, 2026-11-30)

Report: `docs/reviews/egm/2026-11-30-plan2/consolidated_review_report.md`. Where a task below conflicts with this
section, this section wins. Settle that task's checklist items from the report in the task's first commit, before
its code.

1. **Task 1 is "fix and extend".**
   - The check exists in `lib/doctor-hooks.ts` and `lib/vault.ts` `runDoctor`.
   - It queries `path`, not `root_path` (`lib/vault.ts:1686`), so doctor always reports "installed". Use
     `store.listProjects()`.
   - Add failing tests for:
     - doctor on a seeded store with a missing hook;
     - a mixed AgentsView plus foreign hook (`conflict`);
     - a worktree whose `.git` is a file;
     - a global `core.hooksPath`.
   - Resolve the hooks folder with `git rev-parse --git-path hooks`. The match string is `agentsview git-hook`.
2. **Task 2:**
   - First, record the real `agentsview why` command and its JSON fields in `docs/agentsview.md`. If it does not
     exist, Task 2 uses trailers, git and Narada records only.
   - The adapter reports missing token fields as null, never 0.
   - `decisions` and `deadEnds` come from `labeledLines()` on commit bodies, never from `activeLearnings`, which
     deletes rows.
3. **Task 4:**
   - Runs settle by report, then by parser marker, then by time from the pick-up time (labelled "matched by time").
     There is no AgentsView search.
   - The session parsers find `Narada-Run: <id>` in the first user turn and keep only the id.
   - The outcome is read from the assignment.
   - `recipe_runs` holds `id, recipe, assignment_id, session_id, match, tokens, started_ts`; drop `checks_passed`.
   - Share `handleRoute` instead of changing `suggestRoute`.
   - Use "tier", not "weight".
   - Bump the schema to 6, and update `lib/approvals.test.ts` and `lib/store-migration.test.ts`.
4. **Task 5 is deferred.** No receiver, port, `model_calls` table or retention job. Reason: the parsers already read
   Claude's per-call cache figures, and a listener is a new service. Revisit only when a report needs a figure the
   parsers cannot give.
5. **Task 6:**
   - The parsers find `prefix-id: <12 hex>` in the first `narada_get_context` result and keep only the id. The
     baseline groups sessions by it. A session without it is `unknown`, and there is no audit time-window join.
   - Ship the waste flags `low-cache` and `cold-restart`; defer `heavy-reading` and `duplicate-reading`.
   - `morning` reuses `buildOwnerView` plus `getCapacity`.
   - `/api/usage/cache` merges into `/api/usage/summary`.
6. **Task 7** also touches `HubDetailView.swift`, `StateRenderer.swift`, `AppDelegate.swift` and `Models.swift`, and
   updates `HubTabTests.swift` (which asserts 4 tabs).

---

### Task 1: Commit trailers in every repo (guided, not automatic)

**Files:**
- Modify: the doctor module (new check `agentsview-git-hooks`)
- Test: `lib/doctor-hooks.test.ts`

**Interfaces:**
- Produces: `gitHookStatus(repoRoot: string): "installed" | "missing" | "conflict"`.
  - It reads `.git/hooks/prepare-commit-msg` and `commit-msg` (resolving `core.hooksPath`) and looks for
    `agentsview`.
- Produces: doctor lists every registered project with its status, and prints one command for all missing repos:
  `for r in <paths>; do (cd "$r" && agentsview git-hook install); done`. It never runs that command itself.
  - The status is `conflict` when an existing hook is not AgentsView's. Doctor then says to keep it, and points to
    the AgentsView docs on chaining hooks.

- [ ] **Step 1: Write the failing tests.** Temp repos for each case:
  - no hooks → `missing`;
  - hook text containing `agentsview git-hook` → `installed`;
  - an unrelated `commit-msg` → `conflict`;
  - `core.hooksPath` set to another folder → the status is read from there.
- [ ] **Step 2: Run** `bun test lib/doctor-hooks.test.ts`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `bun test lib/doctor-hooks.test.ts lib/`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(doctor): show which repos stamp commits with the agent session`

### Task 2: `narada why`

**Files:**
- Create: `lib/why.ts`
- Modify: `lib/agentsview.ts` (adds `agentsviewWhy`), `cli.ts` (`why` command), `lib/tools.ts` (MCP tool
  `narada_why`, read-only)
- Test: `lib/why.test.ts` (fake `agentsview` script, temp git repo, seeded store)

**Interfaces:**
- Consumes: `agentsviewSessions`, `agentsviewStatus` (plan 1 Task 5), `listAssignments`
  (`lib/assignments.ts:150`), learnings from `lib/learnings.ts`, and events.
- Produces: `agentsviewWhy(target: { file?: string; lines?: [number, number]; commit?: string }): AvWhy[] | null`.
  - It runs `agentsview why <target> --format json`.
  - `AvWhy = { commit: string; sessionId: string; agent: string; prompt?: never; url: string | null }`. Prompt text
    is never kept.
- Produces: `buildStory(store, target): Story`.
  - `Story = { target: string; commits: { sha, author, date, subject, sessions: string[] }[]; sessions: { id,
    agent, started, tokens, cacheRatio, url }[]; askedBy: { assignmentId?, from?, package?: string }[];
    decisions: string[]; deadEnds: string[]; costNote: string; gaps: string[] }`.
  - **Commits:** from `git log` for the lines (`git log -L` for a range, `--follow` for a file), with
    `Agent-Session:` trailers parsed.
  - **Sessions:** from trailers first, then `agentsviewWhy`.
  - **askedBy:** assignments in the same project created within 72 h before the first commit, plus any
    `project-notes/north-star/handoff/*.md` whose name or content mentions the project, by modified date. Packages
    are paths only and are never read into the store.
  - **gaps:** a line for each missing source, for example "AgentsView not running", or "No agent session found for
    these lines; last commit by X on D".
- Produces: `narada why <file[:a-b] | --commit sha | --feature "text"> [--project P] [--json]`. It prints a short
  story: Asked by → Done by → What it did → Why → Cost → Links.

- [ ] **Step 1: Write the failing tests.**
  - A file whose 2 commits carry trailers `claude:abc` and `grok:def` → `sessions` has both, oldest first.
  - A file with no trailers and AgentsView absent → `gaps` contains "No agent session found".
  - A feature search for "Capacity" finds commit `feat(hub): Capacity tab` in a fixture repo.
  - The CLI output contains the heading lines in order.
- [ ] **Step 2: Run** `bun test lib/why.test.ts`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `bun test lib/why.test.ts lib/`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(why): tell the story behind a file, commit or feature`

### Task 3: Recipe files and the seed set

**Files:**
- Create: `lib/recipes.ts`, `docs/recipes/*.md` (six seeds, the owner copies them to `~/.narada/recipes/`),
  `docs/recipes/README.md`
- Test: `lib/recipes.test.ts`

**Interfaces:**
- Produces: `readRecipes(dir = ~/.narada/recipes): Recipe[]`, where `Recipe = { name: string; purpose: string;
  tier: "heavy" | "standard" | "light"; scope: string[]; inputs: string[]; steps: string[]; skills: string[];
  checks: string[]; doneWhen: string; file: string }`.
  - Parsed from YAML front matter (`Bun.YAML` if present, otherwise a minimal key parser) plus `## Steps` and
    `## Checks` lists.
  - A malformed file is skipped with a doctor warning.
- Produces six seeds, each converted from its source. Keep each source's rules; write each step as one line:

  | Seed | Source |
  |---|---|
  | `security-pass.md` | `~/Developer/project-notes/north-star/handoff/SECURITY-2026-11-23.md` |
  | `ui-library-pass.md` | `UI-LIBRARIES.md` |
  | `public-document-case.md` | `~/Developer/dharma-kavach/apps/api/tests/cases/bsmile/README.md` |
  | `review-and-merge.md` | the coordinator's routine in `reviews/2026-11-19.md` and `reviews/2026-11-23.md` |
  | `owner-signoff-pack.md` | `north-star/review/sign-off.html` (the structure, not the HTML) |
  | `design-polish-pass.md` | the `impeccable` skill plus Antigravity's 2026-11-23 log entries |

- [ ] **Step 1: Write the failing tests.**
  - Each of the six seeds parses with a non-empty `steps`, `checks` and `doneWhen`.
  - A file without front matter is skipped, with a warning naming it.
- [ ] **Step 2: Run** `bun test lib/recipes.test.ts`. Expected: FAIL.
- [ ] **Step 3: Write the seeds and the parser.**
- [ ] **Step 4: Run** `bun test lib/recipes.test.ts lib/`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(recipes): recipe format and six seeds from past work`

### Task 4: Running recipes and measuring the runs

**Files:**
- Modify: `lib/store.ts` (migration: `recipe_runs`), `lib/route.ts` (accepts a recipe), `cli.ts` (`recipe` command),
  `lib/tools.ts` (MCP `narada_recipe_list`, read-only)
- Create: `lib/recipe-runs.ts`
- Test: `lib/recipe-runs.test.ts`

**Interfaces:**
- Produces: table `recipe_runs(id TEXT PRIMARY KEY, recipe TEXT, project TEXT, agent TEXT, assignment_id TEXT,
  started_ts TEXT, ended_ts TEXT, session_id TEXT, match TEXT CHECK(match IN ('marker','report','time','none')),
  tokens INTEGER, outcome TEXT CHECK(outcome IN ('done','declined','unfinished','unknown')), checks_passed TEXT)`.
- Produces: `narada recipe list`, `narada recipe run <name> --project P [--agent A] [--yes]`, and
  `narada recipe capture --from-session <id>`.
  - **run:** it calls `suggestRoute` with the recipe's tier and scope. On confirmation it posts an assignment
    whose spec is the recipe (steps, checks, done-when), and prints the hand-off: brief prefix, recipe steps, and a
    last line `Narada-Run: <id>`.
  - **capture:** it writes `~/.narada/recipes/drafts/<session>.md` from the session's tool mix, files and checks run
    (AgentsView or the Narada parsers), with no prompt text. It refuses to overwrite an existing file.
- Produces: `settleRuns(store, now)`, run on the daemon tick:
  - a reported assignment → `match:'report'`, with its outcome;
  - else an AgentsView session whose title or first lines contain the `Narada-Run` id → `match:'marker'`;
  - else, after 24 h, a same-project, same-agent session started within 2 h → `match:'time'`, outcome `unknown`;
  - else, after 24 h → `unfinished`.
  - Success rates count `done` with `marker` or `report` only.

- [ ] **Step 1: Write the failing tests.**
  - A reported assignment settles as report/done.
  - An unreported run with a fake AgentsView session containing the marker settles as marker.
  - An unreported run with only a time match settles as time/unknown and is excluded from the success rate.
  - Nothing after 24 h → unfinished.
  - `capture` on an existing file name → an error, and the file is unchanged.
- [ ] **Step 2: Run** `bun test lib/recipe-runs.test.ts`. Expected: FAIL.
- [ ] **Step 3: Implement**, plus the migration test.
- [ ] **Step 4: Run** `bun test lib/recipe-runs.test.ts lib/store-migration.test.ts lib/`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(recipes): run recipes through routing and measure each run`

### Task 5 (DEFERRED by the 2026-11-30 review; do not build): Local OpenTelemetry receiver (Claude Code live events)

**Files:**
- Create: `lib/otel.ts`
- Modify: `http-server.ts` or a second `Bun.serve` on `127.0.0.1:4318`, started by the daemon; `lib/store.ts`
  (migration: `model_calls`); the doctor module (prints the settings snippet)
- Test: `lib/otel.test.ts`

**Interfaces:**
- Produces: table `model_calls(session_id TEXT, agent TEXT, ts TEXT, model TEXT, input INTEGER, output INTEGER,
  cache_read INTEGER, cache_write INTEGER, cost_usd REAL, duration_ms INTEGER, tool TEXT, kind TEXT)`, indexed on
  (session_id, ts).
- Produces: `ingestOtlpLogs(store, body: unknown): number`. It returns the number of rows stored.
  - Allow-list: `event.name` in {`claude_code.api_request`, `claude_code.tool_result`},
    `session.id`, `model`, `input_tokens`, `output_tokens`, `cache_read_tokens`, `cache_creation_tokens`,
    `cost_usd`, `duration_ms`, `tool_name`, `success`.
  - Everything else is dropped. Retention is 90 days.
- Produces: doctor check `claude-otel`, which prints the exact `env` block for `~/.claude/settings.json`:
  `CLAUDE_CODE_ENABLE_TELEMETRY=1`, `OTEL_LOGS_EXPORTER=otlp`, `OTEL_EXPORTER_OTLP_PROTOCOL=http/json`,
  `OTEL_EXPORTER_OTLP_ENDPOINT=http://127.0.0.1:4318`. Narada never writes it.

- [ ] **Step 1: Write the failing tests.**
  - A recorded OTLP JSON sample with one `api_request` and one `tool_result` → 2 rows with the exact numbers.
  - A sample with a `prompt` attribute of 5,000 characters → no stored string over 200 characters.
  - A non-JSON body → 400, and nothing stored.
  - A request from a non-loopback address is refused.
- [ ] **Step 2: Run** `bun test lib/otel.test.ts`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `bun test lib/otel.test.ts lib/`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(otel): local receiver for Claude Code usage events, numbers only`

### Task 6: Cache report and the North Star baseline

**Files:**
- Create: `lib/cachereport.ts`
- Modify: `cli.ts` (`narada cache`, `narada morning`), `http-server.ts` (`GET /api/usage/cache`,
  `GET /api/morning`)
- Test: `lib/cachereport.test.ts`

**Interfaces:**
- Consumes: `scanSessions` (now with Antigravity), `model_calls`, `agentsviewSessions`, briefs' `prefixId`
  (plan 1 Task 3), and `recipe_runs`.
- Produces: `cacheReport(input, week: string): { perAgent: { agent, sessions, cacheRatio: number | null,
  tokensBeforeFirstEdit: { withBrief: number | null; withoutBrief: number | null; n: [number, number] } }[];
  wasteFlags: { kind: "low-cache" | "heavy-reading" | "cold-restart" | "duplicate-reading"; session: string;
  detail: string }[] }`.
  - **cacheRatio** = cache_read ÷ (input + cache_read), or null when there are no sessions.
  - **withBrief:** sessions whose first Narada call returned a brief (from the audit log `narada_get_context` in
    the first 2 minutes), compared with those without.
  - **Thresholds:** low-cache under 0.5; heavy-reading over 40 read calls before the first edit; cold-restart is a
    new session in the same project within 30 minutes of the last one ending; duplicate-reading is two agents
    reading the same 10+ files on the same day.
- Produces: `narada cache [--week YYYY-Www]` and `narada morning`. `morning` gives yesterday per project: what each
  agent did (stories from Task 2, titles only), spend, headroom now (plan 1), and open recipe runs, in plain
  language within 40 lines.

- [ ] **Step 1: Write the failing tests.**
  - With fixture sessions: a ratio of 0.9 for Claude; Grok with no sessions → `cacheRatio: null` and "no sessions
    this week".
  - A pair of with/without-brief sessions gives a median for each.
  - Each waste flag fires on its fixture and not on a control.
  - `morning` output is 40 lines or fewer.
- [ ] **Step 2: Run** `bun test lib/cachereport.test.ts`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `bun test lib/cachereport.test.ts lib/`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(cache): weekly cache report, waste flags and North Star baseline`

### Task 7: Hub Story, Recipes and Usage tabs

**Files:**
- Modify: `menubar/Sources/Narada/HubWindow.swift` (adds `.story`, `.recipes`, `.usage`), `BridgeClient.swift`
- Create: `menubar/Sources/Narada/StoryTabView.swift`, `RecipesTabView.swift`, `UsageTabView.swift`
- Modify: `http-server.ts` (`GET /api/why`, `/api/recipes`, `/api/usage/summary`)
- Test: `menubar/Tests/NaradaTests/StoryRecipesUsageTests.swift`, `lib/hub-endpoints.test.ts` (extend)

**Interfaces:**
- **Story:** pick a project. The list holds the last 30 commits with agent badges; selecting one shows the Task 2
  story, with a "Open in AgentsView" link when a URL exists.
- **Recipes:** each recipe with runs, success (marker and report matches only), average tokens, and best agent;
  "Run…" opens the route suggestion.
- **Usage:** stacked daily tokens by agent (Swift Charts), cache ratio per agent, tokens before first edit with and
  without the brief, and the week's waste flags.
- All tabs show a clear empty state ("No recipe runs yet: try `narada recipe run security-pass --project X`") and
  respect Reduce Motion.

- [ ] **Step 1: Write the failing tests.**
  - Fixture JSON decodes and renders for each tab.
  - Empty fixtures render the empty-state text.
  - The endpoints return 200 with the documented shapes.
- [ ] **Step 2: Run** the Swift tests (with `SDKROOT`) and `bun test lib/hub-endpoints.test.ts`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the Swift build and test, `bun test lib/`, and offscreen renders saved to
  `docs/screenshots/{story,recipes,usage}-tab.png`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(hub): Story, Recipes and Usage tabs`

### Task 8: Hand over

- [ ] **Step 1: Run the full check.** `bun test lib/ && bun run test_suite.ts`, plus the Swift build and test.
  Paste the counts into `docs/plans/AGENT-LOG.md`.
- [ ] **Step 2: Write the log entry.**
  - The owner's setup lines:
    - the hooks command from doctor;
    - the Claude OpenTelemetry env block;
    - copy `docs/recipes/*.md` to `~/.narada/recipes/`.
  - What is not verified: live AgentsView `why` on a real repo.
- [ ] **Step 3: Push** `agent/north-star` and run `narada handoff --to owner`. The coordinator merges and deploys.
