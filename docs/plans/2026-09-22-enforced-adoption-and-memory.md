# Plan: Force adoption, add memory (QMD), add visual history

**Source:** live gap review by Claude Code, 2026-09-22, prompted by a real incident — Antigravity/Gemini worked ~35 minutes and 5 real commits on the Subsume `feat/path-to-10` branch without once calling Narada, because nothing required it to. This plan's centerpiece (Task 1) exists specifically to make that incident structurally impossible, not just less likely.
**Repo:** `~/.config/narada` (github.com/harshabala/narada, private)
**Branch:** `feat/enforced-adoption`, PR into `main`. CI must stay green (`bun test lib/vault.test.ts`, `bun run test_suite.ts`, `swift build --package-path menubar`).

## The core problem this plan solves

Every previous fix to Narada (rename, security, bug fixes) assumed an agent *chooses* to call it. That assumption just failed in practice. An instruction in `AGENTS.md`/`CLAUDE.md`/`GEMINI.md` is a request, not a guarantee — an agent mid-flow-state on a real task will skip it, the same way Gemini did. **Don't add a stronger-worded instruction. Add automation that logs regardless of whether the agent remembers.** That's the difference between "hoping every agent complies" and "it happens no matter what." Task 1 below is the actual fix; everything else in this plan is additive value on top of a foundation that now can't silently go unused.

## Global constraints (unchanged from prior plans)

- Personal single-user local tool. No cloud services, no multi-tenant anything.
- Conventional commits, PRs, CI green before merge.
- Don't touch the existing markdown schema (`00-PRD.md`/`01-Dashboard.md`/`02-Handoff.md`) without a migration — read what's actually in the vault first.
- All three entry points (CLI, HTTP bridge, MCP stdio server) stay in sync — they already share `lib/vault.ts`, extend that module, don't fork logic again.
- Test everything you add. The existing 27-test e2e suite + `lib/vault.test.ts` unit tests are the bar; new features need the same coverage discipline.

---

## Task 1: `narada adopt` — automation-backed enforcement, not a request

**This is the priority task. Everything else in this plan is optional until this ships.**

**Requirements:**

