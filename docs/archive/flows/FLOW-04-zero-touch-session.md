# FLOW-04: Zero-Touch Agent Session

## 1. Goal
Enable an AI coding agent (such as Claude Code) to work in an adopted repository without requiring the human developer to manually copy context from a dashboard or prompt an agent to write a handoff at the end of the session.

## 2. Preconditions
- Local git repository adopted with `narada adopt <dir>`.
- Hooks registered in `.claude/settings.local.json` (`SessionStart` and `Stop` hooks).

## 3. Numbered Steps
1. Developer opens terminal and launches agent in the repository:
   ```bash
   cd ~/src/my-project && claude
   ```
2. **Session Start (`narada hook session-start`)**:
   - Claude Code fires the `SessionStart` hook.
   - Narada automatically resolves the project name and calls `buildPacket()`.
   - Injects project metadata, active tasks, open issues, and the latest handoff summary into the session context (capped strictly to ≤80 lines to preserve context window).
   - Writes `.git/narada-session-start` recording `{ startedAt, headSha, agent, project }`.
   - The agent begins working immediately, fully aware of context without human pasting!
3. **During Session**:
   - Agent performs edits, runs tests, and creates git commits.
   - `post-commit` hook posts quiet progress events to Narada store without terminal noise.
4. **Session End (`narada hook session-end`)**:
   - When the agent session terminates, the `Stop` hook runs.
   - If the agent already called `narada_create_handoff` explicitly, that handoff is preserved.
   - If no explicit handoff was written, Narada inspects git diff stat, commit messages, and touched tasks since `.git/narada-session-start` and automatically generates a structured **draft handoff** (`draft: true`).
5. Every session ends with a valid handoff ready for the next agent session or human review!

## 4. UI States
- **Hub Project View:**
  - Before session: shows last handoff with timestamp and target agent.
  - During session: events stream into the Timeline tab in real time.
  - After session: new handoff card appears with badge "Draft" or "Completed", ready for one-click review.

## 5. Live Verification Status: ⚠️ Partial (Automated Pass / Real Login Pending)
- **Status Clarification (2026-10-03):** Previously marked verified on the basis of running `narada hook session-start` manually by hand. However, a live Claude Code session has not yet fired the hook in real use because Claude Code is not logged in on this machine.
- **Dual Scope Support (H2):** Hooks support two scopes:
  1. `this repo only` (`--scope repo`, writes `.claude/settings.local.json`).
  2. `all repos` (`--scope global`, user-global `~/.claude/settings.json`).
  In global scope, hooks resolve the project from the working directory and **exit 0 silently when the repo is not adopted**, ensuring zero noise in unrelated sessions.
- **Automated Tests (Passing):**
  ```bash
  bun test lib/hooks.test.ts
  bun test lib/zerotouch.e2e.test.ts
  ```
- **Real Verification Requirement:** The user must log in to Claude Code (`claude login`), start a real Claude Code session in an adopted repo, and observe the injected context in that session's transcript.
- **Screenshots:**
  - `docs/screenshots/flow-dispatch-idle-light@2x.png`
  - `docs/screenshots/03-all-clear-light@2x.png`
  - `docs/screenshots/full/01-hub-activity-populated-dark.png`
  - `docs/screenshots/full/01-hub-activity-populated-light.png`

## 6. Fixing PRs
- PR #15 (`0c7d54b`): Session start/end hook implementation (`lib/hooks.ts`).
- PR #17 (`9c8dd9d`): Safe post-commit hook silencing stderr noise.
