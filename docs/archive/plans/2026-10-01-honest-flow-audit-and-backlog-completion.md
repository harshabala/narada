# Honest Flow Audit, Rubric Grounding & Backlog Reconciliation Plan

> **For Agent:** Implement this plan task-by-task, adhering to truth in verification and strict host safety.

**Goal:** Re-audit all 13 user flows in `docs/flows/` to accurately distinguish between automated sandbox tests and live real-app execution, recalibrate the review rubrics with grounded evidence, reconcile the P0 backlog (B-01), and present the zero-touch host deployment diff for user confirmation.

**Architecture:** Documentation and rubric audit based on real system state (`narada connect --status`, running process inspection, screenshot catalog), with zero destructive changes to host configuration files without explicit user approval.

**Tech Stack:** Markdown, Bun, Swift, macOS LaunchAgents, JSONL audit logs.

---

### Task 1: Re-audit Core User Flows (`docs/flows/`)
Distinguish automated sandbox/test-suite passes from live host execution.

**Files:**
- Modify: `docs/flows/INDEX.md`
- Modify: `docs/flows/FLOW-01-first-launch.md`
- Modify: `docs/flows/FLOW-04-zero-touch-session.md`
- Modify: `docs/flows/FLOW-05-dispatch-task.md`
- Modify: `docs/flows/FLOW-06-approval.md`
- Modify: `docs/flows/FLOW-11-daemon.md`

**Steps:**
1. Update `docs/flows/INDEX.md` flow status column: 8 flows ✅ Verified, 5 flows ⚠️ Degraded / Partial (FLOW-01, FLOW-04, FLOW-05, FLOW-06, FLOW-11).
2. Update `FLOW-01` to note that first-run checklist is verified in clean-home E2E test; on this host, existing projects and `.narada/` bypass onboarding.
3. Update `FLOW-04` to note that zero-touch session hooks pass in E2E tests, but are pending registration on this real host.
4. Update `FLOW-05` to clarify that dispatch readiness gating and SSE stream are wired and tested, but live autonomous completion with Claude is blocked on `claude /login`.
5. Update `FLOW-06` to record that approvals work via Hub and CLI, but interactive banner buttons (`UNNotificationAction`) are pending (B-03).
6. Update `FLOW-11` to record that daemon supervisor runs in CLI/tests, but `com.harshabalakrishnan.narada.daemon.plist` is pending install in `~/Library/LaunchAgents/`.

---

### Task 2: Ground Design & Usability Rubrics (`docs/reviews/`)
Re-score product rubrics honestly based on the calibrated flow audit.

**Files:**
- Modify: `docs/reviews/roast-rubric.md`
- Modify: `docs/reviews/rams-principles.md`
- Modify: `docs/reviews/nielsen-heuristics.md`

**Steps:**
1. In `roast-rubric.md`, recalibrate the score to **84 / 110** (Grade: **B+** / Robust Implementation, Host Activation Pending). Detail exactly which points are deducted due to pending host hooks and real-agent auth.
2. In `rams-principles.md`, recalibrate the score to **81 / 100**, explicitly detailing where live daemon and session hooks are pending host registration.
3. In `nielsen-heuristics.md`, recalibrate the score to **82 / 100**, documenting the gap between unit-tested capabilities and live banner actions.

---

### Task 3: Backlog Status & P0 Reconciliation (`docs/BACKLOG.md`)
Reflect completed work for B-01 and clarify next roadmap items.

**Files:**
- Modify: `docs/BACKLOG.md`

**Steps:**
1. Update **B-01 (Hub Inline Task & Goal Editor)**: Mark core inline task creation and goal check configuration as completed in PR #22/#26; note future polish items (inline editing of existing task titles, drag-to-reorder).
2. Retain **B-02** (First-Run Welcome Wizard), **B-03** (Interactive Notification Actions), and **B-04** (Live Real-Agent Zero-Touch Run) as active P0 priorities.

---

### Task 4: Zero-Touch Host Deployment Dry-Run Presentation
Present the user with the exact dry-run diff for session hooks and daemon installation.

**Steps:**
1. Execute `narada connect --dry-run` to capture the exact planned file writes.
2. Present the diff in chat and request user confirmation before applying.
