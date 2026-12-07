# Plan: Narada to 10/10 (instruction package for Grok)

**Repo:** `~/.config/narada` (github.com/harshabala/narada, private)
**Branch:** create `feat/path-to-10` off `main`. One PR per task below, not one giant PR — merge and confirm CI green before starting the next task.
**Source of truth for Tasks 2–5:** `docs/plans/2026-09-22-enforced-adoption-and-memory.md` in this repo. That document has the full requirements, acceptance criteria, and sequencing rationale for those four tasks — this package restates the essentials so you don't have to context-switch, but if anything here is ambiguous, that file is the tie-breaker, not this one.

## Read this before you start anything

Task 1 of that plan (`narada adopt`) already shipped — a git `post-commit` hook now auto-logs every commit to Narada with zero agent involvement, and a `pre-push` hook warns on a stale handoff. **Before you write any code, run `narada adopt ~/.config/narada Narada` yourself** (it's idempotent, safe to re-run) so your own commits on this task show up in the Narada dashboard automatically. This is not optional — it's the entire point of Task 1, and the incident that prompted this plan was exactly an agent (not you, a prior session) doing 5 real commits on a different repo with zero visibility into Narada. Don't repeat it here.

Narada is a **personal single-user local tool**, not a product with external users. "10/10" here does not mean acquiring users or revenue — there's no market-timing or monetization dimension. It means: every one of the three entry points (CLI, HTTP bridge, MCP server) does what it claims, nothing rots silently, and the two surfaces the user actually looks at with their eyes — the menubar popover and the CLI output — feel like they were built with care, not just correctness. Be honest about that split:

- **Correctness bar (Tasks 2–5):** QMD memory search actually returns historical results, snapshots actually render inline in Obsidian, notifications actually fire once and don't spam, the vault actually recovers from a corrupted write via `git checkout`. Each task below has a concrete acceptance test — don't call a task done until you've run it yourself and seen it pass, not just written code that should pass it.
- **Craft bar (Task 6):** the menubar popover and CLI output should not look or read like a first draft. This is scored by inspection, not a test suite — see Task 6.

## Global constraints (unchanged from prior Narada work)

- Personal single-user local tool. No cloud services, no multi-tenant anything, no telemetry.
- Conventional commits, PRs, CI must stay green: `bun test lib/vault.test.ts && bun run test_suite.ts` (18 unit + 27 e2e tests) plus `swift build --package-path menubar`.
- Don't touch the existing markdown schema (`00-PRD.md`/`01-Dashboard.md`/`02-Handoff.md`) without a migration — read what's actually in the vault first (`~/Library/Mobile Documents/iCloud~md~obsidian/Documents/My Projects/`).
- All three entry points (CLI, HTTP bridge, MCP stdio server) stay in sync — they already share `lib/vault.ts`. Extend that module; do not fork logic into any one entry point again (this exact duplication was already cleaned up once — see `6c13844` in git log — don't reintroduce it).
- Test everything you add. The existing 27-test e2e suite + `lib/vault.test.ts` unit tests are the bar; new features need the same coverage discipline (see the `adoptProject` tests already in `lib/vault.test.ts` for the expected shape: idempotency, "doesn't clobber existing content", path-traversal/error-path cases).
- The HTTP bridge binds `127.0.0.1` only — this has regressed once before (`abfa529`). `narada doctor` and the test suite both assert this. Never touch the `hostname:` argument to `Bun.serve` without re-reading that history.
- Every task ends with `narada progress Narada --status ... --summary ...` (this now also happens automatically per-commit via the Task 1 hook, but a session-level summary with real detail is still worth one manual call), and a `narada handoff --to "Claude Code" --summary ... --next-steps ...` when you stop for the day so the next agent has real narrative context, not just a commit list.

---

## Task 2: QMD integration — give Narada actual memory

**Why:** right now Narada is a live status board — three markdown files representing *current* state. Once a handoff gets archived or the activity feed scrolls past a few entries, there's no way to ask "what did we decide about X three weeks ago." [QMD](https://github.com/tobi/qmd) is a local hybrid search engine (BM25 + vector + LLM re-ranking, fully on-device) for exactly this.

**Requirements:**
1. Install QMD and point it at the vault root: `~/Library/Mobile Documents/iCloud~md~obsidian/Documents/`. Confirm it indexes existing project markdown — the archived `<details>` blocks in `02-Handoff.md` are exactly the history QMD should make searchable.
2. Register QMD as its own MCP server (it exposes `qmd_search`) alongside `narada` in MCP config — don't merge them into one server. Narada = current state + writes; QMD = historical search, read-only.
3. Add `narada search <query>` to the CLI that shells out to QMD if installed, falling back to a plain `grep -r` across the vault if it isn't. Don't hard-require QMD as a dependency.
4. Document the one-line setup in `README.md`.
5. Figure out whether QMD watches for file changes or needs periodic re-indexing. If the latter, hook a re-index into `http-server.ts`'s existing `fs.watch` debounce (it already watches the projects dir for SSE) — don't add a second watcher.

**Acceptance:** from a fresh session, `narada search "backup pricing decision"` (or an equivalent query against real archived content) surfaces the actual historical entry, not just current-state files. Paste the real command output into your handoff notes as evidence — don't just say "implemented."

---

## Task 3: Visual timeline — screenshots as agents build

**Why:** the explicit ask was to open a project's Obsidian note and watch the product evolve visually, not just read status text.

**Requirements:**
1. New command `narada snapshot <project-name> --image <local-path> --caption "<text>" [--agent <name>]`, available via CLI, HTTP bridge (`POST /api/snapshot`, multipart or base64 body — the bridge currently only handles JSON, add a real upload path), and MCP tool.
2. Storage: copy the image into `My Projects/<project-name>/screenshots/<timestamp>-<slug>.png`, keeping the vault self-contained. No external URLs that rot.
3. New `03-Timeline.md` per project — don't cram images into `01-Dashboard.md`, that's a live status view, not a scrollback log. Each `snapshot` call appends a dated entry with the image embed (`![caption](screenshots/...)`) and caption.
4. Document the pattern in the `narada adopt`-injected `AGENTS.md` snippet (in `lib/vault.ts`'s `agentsSnippet()`): "after a visible UI change, call `narada snapshot` so the PM can see it."
5. Cap image width on ingest (resize, don't store raw screenshots at full resolution) so this doesn't silently balloon the vault/iCloud sync.

**Acceptance:** call `narada snapshot Narada --image <path> --caption "menubar popover after Task 6 polish"` and open `03-Timeline.md` in Obsidian — the image renders inline with caption and timestamp.

---

## Task 4: Stale/blocked notifications

**Why:** the menubar already has a pull-based "Attention" filter (blocked + stale-handoff projects, see `needsAttention` / `.attention` case in `NaradaApp.swift`) — good, already shipped. Nothing tells you proactively.

**Requirements:**
1. When the bridge's file watcher detects a project's status flip to `blocked`, or a handoff crosses the existing staleness threshold (`isStaleHandoff` in `lib/vault.ts` — reuse it, don't reimplement), fire a macOS local notification (`UserNotifications` framework) from the menubar app.
2. Debounce/dedupe: notify once on state transition, not on every ~4s poll tick for the same still-stale item.
3. Add a Settings toggle next to the existing "Open Narada at login" option, default on.

**Acceptance:** manually flip a test project to `blocked` via `narada progress <name> --status blocked ...`, confirm a macOS notification fires within a few seconds, confirm it doesn't repeat-fire on the next poll cycle.

---

## Task 5: Give the vault its own version history

**Why:** iCloud syncs `My Projects/` but gives no reliable rollback if an automated write goes wrong (a bad regex replace corrupting a dashboard's frontmatter, for instance). No recovery path today beyond hoping iCloud's version cache has it.

**Requirements:**
1. `git init` the `My Projects/` directory specifically — not the whole Obsidian vault, which has unrelated personal notes outside Narada's concern. Scope this tightly.
2. Hook an auto-commit into the same write path every mutation already goes through (`atomicWriteFileSync` in `lib/vault.ts`) — after every successful write, `git add -A && git commit -m "auto: <project> <what changed>"` in that directory. Keep commits small and mechanical; this is a recovery log, not curated history.
3. Local-only version control — no remote, no GitHub. Purely so you can `git log`/`git diff`/`git checkout` your way out of a bad automated write.
4. Confirm a `.git` directory inside an iCloud-synced folder doesn't cause sync churn or conflicts — test this specifically before calling the task done, don't assume it's fine.

**Acceptance:** deliberately corrupt a test project's dashboard via a malformed API call, confirm `git log`/`git checkout` in `My Projects/` recovers the last-good version.

**Sequence this before Task 2/3** — you want write-safety in place before those start generating more automated writes (Task 3's snapshot writes to the vault; Task 2's search is read-only and doesn't need this first).

---

## Task 6: Design and craft pass across the entire product surface

**Why:** Tasks 2–5 add correctness. This task is the difference between "works" and "feels built with care" — the gap the user explicitly called out. Treat this as a real design review, not a lint pass.

**Method — use sub-agents, run them in parallel, one per surface, then reconcile:**
1. **Menubar popover** (`menubar/Sources/Narada/NaradaApp.swift`, ~1080 lines, SwiftUI: `HubView`, `HeaderBar`, `FilterBar`, `ProjectCard`, `StatusBadge`, `MetaChip`, `ActionButton`, `IconButton`, `EmptyVault`, `EmptyFilter`, `FooterBar`, `NewProjectSheet`). Audit for: spacing/alignment consistency across cards, color/contrast in both light and dark menu bar modes, empty-state copy quality, whether the "Attention" filter and stale/blocked badges are visually legible at a glance not just technically present, animation smoothness on popover open/close and card state transitions, whether long project names or long status text truncate gracefully. Fix what you find directly in the SwiftUI views — don't just list findings.
2. **CLI output** (`cli.ts`). Audit every command's stdout for: consistent formatting (the current mix of plain `console.log` calls has no shared style — decide on one and apply it everywhere), whether error messages tell the user what to do next or just what broke, whether `narada list`/`narada doctor` output is scannable at a glance for someone running it daily. Don't add a heavy CLI framework dependency for this — plain, disciplined formatting is enough for a personal tool.
3. **README and generated docs** — `README.md`, and the `AGENTS.md`/`CLAUDE.md`/`GEMINI.md` snippet generated by `agentsSnippet()` in `lib/vault.ts`. Confirm the README documents every command that now exists (`adopt`, `search`, `snapshot`, whatever Tasks 2–4 added) with a real example, not a stub. Confirm the injected agent-instructions snippet reads as authoritative and unambiguous to an agent seeing it cold, not just to you having written it with full context.
4. **HTTP bridge error surface** (`http-server.ts`) — confirm every error path returns a JSON body with an actionable `error` message and the right status code, not a raw stack trace or a bare 500.

**Bar for "done" on each surface:** would a stranger opening this for the first time (a future agent, or the user six months from now) understand what they're looking at and what to do next, without asking anyone. If you have to explain it, it's not done.

**Constraints specific to this task:**
- Motion in the menubar app should stay fast and subtle — this is a utility popover checked several times a day, not a marketing site. No animation over ~250ms, nothing that delays the user getting information they came for.
- Don't redesign the information architecture (card layout, filter categories, the three-file-per-project model) without a strong reason — this task is about polish and legibility, not a rewrite. If you think the IA itself is wrong, say so in your handoff instead of unilaterally changing it.
- Every visual change to the menubar app: take a screenshot before and after, and log it via `narada snapshot` (Task 3, so sequence this after Task 3 ships) so the change is visible in `03-Timeline.md` without the user having to open the app themselves.

**Acceptance:** no automated test for this one — it's reviewed by inspection. Before calling it done, write a short before/after summary per surface in your handoff (`narada handoff --summary ...`) naming the specific things you changed and why, not "improved UI."

---

## Sequencing

1. Task 5 first (cheap, low-risk, you want write-safety before Task 2/3 start generating automated writes).
2. Task 2 and Task 3 in parallel — independent surfaces (search vs. image capture).
3. Task 4 (depends on the existing staleness/blocked-detection logic, lowest risk, purely additive).
4. Task 6 last, and only after Task 3 has shipped (so snapshot-logging of your own UI changes actually works) — but you can and should start noticing craft issues on every surface as you touch it in Tasks 2–5; fix small things inline as you go rather than saving literally everything for one final pass. Task 6 is for the systematic sweep, not a license to ignore quality until the end.

## Definition of done for this plan

Not "every task technically compiles." The real bar: **you ran the acceptance test for each task yourself and saw it pass with real data**, not synthetic happy-path data you constructed to make it pass. Task 6 additionally requires that the menubar popover and CLI output would not embarrass you if the user pulled them up in front of someone else. If a task isn't there yet, say so plainly in the handoff rather than marking it complete — an honest "80% done, here's what's left" is worth more than a false "done" that the user discovers is broken next week.
