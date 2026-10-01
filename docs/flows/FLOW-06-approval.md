# FLOW-06: Human-in-the-Loop Approvals

## 1. Goal
Provide secure human-in-the-loop supervision where an autonomous agent encountering a sensitive action (shell command, external network call, or sensitive file write) pauses execution and requests permission. The human reviews the request and approves or denies it with a single click in the Hub or CLI, while ensuring the agent cannot approve its own requests.

## 2. Preconditions
- Agent runs with permission policy `"ask"`.
- Human token exists at `~/.narada/human.token` (permissions `0o600`), separate from agent bearer token `~/.narada/token`.

## 3. Numbered Steps
1. During an autonomous cycle, the executor initiates a sensitive operation:
   - ACP sends `session/request_permission` or executor calls `narada_request_approval`.
2. Narada store records pending approval row in `approvals` table (`status: 'pending'`, TTL 600s) and appends `approval.requested` event.
3. The executor pauses and enters `waitForApproval(store, approvalId)`.
4. In the Hub window:
   - The project card and sidebar show the amber attention badge.
   - The **Approvals** tab displays the pending request card showing:
     - Requesting Agent name
     - Action Summary (e.g. `git push origin feat/clean-api`)
     - Approval ID and countdown timer
     - Action buttons: **Approve**, **Deny**, and **Allow for Project** (blanket approval).
5. Human developer clicks **Approve** (or runs `narada approve <id>`):
   - The request is signed with the local `human.token`.
   - `POST /api/approvals/resolve` receives the request.
   - **Security Check:** If an agent attempts to call this endpoint using `~/.narada/token`, the server responds with **HTTP 403 Forbidden**!
   - The approval status transitions to `'approved'`.
6. The waiting executor is released and resumes the autonomous run seamlessly!

## 4. UI States
- **Pending List State:** Card showing approval action summary, requester, and Approve / Deny actions (`flow-approval-card`).
- **All Clear State:** When no approvals are pending, Approvals tab displays `noIssues` or all-clear checkmark.
- **Card State:** The project card displays primary button "Approve / Deny" taking the human straight to the decision.

## 5. Live Verification Status: ⚠️ Degraded / Partial (Hub & CLI Verified / Banner Action Pending)
- **Automated Tests:** `lib/approvals.test.ts` & `lib/zerotouch.e2e.test.ts`
  ```
  ✓ approvals: schema & store operations > request -> list pending -> resolve approve/deny -> expiry [11.39ms]
  ✓ approvals: security invariant > agent bearer token gets 403 Forbidden on resolve endpoint; human token gets 200 [28.21ms]
  ✓ approvals: executor in-flow waiting > ClaudeExecutor with store/ask waits for approval and succeeds [763.82ms]
  ```
- **Live Real-Host Note:** Hub UI Approvals tab and CLI `narada approve` / `narada approvals` work and enforce the security invariant (403 for agents, 200 with human token). Native macOS UserNotification banner buttons (`UNNotificationAction` for inline Approve/Deny from Notification Center) remain on the product backlog (B-03).
- **Screenshots:**
  - `docs/screenshots/flow-approval-card-light@2x.png`
  - `docs/screenshots/flow-approval-card-dark@2x.png`
  - `docs/screenshots/full/07-hub-approvals-tab-populated-dark.png`
  - `docs/screenshots/full/07-hub-approvals-tab-populated-light.png`

## 6. Fixing PRs
- PR #15 (`0c7d54b`): `approvals` table schema migration v3, `guardHumanRequest` 403 enforcement, and CLI `narada approve`.
- PR #21 (`ea3ef17`): Approvals tab in Hub split view with Approve/Deny buttons.
- PR #22 (`f7ebe7d`): Integrated pending approvals into project card action state machine.