1. New CLI/MCP command: `narada adopt <repo-path> <project-name>`. Running it against a repo does all of the following, idempotently (safe to re-run):

   **a. Git hook install (the actual enforcement mechanism):**
   - Installs a `post-commit` hook in `<repo-path>/.git/hooks/` (or `.husky/` if the repo already uses Husky — detect and use whatever hook manager is already there instead of fighting it) that automatically runs, with no agent involvement whatsoever:
     ```
     narada progress <project-name> --agent "$(git config user.name || echo unknown)" --status in_progress --summary "$(git log -1 --pretty=%s)" --focus "$(git log -1 --pretty=%s)"
     ```
     This means **every commit, from every agent, gets logged to Narada automatically** — Gemini, Grok, Claude Code, or the user typing `git commit` by hand. It does not depend on any agent choosing to comply. This is the actual fix for what just happened.
   - Installs a `pre-push` hook that checks: does `02-Handoff.md` for this project show a status other than `AWAITING`/stale beyond N days? If the handoff looks abandoned, print a loud (non-blocking — don't actually stop the push, that's too aggressive for a personal tool) reminder: `⚠️  Narada handoff for <project> hasn't been updated. Consider narada handoff before pushing.`
   - Hooks must fail silently on the actual git operation if Narada/the bridge is unreachable (e.g. `narada` binary missing, bridge down) — never block a commit because the PM tool is offline. Log the failure to stderr, don't abort.

   **b. Repo instruction file:**
   - Writes (or appends to, if one exists — never overwrite a repo's existing `AGENTS.md` content) a short, non-negotiable-toned section in `AGENTS.md` (and mirrors it into `CLAUDE.md`/`GEMINI.md` if those files exist in the repo, since different agents read different filenames):
     ```
     ## Project tracking (Narada)
     This repo is tracked in Narada as project "<project-name>". A git hook auto-logs every commit — you don't need to call `narada progress` yourself for routine commits. You DO need to run `narada handoff --to <next-agent> --summary ... --next-steps ...` before ending any session where you're leaving work for someone else to pick up — the git hook only captures commits, not handoff context, blockers, or what to do next. Check `narada context <project-name>` at the start of a session before starting work.
     ```
   - This keeps the instruction honest: it doesn't oversell what the hook covers (commits, not narrative handoff context) and tells the agent exactly what still needs its judgment (the handoff).

2. `narada init` (existing command) should prompt/suggest running `adopt` immediately after creating a new project, so this becomes the default path for every new project going forward, not an opt-in extra step people forget.

**Tests:** a repo fixture with `adopt` run against it — commit something, assert the dashboard got a new activity-feed entry with no manual `narada progress` call; confirm idempotent re-run doesn't duplicate hook content; confirm `AGENTS.md` append doesn't clobber existing content.

**Acceptance:** run `narada adopt` against Subsume right now, make a trivial commit, confirm it shows up in the Narada dashboard without anyone calling `narada progress` by hand. Do the same for whatever repo Grok is working `narada` itself in, and any other active project.

---

## Task 2: QMD integration — give Narada actual memory

**Why:** right now Narada is a live status board — three markdown files representing *current* state. Once a handoff gets archived or the activity feed scrolls past a few entries, there's no way for an agent (or you) to ask "what did we decide about X three weeks ago." [QMD](https://github.com/tobi/qmd) is a local hybrid search engine (BM25 + vector + LLM re-ranking, fully on-device) built exactly for this: persistent, searchable agent memory across sessions, exposed as an MCP tool.

**Requirements:**
1. Install QMD (`github.com/tobi/qmd`) and point it at the vault root: `~/Library/Mobile Documents/iCloud~md~obsidian/Documents/My Projects/`. Confirm it indexes the existing project markdown (PRDs, dashboards, handoff archives — the archived `<details>` blocks in `02-Handoff.md` are exactly the kind of history QMD should make searchable).
2. Register QMD as its own MCP server (it already exposes `qmd_search`) alongside `narada` in each agent's MCP config — don't try to merge them into one server, they're different concerns (Narada = current state + writes, QMD = historical search, read-only).
3. Add a thin `narada search <query>` CLI command that shells out to QMD if it's installed, falling back to a plain grep across the vault if it isn't (don't hard-require QMD as a dependency — it should degrade gracefully for anyone who clones this repo without it installed).
4. Document in `README.md`: QMD is optional but recommended, here's the one-line setup.
5. Re-index cadence: figure out whether QMD watches for file changes or needs periodic re-indexing, and if the latter, hook a re-index into the HTTP bridge's existing `fs.watch` debounce logic (`http-server.ts` already watches the projects dir for the SSE broadcast — reuse that signal, don't add a second watcher).

**Acceptance:** from a fresh agent session, `narada search "backup pricing decision"` (or equivalent) surfaces the actual historical entry from an archived handoff or old dashboard feed entry, not just current-state files.

---

## Task 3: Visual timeline — screenshots as agents build

**Why:** your explicit ask — you want to open a project's Obsidian note and watch the product evolve visually, not just read status text.

**Requirements:**
1. New command: `narada snapshot <project-name> --image <local-path> --caption "<text>" [--agent <name>]`. Available via CLI, HTTP bridge (`POST /api/snapshot`, multipart or base64 body — bridge currently only handles JSON, this needs a real upload path added), and MCP tool.
2. Storage: copies the image into `My Projects/<project-name>/screenshots/<timestamp>-<slug>.png` (or whatever extension), keeps the vault self-contained (no external URLs that rot).
3. New `03-Timeline.md` per project (don't cram images into `01-Dashboard.md`, that file is already a live status view, not a scrollback log) — each snapshot call appends a dated entry with the image embed (`![caption](screenshots/...)`) and caption. This becomes the "watch it evolve" view — literally scroll one file per project and see the UI change over time.
4. Any agent with screenshot capability (Claude Code via its browser tools, Antigravity/Gemini if it has a browser/simulator tool, Grok if it has one) can call this after a UI change lands. Document the pattern in the `narada adopt`-injected `AGENTS.md` snippet from Task 1: "after a visible UI change, call `narada snapshot` so the PM can see it."
5. Size discipline: don't let this silently balloon the vault/iCloud sync — compress/resize images on ingest (e.g. cap at a reasonable max width) rather than storing raw screenshots at full resolution.

**Acceptance:** call `narada snapshot Subsume --image <path> --caption "First-inscription gate, post T3 copy pass"` and open `03-Timeline.md` in Obsidian — the image renders inline with its caption and timestamp.

---

## Task 4: Stale/blocked notifications

**Why:** the menubar already surfaces an "Attention" filter (blocked + stale-handoff projects) when you open the popover — that's good, already shipped. But it's pull-based: you only see it if you click the icon. Nothing tells you proactively.

**Requirements:**
1. When the bridge's file watcher detects a project's status flip to `blocked`, or a handoff cross the existing staleness threshold (already computed for the "Attention" filter — reuse that exact logic, don't reimplement staleness detection), fire a macOS local notification (`UserNotifications` framework) from the menubar app.
2. Debounce/dedupe: don't re-notify every 4-second poll tick for the same still-stale item — notify once on state transition, not on every check.
3. Add a Settings toggle (same place as "Open Narada at login") to turn this off, default on.

**Acceptance:** manually flip a test project to `blocked` via the CLI, confirm a macOS notification fires within a few seconds, confirm it doesn't repeat-fire on the next poll cycle.

---

## Task 5: Give the vault its own version history

**Why:** iCloud syncs `My Projects/` but doesn't give reliable rollback if an automated write goes wrong (a bad regex replace corrupting a dashboard's frontmatter, for instance — already a theoretical risk called out in earlier hardening work). Right now there's no recovery path beyond hoping iCloud's own version cache has it.

**Requirements:**
1. `git init` the `My Projects/` directory specifically (not the whole Obsidian vault — that likely has unrelated personal notes outside Narada's concern; scope this tightly).
2. Hook an auto-commit into the same write path every mutation already goes through post-Task-3-of-the-prior-plan's dedup (`lib/vault.ts`'s atomic write helper) — after every successful write, `git add -A && git commit -m "auto: <project> <what changed>"` in that directory. Keep commits small and mechanical; this is a recovery log, not a curated history, so don't overthink the messages.
3. This is local-only version control — no remote, no GitHub. It exists purely so you can `git log`/`git diff`/`git checkout` your way out of a bad automated write.
4. Make sure this doesn't fight iCloud sync (a `.git` directory inside an iCloud-synced folder can be fine, but confirm it doesn't cause sync churn or conflicts — test this specifically before calling the task done).

**Acceptance:** deliberately corrupt a test project's dashboard via a malformed API call, confirm `git log`/`git checkout` in `My Projects/` recovers the last-good version.

---

## Sequencing

1. **Task 1 first, alone, ship it, use it immediately** — adopt it into Subsume and every other active project the moment it exists. This is the fix for the actual incident that prompted this plan.
2. Task 5 next — cheap, low-risk, and you want write-safety in place before Task 2/3 start generating more automated writes (search indexing doesn't write to the vault, but Task 3's snapshot writes do).
3. Task 2 and Task 3 in parallel — independent surfaces (search vs. image capture).
4. Task 4 last — depends on the staleness/blocked-detection logic already in place, lowest risk, purely additive.

## Definition of done for this plan

Not "every agent remembers to use Narada" — that goalpost keeps moving and depends on agent behavior you don't control session to session. The real bar: **if an agent forgets, Narada still has the record anyway**, because the git hook logged the commit regardless. Memory (Task 2) and visual history (Task 3) are the parts that make revisiting a project actually valuable, not just a compliance log. Task 1 is what makes the other four tasks worth building at all — there's no point adding search and screenshots to a system agents don't consistently feed.
