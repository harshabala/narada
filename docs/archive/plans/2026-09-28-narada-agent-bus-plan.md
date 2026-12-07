# Plan: Narada v2 — from Markdown viewer to a leased agent bus

**Repo:** `~/.config/narada` (github.com/harshabala/narada, private). One PR per phase; CI green (`bun test lib/vault.test.ts && bun run test_suite.ts` + `swift build --package-path menubar`) before the next phase starts.
**Inputs:** Gemini's roast (51/110), Grok's remediation sketch, and this plan's own research. Every claim below is tagged **[verified]** (checked against a primary source or the local machine this session) or **[unverified]** (plausible, not checked — treat as a spike, not a fact).

Run `narada adopt ~/.config/narada Narada` first (idempotent) so your commits are logged. **Do Phase 0 before anything else** — it is a live security bug, not a feature.

---

## 1. What the critiques got right, wrong, and missed

| Claim | Verdict | Evidence |
|---|---|---|
| "Implement an MCP server" (roast fix #1) | **Stale.** Already shipped. | `server.ts` exposes 10 tools today [verified]. The real gap is the *shape* of the tools (no claims/leases/events, no auth over HTTP), not their existence. |
| "Hardcoded iCloud path" | **Half true.** | `lib/vault.ts:7` honors `OBSIDIAN_VAULT_PATH`, but the default is the iCloud path and there is no first-run flow [verified]. |
| "Human is the IPC bus" | **True.** | Menubar has copy-to-clipboard as the primary action (`NSPasteboard.copyText`, `Theme.swift`) [verified]. |
| "Use SQLite instead of Obsidian" (roast) vs "store as truth, files as prose" (Grok) | **Grok is right.** Keep Markdown as a projection; make the store canonical. | Design judgment; `bun:sqlite` with WAL works locally [verified]. |
| Grok: "MCP 2026-07-28 is stateless; serve both eras" | **True, but harder than stated.** | Sessions and the GET stream are removed; every request carries `_meta`; `server/discover` is mandatory [verified, spec]. The v2 TypeScript SDK marks 2025-11-25 wire types "no SDK runtime" [verified, package types] — so dual-era serving is *not* free (see §4, Spike S1). |
| Grok: "`agent acp` drives Cursor" | **Wrong on this machine.** | `agent` resolves to the **Grok** TUI; Cursor's CLI is not installed [verified]. Gemini has native `--acp`; Grok has `grok agent stdio` [verified]. |
| Grok: "5–15 tools" | **Community heuristic, not spec.** | The spec sets no tool-count rule; it does set naming, annotation, handle and ordering rules we should follow instead (§4) [verified]. |
| Grok: "still empty space vs Anthropic" | **Unverified.** | Gas Town (Go, 20–30 parallel agents) and Beads (git-backed JSONL issue tracker) exist and overlap [verified]. Agent-team products from vendors were **not** researched. Do not claim an empty market without doing that. |

### Missed by both — and it is the most urgent item

**P0-A: Command injection in the git hooks that `narada adopt` installs** (code merged in PR #1; authored by Claude Code). `postCommitHookBody()` interpolates `projectName` into a shell script. Reproduced this session: `adoptProject({projectName: 'x"; touch PWNED; echo "'})` was accepted, the generated hook contained `progress "x"; touch PWNED; echo ""`, and running the hook created `PWNED`. The same name is written into `AGENTS.md`, which every agent reads (prompt-injection surface). `getProjectDir` only rejects `/`, `\`, `..` — not quotes, `$(`, backticks.

**P0-B: The HTTP bridge accepts cross-origin writes.** No auth, no `Host`/`Origin` check, no CORS handling, and `req.json()` ignores `Content-Type`. Reproduced: `POST` with `Content-Type: text/plain` and `Origin: https://evil.example` was parsed and executed (got the app-level 404, not a 403) [verified]. `/health` also returns the vault path. `/api/adopt` (writes hooks into an arbitrary repo) and `/api/snapshot` with `imagePath` (copies an arbitrary local file into the vault) are exposed. A browser tab can trigger these via cross-origin simple requests, and via DNS rebinding can also *read* responses (no `Host` check). The MCP spec says servers **MUST** validate `Origin` (403 on invalid) and **SHOULD** bind localhost and authenticate [verified, streamable-http spec]. The bridge already binds `127.0.0.1`; that alone is not sufficient.

Chain: DNS-rebind → read `/health` for home dir → `POST /api/adopt` on `~/.config/narada` (always a git repo) with a hostile name → code runs on the next commit.

---

## 2. Research summary (what the design must respect)

**MCP spec 2026-07-28** [verified: modelcontextprotocol.io draft/transports + versioning + tools]
- No protocol sessions, no `initialize` handshake, no GET stream, no `Mcp-Session-Id`. Each request is an independent POST carrying `_meta` (`protocolVersion`, `clientInfo`, `clientCapabilities`). Required headers: `MCP-Protocol-Version`, `Mcp-Method`, `Mcp-Name` (for `tools/call`); header/body mismatch → `400` + code `-32020`.
- `server/discover` is **MUST**. Version mismatch → `UnsupportedProtocolVersionError` (`-32022`) listing `supported`.
- Change notifications use `subscriptions/listen` (a long-lived SSE response). Server→client asks use MRTR (`InputRequiredResult`), not server-initiated requests. SSE is **not** resumable.
- **Stateful tools guidance (normative for us):** carry state via explicit **handles**; handles should be opaque, validated per call, have a lifetime stated in the creating tool's description, and expired handles return a tool-execution error (`isError:true`) so the model can recover. This is exactly the lease model — design `claim_id` to this rule.
- Tools: names ≤128 chars `[A-Za-z0-9_.-]`; return tools in **deterministic order**; annotations are untrusted by clients; `outputSchema` + `structuredContent` supported; a human should be able to deny tool calls. Legacy era (`2025-11-25` and earlier) still uses `initialize` + `Mcp-Session-Id`.

**TypeScript SDK** [verified: npm + package contents]
- Narada uses `@modelcontextprotocol/sdk@1.30.0` (latest 1.x is 1.30.1); it contains **no** `2026-07-28`, `server/discover`, or `subscriptions/listen` support.
- `@modelcontextprotocol/server@2.1.0` (published 2026-09-23) is "the stable release line" for 2026-07-28 and ships `createMcpHandler`, `server/discover`, `subscriptions/listen`, stdio entry. Its 2025-11-25 types are marked deprecated "no SDK runtime." **Unknown:** whether it runs under Bun, and whether it can answer legacy `initialize`.

**Client eras** [unverified] — which protocol era Claude Code, Gemini CLI, Codex, and Cursor actually speak today is unknown. This decides whether v1 or v2 ships first (Spike S1).

**ACP (Agent Client Protocol)** [verified: agentclientprotocol.com]
- JSON-RPC over stdio; **agent = subprocess, client = the host/editor**. Lifecycle: `initialize` → `session/new` (takes `mcpServers`) → `session/prompt` → `session/update` notifications (message chunks, tool calls, plans) → `session/request_permission` → `session/cancel`. Reuses MCP's JSON shapes; remote support is "work in progress."
- Consequence: Narada as ACP **host** can inject its own MCP server into any spawned executor through `session/new.mcpServers` — zero per-agent config. That is the cleanest dispatch design.
- Installed CLIs [verified locally]: `gemini --acp` ✔; `grok agent stdio|headless|serve|leader` ✔; `claude -p` with `--input-format stream-json` ✔ (not ACP); `codex mcp add|list|get` ✔ (client config only; headless mode not checked); **Cursor ✘ (not installed, `agent` is Grok)**.

**Prior art** [verified: search results] — Gas Town (Steve Yegge, Go, tmux-based, 20–30 parallel agents) on **Beads**, a git-tracked, one-issue-per-line JSONL tracker. Beads overlaps our proposed `.narada/events.jsonl` replica. **Decision:** evaluate Beads interop in Spike S3 before inventing a format.

---

## 3. Architecture decision

**Canonical store = SQLite (WAL) in `~/.narada/narada.db`; Markdown = generated projection; Obsidian = optional export target.**

- `bun:sqlite` WAL works here [verified]. One writer process (the daemon); CLI and MCP-stdio talk to it, or open the DB directly with `BEGIN IMMEDIATE` for writes.
- `00-PRD.md` stays **human-owned** (never overwritten; ingested as goal text). `01-Dashboard.md`, `02-Handoff.md`, `03-Timeline.md`, `04-Issues.md` become generated files with a `<!-- generated by narada; edit via narada -->` header. This preserves QMD search, Obsidian, and the current menubar during migration.
- One-time, **non-destructive** importer from the existing vault (read-only against markdown; never delete). Existing projects (`Narada`, `Subsume`, `AI-Workflow-Automation`) are the migration fixtures.
- Event log is the source of truth for history; tables hold current state derived from it.
- Default export dir: `~/.narada/export/<project>/`. `NARADA_EXPORT_DIR` (and Settings) can point at the old iCloud vault so nothing changes for the user.

Schema (minimum): `projects(id,name,root_path,status)`, `events(id,ts,project_id,actor,type,payload_json,client_event_id UNIQUE)`, `tasks(id,project_id,title,status,claim_id,claim_owner,claim_until)`, `handoffs(id,project_id,cycle,packet_json,created_by)`, `issues(id,project_id,severity,status,evidence)`. Defer `goals`/`agents` tables; a goal is a shell predicate in `.narada/project.toml` (`goal.check = "bun test"`), run by the supervisor, exit code = pass/fail.

Frozen event types: `cycle_started claimed progress artifact issue blocked needs_review handoff goal_check unclaimed done` (`progress` added: it is the most common event and was missing from the first draft). `client_event_id` makes every write idempotent — required because stateless MCP clients retry.

---

## 4. Phases

### Phase 0 — Security hardening (1–2 days, **ship alone, first**) — **DONE** (see `fix/phase0-security`; 33 unit + 34 e2e tests, live curl matrix and `narada doctor` verified)

1. **Name validation (all entry points):** enforce `/^[A-Za-z0-9][A-Za-z0-9 ._-]{0,63}$/` inside `getProjectDir` (single choke point). Existing names all pass; reject everything else with an actionable error.
2. **Hooks must not interpolate user data.** `adopt` stores the name with `spawnSync("git",["config","--local","narada.project",name])` (argv, no shell). The hook reads it: `P="$(git config --local --get narada.project)"; [ -n "$P" ] || exit 0` and passes `"$P"` quoted. Use `--summary="$(git log -1 --pretty=%s)"` (the `=` form) so a commit subject beginning with `--` cannot masquerade as a flag. Re-running `adopt` must upgrade already-installed hooks (marker-replace logic already exists — add a test).
3. **HTTP bridge:** bearer token in `~/.narada/token` (mode `0600`, generated on first run); required on every `/api/*` (including `/api/events`); `/health` returns only `{status,name}` (no paths). Enforce a `Host` allowlist (`127.0.0.1:4040`, `localhost:4040`), reject a present-but-unlisted `Origin` with **403**, require `Content-Type: application/json` on POST (**415** otherwise). Remove `/api/adopt` and `imagePath` from HTTP entirely (CLI and MCP-stdio only); HTTP snapshots accept `imageBase64`/multipart only.
4. Menubar reads the token file and sends the header (URLSession supports it; `EventSource` would not — keep using URLSession for the event stream).
5. Keep the existing `hostname: "127.0.0.1"` assertion in `narada doctor` and the tests; add token/Host/Origin checks to `doctor`.

**Acceptance (all automated):** unit tests for hostile names (`x"; …`, `$(…)`, backticks, newlines, unicode, `..`); e2e matrix — no token → 401, wrong `Host` → 403, foreign `Origin` → 403, `text/plain` → 415, valid token+JSON → 200; a test that runs a generated hook against a hostile-name fixture and asserts no side effect file; `bun test` + e2e + `swift build` green; the menubar still shows projects.

### Phase 1 — Store, CLI, projection (days 1–10 after Phase 0)

**Staged, to avoid a big-bang rewrite of the tested markdown path:** **1a** = SQLite store + event log + leases + CLI + dual-write from existing vault operations + importer (markdown stays the projection source). **1b** = flip: dashboards/handoffs generated from the store, `.narada/project.toml` discovery, first-run flow. 1a ships first.

- `lib/store.ts` (schema, migrations, WAL, `BEGIN IMMEDIATE` writes, idempotent `client_event_id`), `lib/project.ts` (`.narada/project.toml` discovery), `lib/projection.ts` (SQLite → markdown, atomic writes, keeps the vault auto-commit behavior that exists today).
- CLI: `narada init [path]`, `projects`, `status [id]`, `handoff [id]`, `log [id] --type … --summary …`, `claim [id] --agent …`, `unclaim`, `goal [id]`, `serve`, `mcp`. Existing commands keep working as thin wrappers for one release.
- First-run: scan `~/` one level for repos containing `.narada/`, `AGENTS.md`, or `CLAUDE.md`; "Add folder…"; optional "Link Obsidian vault" (exporter only). Empty state names the missing path and offers **Init this folder**.
- Importer: vault markdown → SQLite, dry-run mode first.

**Acceptance:** `narada init ~/code/foo` works with no iCloud path; kill/restart the daemon → identical state; two concurrent `claim`s on one task → the second gets `409 claimed_by=<agent> until=<ts>`; the importer round-trips the 3 real projects with no markdown byte changed in `00-PRD.md`; a corrupted DB is rebuilt from the event log.

### Phase 2 — MCP surface (days 11–25)

**Spike S1 — DONE 2026-09-28; result in `docs/decisions/2026-09-28-mcp-sdk-era.md` (Claude Code and Codex are legacy-era → stay on SDK v1).** Original scope: (a) Add a logging shim to the stdio server and record, for Claude Code, Gemini CLI and Codex, whether each sends `initialize` (legacy) or `server/discover`/per-request `_meta` (modern). (b) Try `@modelcontextprotocol/server@2.1.0` `createMcpHandler` under `Bun.serve` and over stdio. (c) Check whether v2 can answer a legacy `initialize`. **Decision gate:** if every target client is still legacy → ship on `@modelcontextprotocol/sdk@1.30.x` now (stdio + HTTP) and keep the tool layer SDK-agnostic (`lib/tools.ts` = pure functions) so migrating is a transport swap; if any is modern → add v2 for that era and keep v1 for legacy behind one endpoint that dispatches on `initialize` vs `_meta`. Record the outcome in `docs/decisions/`.

Tool design (spec-aligned):
- Prefix `narada_`; deterministic order; annotations `readOnlyHint` / `destructiveHint` / `idempotentHint` set honestly; `outputSchema` + `structuredContent` (also mirror JSON as text); every tool takes `project_id` explicitly (stateless).
- Handles: `claim` returns an opaque UUID `claim_id` and `expires_at`; the tool description states the TTL and heartbeat rule ("extended by any `narada_post_event` carrying this `claim_id`; expires 15 min after the last one"); an expired/unknown handle returns `isError:true` with a recoverable message.
- Surface (map from today): `narada_status` (←`list_projects`), `narada_get_context` (←`get_project_context`), `narada_get_handoff` (←`get_latest_handoff`), `narada_claim`, `narada_unclaim`, `narada_post_event` (←`log_progress`), `narada_open_issue`, `narada_write_handoff` (←`create_handoff`), `narada_goal_status`, `narada_search` (←`search_vault`, backed by SQLite FTS5 with QMD as the optional semantic layer), `narada_snapshot` (←`add_snapshot`), admin-only via CLI: `init`, `adopt`, `archive`. Old tool names stay as deprecated aliases for one release.
- Transports: stdio; Streamable HTTP at `127.0.0.1:4040/mcp` with the Phase-0 token/Host/Origin rules. `subscriptions/listen` for MCP clients; keep REST `GET /api/events?project=&since=` for the menubar (non-MCP client).
- Registration docs: `claude mcp add --scope user narada -- narada mcp` (stdio) and `claude mcp add --transport http narada http://127.0.0.1:4040/mcp --header "Authorization: Bearer $(cat ~/.narada/token)"` [syntax verified from `claude mcp add --help`].

**Acceptance:** with no clipboard use, a Claude Code session can read the handoff → claim → post events → open an issue → write a handoff → unclaim; a `blocked` event appears in the menubar Attention list in **≤1 s** (replace the current 4 s poll with the event stream); an expired claim returns a recoverable error and another agent can take over; conformance check against both eras that Spike S1 says we serve.

### Phase 3 — One closed loop (days 26–45)

- Supervisor (a small deterministic process, not an LLM): per poll — notify a human on `blocked`/`needs_review`; run `goal.check`; if pass → `done`; if no claim and work remains → write the next handoff packet; sweep expired claims into a `stale` issue; hard stop on `max_cycles` or wall-clock cap. No agent-to-agent delegation (star topology; document in `AGENTS.md`).
- Handoff packet (cap 80 lines; overflow stays in events): Goal · Core constraints/paths · Verified · Open · Next (definition of done this cycle) · Evidence required.
- Menubar: Return opens the project/hub (Copy becomes a labeled secondary action); popover pin; Attention = a query over `issues` + expired claims + `needs_review`, not a regex over markdown.

**Acceptance:** one project, one orchestrator + one executor, zero paste, the goal predicate flips to pass or the loop halts on the cap; killing the executor mid-claim lets the lease expire and a second executor resume from events.

### Phase 4 — Executors via ACP (days 46–65)

Order by verified availability: **Grok `grok agent stdio`** (ACP) → **Antigravity `agy -p --output-format stream-json`** (Gemini CLI is retired for this account; `agy` has no ACP flag) → **Claude via `claude -p --input-format stream-json`** (not ACP; adapter maps its stream to events) → **Cursor** only after a spike proves an ACP entry point exists (it is **not** verified). Narada is the ACP **client/host**: `session/new` passes `mcpServers=[narada]`, `session/update` maps to `events`, `session/request_permission` surfaces as `needs_review` unless the project policy auto-approves. Disjoint claims only.

**Acceptance:** two different vendors' executors work two different tasks on one project concurrently with no overlapping claim; permission requests reach the human; a killed executor's task is reclaimed.

### Phase 5 — Hub window and off-machine (days 66–85)

- Detachable hub in the same AppKit process (not Electron): event timeline, claim map, issue list, goal status, dispatch. Do **not** build token flame graphs or trace trees.
- CI/off-machine: git carries prose and `.narada/project.toml`; CI appends events to `.narada/events.jsonl`, which the daemon ingests on pull (idempotent via `client_event_id`). Do not bind off loopback until a remote token model exists. **Spike S3:** compare with Beads' JSONL format and reuse it if compatible.

### Phase 6 — Hardening (days 86–90)

Token rotation; per-call audit log; crash-recovery test; both MCP eras conformance; load test (100 events/s, 5 concurrent claimers); empty/error-state copy; `narada doctor` covers token perms, Origin/Host enforcement, DB integrity, projection freshness.

---

## 5. What "10/10" means here (measurable, replaces the vibes scorecard)

1. No known injection/CSRF path; Phase-0 e2e matrix runs in CI.
2. Works on a clean machine with no Obsidian and no iCloud (`narada init` + scan).
3. An agent completes a full claim→work→handoff loop with zero clipboard use (automated test).
4. Two agents can never hold the same task; leases expire and recover (automated test).
5. Delete the DB → rebuilt from the event log; delete the markdown → regenerated.
6. Blocked-to-visible latency ≤1 s.
7. Ships one loop that runs unattended for one real project to a goal pass or a cap-halt.

Outcome-gated dimensions (moat, monetization, market timing) will not move from code alone; do not fake them.

## 6. Non-goals

Replacing Markdown; agents delegating to each other; streaming raw transcripts into the orchestrator; a Kanban SaaS; binding off loopback before a token model exists; multiplayer/CRDT; theming and updater chrome until the loop runs unattended.

## 7. Open questions (each is a spike, not an assumption)

- S1: protocol era of each target client; v2 SDK on Bun; legacy support in v2.
- S2: whether Cursor exposes an ACP/stdio agent entry point (not installed here) and whether Claude Code speaks ACP natively.
- S3: Beads interop vs a bespoke `events.jsonl`.
- S4: whether SQLite FTS5 makes the grep fallback and QMD indexing redundant for keyword search.
- S5: vendor agent-team products (not researched) — needed before any positioning claim.

## Sources (verified this session)

- MCP transports: https://modelcontextprotocol.io/specification/draft/basic/transports
- MCP Streamable HTTP (Origin/localhost/auth, headers, backward compat): https://modelcontextprotocol.io/specification/draft/basic/transports/streamable-http
- MCP versioning and compatibility matrix: https://modelcontextprotocol.io/specification/draft/basic/versioning
- MCP tools (names, annotations, stateful handles, errors): https://modelcontextprotocol.io/docs/concepts/tools
- ACP overview and lifecycle: https://agentclientprotocol.com/overview/introduction , https://agentclientprotocol.com/protocol/overview
- TypeScript SDK releases / `@modelcontextprotocol/server@2.1.0` package contents: https://github.com/modelcontextprotocol/typescript-sdk/releases
- Gas Town / Beads: https://github.com/steveyegge/gastown , https://steve-yegge.medium.com/welcome-to-gas-town-4f25ee16dd04
- Local checks: `claude mcp add --help`, `grok agent --help`, `gemini --help`, `codex mcp --help`, `bun:sqlite` WAL test, hook-injection and HTTP Origin reproductions (scratchpad).
