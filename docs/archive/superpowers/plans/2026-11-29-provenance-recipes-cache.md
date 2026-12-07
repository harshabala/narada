# Provenance, Recipes and Cache (Plan 2 of 2) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Answer "how was this built?" for any file, commit or feature; turn past work into repeatable recipes with
measured runs; and show where tokens are wasted, including Narada's North Star baseline.

**Architecture:**
- Provenance joins AgentsView (`why`, sessions, transcript links) with Narada's own records (assignments, events,
  learnings, instruction packages).
- Recipes are Markdown files under `~/.narada/recipes/`. Each run is an assignment carrying a `Narada-Run:` marker,
  matched back to its session.
- A tiny local OpenTelemetry receiver takes Claude Code's live events (numbers only) for exact cache figures. The
  cache report and the North Star baseline read from it and from the session parsers.

**Tech Stack:** Bun + TypeScript, `bun:sqlite`, `bun test`; SwiftUI for the Hub.

**Spec:** `docs/superpowers/specs/2026-11-24-agent-operations-design.md` (G1 Provenance, G4 Recipes, G5 Cache, owner
views). Plan 1 (`2026-11-24-capacity-and-routing.md`) is built and its interfaces are used here.

## Global Constraints

- Every Global Constraint of plan 1 applies unchanged: local only, read-only agent folders, no message text stored,
  agent configs changed only by the owner, `unknown` never shown as 0, no Codex routing, one commit per task, never
  push to `main`.
- `SCHEMA_VERSION` becomes 6.
- **AgentsView is optional.** Every feature degrades to Narada's own data with the line "AgentsView not running:
  showing Narada's records only".
- The OpenTelemetry receiver listens on `127.0.0.1:4318` only. It accepts OTLP/HTTP JSON at `/v1/logs` and
  `/v1/metrics`, and drops every attribute except those in its allow-list (Task 5).
- Recipe files are the owner's. Narada creates a draft only when asked (`recipe capture`) and never overwrites an
  existing recipe.

## Review Focus

1. **A file never touched by an agent** (hand-written, or older than the archive). `narada why` says "No agent
   session found for these lines; last commit by <author> on <date>" and does not invent a session. (Task 2)
2. **A commit with two `Agent-Session:` trailers** (amended from another session). Both sessions are shown, oldest
   first. (Task 2)
3. **A recipe run whose agent never reports back.** After 24 h the run shows "no report; matched by time" if a
   session matches, else "unfinished". It never counts as a success. (Task 4)
4. **The OpenTelemetry receiver gets a body with prompt text**, because the owner turned on prompt logging. Text
   attributes are dropped before storage, and a test proves no string longer than 200 characters is stored.
   (Task 5)
5. **A week with no data for one agent.** The cache report shows that agent as "no sessions this week" and never as
   0% cache. (Task 6)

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
  weight: "heavy" | "standard" | "light"; scope: string[]; inputs: string[]; steps: string[]; skills: string[];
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
  - **run:** it calls `suggestRoute` with the recipe's weight and scope. On confirmation it posts an assignment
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

### Task 5: Local OpenTelemetry receiver (Claude Code live events)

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
  - What is not verified: live AgentsView `why` on a real repo, live OpenTelemetry from Claude Code.
- [ ] **Step 3: Push** `agent/north-star` and run `narada handoff --to owner`. The coordinator merges and deploys.
