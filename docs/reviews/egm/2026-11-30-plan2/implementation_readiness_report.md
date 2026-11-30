# Stage 9: Implementation Readiness Test (DetailedRange, lines 50-290, single pass)

## Style

No blockers, 7 Major, 5 Nit. The text is mostly direct; the problems are precision.

- **Major 1, lines 124 and 162:** `weight` against `tier`. The spec and plan 1 say "tier". Use one name.
- **Major 2, lines 58-59 against 67:** the match string is `agentsview` in one place and `agentsview git-hook` in the
  other. State one.
- **Major 3, lines 97-99:** "by modified date" could mean a sort or a filter. Give the window. Define "packages" as
  the handoff `*.md` files.
- **Major 4, lines 168-171:** "after 24 h" and "within 2 h" do not say of what. No rule assigns `match = 'none'`.
- **Major 5, line 189:** the host-process choice is left open, and the relay listens on :4040.
- **Major 6, line 208 against 42-43:** the 200-character test is weaker than the rule. `success` has no column, and
  `kind` is unexplained.
- **Major 7, lines 232-233 and 263:** the audit-to-session join is unstated (`AuditRow` has no session id). "Best
  agent" has no criterion.
- Nit 8, lines 227 and 243: say the figures are medians and what `n` holds.
- Nit 9, lines 239 and 267: drop "plain language" and "clear".
- Nit 10, line 262: "a Open" should be "an Open"; line 118 has a comma splice.
- Nit 11, lines 129 and 138: the design-polish seed is "written fresh" (spec); name the log path and what to keep.
- Nit 12, lines 225 and 273: "now with Antigravity" is relative; "the documented shapes" names no document.

## Implementation readiness

Verdict: FAIL, because of the Zero-Decision Rule. 3 Blockers, 10 Major, 5 Nit.

- **B1, store ownership is never stated (Tasks 2, 4-7).** `openStore()` returns one shared store per process
  (`lib/store.ts:1198-1205`). The rule exists only in code comments: CLI handlers close in `finally`, and
  long-running processes never close (`http-server.ts:99`, `lib/tools.ts:160`). Plan 2 adds store users to exactly
  those processes: `settleRuns`, the receiver, five HTTP routes and two MCP tools, each with a CLI twin. A shared
  helper copied from `handleRoute` would close the relay's store. That is this morning's bug again. State the rule:
  library functions take `store` and never open or close; only `cli.ts` entry points close; relay, MCP and tick code
  never close. Test it: after calling each new tool or route, a reference taken earlier still answers `SELECT 1`.
- **B2, "the daemon tick" is ambiguous.** There are two loops: the daemon scheduler (`lib/daemon.ts:721-792`, 30 s)
  and the `http-server.ts` intervals. The relay runs in another process when the daemon is attached
  (`bridgeOwner` app or external). Name the file and function, the interval, which process binds 4318, and what
  happens on `EADDRINUSE`.
- **B3, Task 1 is already built and buggy.** It has the `root_path` bug, so doctor always reports "installed". A mixed
  AgentsView-plus-foreign hook reports `installed`. `hooksPath` is regex-matched in `.git/config`, ignoring global
  config, and fails in worktrees, where `.git` is a file. Rewrite as "fix and extend", with failing tests for each
  case.
- M1: marker matching needs an AgentsView call that does not exist (`AvSession` has no title or first lines).
- M2: `agentsview why --format json` is unverified (the code uses `--json`); the target syntax and fields are
  unknown.
- M3: `buildStory` leaves open:
  - how the repo is found and how `--feature` searches;
  - where tokens come from when AgentsView is down;
  - `costNote`, and how decisions are chosen;
  - the trailer format and the MCP schemas.
- M4: `readRecipes` returns `Recipe[]` but must also report warnings. Front-matter key names are undefined; pick one
  YAML parser.
- M5: list the six recipe files by name; give full seed paths.
- M6: Task 4 leaves open:
  - the run id;
  - what "confirmation" means without `--yes`, and what `--agent` does;
  - the `route.ts` change and the mapping to `AssignmentSpec`;
  - where the brief prefix text comes from (`getBrief` returns `brief` and `prefixId`);
  - the outcome of a marker-only match, and whether settling is idempotent;
  - the `checks_passed` format;
  - capture has no data source.
