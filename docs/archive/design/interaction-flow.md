# Narada: Interaction Structure & Flow Specification

**Version:** 1.0.0  
**Discipline:** `/layers-interaction-flow` (Layers of Product Design — Layer 6)  
**Brand & Design Tokens:** Parchment Cinnabar (`brand.md`, `DESIGN.md`)  
**Status:** Authoritative Design Residue  
**Storage Terminology:** Markdown Vault / Vault Shard / Local Store (100% compliant with storage terminology guard)

---

## 1. System Overview & The Interaction Layer

The interaction flow layer establishes how operators interact with Narada across desktop and browser surfaces without prematurely locking into visual pixel details. It sits above the domain model (projects, tasks, claims, leases, events, approvals) and directly informs the native macOS Swift/SwiftUI interface and loopback Web Console.

### 1.1 Ubiquitous Interaction Language
- **Project**: The isolated workspace tracked by Narada. Holds markdown vault shards, SQLite events, and active agent claims.
- **Task**: An atomic unit of work with a lifecycle: `todo` → `claimed` → `done`.
- **Claim & Lease**: An exclusive, time-bound lock held by an agent with a periodic heartbeat countdown (`claimUntil`).
- **Approval**: A human-in-the-loop permission request triggered by an agent before performing sensitive operations (file writes, bash commands, external network calls).
- **Event**: An append-only historical log entry stored in `~/.narada/narada.db` and streamed via SSE.
- **Markdown Shard**: A projected markdown document (`00-PRD.md`, `01-Dashboard.md`, `02-Handoff.md`, `04-Issues.md`) in the local vault export directory.
- **Supervisor Cycle**: An autonomous loop driving an agent executor (`claude`, `codex`, `grok`, `agy`) toward the project's verification goal.

### 1.2 The Five Interaction Surfaces
1. **macOS System Notifications**: Native `UNUserNotificationCenter` banners with instant "Approve" / "Deny" actions.
2. **Menubar Popover (420×600)**: Quick glance status, live streaming activity pulse, 1-click approvals, and direct handoff dispatch triggers.
3. **Hub Window (840×540 min)**: Deep supervision cockpit structured around 3 unified views: **Activity** (⌘1: Timeline, Claims, Goal), **Attention** (⌘2: Approvals, Issues, Blockers), and **System** (⌘3: Agents, Audit, Settings).
4. **Web Console (127.0.0.1:4040)**: Zero-dependency, loopback-safe, offline-ready operator dashboard.
5. **CLI / MCP Bus**: Machine-to-machine and terminal operator endpoints (`narada claim`, `narada approve`, `narada deny`, `narada watch`, and `narada handoff <name> [targetAgent] [--dispatch]`).

---

## 2. CUJ 1: Human-in-the-Loop Approval & Permission Granting

### 2.1 Job Story
> **When** an autonomous coding agent executing in the background requests elevated permissions for a potentially destructive or external action,  
> **I want to** be notified immediately with crisp context and make a decisive 1-click Approve or Deny decision,  
> **So that** the agent can proceed without delay while my codebase and environment remain safe and strictly supervised.

### 2.2 Breadboard Map: Approval Flow

```
[Agent Emits Approval Request via MCP / REST]
      │
      ├──> macOS Notification Banner
      │       - "Approve" button → [Approval Processing State]
      │       - "Deny" button → [Approval Processing State]
      │       - Click banner body → Hub Window: Attention Tab (Approvals)
      │
      ├──> Menubar Popover: Project Card (Attention State)
      │       - "Approve" button → [Optimistic Card Resolution]
      │       - "Deny" button → [Optimistic Card Resolution]
      │       - "Open" button → Hub Window: Attention Tab (Approvals)
      │
      ├──> Hub Window: Attention Tab (Approvals Section - ⌘2)
      │       - "Approve" button → [Optimistic Item Removal]
      │       - "Deny" button → [Optimistic Item Removal]
      │       - Click Agent chip → Hub Window: System Tab (Agents - ⌘3)
      │
      ├──> Terminal CLI: `narada approve` / `narada deny` / `narada watch`
      │       - `narada approve <project> [id] [--all]` → Immediate Human Approval Grant
      │       - `narada deny <project> [id] [--all]` → Immediate Human Rejection
      │
      └──> Web Console: Approvals Panel (.has-pending)
              - "Approve" button → [Web Toast & Panel Clear]
              - "Deny" button → [Web Toast & Panel Clear]
```

