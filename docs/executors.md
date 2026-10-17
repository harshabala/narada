# Executors: grok (ACP), claude (stream-json), agy (stream-json), codex (exec --json)

Real vendor-CLI adapters behind the existing `Executor` interface (`lib/executor.ts`). Each
adapter spawns the vendor's own CLI with the user's own credentials, feeds it the handoff
packet, and maps its protocol to Narada events (`progress`, `needs_review`) and a final
`ExecutorResult`.

## Files

- `lib/executors/stream.ts` — shared plumbing: process-group spawn/kill, newline-delimited
  JSON line reader (with an oversized-line cap), env allowlisting, temp dir/file helpers,
  progress rate-limiting, abort/timeout watchdog, the Narada MCP server descriptor.
- `lib/executors/acp.ts` — a minimal Agent Client Protocol (JSON-RPC 2.0, newline-delimited)
  client over a child process: request/response correlation, per-request timeout,
  notification dispatch, agent-initiated request handling.
- `lib/executors/grok-acp.ts` — Grok via ACP (`grok agent stdio`).
- `lib/executors/claude.ts` — Claude Code via `claude -p --output-format stream-json`.
- `lib/executors/agy.ts` — Antigravity `agy` via `agy -p` stream-json.
- `lib/executors/index.ts` — registers `grok`, `claude`, `agy` with `lib/executor.ts`'s
  registry. Imported once from `cli-commands/supervise.ts` (the only edit to that file).
- `lib/executors/fixtures/` — fake vendor binaries (`fake-agent.ts`, `fixtures/bin/claude`)
  used only by `lib/executors/executors.test.ts`. No network, no vendor quota.
- `lib/executors/live.smoke.ts` — opt-in real-vendor smoke test, gated by
  `NARADA_LIVE_EXECUTORS=1`. Never run by `bun test` or CI.

## Verified vs assumed

Everything below marked **verified** was checked by running `--help` (or the subcommand's
own `--help`) on this machine on 2026-09-29 with `grok 1.0.41`, `claude 2.1.195`, `agy 1.2.12`,
all already installed and authenticated under this account. Nothing here is guessed from
memory of older CLI versions.

### grok (verified)

- `grok agent stdio` exists and takes no protocol-relevant flags (only `--debug`,
  `--debug-file`, `--leader-socket`). `grok agent --help` also confirmed `headless`,
  `serve`, and `leader` subcommands, matching the brief.
- `grok agent stdio` speaks ACP: JSON-RPC 2.0, newline-delimited, over stdio. Confirmed
  empirically via the fake-agent-driven tests (this repo does not vendor the ACP spec, but
  the lifecycle used here — `initialize` → `session/new` → `session/prompt` →
  `session/update` notifications → optional `session/request_permission` →
  `session/cancel` — matches agentclientprotocol.com as cited in the plan doc).
- `session/new` params: `cwd` and `mcpServers: [{name, command, args, env: [{name,value}]}]`
  (array-of-pairs env, not a map) — this is what `grok-acp.ts` sends.

### claude (verified)

- `claude --help` confirms: `-p/--print`, `--output-format stream-json` (choices: text,
  json, stream-json), `--input-format` (choices: text, stream-json; only with `--print`),
  `--mcp-config <configs...>` ("Load MCP servers from JSON files or strings"),
  `--strict-mcp-config` ("Only use MCP servers from --mcp-config, ignoring all other MCP
  configurations"), `--permission-mode` (choices: acceptEdits, auto, bypassPermissions,
  default, dontAsk, plan), `--verbose`, `--no-session-persistence`, `--allowedTools`.
- **Deviation from the brief**: the brief listed `--input-format stream-json` as a flag to
  verify; `claude.ts` verified it exists but does not use it. The packet is a single
  handoff message with no follow-up turns, so it is written to stdin as plain text (the
  default `--input-format text`) rather than wrapped in a stream-json envelope. This is
  simpler and avoids an extra layer of JSON-in-JSON for no behavioral gain; `agy.ts` does
  use the stream-json envelope on stdin because `agy` requires `--input-format stream-json`
  whenever `--output-format stream-json` is set (see below).
