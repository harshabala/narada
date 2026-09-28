# Narada

A local relay between coding agents and an Obsidian vault. Three surfaces share the same markdown:

- CLI: `narada`
- HTTP + SSE bridge on `127.0.0.1:4040`
- MCP stdio server (Claude Code, and anything else that speaks MCP)

Each project lives at `My Projects/<name>/` inside the vault, with `00-PRD.md`, `01-Dashboard.md`, `02-Handoff.md`, and optional `03-Timeline.md` (screenshots). `My Projects/` is also a local git repo so a bad automated write can be rolled back with `git checkout`.

## Install

```bash
bun install
./scripts/install.sh
```

That links `~/.local/bin/narada`, keeps a one-release `obsidian-pm` shim, and builds `~/Applications/Narada.app`.

Rebuild the menubar app later with:

```bash
./scripts/build-app.sh
```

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
narada archive Subsume
narada doctor
```

`narada adopt` installs a post-commit hook so every commit is logged to the dashboard without the agent remembering. `narada search` uses [QMD](https://github.com/tobi/qmd) when it is on your PATH, otherwise `grep`. Optional QMD setup:

```bash
bun install -g https://github.com/tobi/qmd
# if `qmd` says it is not built: cd into the package and `bun run build`
qmd collection add ~/Library/Mobile\ Documents/iCloud~md~obsidian/Documents/My\ Projects
qmd update
```

## MCP

`run.sh` launches the stdio server. Point the client at this repo’s `run.sh`. For Claude Code, the server key is `narada`:

```json
"narada": {
  "type": "stdio",
  "command": "/Users/YOU/.config/narada/run.sh"
}
```

Keep QMD as its own MCP server (`qmd_search`) — Narada writes current state; QMD searches history.

## Tests

```bash
bun test lib/vault.test.ts
bun run test_suite.ts
```

The HTTP bridge binds **only** to `127.0.0.1`. `narada doctor` and the test suite both fail if that ever regresses.

### Bridge security

Every `/api/*` request needs `Authorization: Bearer <token>`; the token lives in `~/.narada/token` (mode 600, created on first start). The bridge also rejects any `Host` other than `127.0.0.1:<port>` / `localhost:<port>` (DNS rebinding), any foreign `Origin` (browser CSRF), and any POST that is not `application/json` (multipart is allowed only on `/api/snapshot`). `/health` is unauthenticated and returns only `{name,status}`. `narada adopt` and server-side `imagePath` are CLI/MCP-stdio only, never HTTP.

```bash
curl -H "Authorization: Bearer $(cat ~/.narada/token)" http://127.0.0.1:4040/api/projects
```

Project names are limited to 1-64 characters of letters, digits, space, `.`, `_`, `-` (must start with a letter or digit); git hooks read the name from `git config --local narada.project`, never from interpolated script text. `narada doctor` checks the token permissions, auth, and Origin enforcement.

## Layout

- `lib/vault.ts` — path safety, templates, atomic writes, file lock
- `cli.ts` / `http-server.ts` / `server.ts` — the three entry points
- `menubar/` — SwiftPM app (`com.harshabalakrishnan.Narada`)