#### Detailed Breadboard Notation

```
macOS Notification Banner
- click "Approve" action → Approval Processing Toast
- click "Deny" action → Approval Processing Toast
- click banner body → Hub Window: Attention Tab (Approvals)
[ Title: "Narada Approval Required · {project}" ]
[ Body: "{agent}: {summary} (expires {mm:ss})" ]
[ Actions: Approve (.authenticationRequired) | Deny (.destructive) ]

Menubar Popover: Project Card (Pending Approval State)
- click "Approve" → Optimistic Card Resolution
- click "Deny" → Optimistic Card Resolution
- click "Open" → Hub Window: Attention Tab (Approvals)
- click project headline → Hub Window: Attention Tab (Approvals)
- click "..." more menu → Project Action Overflow Sheet
[ Cinnabar left rail (3px) ]
[ Project Name, Status Badge: "Needs Review", Attention Badge "1" ]
[ Active focus description: "{agent} requesting write to src/auth.ts" ]
[ Primary action buttons: Approve (Cinnabar) | Deny (Secondary) | Open ]

Hub Window: Attention Tab (Approvals Section - ⌘2)
- click "Approve" → Optimistic Tab Item Removal
- click "Deny" → Optimistic Tab Item Removal
- click agent name → Hub Window: System Tab (Agents)
- click project in sidebar → Hub Window: Switch Project Focus
[ Tab header: "Attention ({count})" with Cinnabar badge ]
[ Approval row: Agent tag, Summary headline, Detailed payload diff ]
[ Monospaced countdown: "expires in {mm:ss}" with tabular nums ]
[ Actions: Approve (.primary) | Deny (.secondary) ]

Terminal CLI: Approval & Deny Commands
- `narada approve <project> [id] [--all]` → 200 OK + Decision recorded in SQLite
- `narada deny <project> [id] [--all] [--reason <text>]` → 200 OK + Rejection recorded
- `narada watch [project]` → Real-time live interactive monitoring terminal
[ Direct human auth check via ~/.narada/human.token ]
[ Machine agents strictly rejected with 403 Forbidden ]

Web Console: Approvals Panel (.has-pending)
- click ".btn-approve" → Web Console: Resolution Toast
- click ".btn-deny" → Web Console: Resolution Toast
[ Panel highlight: Cinnabar border & glowing pulse ring ]
[ Card: Project tag, Agent pill, Action summary, Expiration clock ]
[ Actions: Approve button | Deny button ]

Approval Processing Toast / Resolution Feedback
- auto-dismiss (2.5s) → Hub Window / Popover (Resting State)
- on network/bridge failure → Error Banner: "Failed to resolve approval"
[ Feedback checkmark / xmark, summary message, updated attention count ]
```

### 2.3 Walk the Flow as the User (Moment-by-Moment)
1. **The Interruption**: Operator is working in terminal or editor. A macOS system notification slides in from the top right: *"Narada Approval Required · core-api: Codex requesting file write to `lib/auth.ts`"*.
2. **The Contextual Glance**: Without switching apps, the operator clicks the notification banner (or runs `narada watch core-api`). The Hub window opens instantly with the **Attention Tab (⌘2)** focused on the pending request.
3. **The Verification**: The operator reviews the diff preview and verifies the lease countdown (`04:12 remaining`).
4. **The Action**: The operator clicks the primary **Approve** button (or runs `narada approve core-api` in terminal).
5. **The Transition**: The row fades out immediately with a 180ms ease-in-out transition. The Hub Attention badge decrements to 0. An ambient toast displays: *"Permission granted to Codex"*.
6. **The Agent Resumes**: In the background, Narada writes the decision to SQLite, unblocks the MCP response, and the supervisor continues the cycle.

### 2.4 Edges & Failure Paths for CUJ 1

