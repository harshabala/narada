# Security

## Reporting a vulnerability

Please do not open a public issue for a security problem.

- Preferred: use **Report a vulnerability** on the repository's Security tab (GitHub private advisory) if it is enabled.
- Otherwise, open an issue titled "Security contact request" with no details, and the maintainer will reply with a private channel.

Include the version or commit, the steps to reproduce, and what an attacker gains. Expect a first reply within a week. This is a personal project with no bug bounty.

## Threat model

- **Local and single-user.** Narada runs on one machine for one person. The HTTP bridge binds only to `127.0.0.1`; `narada doctor` and the test suite fail if that regresses.
- **Other local processes and web pages are the main adversary.** Every `/api/*` and `/mcp` HTTP request needs a bearer token (`~/.narada/token`, mode 600, constant-time comparison). The bridge rejects foreign `Host` headers (DNS rebinding), foreign `Origin` headers (browser CSRF) and non-JSON POSTs.
- **Agents are semi-trusted.** Instructions one agent leaves for another, and web pages fetched as references, are framed as data, size-capped, and cannot grant permissions. Filesystem-touching tools (`adopt_project`, server-side `image_path`) are stdio/CLI only, never HTTP.
- **No network egress by default.** No telemetry, no cloud services. Optional Firecrawl Local runs on the same machine; Firecrawl Cloud is refused.
- **Audit and rate limits.** Tool calls, REST writes and failed authentications are recorded (metadata only) in an append-only audit table and log; per-token rate limits apply.

## Known limitations

- Anyone running as your OS user can read `~/.narada/token` and the SQLite store; file modes are the only protection. The store and markdown export are not encrypted at rest.
- `GET /health` is unauthenticated (it returns only name and status).
- The background runner (`narada supervise`) launches coding-agent CLIs with whatever permissions those CLIs are configured with; Narada does not sandbox them.
- The HTTP MCP token is embedded in the client's config; after a rotation it must be re-added once the grace window ends.
- The 2026 portfolio security audit rated Narada 0 critical, 0 high, 0 medium and 2 low findings; the low findings were not itemised in that report, so they are not listed here.
