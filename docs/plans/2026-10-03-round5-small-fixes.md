# Round 5: small fixes after supervised daemon verification (for Gemini)

Round 4 held up under independent verification (335 unit tests x2, e2e 33/33 both modes, real Hub renders, `main` green). I then ran the **live daemon verification** with the user. Evidence you may cite in FLOW-11 and the PR description:

| Step | Result [V] |
|---|---|
| App closed; new plist installed (`KeepAlive={SuccessfulExit:false}`, `ThrottleInterval=30`); `launchctl enable` + `bootstrap` | `state = running`, `pid = 80435`, `runs = 1`, `last exit code = (never exited)` |
| Who owns :4040 | `lsof` listener PID == launchd PID 80435; `/health` -> `{"pid":80435,"exportAccess":"blocked"}` |
| `kill -9` the daemon | `state = spawn scheduled` at t+3s; at t+43s `state = running, runs = 2, pid = 80560`, listener moved to 80560 |
| Start the menubar app while the daemon owns the bridge | app running; **0** separate `http-server.ts` processes; `runs` stayed 2 over 60 s; `narada doctor`: bridge-local ok (pid 80560); SSE stayed open 20 s with 4 heartbeats |
| `daemon.log` | no new "Failed to start server" lines after enabling (total 401 = the 366 seen earlier + the 35 restarts between 479 and 514 `runs` before the job was disabled) |

So FLOW-11 can go to ✅ **for the supervised run above**, with this table as the evidence, plus the limitation below.

## Defects found by that run
1. **`narada daemon status` still reports the wrong process's view of the export folder.** It printed `Export dir: ok (writable at …/iCloud…)` while the daemon's own `/health` said `"exportAccess":"blocked"` and the daemon log said `Export folder access restricted (EPERM)`. The CLI checks with the *terminal's* permissions; launchd services do not get iCloud Drive access. Same class of error as before (a green line true of a different process). **Fix:** status must read `exportAccess` from the running daemon's `/health`; if the daemon isn't running, say "unknown (daemon not running)". Show the repair: grant Full Disk Access to the `bun` binary, or move the export folder out of iCloud (`narada export link <folder>`). Surface it in `doctor` and as a Hub repair state. **Test:** a fake `/health` returning `blocked` must make `status` print a warning and a non-zero `--json` flag.
2. **Consequence to document and test:** with the daemon owning the bridge, anything projected *inside the daemon process* (HTTP route writes, scheduler ticks) cannot write the user's iCloud export. CLI/MCP/hook-initiated projection still can. State exactly which paths degrade, and make the degradation visible (a `projection` issue event + Hub banner), never silent.
3. **`narada attention` still lists `Beta-2: needs_review` after Beta-2 was archived.** Attention is derived from store events and does not exclude archived projects. Exclude archived/nonexistent projects from `attention()`, the SSE `attention` event, and the sidebar badge. **Test:** archive a project that has a `blocked` event; it must disappear from all three.
4. When the port is held by a **non-Narada** process, `daemon run` logs "falling back to supervisor scheduler attached to existing bridge". It never verified that the owner is Narada. Probe `/health` for `"name":"narada-bridge"`; if it isn't, log a clear error and say the bridge is unavailable (doctor + status must say so too).
5. **Dispatch button looks enabled when it is disabled.** The Round-4 render shows a solid red Dispatch next to "Needs Login". Make the disabled state visibly dim (read `@Environment(\.isEnabled)` in `NaradaActionStyle`) and use the same wording everywhere ("Not logged in" vs "Needs Login": pick one). Add the disabled state to the render matrix.
6. Rebuild note: the installed app binary (Oct 1 15:16) predates the latest Swift changes; after these fixes, tell the user before rebuilding it.

## Standing rules
Report only what you ran; ask before touching the real machine; PRs via `merge-gated.sh` and confirm `main` CI after each merge.