| Edge / Failure Condition | Trigger / Cause | System Behavior & UX Resolution | Destination Place |
|---|---|---|---|
| **Invalid / Missing Token** | `~/.narada/human.token` is missing, unreadable, or expired. | REST call fails with `HTTP 401 Unauthorized`. UI intercepts error, does not dismiss approval card, and displays inline alert: *"Authentication required. Run `narada token rotate`"*. | Error Alert Bar on current surface |
| **Expired Approval Lease** | Human does not act within `claim_ttl_s`. Agent lease expires. | Bridge marks approval `expired`. When user clicks Approve, bridge returns `HTTP 409 Conflict`. UI removes card and displays: *"Approval expired. Agent cycle timed out."* | Hub Window: Attention Tab (Empty State) |
| **Concurrent Intervention** | Agent process crashes or is killed via CLI while human is reviewing. | Approval record is marked `cancelled`. Human click returns `HTTP 404/409`. Optimistic dismissal confirms cancellation: *"Request was aborted by agent."* | StateView: `.allClear` |
| **SSE Disconnection** | Loopback bridge daemon restarts or port 4040 drops. | Menubar app switches from SSE stream to 4s fallback HTTP polling (`attentionPollTimer`). Popover status pill changes from Live (green) to Reconnecting (amber). Approval can still be resolved via direct REST `POST` or CLI `narada approve`. | Reconnecting Header Pill |
| **Empty State** | No approvals require human review. | Hub Attention tab renders `StateView(state: .allClear)`: *"All clear · No pending approvals requiring human review"*. Badge disappears from menubar. | StateView: `.allClear` |
| **Pessimistic Rollback** | Network drops midway through resolving approval. | If the REST call fails, the optimistically removed card snaps back with an ambient shake animation and an error banner: *"Could not resolve approval: Connection lost."* | Hub Window: Attention Tab (Item Restored) |

### 2.5 Mermaid Orientation Diagram: CUJ 1

```mermaid
graph LR
    subgraph Trigger["1. Agent Event"]
        Agent["Autonomous Agent"] -->|MCP Tool Call| Bridge["Narada Bridge :4040"]
        Bridge -->|Store Approval| DB[("narada.db")]
    end

    subgraph Surfaces["2. Notification Surfaces"]
        Bridge -->|UNUserNotification| MacNotif["macOS Notification"]
        Bridge -->|SSE Event Stream| Popover["Menubar Popover Card"]
        Bridge -->|HTTP Poll / SSE| Hub["Hub Attention Tab (⌘2)"]
        Bridge -->|Terminal Watch / CLI| CLI["Terminal CLI (narada approve)"]
        Bridge -->|Web SSE| Web["Web Console Panel"]
    end

    subgraph Decision["3. Operator Action"]
        MacNotif -->|Click Approve/Deny| ResolveAPI["POST /api/approvals/:id/resolve"]
        Popover -->|Click Approve/Deny| ResolveAPI
        Hub -->|Click Approve/Deny| ResolveAPI
        CLI -->|narada approve/deny| ResolveAPI
        Web -->|Click Approve/Deny| ResolveAPI
    end

    subgraph Resolution["4. Execution Resume"]
        ResolveAPI -->|Update Decision| DB
        ResolveAPI -->|Unblock Tool| Agent
        ResolveAPI -->|Optimistic Clear| Complete["All Clear StateView"]
    end
```

---

## 3. CUJ 2: Real-time Supervisor & Executor Lifecycle

### 3.1 Job Story
> **When** I want an autonomous coding agent (Claude Code, Codex, Grok, or Antigravity) to tackle a feature or bugfix,  
> **I want to** trigger a supervisor cycle, monitor its live streaming pulse and countdown lease, verify automated goal completion, or cancel it mid-flight,  
> **So that** complex multi-turn programming progresses autonomously under rigorous operational guardrails.

### 3.2 Breadboard Map: Supervisor Lifecycle

