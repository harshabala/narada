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

## 5. Live Verification Status: ⚠️ Degraded / Partial (Automated Pass / Host Pending)
- **Automated Test:** `bun test lib/hooks.test.ts` & `bun test lib/zerotouch.e2e.test.ts`
  ```
  ✓ hooks (Z-2, Z-3, Q-10) > session-start reuses buildPacket, includes latest handoff, caps at 80 lines [102.85ms]
  ✓ hooks (Z-2, Z-3, Q-10) > session-end generates deterministic draft handoff from commits, diff, events [341.95ms]
  ✓ §3.1 Zero-Touch & §3.2 Clean-Home E2E > complete zero-touch loop from a clean HOME [3458.27ms]
  ```
- **Live Real-Host Note:** Automated unit and end-to-end tests thoroughly verify context packet injection and draft handoff generation. On this physical machine, `narada connect --status` indicates `[ ] Session-start context hook: pending registration` and `[ ] Session-end handoff hook: pending registration` to safeguard user configuration until explicitly enabled (`narada connect --step hooks --yes`).
- **Screenshots:**
  - `docs/screenshots/flow-dispatch-idle-light@2x.png`
  - `docs/screenshots/03-all-clear-light@2x.png`
  - `docs/screenshots/full/01-hub-timeline-populated-dark.png`
  - `docs/screenshots/full/01-hub-timeline-populated-light.png`

## 6. Fixing PRs
- PR #15 (`0c7d54b`): Session start/end hook implementation (`lib/hooks.ts`).
- PR #17 (`9c8dd9d`): Safe post-commit hook silencing stderr noise.
