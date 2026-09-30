# Narada

Local agent bus for coding agents: leases, events, and handoffs backed by a local SQLite store and optional markdown export projections.

<!-- narada:adopt:start -->
## Project tracking (Narada)
Narada is a local agent bus for coding agents (leases, events, handoffs). This repo is tracked in Narada as project "Narada". A git hook auto-logs every commit — you don't need to call `narada progress` yourself for routine commits. You DO need to run `narada handoff --to <next-agent> --summary ... --next-steps ...` before ending any session where you're leaving work for someone else to pick up — the git hook only captures commits, not handoff context, blockers, or what to do next. Check `narada context Narada` at the start of a session before starting work. After a visible UI change, call `narada snapshot Narada --image <path> --caption "..."` so the project dashboard stays current.
<!-- narada:adopt:end -->
