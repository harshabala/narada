# FLOW-09: Settings & Storage Configuration

## 1. Goal
Provide a dedicated macOS Settings window (`⌘,`) with clear sections for General, Storage, Integrations, Agents & Automation, and Security. Specifically, establish storage decoupling so the user understands that Narada stores canonical data in a local SQLite database, with Markdown files acting as an optional export to a folder of the user's choice.

## 2. Preconditions
- User opens Narada and presses `⌘,` or selects Narada → Settings… from the AppKit main menu.

## 3. Numbered Steps
1. The standalone Settings window opens in `.regular` mode with standard toolbar navigation:
   - **General:** Open at login, Show in Dock toggle, Notification settings.
   - **Storage:** Export folder location, source indicator (env / config / default), "Choose Folder…" button, "Reveal in Finder" button, and Projection Mode selector (`Store` / `Off`).
   - **Integrations:** Optional tools (Obsidian vault export link toggle, off by default).
   - **Agents & Automation:** Connect checklist, supervisor autostart defaults, daemon status.
   - **Security:** Bridge port, rotate token, audit log location, "Run Doctor" diagnostics button.
2. In the **Storage** section:
   - User reviews the current export directory (`~/.narada/export` by default, or configured path).
   - User can click "Choose Folder…" to relocate exports or "Reveal in Finder" to browse generated markdown.
   - User can toggle Projection Mode to `Store` (pure database mode, zero markdown writes).
3. In the **Integrations** section:
   - If an Obsidian installation or vault is detected, an optional toggle "Open projects in Obsidian" is available. If disabled, all generic "Open" buttons throughout the app reveal the project folder in Finder.

## 4. UI States
- **Storage Tab Preview:** Shows current folder path, source badge, Reveal in Finder button (`flow-settings-storage`).
- **Missing Folder State:** If configured folder is moved or deleted, displays `exportDirMissing` with "Choose folder" button (`11-export-dir-missing`).

## 5. Live Verification Status: ✅ Verified
- **CLI Commands Verified:**
  ```bash
  narada doctor
  # Validates export directory, storage source, and database health
  ```
- **Automated Tests:**
  - `lib/config.test.ts` (Validates `0o600` permissions and `config.toml` precedence)
  - `lib/paths.test.ts` (Resolves `NARADA_EXPORT_DIR` > `config.toml` > default)
  - `scripts/check-obsidian.ts` (Enforces neutral storage terminology across codebase)
- **Screenshots:**
  - `docs/screenshots/flow-settings-storage-light@2x.png`
  - `docs/screenshots/flow-settings-storage-dark@2x.png`
  - `docs/screenshots/11-export-dir-missing-light@2x.png`

## 6. Fixing PRs
- PR #18 (`9f5a976`): Storage de-obsidian decoupling and guard scripts.
- PR #21 (`ea3ef17`): Native Settings window (`⌘,`) with Storage section.
