# Stage 5: Initial Zoom Out Review

Target: `docs/superpowers/plans/2026-11-29-provenance-recipes-cache.md` (lines 1-290), 2026-11-30.
Context: the agent-operations spec, plan 1, `lib/store.ts`.

## Part B: Inventive Catalyst (REVIEW mode)

Real contradiction found: exact attribution against "keep Narada light, store no message text". Three places settle it
with a time-window guess although exact identifiers already exist (`prefix-id:` in the brief at `lib/brief.ts:101`,
`Narada-Run:`, `Narada-Assignment:`, `Agent-Session:` trailers, and `pickUpAssignment` at `lib/assignments.ts:159`).

1. **Major, Task 4 `settleRuns` (lines 167-172).** `Narada-Run` markers are only searched for in AgentsView sessions.
   AgentsView is optional and reads Grok only as aggregate usage, so runs without it can never succeed, and both
   recipe success rates and routing depend on AgentsView. Fix: scan the first user turn for the marker in Narada's
   own parsers (`lib/tokens.ts`), keeping only the id. Anchor the time fallback on the pick-up time and actor
   recorded by `narada_pick_up_assignment`. Cost: a marker scan per parser, each tested to keep no text, plus a
   "picked up, never reported" state.
2. **Major, Task 6 `withBrief` and baseline (lines 232-233).** "Started from the brief" is decided by joining to
   `narada_get_context` audit rows from the first 2 minutes. Audit rows carry no session id (`lib/store.ts:105-117`),
   so parallel sessions on one project are misattributed. The spec groups by received prefix (spec line 252), and
   `prefixId` is an input at line 225 but never used. Fix: parsers read `prefix-id:` from the first context tool
   result and store only the 12-hex id. Group by it; keep the audit join as a labelled fallback. Cost: pin the
   footer format with a test, plus three agent-specific extraction paths.
3. **Major, Task 2 `askedBy` (lines 97-99).** "Who asked" is guessed from assignments in the 72 h before the first
   commit. The exact chain (trailer session, then run, then assignment) exists but is unused. Plain routed tasks
   record no assignment-to-session link at all. Fix: generalise `settleRuns` and its `session_id` and `match`
   columns to every routed assignment, follow exact joins first, and keep the 72 h window as a "matched by time"
   fallback. Cost: a larger migration and more lookups per tick.
4. **Nit, Task 1 `conflict` (lines 62-63).** A repo with another hook loses trailers for good. Fix: doctor prints a
   chaining wrapper for the owner to apply (Narada still never writes it), plus a time-match fallback labelled as
   such.
5. **Nit, Task 4 on the daemon tick (line 167).** One blocking AgentsView search of up to 10 s per unsettled run can
   stall the tick that also runs capacity estimates. Fix: one batched query per tick from the oldest unsettled start;
   back off after 24 h.

Checked and balanced, not findings: the OTel allow-list that drops by default, `unknown` never shown as 0, and drafts
written only on request.

## Part A: Zoom Out

Verdict: needs revision. No blockers, 7 Major. The goal matches the spec. The plan re-plans existing work, assumes
plan 1 surfaces that were built differently, and adds a network service for data Narada already parses.

- **M1, Task 1 (lines 50-73), mostly built already, with a live bug.** `lib/doctor-hooks.ts` (`gitHookStatus`), its
  test, and the doctor check at `lib/vault.ts:1684-1701` already exist. The check runs
  `SELECT name, path FROM projects`, but the column is `root_path`, so the query throws, the catch leaves the list
  empty, and doctor always reports "installed". Reword as "fix and finish", with a test that a missing repo is
  reported.
- **M2, lines 18-19 and 160-164, "plan 1 interfaces" not as built.** `suggestRoute` takes `busyPaths` as an array and
  `ranked` has no `why`. `handleRoute` (`cli.ts:222-263`) passes `busyPaths: []`, prints no hand-off, prints
  `Narada-Assignment:` without an id, and creates no task. `tasks.tier` and `tasks.paths` do not exist;
  `SCHEMA_VERSION` is 5. Add a "plan 1 as built" section and either build the hand-off in Task 4 or drop it from scope.
- **M3, Task 5 (lines 185-214), the OTel receiver duplicates existing data.** `parseClaudeSession`
  (`lib/tokens.ts:126-179`) already reads per-call cache read and creation tokens for Claude, the only agent OTel
  covers. The receiver costs a port, a table, a retention rule with no mechanism, an allow-list, an owner settings
  change, and a privacy risk. Defer it until a gap is shown. If kept, name the host process (the periodic jobs live in
  the relay, `http-server.ts:95-103`), drop `/v1/metrics`, and say how 90-day retention runs.
- **M4, Task 6 (lines 228-236), two waste flags have no data.** "heavy-reading" and "duplicate-reading" need read
  counts and file paths per session, which nothing stores, and file paths would need a privacy decision. Ship
  `low-cache` and `cold-restart` first.
- **M5, Task 6 (lines 225-233), with-brief comparison has no reliable join.** Audit rows have no session or prefix id
  (`store.ts:276-288`). Record `prefixId` per brief call, or use the existing session-start hook, instead of a time
  window.
- **M6, lines 237-239, `narada morning`.** Reuse `buildOwnerView` (`lib/ownerview.ts`) plus `getCapacity` and open
  runs, not per-commit `buildStory`. Make it its own small task.
- **M7, Task 4 (lines 157-172), `recipe_runs` copies assignment state.** Keep only `id`, `recipe`, `assignment_id`,
  `session_id`, `match` and `tokens`; read the outcome from the assignment. Drop `checks_passed`, which nothing fills.

Nits:
- N1, line 126: pick one YAML parser.
- N2, lines 123-125: `inputs` and `skills` are unread.
- N3, line 88: `prompt?: never` is too detailed for a plan.
- N4, lines 94-96: name Narada's own post-commit `progress` events as the fallback.
- N5, lines 221 and 257: overlapping usage endpoints, and no source for daily series.
- N6, line 26: say which task bumps `SCHEMA_VERSION` to 6.
- N7, lines 133-138: seed recipes must hold only general steps, no other product's details.
- N8, line 167: there is no daemon tick; settle runs in an `http-server.ts` interval.
- N9, lines 42-44 and 208: test the allow-list, not string length.
