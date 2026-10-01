# FLOW-11: Background Daemon & Scheduler

## 1. Goal
Provide a reliable, background daemon managed via native macOS LaunchAgent (or Linux systemd) that hosts the local HTTP event bus and executes periodic supervisor scheduler ticks for projects configured with `autostart = true`.

## 2. Preconditions
- Narada CLI installed in `PATH` or `~/.local/bin/narada`.
- Bun runtime available on the system.

## 3. Numbered Steps
1. Developer runs daemon install command or clicks "Install Daemon" in Settings:
   ```bash
   narada daemon install
   ```
2. Narada writes the LaunchAgent plist to `~/Library/LaunchAgents/com.harshabalakrishnan.narada.daemon.plist` with `RunAtLoad: true` and `KeepAlive: true`.
3. Standard logs are configured under `~/Library/Logs/Narada/daemon.log`.
4. The LaunchAgent launches `narada daemon run`:
   - Binds HTTP bridge strictly to `127.0.0.1:4040` (loopback only).
   - Starts the `startSchedulerLoop` background ticker.
5. On each scheduler tick:
   - Discovers projects with `supervisor.autostart = true`.
   - Checks active leases and goal conditions.
   - If an open task exists and no active lease is held, dispatches an autonomous cycle.
6. The daemon survives process kills and machine reboots via `launchd`.
7. Running `narada daemon status` or `narada daemon logs` provides real-time operational visibility.

## 4. UI States
- **Connection Pill:** Shows green "Live" badge with real-time heartbeat age (`flow-connection-pill-live`).
- **Bridge Down State:** When daemon is stopped, Hub displays `bridgeDown` empty state with "Start bridge" button (`08-bridge-down`).

## 5. Live Verification Status: ⚠️ Degraded / Partial (Automated Pass / LaunchAgent Pending)
- **CLI Commands Verified:**
  ```bash
  narada daemon status --json
  # Reports: installed, running, pid, health
  ```
- **Automated Tests:**
  - `lib/daemon.test.ts` (LaunchAgent plist generation, install, status, uninstall)
  - `lib/scheduler.test.ts` (Autostart filtering, lease enforcement, tick execution)
- **Live Real-Host Note:** Automated tests thoroughly exercise plist creation and the scheduler loop. On this host, `com.harshabalakrishnan.narada.daemon.plist` is pending install in `~/Library/LaunchAgents/` (`narada connect --status` shows `[ ] Background daemon: pending registration`). The HTTP bridge is currently running as a standalone Bun process (`bun run http-server.ts`) rather than via system `launchd`.
- **Screenshots:**
  - `docs/screenshots/flow-connection-pill-live-light@2x.png`
  - `docs/screenshots/flow-connection-pill-down-light@2x.png`
  - `docs/screenshots/08-bridge-down-light@2x.png`
  - `docs/screenshots/full/12-hub-connection-live-dark.png`
  - `docs/screenshots/full/14-hub-connection-offline-dark.png`

## 6. Fixing PRs
- PR #15 (`0c7d54b`): Supervisor scheduler engine and daemon CLI command.
- PR #17 (`9c8dd9d`): Daemon step in setup checklist.
- PR #22 (`f7ebe7d`): Live connection status pill with Start Bridge quick action.