```
Menubar Popover: Project Card (Idle State)
- click "Dispatch" → Menubar Popover: Project Card (Streaming Active)
- select "Handoff to..." → Instant Downstream Agent Chaining
- click "Copy context" → Clipboard Feedback Toast
- click Card Body → Hub Window: Activity Tab (⌘1)
[ Project Name, Status: "Done" / "Planning", Last Agent ]
[ Primary action: Dispatch (.primary) | Handoff menu | Copy context ]

Menubar Popover: Project Card (Streaming Active State)
- click StreamingActivityBanner → Hub Window: Activity Tab (Streaming Focus)
- click "Watch" button → Hub Window: Activity Tab or terminal `narada watch`
- supervisor halts on error → Menubar Popover: Project Card (Blocked State)
- supervisor requests approval → Menubar Popover: Project Card (Approval State)
- supervisor completes goal → Menubar Popover: Project Card (Success State)
[ Cinnabar Left Rail (3px) ]
[ StreamingPulseDot (900ms pulsing cinnabar ring) ]
[ Monospaced activity: "Executing step 2: running test suite..." ]
[ Monospaced elapsed timer: "+24s" / "01:15" with tabular digits ]
[ Actions: Watch (.primary) | More Menu ]

Hub Window: Activity Tab (⌘1 - Unified Timeline, Claims & Goal)
- select executor picker → Hub Window: Updated Executor Choice (Claude, Codex, Grok, Antigravity)
- click "Dispatch" button → Active Supervisor Execution Loop
- click "Stop" button → Immediate SIGTERM Cancellation
- click "Add Task" button → Inline Task Creation in Claims roster
- click task complete circle → Optimistic Strike-through Toggle
- click "Edit Goal Check" → Goal Command Editor Sheet
- click "Save & Run" → Live Goal Verification Execution
[ Top: Live Streaming Banner with Cinnabar Pulse & Elapsed Timer ]
[ Middle: Task Claims Roster with Agent Pill ("· codex") & Lease Countdown ("· 12m 44s") ]
[ Goal Status Bar: Passed (Emerald) | Failed (Crimson) with Exit Code ]
[ Bottom: Virtualized Event Timeline Stream with Type Filters ]

Terminal Watch Mode: `narada watch [project]`
- real-time ANSI terminal rendering with live event feed
- active lease countdown timer and attention badge notifications
- auto-reconnects on bridge restart
```

### 3.3 Walk the Flow as the User (Moment-by-Moment)
1. **The Dispatch**: In the menubar popover, the operator clicks **Dispatch** (or selects an agent from the **Handoff** menu) on the `payment-gateway` project card.
2. **The Streaming Pulse**: The card immediately shifts to the **Streaming Active** state. A cinnabar pulse dot begins breathing at 900ms intervals, and a monospaced line displays: *"Codex initializing supervisor cycle…"*.
3. **Detached Monitoring**: The operator clicks the streaming banner (or runs `narada watch payment-gateway`). The full **Hub Window** springs forward to the **Activity Tab (⌘1)**, where events stream into the LazyVStack.
4. **Lease Visibility**: In the Claims section of the **Activity Tab**, the operator sees Codex holding a lease on `task-03` with a countdown ticking down: `14m 58s`.
5. **Goal Verification**: When Codex finishes the turn, the supervisor automatically invokes the project goal verification command (`bun test`). The **Goal Verification** card illuminates with a green checkmark: *"Passed (Exit code 0)"*.
6. **Completion**: The project status badge updates to **Live / Done** with an emerald pill, and the menubar icon settles into a calm resting state.

### 3.4 Edges & Failure Paths for CUJ 2

| Edge / Failure Condition | Trigger / Cause | System Behavior & UX Resolution | Destination Place |
|---|---|---|---|
| **Binary Missing in PATH** | Operator selects Codex, but `codex` binary is not found. | Process runner fails immediately (`BinaryNotFoundError`). Hub displays inline remediation: *"The Codex CLI was not found in PATH"* with 1-click `narada connect --yes` copy button. | Hub Window: Activity Tab (Outcome Banner) |
| **Agent CLI Needs Login** | Agent CLI outputs `not logged in` or `needs_login`. | Parser detects auth requirement. Surfaces warning banner with tailored fix command (`claude /login` or `codex login`) and 1-click clipboard copy button. | Hub Window: Activity Tab (Outcome Banner) |
| **Active Claim Conflict** | Operator dispatches project while another agent holds a live lease. | Bridge rejects claim with `409 Conflict (busy)`. Popover displays toast: *"Project currently has an active claim held by Grok"*, offering link to Activity tab. | Menubar Popover: Toast & Link to Activity |
| **Emergency Stop (Cancel)** | Operator clicks "Stop" button during active execution. | `stopDispatch()` fires SIGTERM to the child process, cancels event polling tasks, records outcome as `status: "stopped"`, and posts `dispatch_stopped` event to SQLite. | Hub Window: Activity Tab (Stopped State) |
| **Goal Check Failure** | Verification command exits with non-zero status code (`Exit code 1`). | Goal verification badge turns crimson with failed cross. Tail output highlights failing test in monospaced red text. Project status sets to **Blocked**. | Hub Window: Activity Tab (Goal Failed) |
| **Stale Lease Abandonment** | Agent crashes without unclaiming or updating heartbeat. | Hub tick timer detects `claimUntil < now`. Lease tag turns red (`Expired`). Background lease cleanup script reclaims task to `todo` after grace threshold. | Hub Window: Activity Tab (Claims Section) |
| **Event Stream Saturation** | Agent emits >50 events/second during bulk processing. | `EventAnimationBatcher` enforces a 250ms batching window, dropping smooth transition animations and batch-inserting rows to maintain 60 FPS UI responsiveness. | Hub Window: Activity Tab (Timeline Stream) |

