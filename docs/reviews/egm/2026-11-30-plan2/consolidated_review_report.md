# EGM consolidated review: Narada plan 2 (provenance, recipes, cache)

- Target: `docs/superpowers/plans/2026-11-29-provenance-recipes-cache.md`
- Date: 2026-11-30, uninterrupted mode. 10 reviewers across stages 5-9.
- Context: the agent-operations spec, plan 1, `lib/store.ts`.
- Split: lines 1-49 are the design (FeatureRange), lines 50-290 are the tasks (DetailedRange).
- Stage reports in this folder: `zoom_out_report.md`, `comprehension_report.md`, `critic_report.md`,
  `intermediate_zoom_out_report.md`, `implementation_readiness_report.md`.

**Verdict: not ready to build.** The fix makes the plan smaller, not larger. The decisions below were applied to the
plan in one docs-only commit. The per-task details go to the implementer as a checklist to settle, in that task's
first commit, before its code.

## 🔴 Blockers

| # | Action | Applied |
|---|---|---|
| C1 | **State who owns the shared store.** Library functions take `store` and never call `openStore()` or `close()`. Only `cli.ts` and `cli-commands/*` entry points close, in `finally`. The relay, MCP tools, the scheduler tick and any receiver never close. Every new route or tool gets a test showing that a store reference taken before the call still answers `SELECT 1`. | Global Constraints |
| C2 | **Task 1 becomes "fix and extend".** The check exists, but `lib/vault.ts:1686` queries `path`, not `root_path`, so doctor always reports "installed". Add failing tests for: a doctor run on a seeded store; a mixed AgentsView plus foreign hook; a worktree whose `.git` is a file; and global `core.hooksPath`. | Task 1 rewritten |
| C3 | **Name one periodic loop.** `settleRuns` runs in `runSchedulerTick` (`lib/scheduler.ts`), which runs in every daemon mode, not in an `http-server.ts` interval. | Global Constraints, Task 4 |
| C4 | **Defer the OpenTelemetry receiver (Task 5).** `parseClaudeSession` already reads per-call cache figures for Claude, the only agent the receiver covers. The receiver is a new service against plan 1's "no new services", and it brings open port, security and retention questions. The spec allows "from OpenTelemetry or AgentsView". | Task 5 deferred |
| C5 | **Make the baseline exact.** The session parsers read `prefix-id: <12 hex>` from the first `narada_get_context` result, and `Narada-Run: <id>` from the first user turn, keeping only the ids. The baseline groups sessions by prefix id. A session with no readable result is `unknown`. There is no audit time-window join. | Task 6, Task 4 |

## 🟡 Major (decisions applied)

| # | Action |
|---|---|
| C6 | Add "Plan 1 as built": `busyPaths` is hard-coded `[]`, there are no `tasks.tier` or `tasks.paths` columns, `route --yes` prints no brief and no assignment id, and `SCHEMA_VERSION` is 5. The routing and path-safety gaps are known and out of scope. Task 4 builds the recipe hand-off itself. |
| C7 | Settle runs without AgentsView search: by report, then by parser marker, then by time from the pick-up time (labelled). Only report or marker matches count as success. The outcome is read from the assignment. |
| C8 | `recipe_runs` keeps only `id, recipe, assignment_id, session_id, match, tokens, started_ts`. Drop `checks_passed`. |
| C9 | Ship the waste flags `low-cache` and `cold-restart` (from the existing `coldStart`). Defer `heavy-reading` and `duplicate-reading`: no source exists, and file paths would need a privacy decision. |
| C10 | The AgentsView adapter reports missing token fields as null, not 0. Before Task 2, check `agentsview why` and record its command and fields in `docs/agentsview.md`. |
| C11 | Task 4 bumps `SCHEMA_VERSION` to 6 and updates `lib/approvals.test.ts` and `lib/store-migration.test.ts`. |
| C12 | `narada morning` reuses `buildOwnerView` plus `getCapacity` and open runs. `/api/usage/cache` merges into `/api/usage/summary`. Reports use the `tokenRowsNow` worker, never `scanSessions` on the request thread. |
| C13 | Use "tier" (heavy, standard, light), matching the spec and plan 1, not "weight". |

