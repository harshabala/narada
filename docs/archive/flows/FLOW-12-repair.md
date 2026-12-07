# FLOW-12: System Diagnostics & Self-Repair

## 1. Goal
Ensure the system gracefully detects and guides recovery from degraded states, including offline bridge, expired or rotated tokens, corrupt SQLite databases, missing export directories, and denied macOS notification permissions.

## 2. Preconditions
- Narada running or CLI executed in an environment with simulated system fault.

## 3. Numbered Steps
1. **Bridge Offline (`bridgeDown`)**:
   - Symptom: Connection pill shows red "Offline".
   - Cause: Daemon stopped or port 4040 closed.
   - UI: Header pill changes to red with "Start Bridge" button. Detail view renders `bridgeDown` state with button "Start bridge" which attempts to boot the daemon.
2. **Token Desynchronization (`bridgeAuthFailed`)**:
   - Symptom: HTTP requests return 401 Unauthorized.
   - Cause: `~/.narada/token` was rotated or modified out-of-band.
   - UI: View renders `bridgeAuthFailed` with "Re-sync token" button to reload credentials from disk.
3. **Store Corruption (`storeIntegrityFailed`)**:
   - Symptom: SQLite integrity check fails.
   - UI: View displays `storeIntegrityFailed` informing the user that a backup will be created before auto-rebuilding the database from events.
4. **Missing Export Directory (`exportDirMissing`)**:
   - Symptom: Configured export path does not exist on disk.
   - UI: View displays `exportDirMissing` with "Choose folder" button to reset directory path in `~/.narada/config.toml`.
5. **CLI Diagnostics (`narada doctor`)**:
   - User runs `narada doctor` in terminal.
   - Runs checks: token permissions (`0o600`), database schema version (v3), loopback bind (`127.0.0.1`), export directory health, and registered agent tools. Prints clear pass/fail summary.

## 4. UI States
- `08-bridge-down`: "The local Narada bridge is offline." (Action: Start bridge)
- `09-bridge-auth-failed`: "The bridge is running, but token authentication failed." (Action: Re-sync token)
- `10-store-integrity-failed`: "The local SQLite store failed its integrity check." (Action: Rebuild from events)
- `11-export-dir-missing`: "The configured export folder is missing or not writable." (Action: Choose folder)
- `12-notifications-denied`: "macOS notifications are disabled for Narada." (Action: Open System Settings)

## 5. Live Verification Status: ✅ Verified
- **CLI Commands Verified:**
  ```bash
  narada doctor
  # Outputs 9 health checks with 0 failures on healthy install
  ```
- **Automated Tests:**
  - `lib/doctor-hardening.test.ts` (Doctor health checks and diagnostics)
  - `lib/token-rotation.test.ts` (Grace period token rotation and rejection of invalid tokens)
- **Screenshots:**
  - `docs/screenshots/08-bridge-down-light@2x.png`
  - `docs/screenshots/09-bridge-auth-failed-light@2x.png`
  - `docs/screenshots/10-store-integrity-failed-light@2x.png`
  - `docs/screenshots/11-export-dir-missing-light@2x.png`

## 6. Fixing PRs
- PR #15 (`0c7d54b`): Token rotation with grace period and doctor checks.
- PR #19 (`45343e9`): Connection state debouncing and auto-reconnection.
- PR #22 (`f7ebe7d`): Live connection pill with error states and one-click recovery.
