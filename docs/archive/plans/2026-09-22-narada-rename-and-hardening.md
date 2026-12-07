# Plan: Rename to Narada, fix real bugs, ship it properly

**Source:** live review by Claude Code on 2026-09-22 — read every source file, ran the existing 24-test suite (24/24 passed), inspected the running process with `lsof`. This is not speculative; every gap below was directly observed.
**Current location:** `~/.config/obsidian-pm-mcp/` (a git repo as of today — 2 commits, not yet pushed anywhere). No GitHub remote exists.
**Repo name going forward:** `narada` (or `narada-mcp` if you want to keep the MCP-server naming convention — pick one, use it everywhere, don't mix).

## What this tool is, for context

Three surfaces — a Swift menubar app, a Bun HTTP+SSE server on `:4040`, and an MCP stdio server — all read/write the same three markdown files (`00-PRD.md`, `01-Dashboard.md`, `02-Handoff.md`) per project in an Obsidian vault at `~/Library/Mobile Documents/iCloud~md~obsidian/Documents/My Projects/<name>/`. It's a shared status board + handoff relay so multiple coding agents (Claude Code, Antigravity/Gemini, Cursor, etc.) working on the same project can read where things stand and leave notes for whoever picks up next. The architecture is sound. The execution has real gaps, listed below in priority order.

## Global constraints

- This is a personal single-user local tool. Don't over-engineer: no multi-tenant auth system, no cloud database, no Electron rewrite. It's a menubar app + a local server. Keep it that way.
- Conventional commits. Feature branches, PRs into `main`, no direct pushes once the repo is public.
- Do not change the on-disk markdown format (`00-PRD.md` / `01-Dashboard.md` / `02-Handoff.md` with their existing frontmatter schema) without a migration — there may already be real project data written in the old format in the vault. Read `~/Library/Mobile Documents/iCloud~md~obsidian/Documents/My Projects/` first and confirm whatever's there still parses after your changes.
- The three existing entry points (CLI, HTTP bridge, MCP stdio server) must all keep working — Claude Code's MCP config already points at `run.sh` → `server.ts`, and rewriting the protocol without updating that registration will silently break an existing integration. If you rename files/paths, update `run.sh` and tell the user what changed in `~/.claude.json`'s `mcpServers.obsidian-pm` entry (it will need to move to `narada` as the key, with an updated `command` path).
- Full local test suite (`bun run test_suite.ts`) must show all green before any task is called done — it already covers CLI, HTTP, and SSE surfaces end-to-end and is a good regression harness. Extend it, don't replace it.

---

## Priority 0 — already fixed, verify it stays fixed

The HTTP bridge (`http-server.ts`) had no `hostname` set on `Bun.serve()`, so it was listening on `0.0.0.0:4040` — reachable by anything on the same WiFi/LAN with zero authentication, able to read and write the entire PM vault. This was patched (`hostname: "127.0.0.1"` added, committed as `fix: bind HTTP bridge to 127.0.0.1 only`). **Your task:** add a regression test to `test_suite.ts` that fails loudly if this ever regresses (e.g., assert the server rejects/can't be reached via the machine's LAN-facing IP, or at minimum assert `Bun.serve` is called with an explicit `hostname` by inspecting the source — a simple grep-based guard test is fine here, this doesn't need to be fancy).

## Task 1: Rename everything to Narada

**Scope — this touches every surface, be systematic, don't leave half-renamed artifacts:**

1. **Directory & repo:** move `~/.config/obsidian-pm-mcp/` → `~/.config/narada/` (or wherever the new repo root should live — your call, but pick one and be consistent). Update `run.sh`'s hardcoded path, and the Claude Code MCP registration in `~/.claude.json` (`mcpServers` key `obsidian-pm` → `narada`, `command` path updated).
2. **CLI binary:** `~/.local/bin/obsidian-pm` → `~/.local/bin/narada`. Keep a thin `obsidian-pm` shim that prints a deprecation notice and forwards to `narada` for one release, so nothing on the user's PATH breaks silently mid-migration — then it's fine to drop the shim later.
3. **Swift app:** `ObsidianPM` (bundle id `com.harshabalakrishnan.ObsidianPM`, app name `Obsidian PM`) → `Narada` (bundle id `com.harshabalakrishnan.Narada`). Rename `menubar-app/main.swift`'s window/menu title strings ("Cursor Agent Hub" subtitle especially — see Task 2, this is also a branding fix, not just a rename). New app bundle path `~/Applications/Narada.app`.
4. **HTTP bridge identity string:** `http-server.ts` line ~216 returns `"name": "obsidian-pm-http-bridge"` in its `/` and `/health` response — update to `"narada-bridge"`.
5. **All markdown templates** (`cli.ts`, `http-server.ts`, `server.ts` — see Task 3 for deduplication, do the rename in the shared module once you've extracted it, not three times) reference "PM" as a default agent name in a couple of places (`last_agent: "PM"`) — that's fine to keep as a role label, it's not a product name reference, leave it.
6. **Vault folder name** (`My Projects`) — leave as-is, it's user-facing Obsidian content unrelated to the tool's own name.
7. Grep the whole repo for `obsidian-pm`, `ObsidianPM`, `Obsidian PM` (excluding the actual Obsidian vault integration references, which correctly stay — Narada still writes *into* Obsidian) after finishing, confirm nothing stale remains except intentional "writes to your Obsidian vault" language in docs.

**Acceptance:** `narada list`, `narada init`, `narada progress`, `narada handoff` all work from a fresh terminal (PATH updated); the menubar app is named Narada with its own bundle id and launches as `~/Applications/Narada.app`; `curl 127.0.0.1:4040/health` reports `narada-bridge`; Claude Code's MCP connection still works after updating `~/.claude.json`.

---

## Task 2: Give it its own design identity, stop cloning Cursor's

**Finding:** `menubar-app/main.swift`'s `CursorTheme` struct literally uses Cursor-the-IDE's brand: `primary = NSColor(hex: "#f54e00")` commented `// Cursor Orange`, `primaryActive` commented `// Cursor Orange Pressed`, and the popover UI title in the screenshot reads "Cursor Agent Hub". `menubar-app/DESIGN.md` (21KB) is written *as* a description of Cursor's actual marketing site design system, not an original design for this tool. This isn't just a rename — right now the app cosmetically presents itself as an official Cursor product, which it isn't.

**Requirements:**
1. Design a distinct visual identity for Narada. It does not need to be complex — this is a menubar popover, not a marketing site. Keep the existing structural layout (card list, status badges, copy-context/copy-handoff buttons) since that's proven UX; replace the color/type tokens.
2. Suggested direction (not prescriptive — use your judgment, this is a small personal tool, don't overdesign it): something that nods to the Narada namesake without being literal or kitschy — think "a sage who carries messages between realms," which suggests warm ink/parchment neutrals with one saturated accent for active/live state, rather than Cursor's orange. Avoid gold-and-turquoise "generic mythology" clichés. Dark-mode-first is fine since it's already appearance-aware.
3. Rewrite `menubar-app/DESIGN.md` as this tool's actual design system (colors, type scale, component notes) — not a copy of Cursor's site. Keep it short; this is a 3-popover-states app, not a full product.
4. Update the menubar status icon (currently SF Symbol `cursorarrow.rays`) to something that doesn't read as literally "cursor" — a symbol suggesting relay/messaging/dispatch fits better (e.g. something in SF Symbols' `arrow.triangle.swap`, `envelope`, `antenna.radiowaves` families — pick what actually looks good at 15pt in the menubar, test it).

**Acceptance:** a screenshot of the popover next to the current one shows a visually distinct product, not a re-skinned Cursor. No `#f54e00` or "Cursor" branding string remains anywhere in the codebase or docs.

---

## Task 3: Kill the triplicated logic (this is where the real bugs live)

**Finding:** `cli.ts`, `http-server.ts`, and `server.ts` each independently reimplement: `getProjectsDir()`, `getProjectDir()` (path resolution + sanitization), `formatTimestamp()`, the markdown template strings for PRD/Dashboard/Handoff, and the frontmatter regex parsing. They have already drifted:
- `cli.ts`'s `getProjectDir()` validates for empty names, rejects `.`/`..`, and explicitly checks resolved paths stay inside the projects directory (path-traversal defense).
- `server.ts`'s `getProjectDir()` (used by the MCP stdio surface — the one Claude Code actually calls) does **none of that**. It's a bare `sanitized = projectName.trim().replace(/[\/\\:]/g, "-")` with no traversal check at all. A malicious or buggy `projectName` argument reaching the MCP tool could escape the projects directory. This needs the same guard `cli.ts` and `http-server.ts` already have.
- `cli.ts` and `server.ts` use plain `fs.writeFileSync`; `http-server.ts` uses an atomic write-then-rename helper (`atomicWriteFileSync`). The two non-atomic paths risk a corrupted markdown file if the process dies mid-write while iCloud is also syncing the same file.

**Requirements:**
1. Extract a shared module — `lib/vault.ts` or similar — containing: path resolution + traversal-safe `getProjectDir()`, `formatTimestamp()`, `atomicWriteFileSync()`, the markdown template generators (PRD/Dashboard/Handoff), and the frontmatter parsing/patching regexes. All three entry points (`cli.ts`, `http-server.ts`, `server.ts`) import from it. Zero duplicated logic left.
2. This single change fixes the `server.ts` path-traversal gap and the non-atomic-write inconsistency simultaneously, by construction — don't patch the three files separately, extract and let all three inherit the fix.
3. Add unit tests for the shared module directly (traversal rejection, timestamp format, atomic write survives a simulated interrupt) rather than only the existing end-to-end tests.

**Acceptance:** `grep` for the markdown template strings finds them defined exactly once. `server.ts`'s path handling passes the same traversal-rejection test `cli.ts` already has (extend `test_suite.ts`'s existing "CLI Security: Directory traversal is rejected" pattern to also hit the MCP surface, or add a unit test directly against the shared module).

---

## Task 4: Clean up the Swift app's dead code and missing build

**Findings:**
- `menubar-app/ObsidianPMApp.swift` (814 lines) is a full legacy implementation with its own `AppDelegate` and `@main` entry point. It is **not** what's actually running — `menubar-app/main.swift` (1504 lines) is the real entry point (Swift's special top-level-code-in-`main.swift` convention, confirmed by its trailing `NSApplication.shared` / `app.run()` block). The two files would not even compile together (duplicate `AppDelegate`, duplicate `@main`/`main.swift` entry). `ObsidianPMApp.swift` is stale and needs to be deleted, not renamed.
- There's a `menubar-spm/` SwiftPM package sitting alongside, separate from how the actual shipped binary is built. Nothing in the repo documents how `menubar-app/ObsidianPM` was actually compiled (no `build.sh`, no `Makefile`, no `Package.swift` at the `menubar-app/` level). Figure out which build approach is the real one going forward — either commit to raw `swiftc menubar-app/main.swift -o ObsidianPM` in a checked-in `build.sh`, or properly migrate to the `menubar-spm` SwiftPM package as the single source of truth (recommended — it's the standard, reproducible path) and delete `menubar-app/main.swift` once ported, rather than maintaining both indefinitely.
4. Whichever you choose, add a checked-in build script and document it in `README.md` so a rebuild is one command, not tribal knowledge.

