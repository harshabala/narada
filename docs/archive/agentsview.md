# AgentsView

Checked 2026-11-24. `agentsview version` printed `agentsview v0.48.0`.
`agentsview daemon status` printed `agentsview running at http://127.0.0.1:8080`.
`agentsview session list --json` starts the local server if needed, prints
progress, then one JSON object `{"sessions":[...]}`. The first run synced
2740 sessions and was not repeated.

A session row uses `started_at`, `ended_at`, `web_url`, and
`total_output_tokens`. `first_message` and `display_name` contain user text
and are not stored. A missing token field becomes 0 because `AvSession`
requires a number; that 0 means not reported, not a measured zero.
