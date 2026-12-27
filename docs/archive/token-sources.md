# Where each agent's token figures come from

Checked on this machine on 2026-11-16 by reading the files read-only. Nothing here is copied from vendor documentation. Code: `lib/tokens.ts`; command: `narada tokens`; endpoint: `GET /api/tokens` (bearer token, loopback). Only numbers, timestamps, tool names and project names are read out; message text is never stored or returned.

## Definitions

- **fresh** = tokens not served from a prompt cache (new input, cache writes, output). **cached** = served from cache. **total** = fresh + cached.
- **First edit** = the first call to a file-editing tool. Edits made through a shell command (`sed -i`, `cat > file`) cannot be recognised and are missed. Claude Code edits to files under `.claude/` (memory, plans) are ignored.
- **Tokens before first edit** = usage up to and including the model call that made the first edit (for Claude Code also the sub-agents that finished before it).
- **Cold start** = not a resumed session and not a sub-agent. Only cold starts enter the baseline. The baseline is the median over cold sessions that made an edit.
- **Project** = if the session's working directory still exists inside a git repository, the main repository's folder name (read-only `git rev-parse --git-common-dir`, so worktrees fold into their repo). Otherwise the last folder name, lower-cased, with `.claude/worktrees/...` and `.worktrees/...` suffixes removed, and the row is marked `(unresolved)`. Deleted, moved or renamed folders therefore still show as separate projects, unless the owner adds an alias: a `[project_aliases]` table in `~/.narada/config.toml` (`"old-folder-name" = "project"`, empty by default, never guessed). Aliased rows show `(alias)`; aliases never override a live git repository.

## Claude Code: usable, per model call

`~/.claude/projects/<encoded-cwd>/<sessionId>.jsonl`, one JSON object per line. `type:"assistant"` lines carry `message.id`, `message.model`, `message.usage` (`input_tokens`, `cache_creation_input_tokens`, `cache_read_input_tokens`, `output_tokens`) and `message.content[]` with `tool_use` blocks (`name`, `input.file_path`). One API response is written as several lines repeating the same usage, so lines are de-duplicated by `message.id`. `<synthetic>` messages are skipped. `cwd` is on every line. Sub-agents write `<sessionId>/subagents/agent-*.jsonl` in the same shape (timestamped, so they can be placed before or after the first edit). A resumed session's file repeats lines whose `sessionId` is the older session; those are not counted and the file is marked not cold.
Edit tools: `Edit`, `Write`, `MultiEdit`, `NotebookEdit`.

## Codex: usable, per model call

`~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`. First line `session_meta` (`id`, `cwd`, `timestamp`, `parent_thread_id`). `event_msg` lines with `payload.type:"token_count"` carry cumulative `info.total_token_usage` (`input_tokens` including `cached_input_tokens`, `output_tokens`; `total_tokens` equals input plus output on all 58,258 counts checked). Edits are `response_item` / `custom_tool_call` named `apply_patch`; the first `token_count` after it is taken as "before first edit". Threads with a `parent_thread_id` (720 of 818 files, spawned sub-agents and guardian threads) are not cold starts. Codex sub-agent usage is not added to its parent.

## Grok: usable, per turn only

`~/.grok/sessions/<url-encoded-cwd>/<sessionId>/`. `summary.json` has `info.cwd`, `created_at`, `session_kind` (`subagent`, `subagent_resume`, `headless` or absent). `updates.jsonl` has a `turn_completed` update per prompt with `usage` (`totalTokens`, `inputTokens`, `cachedReadTokens`, `cacheCreationTokens`, `outputTokens`, `modelCalls`); `inputTokens` includes the cached part. `events.jsonl` has `turn_started` and `tool_started` (`tool_name`, ISO `ts`). Edit tools: `search_replace`, `write`. Usage is only recorded at the end of a turn, so "before first edit" is the sum of all turns up to and including the turn containing the first edit. That is an upper bound; it is marked `turn` in output. If the number of turns in `events.jsonl` and `updates.jsonl` differs, no before-edit figure is produced. `_meta.totalTokens` on updates looks like current context size, not spend, and is not used. `session_kind` starting with `subagent` is not a cold start. 6 of 415 session folders were incomplete and are skipped.

## Gemini / Antigravity: per-call figures in the brain transcript

The plan checked 144 of 147 conversations on 2026-11-24 and found per-call figures. This session did not recount those files.

`~/.gemini/antigravity/brain/<id>/.system_generated/logs/transcript_full.jsonl` has `PLANNER_RESPONSE` lines with `input_tokens`, `cache_read_tokens`, and `output_tokens`. Narada sums those. The first edit is the first such line whose `tool_calls[].name` is `edit_file`, `write_file`, or `replace_file_content`. Granularity is `call`. The workspace map is `conversation_summaries.db`, opened `?immutable=1`. A missing file or table yields no workspace, and the project name is the folder name, unresolved. Message text is not stored.

- `~/.gemini/antigravity-cli/brain/<id>/transcript.jsonl` and `~/.gemini/antigravity/brain/...`: steps with `created_at`, `source`, `status`, `step_index`, `tool_calls`, `thinking`, `content`. No token or usage key anywhere.
- `~/.gemini/antigravity-cli/conversations/<id>.db` (SQLite): tables `steps`, `gen_metadata`, `executor_metadata`, ... holding protobuf blobs. 58 of 2,773 `gen_metadata` rows contain the ASCII text "token", but the protobuf schema is not published and was not decoded. Not used: decoding it would mean inventing a format.
- `~/.gemini/antigravity-ide/conversations/*.pb`: binary protobuf, not read.
- `~/.gemini/tmp/*/chats/session-*.jsonl` (Gemini CLI): only session headers on this machine, no messages or usage.
- `cli.log`: no usage figures.

Result: Antigravity/Gemini is not in the baseline. Open question for the owner: whether to investigate the `gen_metadata` protobuf (needs a reliable schema source).

## Known limits

- Counts are what the agent logged, not a bill; cached tokens are cheaper than fresh ones, so compare `fresh` as well as `total`.
- A cold session's first edit may come after a long conversation; medians reduce but do not remove that noise.
- Claude Code sessions run through other tools (for example claude-mem observers) appear as projects with zero edits.
- Computed on demand from the transcripts (cached for 60 s in the daemon); nothing is copied into the Narada database.
