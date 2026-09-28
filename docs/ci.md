# CI and off-machine agents

Off-machine agents (CI jobs, cloud agents) cannot reach the loopback daemon. Instead they append events to a repo-local JSONL file, and the daemon on your laptop ingests it.

## Flow

1. In CI: `narada emit <project> --type blocked --summary "..." --actor github-actions` appends one line to `.narada/events.jsonl`. It needs only the CLI, no database.
2. Get the file to the laptop: commit it to a branch, or upload it as a workflow artifact (see `examples/github-action-narada.yml`).
3. On the laptop: `narada ingest` (once), `narada ingest --watch`, or `narada ingest --install-hook` to run it after `git merge`/`git checkout`. The project name comes from `git config --local narada.project`.

## Line format

`{"client_event_id":"...","ts":"ISO-8601","project":"...","actor":"...","type":"<event type>","summary":"...","payload":{}}`

`client_event_id` is required; ingest is idempotent on it (scoped per project, so one project cannot pre-claim another's ids). In GitHub Actions the default id is `gh-<run_id>-<attempt>-<type>-<summary hash>`. Ingested events get `payload.ingested_from` set to the file's relative path; the file cannot override it.

## Trust model

- The events file is untrusted input. A pull request or CI job can write anything to it.
- A repo can only write its own project: lines for any other project are rejected.
- Ingest never executes anything from the file. Fields are validated with the same limits as the store (project regex, actor 80, summary 8000, payload 64KB, known event types, `ts` within one year back and one day ahead), and invalid lines are skipped and counted without blocking the rest.
- Limits: 64KB per line, 10MB per file (larger files are refused). Symlinks resolving outside the repo root are refused. `__proto__` keys are dropped.
- Ingest is not authentication: anyone who can push to the repo can add plausible events for that project. Treat ingested events as hints, not proof. Ingested events can raise an attention flag (`blocked`), so review the source before acting on it.
- The daemon stays on loopback; nothing here opens a remote port.
- Hooks read the project name via `git config --local` and interpolate no user data; they always exit 0.