## 🟡 Major (checklist for the implementer, settled in each task's first commit)

- **Task 2:**
  - repo lookup: `--project` gives `root_path`, otherwise the current directory;
  - `--feature` uses `git log --grep -i` plus event summaries;
  - `decisions` and `deadEnds` come from `labeledLines()` on commit bodies, never from `activeLearnings`, which
    deletes rows;
  - the trailer format is `agent:id`;
  - `Assignment` gains `createdTs`;
  - `agentsviewWhy` takes `cwd` and `env`;
  - handoff files live under `~/Developer/project-notes/north-star/handoff/`;
  - MCP input and output schemas.
- **Task 3:**
  - `readRecipes` returns `{ recipes, warnings }`;
  - pin one YAML parser after checking the installed Bun;
  - list the six file names;
  - give full seed paths;
  - seeds hold only general steps, no product details.
- **Task 4:**
  - the run id is `r_` plus hex;
  - the `AssignmentSpec` mapping: goal is the recipe name and purpose, checks go into `done_when`, steps are capped
    at 12;
  - `--agent` overrides the suggestion;
  - share `handleRoute` instead of changing the pure `suggestRoute`;
  - `capture` uses only what the parsers already return (tool names, counts, checks run), with no file paths;
  - one agent-id normalisation across `agentKey`, `TokenAgent` and AgentsView.
- **Task 6:**
  - type `cacheReport` input as `SessionTokens[]`;
  - source precedence is the parsers first, then AgentsView only for agents the parsers lack;
  - medians reuse `baseline()`;
  - weeks are ISO weeks in local time;
  - "spend" means tokens.
- **Task 7:**
  - files: `HubDetailView.swift`, `StateRenderer.swift`, `AppDelegate.swift`, `Models.swift`, and
    `HubTabTests.swift` (which asserts 4 tabs);
  - write down every endpoint's JSON shape before building the views.

## 🟢 Nits

- **Wording:**
  - define the North Star baseline in one sentence;
  - change "for any file" to "for a file";
  - "a Open" should be "an Open";
  - say what 24 h and 2 h are measured from;
  - drop "plain language" and "clear".
- **Tests:** `bun test lib/` alone runs everything; `bun test X lib/` runs X twice.
- **Hand-over:** give the exact `narada handoff` text.

## Declined (bloat, as Stage 8 advised)

- **New spec-style sections and a glossary:** declined. One pointer to the spec's Non-goals and Approaches is enough.
- **Settling every assignment, a "picked up, never reported" state, hook-chaining wrappers, AgentsView batching:**
  declined.
- **Fixing plan 1's routing and path safety here:** declined. Recorded as a known gap.
- **Receiver hardening:** declined. Moot while the receiver is deferred.
- **An old-binary guard on the version-6 database:** declined. Every migration already has this issue.

## Traceability

| Consolidated | Raw findings |
|---|---|
| C1 | Stage 9 readiness B1 |
| C2 | Stage 5 M1; Stage 9 readiness B3; Stage 9 codebase B1 and N2; Stage 9 style M2 |
| C3 | Stage 9 readiness B2; Stage 9 codebase M9; Stage 5 N8 |
| C4 | Stage 5 M3; Stage 7 design M2 and M3; Stage 7 structural M2 and M3; Stage 7 style M1-M3; Stage 6 findings 8, 9, 12 and 13; Stage 9 codebase B2 and M12-M14; Stage 9 style M5 and M6 |
| C5 | Stage 5 part B 2 and M5; Stage 9 codebase B3; Stage 9 style M7; Stage 7 design N11 |
| C6 | Stage 5 M2; Stage 7 design M1; Stage 9 codebase M6 and M7 |
| C7 | Stage 5 part B 1; Stage 7 design M4; Stage 6 findings 6 and 7; Stage 9 codebase M8 |
| C8 | Stage 5 M7; Stage 9 codebase M9 |
| C9 | Stage 5 M4; Stage 9 codebase M15 |
| C10 | Stage 7 design M5; Stage 9 readiness M2 |
| C11 | Stage 5 N6; Stage 9 codebase M10 |
| C12 | Stage 5 M6 and N5; Stage 9 codebase M16 |
| C13 | Stage 9 style M1 |
