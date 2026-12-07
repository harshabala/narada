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

---

# Round 5b: verified results and three new defects (2026-10-04)

Round 5 verified [V]: `daemon status` now reads the daemon's own `exportAccess` (BLOCKED, exit 1, repair text) against the live daemon; `doctor` fails `daemon-export`; `narada attention` excludes archived projects; non-Narada port owner => exit 0 + error issue; disabled Dispatch renders dimmed with a login action; 341 unit x2, e2e 33/33 both modes, guards + screenshot check green, `main` green.

With the user's approval I then **moved the export folder out of iCloud** (copied to `~/NaradaExport`, byte-identical, 1,218 files, vault git 271 commits; set `export_dir` in `~/.narada/config.toml`; restarted only the daemon; archived a stray test project). Result [V]: `/health` -> `exportAccess: ok`; `daemon status` exit 0; a CLI write landed in `~/NaradaExport` and not in iCloud; vault auto-commit works there; rebuilt and relaunched the app (SDK fallback worked) and it attached to the daemon's bridge (4 connections, 0 extra bridge processes). You may cite this in FLOW-09/FLOW-11 and the Settings/Storage docs.

## New defects
1. **`narada export link <folder>` resurrects archived projects.** `--dry-run` listed `Alpha`, `Beta-2`, `Gamma Project` (archived) as `+ create` active project folders in the new location, because it iterates every project in the store. Same root cause as the attention bug: "known projects" must exclude archived ones (and projects whose only on-disk copy is under `.archive/`). Check `knownProjects`, `rebuild --all`, and the projection hook for the same flaw. **Test:** archive a project, run `export link --dry-run` and `rebuild --all` into a fresh folder; it must not appear. (I avoided the command and edited the config line directly.)
2. **A test run created a real project in the user's vault.** `test-e2e-http-temp` appeared in the live vault today (listed by `narada list`) and had to be archived. The e2e suite was run **without isolation against the live bridge/daemon on :4040**, so its `POST /api/init` created the project in the real export folder, and teardown only cleans the path the *suite* computes, not the daemon's. Fix: make `test_suite.ts` **refuse to run** unless `NARADA_TEST_ISOLATED=1` (or a CI flag) is set and its port is not the user's live port; and make teardown remove what it created through the bridge it actually used. Add this to the standing rules checklist: never run the e2e suite against 4040.
3. **The app still hard-codes an iCloud fallback** (`Models.swift` `vault`: after config it falls back to `~/Library/Mobile Documents/iCloud~md~obsidian/Documents`, then `~/.narada/export`). On a machine with an old Obsidian folder and no config that silently picks iCloud again. The CLI side was fixed to pin-and-persist; make the app resolve through the same single source of truth (ask `narada` for the resolved path, or share the logic) so the two cannot disagree.

Also note for the docs: the user's `obsidian_vault` setting still points at the old iCloud folder (now stale); Settings -> Integrations should show that and let them re-point or clear it.