### 3.5 Mermaid Orientation Diagram: CUJ 2

```mermaid
graph LR
    subgraph Launch["1. Dispatch Trigger"]
        Operator["Operator"] -->|Click Dispatch / Handoff| Dispatcher["Dispatch Engine"]
        Dispatcher -->|Spawn Process| CLI["Vendor CLI (Claude/Codex/Grok/Agy)"]
    end

    subgraph Execution["2. Active Supervision"]
        CLI -->|Heartbeat Lease| Claims["Atomic Task Claim"]
        CLI -->|Progress Events| Bridge["Narada Bridge :4040"]
        Bridge -->|SSE Stream| Banner["Streaming Activity Banner (+pulse)"]
        Bridge -->|SSE Stream| Timeline["Hub Activity Tab (⌘1)"]
        Bridge -->|SSE Stream| Watch["narada watch CLI"]
    end

    subgraph Verification["3. Verification & Guardrails"]
        CLI -->|Finish Turns| GoalCheck["Run Goal Command"]
        GoalCheck -->|Exit Code 0| Success["Passed: Set Project Status Done"]
        GoalCheck -->|Exit Code != 0| Blocked["Failed: Open Issue & Halt"]
        Operator -.->|Emergency Stop| Terminate["SIGTERM Process & Invalidate"]
    end
```
        CLI -->|Finish Turns| GoalCheck["Run Goal Command"]
        GoalCheck -->|Exit Code 0| Success["Passed: Set Project Status Done"]
        GoalCheck -->|Exit Code != 0| Blocked["Failed: Open Issue & Halt"]
        Operator -.->|Emergency Stop| Terminate["SIGTERM Process & Invalidate"]
    end
```

---

## 4. CUJ 3: Shard Audit, Handoff & History Navigation

### 4.1 Job Story
> **When** I need to audit past agent tool executions or hand off structured project context to another terminal session or agent,  
> **I want to** inspect the chronological timeline, review vault shard integrity, examine tool call history, and trigger direct downstream agent chaining (`narada handoff <project> [targetAgent] [--dispatch]`) or copy sanitized handoff context with 1-click,  
> **So that** multi-agent continuity is preserved with zero context loss, manual copy-paste overhead, or audit blind spots.

### 4.2 Breadboard Map: Shard Audit & Handoff

```
Hub Window: Activity Tab (Timeline Stream - ⌘1)
- scroll events → Hub Window: Timeline Virtualized History
- click event row → Hub Window: Event Payload Inspection Drawer
- click "Log Test Event" → Ingest Progress Event (750ms ambient fade)
[ Stream of up to 1000 events, newest first ]
[ Status dot: Cinnabar (claim) | Emerald (success) | Crimson (issue) | Purple (goal) ]
[ Actor pill ("codex", "PM", "claude"), Relative stamp with monospaced digits ]

Hub Window: System Tab (Audit Log & Failures Filter - ⌘3)
- toggle "Failures Only" → Hub Window: Filtered Audit List
- click audit row → Hub Window: Expanded Tool Call Details
- inspect agent matrix → Hub Window: Live Executor Availability
[ Audit counter: "{n} calls · {k} failed" ]
[ Audit Row: Tool name (SF Mono), Actor, Transport (mcp-stdio/rest), Duration (ms) ]
[ Error code chip: E_CLAIM_BUSY, E_AUTH (Crimson ink) ]

