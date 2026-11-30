# Stage 6: Comprehension Test

Reviewer read only the target, no context. FeatureRange 1-49, DetailedRange 50-290.

## Paraphrase: FeatureRange (lines 1-49)

Plan 2 of 2 for Narada. It adds:
- provenance: who asked, which session did it, and why, for a file, commit or feature;
- recipes: repeatable Markdown task templates in `~/.narada/recipes/`, each run tracked as an assignment with a
  `Narada-Run:` marker;
- a cache and waste report fed by a local, numbers-only OpenTelemetry receiver, plus a "North Star baseline".

Rules: everything stays local; AgentsView is optional; the receiver is loopback-only and allow-listed; owner recipes
are never overwritten. Narada keeps assignments, events, learnings and instruction packages in SQLite (schema 5, to
become 6), has a SwiftUI Hub, and is built with Bun and TypeScript. Plan 1 is built. Plan 1's constraints still hold.

## Paraphrase: DetailedRange (lines 50-290)

- Task 1: doctor reports AgentsView hook status per repo and prints one install command.
- Task 2: `narada why` builds a story from trailers, AgentsView, assignments and handoff files, and lists gaps.
- Task 3: the recipe format and six seeds.
- Task 4: runs go through the route suggester into `recipe_runs`; `settleRuns` matches by report, then marker, then
  time; only report or marker matches count. `recipe capture` drafts a recipe.
- Task 5: a loopback OTLP receiver keeps allow-listed Claude numbers in `model_calls` for 90 days.
- Task 6: the weekly cache report, the with/without-brief comparison, four waste flags, `narada morning`.
- Task 7: Story, Recipes and Usage tabs in the Hub.
- Task 8: hand-over.

Could not paraphrase with confidence: where `decisions`, `deadEnds` and `costNote` come from, and what the "North Star
baseline" is.

## Findings

Major:
1. "North Star baseline" is never defined (lines 6, 216, 250). Give a one-sentence definition and the field that
   holds it.
2. Narada and AgentsView are never introduced (lines 1-16). Line 63 refers to "AgentsView docs on chaining hooks"
   without saying where they are.
3. Assignments, events, learnings and instruction packages are undefined (lines 10, 84-85, 97-99).
4. Story fields `decisions`, `deadEnds`, `costNote`, `tokens` and `cacheRatio` have no stated source (lines 91-93,
   102-103).
5. `--feature` has no search mechanism (lines 86, 102, 108).
6. A run matched by marker has no outcome (lines 168-172), yet `done` plus `marker` counts as success.
7. Who gives the printed hand-off to the agent, and to whom the assignment is posted, is unstated (lines 162-164,
   169).
8. `/v1/metrics` is accepted but never handled (lines 29-30, 197-204).
9. Task 5 leaves the host process open (line 189).
10. "scanSessions (now with Antigravity)" implies work no task does (line 225).
11. Task 3 seed sources cannot be found: relative paths with no root (lines 98, 134-138).

Nits:
12. Allow-listed `success` has no column. The `agent` and `kind` values are unexplained. Retention is unexplained.
13. The 200-character test is a loose proxy.
14. Task 1 does not name the doctor file, the project registry, how hooks link to trailers, or the trailer format.
15. Undefined terms: brief, `prefixId`, audit log, headroom, archive, coordinator vs owner, best agent, daemon tick.
16. Median or mean for with/without brief; which source wins for Claude.
17. Recipe `weight` and `scope`, and `checks_passed` format, are unexplained.
18. `SDKROOT` and `test_suite.ts` setup are assumed.
