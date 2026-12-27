# FLOW-08: Review History & Timeline

## 1. Goal
Provide an audit-grade timeline of everything agents and humans have done in a project: chronological event log, active and historical task leases, open and resolved issues, and goal check runs, streaming live from the SSE bridge without polling.

## 2. Preconditions
- Project selected in the Hub window.
- Bridge connected and streaming events via `/api/events`.

## 3. Numbered Steps
1. Developer selects the **Timeline** tab in the project detail view (or uses shortcut `⌘5`).
2. The timeline displays chronological cards of recent events:
   - Event type badge: `task.claimed`, `task.completed`, `handoff`, `issue.opened`, `progress`, etc.
   - Actor chip: `Claude Code`, `Codex`, `Human Developer`, etc.
   - Relative timestamp with tooltips showing exact ISO stamp.
   - Summary and sanitized payload preview.
3. As agents post events via MCP or HTTP, new items arrive via the persistent SSE stream and animate smoothly into view without layout thrashing (batched by `EventAnimationBatcher` at ≤1 animation per 250ms).
4. Developer switches to the **Tasks** or **Issues** tab to inspect open leases and resolved items.
5. If the project has no events yet, the view displays the informative `projectNoEvents` empty state with a "Log a test event" action button.

## 4. UI States
- **Timeline Loaded:** Vertical list of styled event cards with syntax-highlighted actor and action badges.
- **Empty State (Events):** `projectNoEvents` ("No events recorded for this project yet") (`04-project-no-events`).
- **Empty State (Tasks):** `noTasks(hasGoal: Bool)` explaining that supervisor will create the first task (`05-no-tasks`).
- **Empty State (Issues):** `noIssues` with green shield icon (`06-no-issues`).

## 5. Live Verification Status: ✅ Verified
- **Automated Tests:**
  - `lib/sse.test.ts` (Event delivery < 1s over persistent SSE connection)
  - `lib/load.test.ts` (Concurrent event handling and store append)
- **Screenshots:**
  - `docs/screenshots/04-project-no-events-light@2x.png`
  - `docs/screenshots/04-project-no-events-dark@2x.png`
  - `docs/screenshots/05-no-tasks-light@2x.png`
  - `docs/screenshots/06-no-issues-light@2x.png`

## 6. Fixing PRs
- PR #19 (`45343e9`): Persistent SSE keepalive, heartbeat, and idle timeout fix.
- PR #21 (`ea3ef17`): Hub detail tabs (Timeline, Tasks, Issues, Approvals, Agents).
