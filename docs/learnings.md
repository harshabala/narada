# Session learnings

Checked on this machine on 2026-11-18. Nothing here is copied from vendor documentation.

## What is recorded

The session-end hook (`narada hook session-end`, already installed for Claude Code as a `Stop` hook) reads commits made since the session started. A learning is recorded only when a commit body has a line `Decision: ...`. The text is that line, tied to the files in that commit, with the SHA-256 of each file at that moment. The brief's Decisions section includes it until any of those files changes; then the row is dropped. Running the hook again does not duplicate it.

A commit subject is not a decision. Assistant prose in a transcript is not a decision. No other learning type is recorded yet.

## Transcripts have no decision field

Read-only check of one Claude Code session file (`~/.claude/projects/*/*.jsonl`): line types include `assistant`, `user`, `system`, `attachment`. Assistant content blocks carry `type`, and tool uses carry `name` and `input`. There is no decision, summary, or learning field. Token figures from the same files are documented in `docs/token-sources.md`. Parsing message text would be inventing a format, so it is not done. Codex and Grok were not re-checked for a decision field in this pass; their token shapes are in `docs/token-sources.md` and also have no documented decision field.

## Not done

Dead ends, module maps, and gotchas are not captured. A session that never writes `Decision:` in a commit leaves the brief's decisions unchanged. That is intentional.
