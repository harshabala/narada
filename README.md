# Narada

> Narada gives all your coding agents one shared memory of each project, so a new session starts from a short brief instead of re-reading everything.

![Bun](https://img.shields.io/badge/Bun-TypeScript-black?logo=bun)
![macOS](https://img.shields.io/badge/menubar-macOS_14%2B-lightgrey?logo=apple)
![License](https://img.shields.io/badge/license-MIT-gray)

![Narada Hub window showing projects and an event stream](docs/screenshots/live-hub-window.png)
<!-- TODO: add a short demo GIF of first run (adopt a project, fetch the brief from an agent). -->

## What it does

- Keeps one local record per project (events, tasks, handoffs, decisions) that every agent reads through MCP, the CLI or a loopback HTTP bridge.
- Serves each agent a fixed-size project brief (`narada_get_context`, 2,000-token budget) so a fresh session does not re-explore the repo.
- Coordinates several agents on one machine: atomic task claims with leases, handoffs, approvals and instructions left by one agent for another.

The measure is tokens an agent spends before its first useful edit in a project Narada already knows; `narada tokens` prints the baseline per agent per project (see [docs/token-sources.md](docs/token-sources.md)). The plan is in [docs/plans/2026-11-10-north-star.md](docs/plans/2026-11-10-north-star.md).

## Features

| Area | What exists today |
|---|---|
| Project brief | Seven fixed sections (purpose, layout, build/test, decisions, dead ends, in-flight work, open questions), byte-stable, hard token budget |
| Event store | 100% local SQLite (`~/.narada/narada.db`, WAL, mode 600), append-only event log, idempotent writes via `--event-id` / `client_event_id` |
| Tasks and leases | `claim` is atomic; leases expire on their own and raise an issue |
| Agent instructions | Roster of agents on the machine, assignments addressed to a named agent, delivered first in its brief |
| Write-back | Commit hooks record `Decision:`, `Dead end:` and `Gotcha:` lines, tied to the files the commit touched |
| Token baseline | `narada tokens` reads Claude Code, Codex and Grok transcripts on disk |
| Background runner | `narada supervise` dispatches tasks to Claude Code, Codex, Grok or Antigravity executors |
| Surfaces | CLI (`narada`), MCP over stdio and HTTP, loopback HTTP + SSE bridge on `127.0.0.1:4040`, native macOS menu bar app and Hub |
| Markdown projection | Optional per-project markdown export (`01-Dashboard.md`, `02-Handoff.md`, ...) in a local git repo |
| Operations | Backup/restore, token rotation, audit log, rate limits, `narada doctor` |

MCP clients: Claude Code, Codex, Cursor, Gemini, OpenCode, and anything else that speaks MCP.

## Quick start

Requires [Bun](https://bun.sh). The menu bar app needs macOS 14+ and a Swift 6 toolchain; the CLI, bridge and MCP server run without it.

```bash
git clone https://github.com/harshabala/narada.git && cd narada
bun install
./scripts/install.sh               # links ~/.local/bin/narada and builds ~/Applications/Narada.app
cd ~/code/foo && narada init .     # register a project
narada adopt ~/code/foo foo        # install git + Claude session hooks
claude mcp add --scope user narada -- narada mcp      # stdio MCP; see "MCP" below for HTTP
```

Then ask your agent to call `narada_get_context` with the project name, or run `narada context foo`.

## Architecture

```mermaid
flowchart LR
  subgraph Agents
    CC[Claude Code]
    CX[Codex]
    GK[Grok]
    AG[Antigravity / others]
  end
  CC & CX & GK & AG -- MCP stdio --> MCP[server.ts / narada mcp]
  CC & CX & GK & AG -- MCP over HTTP --> HTTP
  Hooks[git + session hooks] --> CLI
  User((Owner)) --> CLI[cli.ts / narada]
  User --> App[macOS menu bar app + Hub]
  App -- REST + SSE, bearer token --> HTTP[http-server.ts<br/>127.0.0.1:4040]
  MCP --> Lib[lib/: store, brief, leases,<br/>assignments, tokens, audit]
  CLI --> Lib
  HTTP --> Lib
  Lib --> DB[(SQLite<br/>~/.narada/narada.db)]
  Lib -. optional projection .-> MD[Markdown export<br/>My Projects/&lt;name&gt;/]
  Sup[narada supervise] --> Exec[executors: claude, codex,<br/>grok, agy]
  Sup --> Lib
```

## Tech stack

| Layer | Choice |
|---|---|
| Runtime | Bun, TypeScript |
| Storage | `bun:sqlite` (WAL) |
| Agent protocol | `@modelcontextprotocol/sdk`, `zod` |
| HTTP bridge | `Bun.serve`, Server-Sent Events, loopback only |
| Desktop app | Swift 6 / SwiftUI + AppKit (SwiftPM, `menubar/`) |
| Tests | `bun test`, end-to-end `test_suite.ts`, Swift Testing |

## Status / roadmap

Honest status, from [the North Star plan](docs/plans/2026-11-10-north-star.md) (self-scored 4/10 on 2026-11-29):

- Done: local store, CLI, MCP and bridge; tasks, leases, handoffs, approvals; the project brief; agent roster and assignments; token baseline for Claude Code, Codex and Grok; commit-line write-back.
- Partly done: the Hub "Overview" and Capacity tabs; reference pages fetched with Firecrawl Local (works on a fixture page, not yet on a real project).
- Not done or not measured: tokens-before-first-edit halved on two agents (not yet measured on real sessions); write-back from transcripts; every agent starting from the brief; skill and design-system indexes; a Usage/trends tab.
- Known: CI on `main` is currently red (TypeScript strict errors, the clean-home job, and `swift test` on macOS); some process-group and permission tests fail when run as root in a Linux container.

Single-user and local-only by design. Not packaged for release yet.

## Install

```bash
bun install
./scripts/install.sh
```

That links `~/.local/bin/narada` and builds `~/Applications/Narada.app`.

Rebuild the menubar app later with:

```bash
./scripts/build-app.sh
```

`build-app.sh` automatically probes your installed macOS SDKs (default `xcrun --show-sdk-path` and CommandLineTools `MacOSX*.sdk`), falling back to the newest working SDK (e.g. `MacOSX26.5.sdk` when preview SDKs lack external macro plugins). You can also specify an explicit SDK with `SDKROOT=/path/to/MacOSX.sdk ./scripts/build-app.sh`. Run `narada doctor` to inspect your active Swift toolchain and SDK. Raw `swift build` / `swift test` in `menubar/` use the default SDK only; if they fail with `plugin for module 'SwiftUIMacros' not found`, pass `--sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk` (or install Xcode). `swift test` needs a full Xcode install for XCTest; CI runs it on `macos-latest`.

## First run

Narada runs out of the box with its SQLite store (`~/.narada/narada.db`) and needs no external editor or cloud drive. Markdown projections are written to the first configured export location: `NARADA_EXPORT_DIR`, `config.toml` (`export_dir`), `OBSIDIAN_VAULT_PATH` (deprecated backward-compatible alias), an existing export folder (if present), then `~/.narada/export`. `narada doctor` shows which source is active. Optional integration with Obsidian is available via Settings or `narada export link`.

```bash
cd ~/code/foo && narada init .     # writes .narada/project.toml, registers the project
narada adopt ~/code/foo foo        # installs git + Claude session hooks
narada discover --add              # or: find repos under ~ that have .narada/, AGENTS.md or CLAUDE.md
narada projects                    # registry with root paths and status
narada export link ~/Notes --yes   # optional: link an export folder (or optional Obsidian vault) and project markdown
```

`narada init <name> [goal]` (a name that is not a directory) initializes a tracked project directly in the store and export directory. An existing `.narada/project.toml` is never overwritten.

**The markdown is a projection.** By default (`NARADA_PROJECTION=store`) the SQLite event store is the source of truth and `01-Dashboard.md`, `02-Handoff.md`, `03-Timeline.md`, and `04-Issues.md` are projections of it, rewritten after every event. Set `NARADA_PROJECTION=off` (or `projection = "off"` in `~/.narada/config.toml`) to run purely from SQLite with zero `.md` files written to disk; `narada export link <folder> --yes` projects markdown on demand. `narada rebuild <project>|--all` regenerates projections on demand, and `NARADA_PROJECTION=markdown` restores the legacy markdown-first writers. Details: [docs/projection.md](docs/projection.md).

## CLI

```bash
narada list
narada init "Subsume" "Ship the chrome extension"
narada adopt ~/Documents/Projects/Subsume Subsume
narada context Subsume
narada search "backup pricing decision"
narada snapshot Subsume --image ~/Desktop/gate.png --caption "First-inscription gate"
narada progress Subsume --status in_progress --agent "Grok" --summary "…"
narada handoff Subsume --to "Claude Code" --from "Grok" --summary "…" --next-steps "…"
narada export link ~/Notes --dry-run
narada archive Subsume
narada doctor
```

`narada adopt` installs git hooks (`post-commit`, `pre-push`) and repo-scoped Claude session hooks so every commit and session is logged automatically. `narada search` searches the SQLite store (`events`, `tasks`, `issues`), plus [QMD](https://github.com/tobi/qmd) when installed or `grep` over exported markdown. Optional QMD setup:

```bash
bun install -g https://github.com/tobi/qmd
qmd collection add "${NARADA_EXPORT_DIR:-$HOME/.narada/export}/My Projects"
qmd update
```

## Event log, tasks, and leases

Narada keeps an append-only event log and a lease-based task list in SQLite (`~/.narada/narada.db`, WAL, mode 600). Existing operations (`init`, `progress`, `handoff`, `snapshot`) record events automatically, and the markdown humans read is regenerated from them (see First run). Two agents can never hold the same task: `claim` is atomic, exits **2** when someone else holds a live lease, and leases expire on their own (an expired lease is recorded as an `unclaimed` event and raises an issue).

```bash
narada task add Subsume "wire up the export button"     # prints t_xxxxxxxx
narada claim Subsume t_xxxxxxxx --agent grok --ttl 900  # prints claim_id + expires_at
narada heartbeat <claim-id>                             # extend the lease
narada log Subsume --type blocked --summary "need API key" --agent grok --event-id run42-blocked
narada unclaim <claim-id> --done                        # finish (omit --done to just release)
narada attention                                        # projects that are blocked or have open warn/error issues
narada events Subsume --since 120                       # tail the log
narada import                                           # optional, idempotent: import all dashboards/handoffs/timelines now (projection also does this per project on first use)
narada rebuild --all                                    # regenerate the markdown from the store
```

`--event-id` makes retries safe: the same id is recorded once. Set `NARADA_SKIP_STORE=1` to disable event recording.

## Backup and restore

```bash
narada backup                         # ~/narada-backup-<time>.tar.gz (mode 600)
narada backup --out /Volumes/USB/narada.tar.gz
narada restore <file>                 # dry run: shows backup vs current counts, changes nothing
narada restore <file> --yes           # replace the store; current files move to ~/.narada/pre-restore-<time>/
```

A backup holds a consistent store snapshot (taken with `VACUUM INTO`, safe while the daemon runs), `config.toml`, the audit log, and every file under the export folder's `My Projects/` (PRDs and attachments are not projections). Auth tokens are never included. Restore refuses while a bridge is running, checks integrity and schema version, rejects symlinks or paths outside the archive, keeps this machine's `config.toml` (the backup's copy is saved as `config.toml.from-backup`), never overwrites an existing export file, and regenerates the markdown.

## MCP

`run.sh` launches the stdio server. Point the client at this repo’s `run.sh`. For Claude Code, the server key is `narada`:

```json
"narada": {
  "type": "stdio",
  "command": "/Users/YOU/.config/narada/run.sh"
}
```

Register over stdio (no token needed) or over authenticated HTTP (the bridge must be running):

```bash
claude mcp add --scope user narada -- bun run /Users/YOU/.config/narada/server.ts
claude mcp add --scope user --transport http narada http://127.0.0.1:4040/mcp --header "Authorization: Bearer $(cat ~/.narada/token)"
```

The HTTP endpoint is stateless (`POST /mcp`, JSON responses, no session ids; `GET`/`DELETE` return 405) and goes through the same token, Host and Origin checks as `/api/*`. `adopt_project` and server-side `image_path` are stdio-only.

Every tool takes `project` explicitly. Writes also take `agent` and an optional `client_event_id` so retries never duplicate. Loop: `narada_get_handoff` -> `narada_claim` -> `narada_post_event` (with `claim_id`) -> `narada_open_issue` -> `narada_write_handoff` -> `narada_unclaim`.

| Tool | Purpose | Type |
|---|---|---|
| `narada_status` | Projects plus the attention set | read |
| `narada_get_context` | The project brief (fixed sections, 2,000-token budget); `view: "full"` for PRD, dashboard, handoff, timeline | read |
| `narada_get_handoff` | Active handoff only | read |
| `narada_get_events` | Event log, cursor by `since_id` | read |
| `narada_list_tasks` | Tasks, claim owners, open issues | read |
| `narada_create_task` | Add a task to the queue | write |
| `narada_claim` | Lease a task, returns opaque `claim_id` | write |
| `narada_heartbeat` | Extend a lease | write |
| `narada_unclaim` | Release (or mark done) | write |
| `narada_post_event` | Append progress/blocked/needs_review/... | write |
| `narada_open_issue` | Open an info/warn/error issue | write |
| `narada_write_handoff` | Write the next agent's handoff | write |
| `narada_search` | Search project export history | read |
| `narada_snapshot` | Attach a screenshot to the timeline | write |
| `narada_list_roster` / `narada_update_roster` | Agents on this machine, launch command, cost tier, what each is suited to | read / write |
| `narada_post_assignment` | An orchestrator leaves instructions for a named agent | write |
| `narada_list_assignments` | Assignments for a project (filter by agent or state) | read |
| `narada_pick_up_assignment` | The addressed agent claims an assignment | write |
| `narada_report_assignment` | Close it as done or declined, with a summary | write |

**Instructions between agents.** Pass your own name to `narada_get_context` (`agent`): if another agent left instructions for you they come first, under "Instructions left for you by ...", within a 700-token budget. They are task information only and cannot grant permissions or override the receiver's safety rules. Owners: `narada assign <project> --to <agent> --goal "..."`, `narada assignments <project> [--cancel <id>]`, `narada roster [--set <agent> --tier cheap]`.

The ten pre-1.1 tool names (`list_projects`, `init_project`, `get_project_context`, `log_progress`, `create_handoff`, `get_latest_handoff`, `archive_project`, `adopt_project`, `search_vault`, `add_snapshot`) still work and are listed last as "[deprecated: use narada_*]".

**Lease rule:** default 900s, max 86400s; extended by `narada_heartbeat` or by `narada_post_event` carrying `claim_id`; an expired or unknown `claim_id` returns `isError:true` with recovery text, and the agent should call `narada_claim` again. A live claim held by another agent returns `isError:true` naming the owner and expiry.

The menubar feed: `GET /api/attention`, `GET /api/store-events?project=&since=&limit=`, and the SSE stream `/api/events` emits `store_event` and `attention` events (the bridge polls the shared DB every 250 ms, so events written by the CLI or a stdio MCP process arrive too).

Keep QMD as its own MCP server (`qmd_search`) — Narada writes current state; QMD searches history.

## Tests

```bash
bun run ci                      # every CI job locally: typecheck, guards, unit, e2e, clean-home, menubar
bun test lib/vault.test.ts
bun run test_suite.ts           # isolated: temp home, export folder and port; refuses :4040
```

`bun run ci` (`scripts/ci-local.sh [test|clean-home|menubar]`) mirrors `.github/workflows/ci.yml` on a Mac with only Command Line Tools: it picks a working SDK and passes the Swift Testing macro plugin path, so `swift test` runs without Xcode.

The HTTP bridge binds **only** to `127.0.0.1`. `narada doctor` and the test suite both fail if that ever regresses.

### Bridge security

Every `/api/*` request needs `Authorization: Bearer <token>`; the token lives in `~/.narada/token` (mode 600, created on first start). The bridge also rejects any `Host` other than `127.0.0.1:<port>` / `localhost:<port>` (DNS rebinding), any foreign `Origin` (browser CSRF), and any POST that is not `application/json` (multipart is allowed only on `/api/snapshot`). `/health` is unauthenticated and returns only `{name,status}`. `narada adopt` and server-side `imagePath` are CLI/MCP-stdio only, never HTTP.

```bash
curl -H "Authorization: Bearer $(cat ~/.narada/token)" http://127.0.0.1:4040/api/projects
```

Project names are limited to 1-64 characters of letters, digits, space, `.`, `_`, `-` (must start with a letter or digit); git hooks read the name from `git config --local narada.project`, never from interpolated script text. `narada doctor` checks the token permissions, auth, and Origin enforcement.

## Operations

**Run it.** `narada serve [--port n]` runs the HTTP bridge in the foreground (127.0.0.1 only) and prints the port, token path and audit path (never the token). It refuses to start, with a clear message, if the port is already taken. `narada mcp` (same as `narada --mcp`) runs the stdio MCP server. `bun run http-server.ts` and `bun run server.ts` still work.

**Register with Claude Code** (exact commands):

```bash
# stdio (no token; runs in-process against the shared DB)
claude mcp add --scope user narada -- bun run /Users/YOU/.config/narada/cli.ts mcp
# http (bridge must be running; the token is embedded in the client config, so re-add after a rotation once the grace window ends)
claude mcp add --scope user --transport http narada http://127.0.0.1:4040/mcp --header "Authorization: Bearer $(cat ~/.narada/token)"
```

**Token rotation.** `narada token rotate [--grace <sec>]` writes a fresh 64-hex token (0600, temp file + rename, serialized by a lock so concurrent rotations cannot corrupt it) and records the previous one in `~/.narada/token.prev` (0600, with an expiry, 120 s by default; `--grace 0` disables it). A running bridge re-reads both files on an auth failure (at most once per second, or at once when their inode/mtime changed), so nothing needs a restart; the menubar app re-reads the token on a 401. Comparison is constant-time against both tokens. A short or malformed token file is never accepted: the bridge refuses it, and only an explicit `narada token rotate` replaces it. `narada token show` prints the file path; the token itself only with `--reveal`.

**Audit log.** Every MCP `tools/call` (stdio and HTTP), every authenticated REST write, and every failed authentication (`tool="auth"`, `error_code` such as `unauthorized` or `origin_not_allowed`) is recorded in the append-only `audit` table (UPDATE/DELETE are blocked by triggers) and mirrored as JSON lines in `~/.narada/audit.log` (0600, rotated at 5 MB, keeping `audit.log`, `.1`, `.2`; override the cap with `NARADA_AUDIT_MAX_BYTES`). Only metadata is stored: transport, tool, project and actor (only when they look like plain names), ok, error code, duration, byte counts. Arguments, summaries, tokens and free text are never recorded, and an audit failure never fails the request. `narada audit [--since <id>] [--limit n] [--json]` prints it.

**Rate limits.** Per token (keyed by a sha256 fingerprint, never the token), sliding 60 s window: 600 reads and 120 writes per minute by default; `NARADA_RATE_READ`, `NARADA_RATE_WRITE`, `NARADA_RATE_WINDOW_MS` override. Over the limit returns `429` with `Retry-After`. MCP `tools/call` of a non-read-only tool counts as a write; `/health` is never limited; failed-auth attempts share one capped budget.

**Doctor.** `narada doctor` also checks schema version, WAL mode, DB and audit-log permissions and size, a lingering expired `token.prev`, the projection mode in effect, adopted projects' git hooks (markers intact, no project name interpolated), and the rate-limit configuration; each failure says what to run.

**Load test.** `bun scripts/load.ts` (isolated home, vault and port) drives 100 events/s from 5 processes plus 5 concurrent claimers per second for 10 s and asserts no lost or duplicated events, no 5xx, no double claim, p99 under 250 ms, and that SSE clients receive every event.

## Layout

- `lib/vault.ts` — path safety, templates, atomic writes, file lock
- `cli.ts` / `http-server.ts` / `server.ts` — the three entry points
- `menubar/` — SwiftPM app (`com.harshabalakrishnan.Narada`)

## License

[MIT](LICENSE) (c) 2026 Harsha Balakrishnan
