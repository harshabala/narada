# Port and health unification (U1)

## Primary goal

Doctor, status, restore, connect, serve, and the live bind all talk to the same port, and they agree the process on it is `narada-bridge`.

> **How this serves the primary goal:** every later phase is scoped to that outcome. If a phase does not make those tools agree, it does not belong here.

## Phase 0 — Allowed APIs

Copy these. Do not invent a PortProvider, health client class, or second port env.

- `resolvePort(env?, home?)` `lib/paths.ts:41` — `PORT` (1–65535) → `config.toml port` → `DEFAULT_PORT` 4040 (`lib/config.ts:18`). Tests: `lib/paths.test.ts:80`.
- Live bind: `const PORT = resolvePort()` `http-server.ts:41`; `Bun.serve({ hostname: "127.0.0.1" })` `:728`.
- `/health` JSON `{ name: "narada-bridge", status: "active", pid, exportAccess }` `http-server.ts:693`.
- Existing fetch+timeout pattern to copy: `lib/backup.ts:139` (`AbortSignal.timeout(800)`), daemon `lib/daemon.ts:524` (already requires `name === "narada-bridge"`).
- Hub twin (leave Swift): `NaradaPaths.bridgePort` `Models.swift:199` (`NARADA_PORT` test seam then config); `isHealthy` `ProjectStore.swift:455` already requires `narada-bridge`.
- Doctor bind-source grep `lib/vault.ts:1528` stays. It is not health.

**Anti-patterns:** `Number(process.env.PORT) || 4040`; connect-local `NARADA_PORT` ignoring config; treating any HTTP 200 as the bridge; changing bind hostname; merging `human.token` with the agent token while editing `security.ts`.

---

## Phase 1 — `probeBridge` next to `resolvePort`

> **How this serves the primary goal:** one function decides “is narada-bridge on this port?” so doctor/restore/status cannot disagree.

**What to implement:** In `lib/paths.ts`, add `probeBridge(port?, opts?)` that `GET http://127.0.0.1:${port}/health` with `AbortSignal.timeout(opts.timeoutMs ?? 800)`. `port` defaults to `resolvePort(opts.env, opts.home)`. Inject `opts.fetch` for tests (copy daemon `fetchFn` `lib/daemon.ts:522`).

Result shape:

```ts
{ ok: boolean; port: number; name: string | null; status: string | null; pid: number | null; exportAccess: string | null; foreign: boolean }
```

`ok` is true only when the response is JSON and `name === "narada-bridge"`. `foreign` is true when HTTP succeeds but the name is missing or different.

**Docs:** copy `/health` body from `http-server.ts:693`; timeout from `lib/backup.ts:139`.

**Verification:** `bun test lib/paths.test.ts` — see Phase 1 tests. Watch them fail before adding the function.

**Anti-pattern guards:** no class, no retry/backoff, no registry.

---

## Phase 2 — Call sites use `resolvePort` + `probeBridge`

> **How this serves the primary goal:** config.toml `port = 5150` with `PORT` unset makes every tool hit 5150, and a non-Narada 200 on that port is “down” / foreign.

Replace:

| File | Today | After |
|---|---|---|
| `cli-commands/serve.ts:28` | `PORT \|\| 4040` then `--port` | `resolvePort()` then `--port` override; still `process.env.PORT = String(port)` |
| `cli-commands/daemon.ts:166` | `PORT \|\| DEFAULT_DAEMON_PORT` | `resolvePort()` |
| `lib/daemon.ts:260,:483,:662` | same | `opts.port ?? resolvePort(env)` |
| `lib/daemon.ts:524,:699,:775` | inline fetch | `probeBridge(port, { fetch: fetcher })` |
| `lib/vault.ts:1479,:1542` | `PORT \|\| 4040`; `/health` no timeout | `opts.port ?? resolvePort()`; `probeBridge(port)` |
| `cli-commands/status.ts:182,255,280` and `fetchStatusData :23` | `PORT \|\| 4040`; any `res.ok` | `resolvePort()`; `probeBridge` (`timeoutMs: 600` ok) |
| `cli-commands/approve.ts:86` | `PORT \|\| 4040` | `resolvePort()` |
| `lib/web-console.ts:20` | `PORT \|\| 4040` | `opts.port ?? resolvePort()` |
| `lib/connect.ts:150,:587,:851` | local `NARADA_PORT` | delete local fn; `opts.port ?? resolvePort(env, home)` |
| `lib/setup.ts:321` | `NARADA_PORT \|\| 4040` | `opts.port ?? resolvePort(env, home)` |
| `lib/security.ts:345` | `url.port \|\| PORT \|\| 4040` | `opts.port ?? Number(url.port) \|\| resolvePort(opts.env)` |
| `lib/backup.ts:139` | `resolvePort` already; any `res.ok` | `probeBridge(port).ok` |

Keep `DEFAULT_DAEMON_PORT` export as `DEFAULT_PORT` if callers still import the name.

**Verification:** grep `PORT \|\| 4040` and `NARADA_PORT` in `*.ts` production files is empty except comments / Hub is Swift. `bun test lib/paths.test.ts lib/backup.test.ts lib/daemon.test.ts lib/connect.test.ts lib/doctor-hardening.test.ts lib/serve.test.ts`.

**Anti-pattern guards:** do not keep `PORT\|\|4040` behind a flag. Do not add REST claim. Do not touch Hub FS catalog.

---

## Phase 3 — Verification

> **How this serves the primary goal:** proves the tools agree, including the Pathfinder regression (config 5150, PORT unset).

- `bun test lib/`
- grep: no `Number(process.env.PORT) || 4040` in `cli-commands/` or `lib/` except tests if they set PORT.
- `probeBridge` mock: non-narada JSON → `ok: false, foreign: true`.
- Doctor still has bind-source grep.
- `Bun.serve` hostname still `127.0.0.1`.
- Swift unchanged this pass (`isHealthy` already requires `narada-bridge`).

## Not now

U2 register/list · U3 attention · U4 Hub REST catalog · Hub `NARADA_PORT` rename to `PORT` · changing bind hostname · merging tokens.
