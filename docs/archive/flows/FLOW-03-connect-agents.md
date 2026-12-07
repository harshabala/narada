# FLOW-03: Connect Agents

## 1. Goal
Connect installed AI coding agents (Claude Code, Codex, Grok, Antigravity) to Narada's MCP server, showing truthful non-interactive authentication status, unified diffs before modifying vendor configuration files, atomic backups (`.narada.bak.<ts>`), and instant reversible undo capability.

## 2. Preconditions
- One or more vendor CLIs installed on the machine (`claude`, `codex`, `grok`, `agy`).
- Narada CLI binary installed at `~/.local/bin/narada` or in `PATH`.

## 3. Numbered Steps
1. User navigates to the **Agents** tab in the Hub window (or runs `narada connect`).
2. The agent status matrix displays per-agent status:
   - **Installed**: yes / no
   - **Authenticated**: yes / no / unknown (measured via real non-interactive commands: `claude auth status`, `codex login status`; never assumed)
   - **MCP Registered**: yes / no
   - **Last MCP Call**: timestamp or "Never"
3. In dry-run mode (`narada connect` or Hub preview), planned changes are previewed with full file path, unified diff, and proposed backup path.
4. User clicks "Connect Agents" (or runs `narada connect --yes`):
   - Backups are created: `<file>.narada.bak.<timestamp>` with mode `0o600`.
   - Tool settings are updated (e.g. `~/.claude.json`, `~/.codex/config.toml`, `~/.grok/config.toml`).
   - If an agent is not authenticated, the card highlights the exact login command (e.g. `claude /login`) with a copy button.
5. If the user ever wants to revert, clicking "Undo Setup" (or running `narada connect --undo`) restores byte-identical original configurations.

## 4. UI States
- **Status Matrix State:** Cards showing each agent with status chips and copyable fix commands when unauthenticated.
- **Preview State:** Modal/sheet with diff viewer for review.
- **Success State:** Chip updates to "MCP Active" and displays last seen activity from `audit.jsonl`.
- **Degraded State:** When an agent CLI exists but is unauthenticated, status shows amber "Not Logged In" with explicit terminal command hint.

## 5. Live Verification Status: ✅ Verified
- **CLI Commands Verified:**
  ```bash
  narada connect --status --json
  # Reports: installed, authenticated (yes/no/unknown), registered, last_mcp_call
  ```
- **Automated Tests:** `lib/connect.test.ts` & `lib/setup.test.ts`
  ```
  ✓ Setup Checklist Engine (F3 / R3) > dry-run makes zero writes to disk [4.12ms]
  ✓ Setup Checklist Engine (F3 / R3) > apply is idempotent [2.44ms]
  ✓ Setup Checklist Engine (F3 / R3) > undo restores byte-identical files from latest backup [3.82ms]
  ✓ Setup Checklist Engine (F3 / R3) > per-step apply and failure isolation [3.46ms]
  ✓ narada connect > migrates legacy run.sh to narada mcp and backs up existing config files [1040.64ms]
  ```
- **Screenshots:**
  - `docs/screenshots/flow-agents-matrix-light@2x.png`
  - `docs/screenshots/flow-agents-matrix-dark@2x.png`
  - `docs/screenshots/13-executor-not-ready-light@2x.png`

## 6. Fixing PRs
- PR #19 (`45343e9`): Added real auth checks (`claude auth status`, `codex login status`) and login guards.
- PR #17 (`9c8dd9d`): Setup checklist engine with dry-run, apply, and undo.
- PR #22 (`f7ebe7d`): Agents tab UI in Hub with status table and copy actions.
