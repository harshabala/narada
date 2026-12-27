# Decision: HTTP MCP uses the SDK's web-standard Streamable HTTP transport, stateless

**Status:** accepted, 2026-09-28 (Phase 2)

`@modelcontextprotocol/sdk@1.30.0` ships `WebStandardStreamableHTTPServerTransport` (Request -> Response, no Node `http` objects), so it runs directly inside `Bun.serve`. Verified by an integration test that drives `/mcp` with the SDK's `StreamableHTTPClientTransport` and with raw `fetch`.

Configuration: `sessionIdGenerator: undefined` (stateless, no `Mcp-Session-Id`), `enableJsonResponse: true` (plain `application/json`, no SSE), and a fresh `Server` + transport per request, because the SDK's stateless mode forbids reusing a transport across requests. Tool state lives in SQLite, so nothing is lost.

A hand-written JSON-RPC handler was not needed. `/mcp` runs after `guardRequest` (token, Host, Origin, JSON-only POST); `GET`/`DELETE` return 405 (no server-initiated stream). Tool logic is in `lib/tools.ts` and independent of the SDK, so the v2 swap in the SDK-era decision remains a transport change.
