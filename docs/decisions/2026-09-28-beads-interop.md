# Spike S3: Beads interop vs a bespoke events.jsonl

Status: decided 2026-09-28. Sources: github.com/steveyegge/beads (README, docs/reference/events-journal.md, docs/reference/json-schema.md), fetched via WebFetch summaries, so field details are second-hand.

## What Beads has

- Source of truth is a Dolt database, not JSONL. `.beads/issues.jsonl` is described as "an export for viewers and interchange, not the source of truth or a backup". License MIT.
- Issue records (CLI `--json`, and per the docs `bd export --json` emits similar JSONL without `schema_version`): `id` (hash IDs such as `bd-a1b2`, hierarchical `bd-a3f8.1`), `title`, `status`, `priority` (number), `issue_type`, `created_at`, optional `description`, `owner`, `updated_at`, `closed_at`, `labels`, `dependencies`, `parent`.
- Separate opt-in events journal (`bd config set events-journal true`): JSONL records `{seq, ts, op, issue_id, actor, issue, dep, comment}` with `op` in create/update/close/delete/dep_add/dep_remove/comment. It is stored in local Dolt tables excluded from sync, and read via `bd events tail|export` or HTTP.

## Compared with our format

Ours is an append-only activity stream: `{client_event_id, ts, project, actor, type, summary, payload}` with types like claimed, progress, blocked. Beads' journal is issue-state mutations keyed by `seq` and `issue_id`, with full issue snapshots. Beads' issue export is a state snapshot, not a log.

- Our format cannot be a superset of the issue export: different shape (state vs events), and we have no priority, dependency or issue_type model.
- Beads' journal could be bridged: each record maps to one event (`ts`, `actor` carry over; `op`+`issue.title` becomes `summary`; `issue_id`, `seq`, `op` go in `payload`; `client_event_id = "beads:<seq>"` gives idempotency). Only `close` maps cleanly to a type (`done`); `create` maps to `progress`, which is lossy.
- Reuse is wrong for the CI case: CI jobs would need `bd` and a Dolt workspace to emit, versus one appended line from `narada emit`. Beads' export is a state file that merges poorly when appended to from parallel jobs.

## Recommendation

Keep the bespoke `events.jsonl` for CI and off-machine agents. If Beads users appear, add a one-way bridge that maps `bd events export` records to our events (idempotent via `beads:<seq>`) rather than adopting its schema.

## Unverified

- Exact `bd export` JSONL field set (docs describe CLI `--json`; export is stated to be similar but I did not fetch a real file).
- Whether the events journal is enabled by default (docs say opt-in) and its stability; the repo also appears to exist under another org name (gastownhall), which I did not fetch.
- The `issue.dependencies` object schema (docs give no detail).
