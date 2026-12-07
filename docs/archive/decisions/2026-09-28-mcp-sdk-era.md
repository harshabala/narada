# Decision: stay on MCP SDK v1 (legacy era) for now; keep the tool layer transport-agnostic

**Status:** accepted, 2026-09-28 (Spike S1 of `docs/plans/2026-09-28-narada-agent-bus-plan.md`)

## Evidence (measured, not assumed)

A logging stdio MCP shim recorded the first messages each client sent. Configs were injected per run (`--mcp-config --strict-mcp-config`, `-c mcp_servers...`); no user config was modified.

| Client | Version | First message | protocolVersion | `server/discover` / `_meta` |
|---|---|---|---|---|
| Claude Code | 2.1.195 | `initialize` | `2025-11-25` | none |
| Codex | 0.142.0 | `initialize` | `2025-06-18` | none |
| Gemini CLI | 0.39.1 | not testable | - | Google retired this client for the account tier ("migrate to Antigravity"); auth fails before MCP discovery |
| Antigravity `agy` | 1.2.12 | not tested | - | testing needs `agy mcp add` (mutates user config); era unverified |

The 2026-07-28 spec removes `initialize` and sessions. `@modelcontextprotocol/server@2.x` implements it and marks the 2025-11-25 vocabulary "no SDK runtime". Every measured client is legacy, so a v2-only server would not work with them today.

## Decision

1. Keep `@modelcontextprotocol/sdk@1.30.x` for stdio and HTTP.
2. Put tool logic in pure functions (`lib/store.ts`, later `lib/tools.ts`) so a v2/modern transport is a swap, not a rewrite.
3. Re-run the shim when any target client updates. Adopt v2 (dual-era dispatch on `initialize` vs `_meta`) once any client speaks the modern era.

## Consequences for the plan

- Gemini CLI is not an executor target for this user. Antigravity (`agy`) replaces it, but it has no ACP flag; it offers `-p` with `--input-format/--output-format stream-json`, the same adapter shape as `claude -p`.
- Still unverified: v2 SDK under Bun; legacy `initialize` support in v2; whether `agy` speaks legacy or modern MCP.
