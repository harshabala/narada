# FLOW-05: Dispatch Task & Progress Stream

## 1. Goal
Provide a transparent, responsive dispatch interface where the human developer can trigger an autonomous agent cycle, inspect pre-dispatch configuration, follow live streaming terminal activity with an elapsed timer, stop a running process at any time, and receive actionable outcome summaries with copyable fix commands.

## 2. Preconditions
- Project selected in the Hub window.
- An executor chosen (Claude Code, Codex, Grok, or Antigravity).
- Permission policy selected (Ask, Allow Edits, or Deny All).

## 3. Numbered Steps
1. In the Hub Detail view, the developer inspects the **Dispatch** section:
   - **Pre-dispatch state:** shows selected executor, policy, and open task preview.
   - If project is idle with no tasks and no goal check, it displays: *"Nothing to do: no open task and no goal check"* with buttons "Add Task" and "Set Goal Check".
   - If selected executor is unauthenticated (e.g. Claude Code not logged in), Dispatch button is disabled with an amber pill *"needs login"* and copyable command `claude /login`.
2. Developer clicks **Dispatch** (or presses primary action shortcut).
3. The UI immediately transitions to the **Live Progress** state:
   - Live waveform icon pulsates.
   - An elapsed timer increments second-by-second (`Running 14s`).
   - A live activity line streams the latest output chunk from stdout/stderr.
   - A red **Stop** button is active to terminate the process group instantly on click.
4. **Execution Outcomes**:
   - **Idle:** Explains why nothing ran and provides shortcuts to add tasks or configure goal checks.
   - **Done:** Green status chip, summary of changes, duration, and link to Timeline.
   - **Failed / Needs Login:** Amber/Red status card explaining exact root cause and providing a copyable terminal command.
   - **Needs Approval:** Direct link to the Approvals tab to review pending permission request.
5. The dispatch record is automatically appended to the project's **Last 10 Dispatches** collapsible history list with duration and outcome badge.

## 4. UI States
- **Idle State:** Pre-dispatch summary with readiness check (`flow-dispatch-idle`).
- **Running State:** Streaming progress bar with elapsed timer and Stop button (`flow-dispatch-running`).
- **Outcome Card (Error/Login):** Card with root cause and copyable terminal fix action (`flow-dispatch-failed`).
- **History Drawer:** Collapsible list of the last 10 dispatches with status badge and expandable detail.

## 5. Live Verification Status: ⚠️ Degraded / Partial (Gating & Stream Verified / Live Agent Login Pending)
- **CLI Commands Verified:**
  ```bash
  narada supervise Beta-2 --executor fake --once
  # Returns structured JSON and logs progress cleanly
  ```
- **Automated Tests:**
  - `lib/executors/executors.test.ts` (Login failure detection, process termination, output sanitization; 326/326 passing)
  - `menubar/Tests/NaradaTests/NaradaLogicTests.swift` (`testDispatchExecutorMapping`, `testHubConnectionStatusTransitions`)
- **Live Real-Host Note:** The pre-dispatch readiness gate and live SSE stream progress are fully verified in tests and UI code. On this machine, Claude Code is detected but unauthenticated (`claude /login`), correctly disabling dispatch and displaying the copyable fix command. Live multi-turn execution with an external production LLM model is pending user login (Backlog B-04).
- **Screenshots:**
  - `docs/screenshots/flow-dispatch-idle-light@2x.png`
  - `docs/screenshots/flow-dispatch-running-light@2x.png`
  - `docs/screenshots/flow-dispatch-failed-light@2x.png`
  - `docs/screenshots/full/01-hub-activity-populated-dark.png`
  - `docs/screenshots/full/20-settings-agents-dark.png`

## 6. Fixing PRs
- PR #19 (`45343e9`): Fixed "claude reported success: Not logged in" mislabel bug and added executor auth guards.
- PR #22 (`f7ebe7d`): Full Hub dispatch UI overhaul: streaming activity line, timer, stop button, outcome cards, and history.
