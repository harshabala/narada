# Stage 7: Critic Review (FeatureRange, lines 1-49, single pass)

## Structural (feature-spec standard)

Verdict: revise. 3 Major, 5 Nit. The header layout matches plan 1.

- **Major 1, lines 1-49:** no Problem Statement, Non-Goals, Alternatives or Risks sections. The spec has them (Goals at
  line 42, Non-goals at line 59, Approaches considered at line 86), but line 18 does not point to them. Add a pointer.
- **Major 2, lines 12-14 against 29-30 and 42-44:** "numbers only" contradicts the allow-list, which keeps session
  ids, tool names and event names (spec line 112). Fix line 13.
- **Major 3, line 13:** the plan narrows the receiver to Claude Code; the spec includes Codex (lines 93, 112). Record
  this as out of scope.
- Nit 4, line 26: anchor `SCHEMA_VERSION` (`lib/store.ts:186`) and `Store.migrate()` (`lib/store.ts:234`).
- Nit 5, lines 18-19: give plan 1's full path; match "Owner views".
- Nit 6, line 16: Swift Charts and `menubar/` are dropped compared with plan 1.
- Nit 7, lines 34-46: uneven task references and unmarked placeholders.
- Nit 8, line 48: no `## Tasks` heading above the task H3s (shared with plan 1).

## Style

Verdict: revise. 4 Major, 7 Nit.

- **Major 1, lines 23-25:** "Every Global Constraint of plan 1 applies unchanged" is false. The schema version moves
  to 6, and the receiver is a new service against plan 1's "no new services". The summary list also narrows
  constraints: "no message text" drops prompt and thinking text, and `?immutable=1`, the credential-file ban, commit
  rules and the green test baseline are missing. Say "apply, with these changes:" and list only the changes.
- **Major 2, line 13:** "numbers only" contradicts the allow-list (same finding as Structural 2).
- **Major 3, lines 42-44:** a 200-character limit cannot prove that prompt text is dropped. Assert that no stored
  field contains the fixture's prompt text.
- **Major 4, lines 5-6:** "wasted" has no threshold. Name the measures: cache-hit ratio and tokens before the first
  edit. Also change "for any file" to "for a file".
- Nit 5, line 13: "tiny" and "exact" are vague.
- Nit 6, line 6: gloss the North Star baseline.
- Nit 7, lines 11-12: name both match methods.
- Nit 8, lines 27-28: "degrades" does not say what is lost.
- Nit 9, line 31: redundant sentence.
- Nit 10, lines 36-38: which archive; "amended in a second session".
- Nit 11, lines 40-41: 24 h from what, and the time window.

## Design critic (feature-spec standard)

Verdict: needs revision. 6 Major, 5 Nit.

- **Major 1, lines 18-19:** plan 1 is not built as plan 2 assumes. There are no `tasks.tier` or `tasks.paths` columns.
  `busyPaths: []` is hard-coded at `cli.ts:235-241` and `http-server.ts:381-382`, so the rule that no two agents get
  the same files is not enforced. Routing never uses recipe success. `route --yes` prints no brief-plus-task hand-off.
  Add "Plan 1 as built" and either wire the gaps or drop the scope-safety claim.
- **Major 2, line 13:** the receiver's "exact cache figures" are not backed. Session files and AgentsView already have
  per-message cache counts (spec lines 305-308, 314). Say what only OTel gives, or build on the parsers.
- **Major 3, lines 29-30 and 42-44: receiver security.**
  - (a) A web page can POST `text/plain` to 127.0.0.1:4318 without a preflight, and DNS rebinding is a second route.
    Either fakes usage. Require `application/json`, check `Host`, and consider a token header.
  - (b) The 200-character test is the wrong property; test the allow-list.
  - (c) Nothing says what happens when port 4318 is already taken.
  - (d) "Numbers only" is inaccurate.
- **Major 4, line 27 against lines 11-12 and 40-41:** without AgentsView, runs never succeed, and Grok's marker path
  never works. The adapter (`lib/agentsview.ts`) has no search call, and `first_message` is not stored
  (`docs/agentsview.md`). Scan the first turn in Narada's own parsers, or narrow line 27.
- **Major 5, lines 9 and 23-25:** AgentsView `why` and search are unchecked (`docs/agentsview.md` records only
  version, status and session list). The built adapter turns missing token fields into 0, which breaks "unknown never
  0" for the cache report. Add a check step; return null for missing fields.
- **Major 6, lines 1-49:** no alternatives or risks for plan 2's own choices (OTel against parsers, marker against
  report, Markdown recipes against rows, `why` through AgentsView against git trailers). Missing risks: the listener,
  the AgentsView dependency, `model_calls` growth, and an older live copy opening a version-6 database.
- Nit 7, lines 38-39: order sessions by what when AgentsView is absent?
- Nit 8, line 26: which commit bumps the schema; an older binary opens a newer database silently.
- Nit 9, line 23: state that the receiver runs in an existing process, with no new launchd job.
- Nit 10, line 40: justify the 24 h cutoff; say whether a late report supersedes "unfinished".
- Nit 11, lines 5-6: no per-session brief hash exists, so the baseline is weaker than the spec requires.
