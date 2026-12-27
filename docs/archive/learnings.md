# Session learnings

Checked on this machine on 2026-11-18. Nothing here is copied from vendor documentation.

## What is recorded

The session-end hook (`narada hook session-end`, already installed for Claude Code as a `Stop` hook) reads commits made since the session started. A learning is recorded when a commit body has a line `Decision: ...`, `Dead end: ...`, or `Gotcha: ...`. The text is that line, tied to the files in that commit, with the SHA-256 of each file at that moment. The same commit also records the directories it wrote (`Wrote lib/, docs/.`), tied to those files. The brief shows a decision under Decisions, a dead end and a gotcha under Dead ends, and the directory line under Layout map, until any tied file changes. Running the hook again does not duplicate a row.

A commit subject is not a learning. Assistant prose in a transcript is not a learning.

## Transcripts have no decision field

Read-only check of one Claude Code session file (`~/.claude/projects/*/*.jsonl`): line types include `assistant`, `user`, `system`, `attachment`. Assistant content blocks carry `type`, and tool uses carry `name` and `input`. There is no decision, summary, or learning field. Token figures from the same files are documented in `docs/token-sources.md`. Parsing message text would be inventing a format, so it is not done. Codex and Grok were not re-checked for a decision field in this pass; their token shapes are in `docs/token-sources.md` and also have no documented decision field.

## Not done

A session that never writes a labeled line still records only the directories its commits wrote. That line names directories, not what the modules do. Transcript prose is still not parsed.
