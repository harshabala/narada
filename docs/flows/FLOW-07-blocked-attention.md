# FLOW-07: Blocked State & Attention Dot

## 1. Goal
Provide immediate, ambient visual signaling when a project requires human intervention, bubbling up blocked issues, expired task leases, pending approvals, or failing goal checks via attention dots, badge counters, and native notifications.

## 2. Preconditions
- A project is tracked in the Hub.
- An attention condition occurs (e.g. test failure, approval requested, or agent crash).

## 3. Numbered Steps
1. An event occurs in the local bus:
   - Agent reports an issue with `issue.opened` (`severity: blocked` or `needs_review`).
   - Or a task lease expires (`lease_expired`).
   - Or a goal check command fails (`goal_failed`).
   - Or an approval request is created (`approval_pending`).
2. `AttentionEngine` calculates the project's attention status:
   - Computes reason: `approval_pending`, `issue_blocked`, `lease_expired`, or `goal_failed`.
   - Maps reason to human-readable title and urgency level.
3. In the Menubar popover and Hub window:
   - Sidebar project row highlights an attention dot (amber or cinnabar).
   - Menubar icon shows attention indicator badge if configured.
   - Attention banner appears in the project header: *"Needs attention: Test failure in lib/auth.ts"*.
4. Developer clicks the attention banner or primary action:
   - The UI navigates directly to the relevant issue, approval, or task card.
   - Once resolved (e.g. issue marked resolved, approval granted, or tests pass), the attention dot clears smoothly using `Motion.animation(.state)`.

## 4. UI States
- **Normal State:** No attention dot; status badge displays "Idle", "Active", or "All clear".
- **Attention Active:** Amber/Red dot alongside project name in sidebar; detail header displays attention banner with reason and quick-fix button.
- **Empty State (Issues):** When issues are resolved, Issues tab displays `noIssues` state.

## 5. Live Verification Status: ✅ Verified
- **Automated Tests:**
  - `menubar/Tests/NaradaTests/NaradaLogicTests.swift` (`testAttentionEngineExtendedReasons`, `testCardActionStateMachine`)
- **Screenshots:**
  - `docs/screenshots/06-no-issues-light@2x.png`
  - `docs/screenshots/06-no-issues-dark@2x.png`
  - `docs/screenshots/03-all-clear-light@2x.png`

## 6. Fixing PRs
- PR #15 (`0c7d54b`): Added AttentionEngine and extended reason titles (`approval_pending`, `lease_expired`, `goal_failed`, `executor_failed`).
- PR #21 (`ea3ef17`): Attention dots and sorting in NavigationSplitView sidebar.
