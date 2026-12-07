# FLOW-10: Archive Project & Data Safety

## 1. Goal
Allow the human developer to safely remove completed or test projects from active views without permanently deleting historical data, backed by explicit confirmation alerts and non-destructive archival in the SQLite store and export directory.

## 2. Preconditions
- A project is selected in the Hub window.
- The project status is not currently running an active dispatch cycle.

## 3. Numbered Steps
1. In the Hub Detail view, developer opens the project actions menu (`...` menu in the header toolbar) and clicks **"Archive Project…"**.
2. A native macOS confirmation alert appears:
   - Title: *"Archive '<ProjectName>'?"*
   - Message: *"Archiving moves this project out of active views. Its event history and tasks remain safe in the Narada database and can be restored at any time."*
   - Buttons: **"Archive Project"** (destructive style) and **"Cancel"**.
3. Developer confirms archival:
   - Narada updates the project status to `'archived'` in `~/.narada/narada.db`.
   - Appends a `project.archived` audit event.
   - If projection is enabled, moves the project folder into `_Archived/`.
4. The project is removed from the active sidebar list with a smooth spring transition (`Motion.animation(.panel)`).
5. If the user ever wants to restore an archived project, running `narada restore <project>` or selecting "Show Archived" brings it back immediately.

## 4. UI States
- **Confirmation Alert:** Native AppKit alert preventing accidental clicks.
- **Archived State:** Project removed from active list; if no other projects remain, view transitions to all-clear or first-run state.

## 5. Live Verification Status: ✅ Verified
- **Automated Tests:**
  - `lib/vault.test.ts` (`project lifecycle > init, progress, list, archive`)
  - `menubar/Tests/NaradaTests/NaradaLogicTests.swift` (`testActionKindDestructiveStyle`)
- **Screenshots:**
  - `docs/screenshots/03-all-clear-light@2x.png`
  - `docs/screenshots/01-first-run-checklist-light@2x.png`

## 6. Fixing PRs
- PR #18 (`9f5a976`): Neutral storage archival handling.
- PR #22 (`f7ebe7d`): Project header actions menu, "Archive Project…" action, and confirmation alert.