**Acceptance:** one documented, scripted build path exists; the dead legacy Swift file is gone; running the build script from a clean clone produces a working `Narada.app`.

---

## Task 5: Auto-launch and self-healing

**Finding:** the bridge only runs while the menubar app is open, and the menubar app only runs if manually launched — there's no Login Item registration. If it's not running, any agent hitting `:4040` gets connection-refused with no diagnostic. There's also no equivalent of `narada doctor` to self-check (is the bridge port free/bound correctly, does the vault path exist, is `bun` on the expected path).

**Requirements:**
1. Register Narada as a Login Item (macOS `SMAppService` on modern macOS — don't use the deprecated `SMLoginItemSetEnabled`) with a Settings toggle to opt in/out, off by default unless the user explicitly wants it always running — ask them, don't silently add a login item.
2. Add a `narada doctor` CLI command: checks bridge reachability on `127.0.0.1:4040`, confirms it's *not* reachable on a LAN-facing interface (regression guard for Priority 0), confirms the vault path exists and is writable, confirms `bun` is resolvable at the hardcoded path, reports pass/fail per check.

**Acceptance:** `narada doctor` runs and reports a clean bill of health on this machine; Login Item toggle works and is off by default.

---

## Task 6: Publish to GitHub + CI

**Requirements:**
1. Create a **private** GitHub repo (`harshabala/narada` or similar — match the user's existing naming, check `gh repo list harshabala` for convention) unless the user tells you otherwise when you get to this step — this contains personal project-status data patterns and local machine paths in its test suite, private-by-default is the safe call.
2. Push the existing git history (already initialized locally with 3 commits as of this plan) plus everything from Tasks 1–5.
3. GitHub Actions CI: on every PR and push to `main` — `bun install`, `bun run test_suite.ts` (needs the bridge running; either start it as a background step before the test job or teach `test_suite.ts` to skip/report clearly when no menubar app is present in CI — CI has no macOS menubar, so the "AppKit: ObsidianPM/Narada process is actively running" checks in the current suite need to be conditional/skipped in CI, not hard-fail). Also run `swiftc -typecheck` (or `swift build` if you migrated to SwiftPM per Task 4) on the Swift sources so a broken Swift build fails the PR, since there's currently zero CI validation of the Swift side at all.
4. Branch protection on `main`: require the CI check to pass before merge.

**Acceptance:** repo is live on GitHub (private), CI runs on every PR, a deliberately broken PR (e.g. a syntax error in `main.swift`) is caught by CI before merge.

---

## Task 7: Features it should have but doesn't

Pick and scope these with the user before building — this is a wishlist grounded in real gaps observed in the current tool, not a mandate to build all of it blind:

1. **Concurrent-write safety across agents.** Right now two agents (say, Claude Code via MCP and Antigravity via the CLI) could both call `progress` on the same project within the same second and race on the read-modify-write of `01-Dashboard.md`. There's no locking. Worth a simple file-lock (even an advisory lockfile) around the read-modify-write in the shared module from Task 3.
2. **A "stale handoff" signal.** If a handoff has sat `AWAITING` for days, the dashboard doesn't surface that — it looks identical to a fresh one. A simple age indicator (in the menubar card, and in `narada list`) would make the tool more useful as an actual PM layer, matching its purpose.
3. **Project archiving.** `completed` is a status value but nothing removes a finished project from the active list — the menubar app will show completed projects forever alongside active ones. An archive action (move the project folder to a `My Projects/.archive/` subpath, filtered out of listings) would keep the hub relevant.
4. **Agent identity beyond a free-text string.** `agentName` is whatever string the caller sends — no validation, no canonical set (you'll get "Claude Code", "claude-code", "Claude" all referring to the same thing over time, fragmenting the activity feed). A small enum/known-agents list with free-text fallback would make the dashboard read more cleanly over months of use.
5. **A way to see this across all your projects at once**, not just one at a time — given you said you plan to roll this out to every repo you work on, the current menubar list already does this reasonably well, but there's no aggregate view of "what's blocked across all my projects right now." Worth a simple filter/sort by status in the popover (blocked/needs-review projects surfaced first) rather than the current alphabetical-with-in-progress-first sort.

Don't build all five blind — confirm scope with the user first once Tasks 1–6 are done and this is live on GitHub; this section is intentionally a menu, not a spec.
