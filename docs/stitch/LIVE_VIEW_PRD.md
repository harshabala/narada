# Narada Live view: PRD (Synced from Owner 2026-12-26)

Draft 1, 2026-12-03. Saved verbatim from owner's Google Doc for Google Stitch design execution.

## Core Thesis
**Live view shows, at a glance from the menu bar, what each of your coding agents is doing right now, what it plans to do next, and whether it is waiting on you.**

## Game HUD Design Principles
1. **Glance, then drill.** Menu bar icon answers "is anything waiting on me?". Popover answers "what is each agent doing?". Hub answers "how did it get here?".
2. **State, not log.** Show the current step and the plan. Do not show a scrolling transcript.
3. **Fog of war.** Show which parts of the project the agent has seen (`not seen`, `read/seen`, `edited`).
4. **Honest display.** Never invent a plan, confidence score, or reason. If missing, say `"plan not reported"`, `"thinking not reported"`, or `"waiting not reported"`.
5. **Quiet by default.** Color and motion ONLY for things needing the owner: warning/sunset for `"waiting on you"`, danger for `"failed"`. Everything else is muted.

## Real Signals per Agent (Hooks-first; OTel for Phase 2 numbers)
- **Claude Code** (terminal): Hooks (`SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `Notification`, `Stop`), native OTel (`CLAUDE_CODE_ENABLE_TELEMETRY=1`), `TodoWrite` plan tree, transcript summarised thinking.
- **Grok CLI** (terminal): Same Claude-style hooks in `$GROK_HOME/hooks/narada.json` + `PostToolUseFailure` + `PermissionDenied`, OTel (`GROK_EXTERNAL_OTEL=1`, `grok_code.*`). **Hooks run ONLY in trusted folders** (`/hooks-trust` or `--trust`) — `doctor` warns when untrusted!
- **Antigravity** (Google partner plan): Lifecycle hooks (`PreToolUse`, `PostToolUse`, `PreInvocation`, `PostInvocation`, `Stop` in `~/.gemini/config/hooks.json`). **Model switches per step** (`Gemini 4 Hydrogen` ↔ `Gemini 4 Carbon` under Orchestrator) — display `model` **per step, not per session**!
- **Codex** (lowest priority): Planned OTLP receiver `127.0.0.1:4318`, numbers only.
- **Optional Phase 3 (`web:claude`, `web:chatgpt`)**: Chrome extension via native messaging; broken parser shows `"this site changed; update needed"`.

## Normalized `LiveEvent` Shape
`agent`, `session_id`, `model` (per event!), `project`, `ts`, `kind` (`session_start | prompt | plan | step_start | step_end | waiting | thinking | idle | session_end | error`), `tool`, `target` (max 120 chars), `status` (`ok | failed | null`), `duration_ms`, `plan` (`{ items: [{ text, state: pending | in_progress | done }] } | null`), `text` (MEMORY ONLY — never stored!).

## Non-Negotiable Privacy & Safety Rules
- **R7: Show everything live, store ZERO text.** Prompt, thinking summary, and reply live **in daemon memory only** (last 500 events/session, dropped 30 min after last event). Never written to SQLite, Markdown projections, logs, or backups.
- **1-click `"Hide text"` switch** in both the Menu Bar Popover and the Hub Live tab for screen sharing.
- **Zero-token hook rule:** Prints nothing to stdout, always exits 0, never blocks tool calls, drops silently within 200ms if bridge is down, < 50ms median overhead.
- **No fabricated metrics:** No confidence meter, no invented plans. Transcript replay belongs in AgentsView (`http://127.0.0.1:8080`, linked, not rebuilt).
- **Phase 1 Live View is read-only steering:** Click opens the right terminal. Approvals stay in the existing approval flow.
