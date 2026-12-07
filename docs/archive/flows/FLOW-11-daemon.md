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

## 5. Live Verification Status: ✅ Verified on Host (Supervised Run)

Independent live verification executed with the user on host system (`darwin arm64`):

| Step | Result [V] |
|---|---|
| App closed; new plist installed (`KeepAlive={SuccessfulExit:false}`, `ThrottleInterval=30`); `launchctl enable` + `bootstrap` | `state = running`, `pid = 80435`, `runs = 1`, `last exit code = (never exited)` |
| Who owns :4040 | `lsof` listener PID == launchd PID 80435; `/health` -> `{"pid":80435,"exportAccess":"blocked"}` |
| `kill -9` the daemon | `state = spawn scheduled` at t+3s; at t+43s `state = running, runs = 2, pid = 80560`, listener moved to 80560 |
| Start the menubar app while the daemon owns the bridge | app running; **0** separate `http-server.ts` processes; `runs` stayed 2 over 60 s; `narada doctor`: bridge-local ok (pid 80560); SSE stayed open 20 s with 4 heartbeats |
| `daemon.log` | no new "Failed to start server" lines after enabling (total 401 = the 366 seen earlier + the 35 restarts between 479 and 514 `runs` before the job was disabled) |

### iCloud Permission Limitation & Path Degradation Matrix

Background daemons run under `launchd` without macOS TCC (Full Disk Access) privileges to iCloud Drive (`~/Library/Mobile Documents/com~apple~CloudDocs/Documents/...`).

- **Intact Paths (Full Markdown + Store Sync):**
  - CLI operations (e.g. `narada progress`, `narada handoff`, `narada adopt`, `narada snapshot`).
  - MCP tool invocations (run from terminal agent sessions or editor plugins that inherit user shell TCC).
  - Git session hooks (post-commit, pre-push run inside user terminal).
  - Explicit user rebuilds (`narada rebuild <project>`).

- **Degraded Paths (Store-Only Mode):**
  - Writes originating strictly inside the background daemon process (REST HTTP writes sent to the daemon bridge, background supervisor auto-ticks).
  - These writes persist 100% reliably in SQLite (`~/.narada/narada.db`), but background markdown file projection to iCloud fails with `EPERM`.
  - **Degradation Visibility:** Never silent. When daemon projection hits `EPERM`, `reportProjectionFailure` opens a `warn` issue event on the project, surfaces in `narada doctor` as `daemon-export: FAIL`, causes `narada daemon status` to warn and return non-zero exit code, and renders an attention banner in the Narada Hub.
  - **Remediation:** Grant Full Disk Access to the `bun` binary in macOS System Settings > Privacy & Security > Full Disk Access, or migrate the export folder out of iCloud using `narada export link <folder>`.

## 6. Fixing PRs
- PR #15 (`0c7d54b`): Supervisor scheduler engine and daemon CLI command.
- PR #17 (`9c8dd9d`): Daemon step in setup checklist.
- PR #22 (`f7ebe7d`): Live connection status pill with Start Bridge quick action.
- PR #30 (`97c982e`): Bridge adoption, plist throttle interval, crash breaker, and iCloud EPERM fallback.