Menubar Popover / Hub Window: Shard, Handoff & Chaining Actions
- select "Handoff to..." menu → Instant Downstream Agent Chaining without copy-paste
- click "Copy handoff" → System Clipboard + "Copied" Checkmark Toast (2.5s)
- click "Copy context" → System Clipboard + Context Envelope Toast
- click "Open Project Folder" → macOS Finder window at ~/.narada/projects/{project}
- click "Open Export Directory" → macOS Finder window at Markdown Vault Directory
[ Handoff target pill: "→ Grok" (Accent ink) ]
[ Stale handoff indicator: "Stale" (Amber ink, if >24h elapsed) ]
[ 1-click ActionButtons: Handoff Dispatch | Copy handoff | Copy context ]

CLI Direct Handoff Chaining:
- `narada handoff <project> <targetAgent> [--dispatch]` → Writes handoff and triggers downstream supervisor
- `narada latest-handoff <project>` → Prints active handoff slice directly to stdout

Hub Window: Attention Tab (Shard Desync & Issues - ⌘2)
- click "View Issues" → Hub Window: Attention Tab (Projection Issue Focused)
- click "Re-project Shards" → Bridge Re-projects Shards from SQLite Event Store
[ Amber alert strip: "Projection Shard Desynchronized" ]
[ Evidence text: "01-Dashboard.md modified externally while SQLite is at seq 42" ]
```

### 4.3 Walk the Flow as the User (Moment-by-Moment)
1. **The Investigation**: Operator notices a task failed. They open the Hub window and select the **System Tab (⌘3)** to inspect the Audit Log.
2. **Filtering the Signal**: Operator toggles the **"Failures only"** checkbox. The 84-call list collapses to 2 failed calls.
3. **The Root Cause**: Operator inspects the top failure: `narada_claim` failed with error code `E_CLAIM_BUSY` because Codex held a competing lease.
4. **Context Preparation & Direct Chaining**: The operator transfers the project to Claude Code. In the UI, they select Claude from the **Handoff** menu (or run `narada handoff core-api claude --dispatch` in terminal).
5. **Atomic Chaining Resumption**: Narada writes the active handoff slice to `02-Handoff.md`, archives the previous cycle, and immediately dispatches Claude Code on the project with fresh context, completely bypassing manual copy-paste.
6. **Optional Clipboard Fallback**: If using an external unmanaged session, the operator clicks **"Copy handoff"** to load the clean slice directly onto the macOS pasteboard.

### 4.4 Edges & Failure Paths for CUJ 3

| Edge / Failure Condition | Trigger / Cause | System Behavior & UX Resolution | Destination Place |
|---|---|---|---|
| **Shard File Corrupted** | External editor corrupts `01-Dashboard.md` YAML frontmatter. | Projection auditor detects schema invalidity and raises `warn` issue. Hub displays amber banner: *"Projection Shard Desynchronized"*. | Hub Window: Attention Tab (Issues) |
| **Stale Handoff (>24h)** | Handoff `last_updated` exceeds 24h while project is not `done`. | Card renders high-visibility amber badge: *"Stale"*. Attention engine elevates project to the top of the Attention filter list. | Menubar Popover: Attention Filter List |
| **Empty Shard Notes** | Operator clicks "Copy context" on freshly created project with no notes. | System detects zero text in PRD, Dashboard, and Handoff. Prevents clipboard pollution and displays: *"No notes yet for {project}"*. | Popover Toast: Info State |
| **Clipboard Unavailable** | macOS pasteboard server is locked or temporarily unresponsive. | System catches AppKit error gracefully, logs warning to console, and alerts operator: *"Clipboard unavailable"*. | Popover Toast: Warning State |
| **Zero Audit Entries** | Project has just been initialized; no MCP tools called yet. | Audit view in System tab renders `StateView(state: .noAuditEntries)`: *"No audit entries yet · MCP tool calls and REST writes will appear here"*. | StateView: `.noAuditEntries` |
| **Event Replay Saturation** | SSE stream recovers after bridge restart and replays 500 events. | Virtualized `LazyVStack` caps rendering at 1000 items, and `eventBatcher` suppresses single-item animations to prevent frame drops. | Hub Window: Activity Tab (Stable 60 FPS) |

### 4.5 Mermaid Orientation Diagram: CUJ 3

```mermaid
graph LR
    subgraph Store["1. Storage Core"]
        DB[("narada.db Event Store")] -->|Projection Hook| Shards["Markdown Vault Shards"]
        DB -->|Audit Logger| AuditFile["audit.jsonl"]
    end

    subgraph Inspection["2. Supervisory Views"]
        DB -->|Stream Events| Activity["Hub Activity Tab (⌘1)"]
        AuditFile -->|Query Entries| System["Hub System Tab (⌘3: Audit)"]
        Shards -->|Health Monitor| Attention["Hub Attention Tab (⌘2: Issues)"]
    end

    subgraph Handoff["3. Operator Handoff & Chaining"]
        Shards -->|Direct Handoff| Chaining["CLI: narada handoff --dispatch"]
        Chaining -->|Automatic Execution| DownstreamAgent["Claude / Codex / Grok / Agy"]
        Shards -->|Parse Active Slice| CopyHandoff["Copy Handoff (Clipboard)"]
        Shards -->|PRD + Dash + Handoff| CopyContext["Copy Context (Envelope)"]
        CopyHandoff -->|Paste| ExternalCLI["Terminal Session"]
    end
