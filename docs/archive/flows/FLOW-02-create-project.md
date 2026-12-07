# FLOW-02: Create Project from Folder

## 1. Goal
Initialize a tracked project in Narada from any existing local folder or git repository, registering it with the local SQLite store and making it immediately selectable in the Hub sidebar.

## 2. Preconditions
- Target directory exists on disk (e.g. `/path/to/my-repo`).
- Narada bridge is reachable or local store is writable.

## 3. Numbered Steps
1. In the Hub window, user clicks "New Project" in the sidebar footer or uses shortcut `⌘N` (File → New Project).
2. The `NewProjectSheet` appears presenting:
   - Project Name (auto-suggested from folder name or custom string).
   - Folder path picker (`NSOpenPanel` restricted to directories).
   - Initial Goal description (optional).
   - Goal check command (e.g. `bun test`).
3. User selects the folder and clicks "Create Project".
4. App invokes `initRepoProject(folder, opts)`:
   - Writes `.narada/project.toml` with `id`, `name`, `[supervisor] autostart = false`, and optional `[goal]`.
   - Idempotently creates git hooks (`post-commit` calling `narada progress` quietly).
   - Appends `project.created` event to `~/.narada/narada.db`.
5. The project immediately appears in the Hub sidebar, selected automatically.

## 4. UI States
- **Empty State (Pre-Creation):** If no projects exist, sidebar displays "No projects yet" with prominent "New Project" button.
- **Form State:** Sheet with validation (project ID sanitized, valid characters only).
- **Success State:** Sheet dismisses smoothly (`Motion.animation(.panel)`), sidebar animates new row, detail header shows project title and "All clear".
- **Error State:** If folder is invalid or permission denied, sheet displays inline error banner with guidance.

## 5. Live Verification Status: ✅ Verified
- **Automated Test:** `bun test lib/project.test.ts` & `bun test lib/vault.test.ts`
  ```
  ✓ project.toml > round-trips the fixed schema including supervisor.autostart [1.03ms]
  ✓ adoptProject > creates the project, installs hooks, and writes AGENTS.md [271.65ms]
  ```
- **Screenshots:**
  - `docs/screenshots/03-all-clear-light@2x.png`
  - `docs/screenshots/03-all-clear-dark@2x.png`

## 6. Fixing PRs
- PR #15 (`0c7d54b`): Project TOML validation and adoptProject flow.
- PR #21 (`ea3ef17`): Hub split view sidebar project selection and AppKit menu item `⌘N`.
