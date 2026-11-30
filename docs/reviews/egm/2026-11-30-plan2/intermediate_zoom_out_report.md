# Stage 8: Intermediate Zoom Out

Audits stages 5-7 against the unedited plan. Verdict: needs revision, and the fix makes the plan smaller. About 60
proposed changes; adopting all of them would double the plan. Four structural decisions resolve the essential ones.

## Essential (adopt)

1. **Defer Task 5, the OTel receiver.** `parseClaudeSession` already reads per-call cache figures, and the receiver
   is a new service. The spec allows "from OpenTelemetry or AgentsView" (line 178). This moots about 15 findings.
2. **Add "Plan 1 as built".**
   - `busyPaths` is a hard-coded empty list.
   - There are no `tasks.tier` or `tasks.paths` columns.
   - No route hand-off is printed, and `Narada-Assignment:` carries no id.
   Task 4 builds the recipe hand-off itself. The routing and path-safety gaps are known and out of scope.
3. **Join the baseline on `prefix-id`.** The parsers read it from the first context result and keep only the id. If
   a session's tool results can't be read, mark it `unknown`; don't fall back to an audit time window.
4. **Settle runs without AgentsView.** Scan for `Narada-Run:` in the same parser pass, keeping only the id. Anchor
   the time fallback on the pick-up time.
5. **Task 1 becomes "fix and finish"**, covering the `root_path` bug, with a test that reports a missing repo.
6. **Smaller `recipe_runs`.** Take the outcome from the assignment and drop `checks_passed`.
7. **Two waste flags, not four:** keep `low-cache` and `cold-restart`, defer the other two.
8. **AgentsView missing token fields become null.** Record the `why` output in `docs/agentsview.md` first.
9. **One-line fixes:**
   - Define the baseline.
   - Name the sources of `decisions`, `deadEnds` and `costNote`.
   - Say how `--feature` searches (`git log --grep` plus event summaries).
   - Settle in an `http-server.ts` interval.
   - Name the task that bumps the schema.
   - Give full seed paths.
   - Drop "(now with Antigravity)".
   - Build `morning` on `buildOwnerView`.
   - Merge the cache endpoint into the usage summary.
   - Replace the constraints paraphrase with "apply; changes: schema 6".

## Bloat (reject)

- New Problem, Non-goals, Alternatives or Risks sections; at most one pointer to the spec.
- A glossary.
- Settling every assignment, not only recipe runs.
- Hook-chaining wrappers.
- AgentsView batching.
- A "picked up, never reported" state.
- Fixing plan 1's routing inside plan 2.
- Receiver hardening (moot).
- Implementer-level details.
- An old-binary guard.

## The revised plan must NOT add

- spec copies or a glossary;
- any OTLP receiver, port, `model_calls` table or retention job;
- assignment-wide settling or new states;
- plan 1 routing fixes;
- hook wrappers or batching;
- storage of read counts or file paths.