- M7: which task bumps `SCHEMA_VERSION` to 6; the v5 to v6 test assertions; the index name.
- M8: receiver details are missing:
  - metrics handling;
  - the column mapping, including `success`;
  - string caps and status codes;
  - how retention runs;
  - how the loopback refusal is tested.
- M9: Task 6 leaves open:
  - the `input` type;
  - de-duplication across sources, and agent name normalisation;
  - the source of the read-count, file-list and end-time data that the waste flags need;
  - the audit-to-session join;
  - median, timezone, and dollars against tokens;
  - the `/api/morning` shape.
- M10: Task 7 endpoints have no shapes, the BridgeClient methods are unnamed, and the `SDKROOT` value is missing.
- Nits:
  - the doctor module is `lib/vault.ts` `runDoctor`;
  - the env block lacks `OTEL_METRICS_EXPORTER`;
  - the 40-line truncation rule;
  - the exact `narada handoff` text;
  - `bun test X lib/` runs X twice.

Ready as written: the constraints, the `recipe_runs` and `model_calls` columns, the allow-list, the settle order, the
waste thresholds and the commit messages.

## Codebase details

Verdict: not ready. 3 Blockers, 17 Major, 6 Nit.

- **B1, Task 1:** already built; the `root_path` bug (`lib/vault.ts:1686`) means doctor always reports "installed".
  Name `lib/vault.ts` `runDoctor`, mark `lib/doctor-hooks.test.ts` as Modify, use `store.listProjects()`, and add a
  doctor test against a seeded store.
- **B2, Task 5:** the host is left open. `http-server.ts` serves :4040, and the daemon imports it only when it owns
  the bridge (`lib/daemon.ts:753`).
- **B3, Task 6:** `prefixId` is never stored. Audit rows have no session id, actors are free text, `audit.log`
  rotates, and CLI briefs are not audited. The baseline cannot be computed as written.
- **Major findings:**
  - M1: Create/Modify is unmarked; some paths are not paths; the recipe glob.
  - M2: `Assignment` has no `createdTs` (`toAssignment` drops it), so the 72 h filter can't work.
  - M3: `agentsviewWhy` needs `cwd` and `env`, and its exact arguments.
  - M4: the handoff folder's base path and the `--feature` method.
  - M5: reuse `labeledLines` (`lib/learnings.ts:56`). `activeLearnings` deletes rows, so it can't be called from a
    read-only tool.
  - M6: `suggestRoute` is pure; reuse `handleRoute` rather than changing `route.ts`.
  - M7: the `AssignmentSpec` mapping (`goal`, checks, scope join, 12-step cap); no hand-off printer exists.
  - M8: `AvSession` and `SessionTokens` have no title, first lines, tool mix or files.
  - M9:
    - `checks_passed` and the tokens source;
    - the run id format (`r_` + hex, like `a_` and `t_`);
    - superseded assignments;
    - settle in `runSchedulerTick` (`lib/scheduler.ts`).
  - M10: `lib/approvals.test.ts:75-76` and `lib/store-migration.test.ts` assert version 5.
  - M11: agent ids differ: `claude|codex|grok|agy`, `claude-code|antigravity`, and AgentsView's free text.
  - M12-M14: receiver metrics, deduplication, retention, `agent` and `kind` columns, request policy.
  - M15: the `cacheReport` input, source precedence, `Usage` mapping, missing read counts and end times.
  - M16: reuse `baseline()` and `median` (`lib/tokens.ts:383-415`) and the `tokenRowsNow` worker.
  - M17: Task 7 also touches `HubDetailView.swift`, `StateRenderer.swift`, `AppDelegate.swift` and `Models.swift`;
    `HubTabTests.swift:7-8` asserts 4 tabs.
- **Nits:**
  - N1: the hook marker string.
  - N2: `resolveHooksDir` handles neither global hooks nor worktrees, and mishandles the mixed case.
  - N3: pick one YAML parser.
  - N4: seed paths; "typical cost".
  - N5: loopback test mechanism; `intValue` arrives as a string.
  - N6: timezones.
- **Reuse:** new commands go in `cli-commands/*.ts`.
