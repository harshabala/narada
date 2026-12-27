# FLOW-01: First Launch & Setup Checklist

## 1. Goal
When a user launches Narada for the first time on a fresh macOS system with no previous configuration, no agents connected, and no Obsidian installed, the application presents a guided 4-step onboarding checklist in the primary Hub window that enables daemon setup, agent connection, and project initialization without confusion.

## 2. Preconditions
- Clean user environment: `$HOME/.narada/` does not exist.
- No `NARADA_EXPORT_DIR` or `OBSIDIAN_VAULT_PATH` environment variables set.
- Narada process launches in `.regular` mode with primary Hub window visible.

## 3. Numbered Steps
1. User launches Narada.app.
2. The Hub window opens automatically with the sidebar showing 0 projects.
3. The detail pane renders the `firstRunNoProjects` state checklist:
   - Step 1: **Bridge running** (Action: "Start daemon")
   - Step 2: **Agent connected** (Action: "Connect agents")
   - Step 3: **First project initialized** (Action: "Init a folder")
   - Step 4: **First event logged** (Action: "Send a test event")
4. User clicks "Start daemon" or runs `narada daemon install`. The daemon plist is created under `$HOME/Library/LaunchAgents/` and starts the HTTP loopback bridge on `127.0.0.1:4040`.
5. Step 1 marks complete (green checkmark).
6. User clicks "Connect agents" or runs `narada connect --yes`. Detected vendor CLIs are registered with atomic backups.
7. Step 2 marks complete.
8. User clicks "Init a folder" (or File → New Project `⌘N`). A folder is chosen, `.narada/project.toml` is written, and the project appears in the sidebar.
9. Step 3 & Step 4 mark complete; detail pane transitions to project dashboard.

## 4. UI States
- **Empty / Onboarding State:** Renders `StateView(state: .firstRunNoProjects(...))` displaying checklist progress.
- **Loading State:** `loadingSkeleton` displays while testing initial bridge ping and checking agent status.
- **Success State:** All 4 steps checked, project card rendered in sidebar.
- **Error State:** If bridge port is occupied or daemon install fails, card transitions to `bridgeDown` with explicit troubleshooting instructions.

## 5. Live Verification Status: ⚠️ Degraded / Partial (Sandbox Verified / Host Active)
- **Automated Test:** `bun test lib/zerotouch.e2e.test.ts` (Step 1 Clean-Home Init, Adopt & Connect)
  ```
  ✓ §3.1 Zero-Touch & §3.2 Clean-Home E2E > complete zero-touch loop from a clean HOME without Obsidian, iCloud, or clipboard plumbing [3458.27ms]
  ```
- **Swift Unit Tests:** `NaradaLogicTests.swift` passes `testNaradaEmptyStatesExposeRequiredContent`.
- **Live Real-Host Note:** On this machine, `$HOME/.narada/` and active projects (Alpha, Subsume, Narada) are already established. The first-run onboarding screen is bypassed in normal app launches unless explicitly reset in a fresh environment.
- **Screenshots:**
  - `docs/screenshots/01-first-run-checklist-light@2x.png`
  - `docs/screenshots/01-first-run-checklist-dark@2x.png`
  - `docs/screenshots/full/22-first-run-checklist-dark.png`
  - `docs/screenshots/full/22-first-run-checklist-light.png`

## 6. Fixing PRs
- PR #17 (`9c8dd9d`): Added setup checklist engine and `lib/setup.ts`.
- PR #21 (`ea3ef17`): Hub app shell, NavigationSplitView, and activation policy.