```

---

## 5. Global Interaction Policies & Decision Records

### 5.1 Optimistic vs Pessimistic State Transitions
| Action | Policy | Rationale | Failure Fallback |
|---|---|---|---|
| **Resolve Approval** (`Approve` / `Deny`) | **Optimistic** | Operators expect instant responsiveness in notifications and popovers. | Shake card, restore item, display error toast on 401/409. |
| **Dispatch Supervisor** | **Pessimistic** | Spawning external CLI processes carries validation, binary, and PATH failure risks. | Button enters loading spinner; streaming state triggers only upon process PID acquisition. |
| **Stop Supervisor** | **Optimistic** | Emergency cancellation must feel instantaneous to operator. | UI stops immediately; background task delivers SIGTERM and syncs exit code. |
| **Task Completion Toggle** | **Optimistic** | Checkbox click reflects immediately with strike-through typography. | If REST call fails, strike-through unrolls and error alert displays. |
| **Save Supervisor Config** | **Pessimistic** | Configuration modifies daemon autonomous loop limits; must confirm disk persistence. | Shows inline spinner; displays green checkmark for 2.5s on confirmed write. |

### 5.2 Keyboard & Accessibility Matrix
- **`Escape` Key Stack**: Dismisses active modal sheet → Dismisses search query → Closes Menubar Popover.
- **`Return` Key**: Activates focused project card in Popover, opening the Hub Window.
- **`Cmd + 1` through `Cmd + 3`**: Instantly switches between the 3 unified Hub Window tabs: **Activity** (⌘1), **Attention** (⌘2), and **System** (⌘3).
- **Tab & Arrow Navigation**: All cards, action buttons, and segmented pickers possess 2px continuous Cinnabar focus rings (`#C24A3A`) adhering to WCAG 2.1 AA.
- **VoiceOver & Accessibility Elements**: All cards combine subviews into descriptive announcements (e.g. *"core-api, Blocked, needs attention, active supervisor running"*).

### 5.3 Operability & 2 AM Failure Checklist
- [x] **How will we know it is broken?** Menubar Veena mark dot turns amber (`Bridge off`) or red (`Bridge failed`). Popover renders dedicated `bridgeDown` or `bridgeAuthFailed` state views.
- [x] **How will we diagnose it?** Hub System tab exposes every tool call duration and error code. Log file maintained at `~/Library/Logs/Narada-bridge.log`.
- [x] **How will we fix it without downtime?** 1-click "Restart Bridge" action in popover header and Hub status view kills stale PIDs via `lsof` and respawns the daemon.
- [x] **What is the data recovery story?** SQLite database resides in WAL mode at `~/.narada/narada.db` (file mode 0600). Markdown vault shards can be completely regenerated from the event store via `narada reproject`.
- [x] **Who gets paged at 2 AM?** The local operator. Native macOS push notifications fire only on critical attention transitions (`approval_pending`, `blocked`), remaining quiet during normal autonomous agent progression.
