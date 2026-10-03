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

## 5. Live Verification Status: ❌ Blocked / Under Repair
- **Audit Finding (2026-10-03):** Previously marked verified based on a status line (`Bridge: healthy`), but that health check was answered by `Narada.app`, not the daemon. Under `launchd`, the daemon had crash-looped 514 times (`state = spawn scheduled, runs = 514, last exit code = 1`) due to two independent root causes:
  1. Port 4040 collision: `Narada.app` was already listening on 4040, causing `narada daemon run` to throw `EADDRINUSE` and exit 1 in an infinite loop.
  2. iCloud TCC EPERM: Background `launchd` services lack Full Disk Access to iCloud Drive directories (`Mobile Documents/.../Documents/My Projects`), causing `fs.watch` to fail with `EPERM`.
- **Status:** The user manually disabled and booted out the LaunchAgent daemon (`launchctl bootout` + `launchctl disable`).
- **Remediation in Progress:**
  - LaunchAgent plist updated with `<key>ThrottleInterval</key><integer>30</integer>` and `<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>`.
  - Bridge adoption: `runDaemonForeground` probes port 4040 first; if a healthy Narada bridge already exists (e.g. hosted by `Narada.app`), it adopts it and runs scheduler-only mode without crashing.
  - Stateful crash-loop breaker: stops after 5 failures in 120s, logs an issue, and exits 0 to prevent restart loops.
  - TCC fallback: export folder `EPERM`/`EACCES` degrades gracefully to SQLite store-only mode without crashing.
  - Truthful status reporting: `narada daemon status` reports LaunchAgent state, last exit code, restart count, real daemon PID, bridge owner (daemon vs app vs external vs none), and export folder access status.
- **Pending Live Verification:** With the menubar app closed, re-enable the daemon under user consent, confirm real PID answering :4040, kill it and observe restart via `launchctl print`, then start the menubar app and verify zero crash looping.

## 6. Fixing PRs
- PR #15 (`0c7d54b`): Supervisor scheduler engine and daemon CLI command.
- PR #17 (`9c8dd9d`): Daemon step in setup checklist.
- PR #22 (`f7ebe7d`): Live connection status pill with Start Bridge quick action.