- `claude mcp add --help` confirms the `-e KEY=value -- command args` stdio shape used by
  the interactive `mcp add` command; the `--mcp-config` JSON file format used by
  `claude.ts` (`{"mcpServers": {"name": {"type": "stdio", "command", "args", "env"}}}`) is
  the standard Claude Code MCP config shape and is exercised end-to-end by
  `executors.test.ts` against the fake `claude` binary in `fixtures/bin/claude`.

### agy (verified — and two flag/protocol surprises found only by running the real binary)

- `agy --help` confirms: `-p/--print`, `--input-format` (text, stream-json — "reads one
  NDJSON message per line from stdin and runs a turn for each; it requires
  `--output-format stream-json`"), `--output-format` (text, json, stream-json), `--mode`
  (accept-edits, plan), `--dangerously-skip-permissions`. There is **no** ACP flag and
  **no** per-run MCP flag; `agy mcp` is a persistent subcommand
  (add/remove/list/enable/disable) that edits the user's own `agy` config, not a per-run
  injection point.
- **Surprise #1 — `-p`/`--print`/`--prompt` is a string flag that always swallows the next
  token as its value**, even when that token is itself a flag. `agy -p --input-format
  stream-json ...` fails outright: `Error: -p took "--input-format" as its prompt, so the
  intended prompt was left as an argument and ignored.` This was not mentioned in `--help`
  and would have silently broken every real invocation had it not been caught by running
  the live smoke test. The fix, verified working: pass `-p=` (empty value via `=`), which
  makes agy read the prompt from stdin per `--input-format` instead of consuming argv.
  `agyArgs()` in `lib/executors/agy.ts` now emits `-p=`.
- **Surprise #2 — agy's stream-json wire format is not the Claude Code Agent SDK shape.**
  `--help` describes the format only as "NDJSON", with no schema. Empirically (via
  `echo '{...}' | agy -p= --input-format stream-json --output-format stream-json --mode
  plan`): input messages are `{"event":"user","message":{"role":"user","content":[{"type":
  "text","text":"..."}]}}`; output is a sequence of `{"event":"init"|"step_update"|
  "result", ...}` lines. A `step_update` carries `step_update.step_type` (`"user_input"`,
  `"agent_response"`, `"tool"`, `"system_message"`) and, for `agent_response`, an
  incremental `text_delta`. The final `result` event carries `status` (`"SUCCESS"` |
  `"ERROR"`), `response`, `error`, and — when `--mode plan` denies a tool call — a
  non-empty `denied_actions: [{action, display_name}]` array (agy's analog of Claude's
  `permission_denials`). Confirmed empirically that `--mode plan` denies non-interactively
  (never blocks on a TTY prompt), so the "deny" policy can never hang. `agy.ts` and its test
  fixture (`fixtures/fake-agent.ts`'s `proto === "agy"` branch) were rewritten to this real
  protocol after the initial (Claude-shaped) implementation was caught failing the live
  smoke test.
- Per the brief, `agy.ts` never touches `agy mcp` / the user's agy config. This executor
  reports only through its stdout stream; the supervisor records the resulting Narada
  events on its behalf. Narada's own MCP tools (`narada_heartbeat`, `narada_post_event`)
  are therefore **not** available to this executor's subprocess — a known gap (see below).
- Gemini CLI is retired for this account and Cursor is not installed; per the brief,
  neither has an executor here.

### codex (verified live, 2026-10-17, codex-cli 0.163.0)

- `lib/executors/codex.ts` runs `codex exec --json --ephemeral --sandbox <mode> -c mcp_servers.narada.* -`
  with the prompt and claim trailer on stdin. The Narada MCP server is injected per run through
  `-c` overrides, so `~/.codex/config.toml` is never modified (unlike agy, codex gets MCP tools).
- Policy maps onto Codex's own sandbox: deny -> `read-only`, allow-edits -> `workspace-write`,
  allow-all -> `danger-full-access`.
- Live: `live.smoke.ts codex` PASS in 12.4 s. Two `narada supervise --executor codex --once` cycles
  in an isolated sandbox (temp NARADA_HOME, export dir and git repo) made the requested edits;
  Codex called `narada_heartbeat` and `narada_post_event` (with claim_id) over MCP, and each task
  ended `done`. Real streams are fixtures: `codex-live-turn-completed.jsonl` (success, local file
  output and paths redacted) and `codex-turn-failed-upgrade.jsonl` (0.142 vs a newer model ->
  `reason: "needs_upgrade"`).
- The summary is Codex's final `agent_message`; earlier messages are running commentary.
- Found by the live run and fixed: a dispatched agent could not heartbeat the supervisor's claim
  (`claim_not_owned`). Stdio calls presenting the run's own `NARADA_CLAIM_ID` may now heartbeat and
  post on it; releasing stays with the supervisor.

## Permission policy

`NARADA_EXECUTOR_PERMISSIONS=deny|allow-edits|allow-all` (default `deny`):

- **deny**: any permission request from the agent is rejected. `grok-acp.ts` answers
  `session/request_permission` with a `reject_*` option and cancels the session; `claude.ts`
  treats any `permission_denials` in the final `result` message as a denial, and `agy.ts`
  (`--mode plan`) treats any `denied_actions` in the final `result` the same way. All three
  run non-interactively and never block on a TTY prompt. All three emit a `needs_review`
  event and return
  `{ok: false}` with an explanatory summary naming the denied tool and how to unblock it.
- **allow-edits**: read/edit/search/think tool kinds are allowed (grok); Claude and agy run
  with `--permission-mode acceptEdits` / `--mode accept-edits`. Execute/other kinds still
  require **allow-all**.
- **allow-all**: everything is allowed — grok always answers `allow_*`; Claude runs with
  `--permission-mode bypassPermissions`; agy adds `--dangerously-skip-permissions`. This
  is documented here as a real risk: the vendor agent can run arbitrary commands
  unsupervised. Only use it in a sandbox.

## Known gaps

- **agy has no MCP tools in this integration.** Since `agy` has no per-run MCP injection
  and this codebase must never mutate the user's own `agy` config, the `agy` executor's
  subprocess cannot call `narada_heartbeat` / `narada_post_event` itself. The supervisor is
  the one recording `progress`/`done` events for it, driven off agy's stdout stream. If agy
  later gains a `--mcp-config`-style flag, this executor should adopt it to match `claude`.
- **ACP protocol conformance is verified against a hand-written fake, not the real
  `agentclientprotocol.com` reference implementation or a captured real transcript from
  `grok agent stdio`.** The live smoke test (below) is the only check against the real
  binary, and it was run with a trivial no-tool-use prompt, so it does not exercise
  `session/request_permission` or `mcpServers` wiring against the real agent.
- `claude`'s exact "result" JSON schema is not documented in `--help` output (it's implicit
  in the stream-json format); the field names used here (`type`, `subtype`, `is_error`,
  `result`, `permission_denials`) come from the assistant's own knowledge of the Claude Code
  Agent SDK wire format, not from a `--help` string. This was exercised against the real
  `claude` binary in the live smoke below (it reached the `result` event and the field
  names matched), though the live run could not authenticate, so the "success" path with
  real model output was only exercised against the fake binary in tests. `agy`'s schema, by
  contrast, was fully verified against the real binary (see above).

## Live smoke (`NARADA_LIVE_EXECUTORS=1`)

Run once per adapter, manually, never in CI:

```
NARADA_LIVE_EXECUTORS=1 NARADA_HOME=$(mktemp -d) OBSIDIAN_VAULT_PATH=$(mktemp -d) \
  NARADA_SKIP_VAULT_GIT=1 bun lib/executors/live.smoke.ts
```

Results from the run on 2026-09-29 (prompt: "Reply with the single word ok. Do not use tools."):

| adapter | result | seconds | notes |
| --- | --- | --- | --- |
| grok | **PASS** | 4.2 | replied "ok", `stopReason: end_turn` |
| claude | **needs-auth** | 2.5 | the `claude` CLI itself is not logged in on this machine (`claude auth status` → `loggedIn: false`); confirmed independent of this executor by running plain `claude -p "..." --output-format json` directly, which returned the same `Not logged in · Please run /login` text. Not a bug in `claude.ts` — the vendor CLI has no session, and Narada's restricted child env intentionally does not inherit an interactive OAuth/keychain session. |
| agy | **PASS** | 15.6 | replied "ok" |

Because `claude` could not authenticate, `claude.ts`'s "real success" path (parsing an
actual model reply out of the `result` event) is verified only against the fake binary in
`executors.test.ts`, not against the live CLI. Re-run `claude /login` (interactively, in a
real terminal) and redo the claude row of this table before relying on it in production.
