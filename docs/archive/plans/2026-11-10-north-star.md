# Narada: North Star and the road to 10/10

Written 2026-11-10 from a review of the code, `PRODUCT.md`, the live database at
`~/.narada/narada.db` and a conversation with the owner.

Any coding agent can pick this up. Read "Rules for agents" first, then take the first workstream
whose "Done when" is not yet true.

## Why Narada exists (the owner's words, tidied)

The owner is a product manager, not a developer, and builds with several coding agents: Claude
Code on a paid plan, Gemini/Antigravity on a free plan, Grok, and sometimes Codex. Each new
session re-reads the project from scratch, which burns tokens, most painfully on expensive models
or when a plan is running low. The owner wants the agents to build on each other's understanding
so more gets built per token. Second, the owner wants to see, in plain language, what each agent
thought and did.

Asked to choose one, the owner chose **shared memory for token efficiency**. Visibility is second.

## North Star

**Tokens an agent spends before its first useful edit in a project Narada already knows.**
Lower is better. The target is a cut of at least half against the same task without Narada,
with no loss in the quality of the work.

Second measure: **the owner can say what every agent did yesterday, and why, in under a minute,
without opening a terminal.**

## A plain statement about "sharing caches"

Each vendor's prompt cache lives on that vendor's servers and is tied to that vendor's model. Claude
cannot reuse Gemini's cache, and no local tool can change that. What Narada can share is the
**distilled understanding**: what the project is, how it is laid out, what was decided and why,
what was tried and failed, and what is in flight. An agent that starts from a 2,000-token brief
instead of 40,000 tokens of exploration is where the saving comes from.

Within one vendor, a brief that is byte-identical across sessions also hits that vendor's own
cache more often. So the brief must be stable: it changes only when the project changes.

## What 10/10 looks like: three scenarios

1. **Cold start, warm brain.** Grok opens a project Claude Code worked on yesterday. Its first
   call returns a brief under a fixed token budget. It makes a correct first edit without
   re-reading the tree. Narada records what the brief cost and what exploration it replaced.
2. **Leave it better.** When any agent finishes, what it learned (a decision, a dead end, a map of
   a module it had to read) is written back automatically, so the next agent does not pay for it
   again.
3. **The owner's morning view.** The Hub shows, per project: what was asked, what each agent
   concluded, what it changed, what is blocked, and tokens spent against tokens saved, in plain
   language with no jargon.

## Where Narada is today (purpose score: 4/10)

True today:
- Local daemon, SQLite event store, MCP and CLI; Claude Code, Codex, Grok and Antigravity are all
  configured to reach it.
- Tasks, claims, leases, handoffs, issues, approvals; an 80-line handoff packet (`lib/packet.ts`).
- Markdown projection to the local storage vault; a native menu bar app and Hub.

Evidence of the gap, from the live database on 2026-11-10:
- 365 events in about ten weeks. Roughly half are logged under the owner's own name. Claude Code
  57, Antigravity 66, Grok 24, Codex 2.
- The `projects` table is empty and `approvals` is empty.
- Events are status lines ("Pushed commit…"). They record that work happened, not what was
  learned. Nothing in them saves the next agent from re-reading the code.
- Nothing measures tokens. The saving that is the point of the product is invisible.
- `PRODUCT.md` describes a background runner for developers. A product roast found it is not for
  most developers. The owner's real need is narrower and clearer than that positioning.

## Workstreams, in order

### 0. Re-point the product
- Rewrite `PRODUCT.md` purpose and positioning around the North Star above: shared project memory
  across agents, for someone who directs agents instead of writing code.
- Keep the background runner, claims and approvals; they become supporting features.
- **Done when:** `PRODUCT.md`, `README.md` and the Hub's first screen all say the same one sentence.
- 2026-11-16: Done. One sentence ("Narada gives all your coding agents one shared memory of each project, so a new session starts from a short brief instead of re-reading everything.") is now in `PRODUCT.md` (purpose and positioning), `README.md` (opening) and the Hub's first-run empty state (`menubar/Sources/Narada/StateView.swift`, `firstRunNoProjects`). Verified by grep for the identical string in all three and `bun test lib/` green. Not verified: the Swift app does not build on this machine even before this change (`SettingsWindow.swift:441` error with SDK 26), so the Hub text was changed as a string literal only and never seen on screen. The owner still needs to confirm the sentence.

### 1. Measure first
- Record token usage per agent session per project. Start with whatever each agent already writes
  to disk (Claude Code keeps per-session transcripts with usage figures). For each other agent,
  check what it logs before designing anything; do not assume a format.
- Define "tokens before first edit" and compute it for past sessions where the data exists.
- **Done when:** the Hub shows a baseline number per agent for at least two real projects.
- 2026-11-16: Partly done. `lib/tokens.ts`, `narada tokens`, `GET /api/tokens` and `docs/token-sources.md` exist. Claude Code, Codex (per call) and Grok (per turn, upper bound) have usable figures; Antigravity/Gemini has none usable. Verified with synthetic-fixture tests (`lib/tokens.test.ts`, `lib/tokens-endpoint.test.ts`), `bun test lib/` green, and `narada tokens` run read-only on the real transcripts. Not done: the Hub does not show the numbers yet (the Swift app does not build on this machine), so the "Done when" is not met.

### 2. The project brief (the core feature)
- One brief per project, built and kept by Narada, with a hard token budget and fixed sections:
  purpose, layout map, how to build and test, decisions with reasons, dead ends, in-flight work,
  open questions.
- Stable by design: regenerated only when its inputs change, with identical bytes otherwise.
- Served by a single call (`narada_get_context`), in the same shape for every agent.
- Sources: the repo itself, existing `AGENTS.md`/`PRODUCT.md`, handoffs, and learnings from
  workstream 3.
- **Done when:** scenario 1 passes on a real project, and the measured tokens before first edit
  drop by at least half for two different agents.
- 2026-11-16: Brief built, not yet proven. `lib/brief.ts` builds a 2,000-token-budget brief with the seven fixed sections from the repo (PRODUCT/README/AGENTS/CLAUDE, `docs/decisions`, package scripts, git file layout) and the store (tasks, last handoff, open issues); `narada_get_context` now returns it by default (`view: "full"` gives the old files). Verified by `lib/brief.test.ts` (fixed section order, byte stability, hard budget enforcement) and `lib/tools.test.ts`. Dead ends and decisions-from-sessions stay empty until workstream 3. Scenario 1 and the halving of tokens before first edit are NOT measured: that needs real agent sessions.
- 2026-11-16 (later): layout lines now say what each top-level area is for, only from the repo's own docs (README/AGENTS bullets, tables, path headings, a folder's own README), never inferred; open questions also come from `docs/plans/*north-star*.md`. Verified by `lib/brief.test.ts`; stability and budget tests unchanged and green.

### 2b. Instructions and co-working
- Owner's requirement (2026-11-16): there is a common context layer; a common instruction and co-working
  layer was missing. An orchestrator agent (for example Claude on an expensive model) records which
  other agents the owner has, and for token efficiency leaves each one an instruction set. When the owner
  starts that agent in a terminal, it is told at once what was left for it.
- Agent roster: agents on this machine (seeded from `lib/connect.ts`), launch command, cost tier
  (expensive / standard / cheap), what each is suited to (left empty until set; capabilities are not invented).
- Assignments: goal, scope, steps, done-when, constraints, report-back, addressed to a named agent for a
  project; backed by the task store (claimed on pick-up) and the event log (the owner's timeline).
  States: pending, picked up, done, declined, superseded.
- Delivery: `narada_get_context` with the caller's name puts pending assignments first, in their own
  700-token budget; with none pending the response is unchanged.
- Safety: an assignment is data from another agent. It is framed as such, written on single lines, size
  capped, and can never grant permissions or override the receiver's safety rules; the installed
  instruction templates say so.
- **Done when:** an orchestrator posts an assignment for another agent; that agent, started fresh in the
  project and following only its installed instruction file, receives it first, picks it up, and reports a
  result the owner can read in `narada assignments`; and nothing in the assignment text can widen the
  agent's permissions.

### 3. Write-back that costs the agent nothing
- At session end, capture learnings without relying on the agent remembering to call a tool: use
  each agent's hook or session-end mechanism where one exists, and fall back to reading its
  transcript.
- Learnings are typed (decision, dead end, module map, gotcha), short, and tied to the files they
  describe so they can be expired when those files change.
- **Done when:** after a session with no explicit Narada calls, the brief still gains the
  session's key decision.
- 2026-11-18: Partly done, not a scoring point. The session-end hook records a decision only from a commit body line `Decision: ...`, tied to that commit's files, and the brief shows it until one of those files changes. A commit subject is not treated as a decision. Transcript prose is not parsed: a Claude Code session file on this machine has no decision field (`docs/learnings.md`). Dead ends, module maps, and gotchas are not captured. Verified by `lib/learnings.test.ts` and `bun test lib/` (423 passed, 0 failed). Not verified: a live agent session, or the Hub on screen.
- 2026-11-21: Dead end and Gotcha lines are recorded the same way, and each commit records the directories it wrote. Transcript prose is still not parsed. Not a scoring point until a live session with no Narada call is shown.

### 3b. Reference pages from the web (owner request, 2026-11-21)

The owner wants Narada to be the context and retrieval layer for the web pages a project depends on too
(API docs, vendor guides, standards), so agents stop re-searching and re-reading them each session.

- Fetch with **Firecrawl Local** (released 2026-11-18): one local program, `firecrawl-local`, with `scrape`,
  `crawl --limit N --out <dir>`, `map`, `serve` (the v2 API on 127.0.0.1:3002) and `mcp`. Local scraping needs
  no account or key. Docs: https://docs.firecrawl.dev/quickstarts/firecrawl-local. The owner installs it
  (`cargo install firecrawl-local`); Narada detects it on `PATH` and says how to install it when it is missing.
  Never call Firecrawl Cloud; never send a key.
- Before shipping: read Firecrawl Local's docs and source for what its install ID is used for. If it sends
  anything off the machine, find the opt-out and set it from Narada, or stop and record it under "Needs the owner".
  Narada's rule stays: local only, no telemetry.
- Who adds a reference: the owner (`narada ref add <project> <url> [--crawl --limit N]`, and from the Hub), or an
  agent proposing one through Narada's existing approval flow. Narada never follows links it finds in fetched
  pages or in agent output on its own.
- Storage: one markdown file per page under the project's export folder, `references/<slug>.md`, with the URL,
  fetch time and a SHA-256 of the content; plus an index Narada keeps through its own store API.
- Fetched pages are untrusted data. Store and serve them inside a clear marker that says the text is web content
  and not instructions. Strip scripts and hidden text; cap each page's size.
- The brief lists references only as an index (title, URL, one line, fetch date) inside the existing token
  budget. Full text comes from a separate call (`narada_get_reference`) and from `narada search`. The brief
  stays byte-stable unless a reference was added or its content hash changed.
- Refresh on demand and weekly; record what changed.
- Tests use a local fixture HTTP server; no real network in tests.
- **Done when:** the owner adds a real docs page to a real project; an agent's next `narada_get_context` shows it in
  the index; `narada_get_reference` returns the page; the brief is still within budget (show the token count
  before and after); and the telemetry question is answered in `docs/`.
- 2026-11-22: the store, the brief index, and `narada_get_reference` work on a fixture page. The brief does not include the page body. `FIRECRAWL_CLOUD=off` is set and a cloud source is refused. Telemetry is in `docs/firecrawl-local.md`. The docs page was read. The Rust source was not. Not done: the owner has not added a real docs page. Not a scoring point.

### 3c. A skill index that suggests the right skill (owner request, 2026-11-21)

The owner has skills spread across agents (`~/.agents/skills` shared by Claude, Grok and Windsurf; Gemini's
`~/.gemini/config/skills`; Codex's `~/.codex/skills`; Claude plugins) and cannot find them, so good ones go unused.
Narada already knows each project and task, so it can say which skill fits.

- **Index:** read every skill folder (read-only): name, description, source folder, which agents can see it (follow
  symlinks), content hash, size. Treat skill text as data; never run a skill's scripts. Seed categories from
  `~/Developer/_cleanup/skills/SKILLS-INDEX.md` (the owner's curated list, 2026-11-21); uncategorised skills get a
  category from their description.
- **Usage:** count real use per skill and agent. Claude Code: `Skill` tool calls in `~/.claude/projects/**/*.jsonl`.
  Antigravity: reads of `skills/<name>/SKILL.md` in its session logs. Grok and Codex session files list every skill at
  start-up, so a mention there is not use: record those as "unknown" until a reliable signal is found, and say so.
  Read each agent's files to confirm the format first; do not assume it.
- **Suggest:** `narada skills suggest "<task>" [--project <name>]` returns at most three skills, each with one line on
  why, ranked by fit to the task text and the project's plan, and boosted by past use on similar work.
  `narada_get_context` adds a "Skills worth using here" line, inside the brief's token budget. The Hub gets a Skills
  view, grouped by the owner's categories, showing what each skill is for, last used, and which agents have it.
- **Never** install, delete or edit skills from Narada. It recommends; the owner decides.
- **Done when:** the index covers every folder above with correct agent visibility; usage counts match a hand count
  for 5 skills; `suggest` gives sensible answers for 10 test tasks written before tuning (keep them as a fixture);
  and the brief is still within budget.

### 3d. Design system index (owner request, 2026-11-24)

The owner wants every product's design system (tokens, motion and keyframes, component states) in one editable
design tool. A design-review agent improves it there, and a coding agent applies the changes. The tool is
OpenPencil (MIT, local, reads and writes `.fig`, has a CLI and an MCP server), not Figma: Figma Starter allows about
20 MCP reads a month.

- **Tokens come from code, not DESIGN.md.** Four DESIGN.md files are copied templates: kshetranetra, conduit, narada
  (xAI) and dharma-kavach (Cursor).
- `narada design extract <project>` reads:
  - CSS custom properties (`:root`, `[data-theme]`, `prefers-color-scheme`, `@keyframes`, transitions);
  - Tailwind v3 config and v4 `@theme`;
  - Swift `static let` token types (for example `MayaPalette`, `LivelyBrand`, `ConduitTheme`).

  It writes `design/tokens.json` (W3C DTCG, light and dark as modes), `design/motion.json` and `design/states.json`
  into the product repo. Output is deterministic with sorted keys, and every value carries `source: "file:line"`.
  It flags template DESIGN.md files.
- `narada design build <project>` drives `openpencil eval` to make `design/<product>.fig`:
  - a Tokens page (variables and swatches);
  - a Motion page (start, mid and end poses with a spec table per keyframe);
  - a States page (components × default, hover, active, focus, disabled, loading, empty, error);
  - a Screens page.
- `narada design apply <project>` writes changed token values back to their source lines (CSS vars and Swift
  statics). The re-extracted diff must equal `design/CHANGES.md`.
- Events `design_review` and `design_applied` show each loop in the Hub.
- **Done when:**
  - Subsume and Maya have all four pages.
  - One token change has gone from `.fig` to code and back, with an identical diff.
  - Golden tests pass: Subsume about 249 vars and 34 keyframes; Maya every `MayaPalette`, `MayaSpace` and
    `MayaMotion` member.

### 4. Every agent actually uses it
- Each agent's instruction file (`CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, Grok's equivalent) tells it
  to fetch the brief first and trust it. Narada installs and checks these lines.
- A "doctor" check shows, per agent: connected, fetched the brief in its last session, wrote back.
- **Done when:** the last five sessions of each of the three main agents all began with the brief.

### 5. The owner's view
- Hub, per project: a plain-language timeline of what was asked, what each agent concluded, what
  changed, what is blocked; then tokens spent and tokens saved.
- Written for a product manager. No tool names, no event types, no file paths unless asked.
- **Done when:** scenario 3 passes with the owner reading it cold.
- 2026-11-16: First version built: a third Hub tab, "Overview" (command-3), per project, in plain language: tokens before first edit per agent, the brief's size, instructions passed between agents with results, what each agent last reported; with loading, empty and error states. Data from `GET /api/owner-view` (`lib/ownerview.ts`, tested). Verified: `swift build` (SDKROOT=macOS 26 SDK), `swift test` (all suites pass, incl. new `OwnerOverviewTests`), and offscreen renders from `--render-states` (loaded, empty, error looked at; loading rendered but not inspected). NOT verified: the tab in the running app, live data, and the owner reading it cold (the plan's "Done when").

### 5b. Usage and trends (owner request, 2026-11-24)

The owner wants to see how every agent works: tokens per task, what each did, the mix of work, and trends.

- **Persist** what `lib/tokens.ts` now computes live:
  - Tables `agent_sessions`, `agent_session_tools` and `agent_daily`.
  - Incremental ingest keyed on file mtime and size, at daemon start, every 10 minutes and on SessionEnd.
  - Add Antigravity: `~/.gemini/antigravity/brain/<id>/.system_generated/logs/transcript_full.jsonl`
    `PLANNER_RESPONSE` has input, output and cache_read tokens and tool_calls. The workspace and title come from
    `conversation_summaries.db`, opened `?immutable=1`. Fix `docs/token-sources.md`, which says Antigravity has no
    figures.
  - Keep model, git branch, tool counts by category, files and lines edited (Grok `signals.json`), and title from
    each agent's own title field only (capped at 120 characters, can be turned off). Never message or thinking
    text.
- **Cost:**
  - `~/.narada/pricing.toml`, editable by the owner, converts tokens to USD; computed figures are labelled
    "estimated".
  - Use Grok's `costUsdTicks` only after its unit is checked against one session.
- **Actors:** normalise `events.actor` through `canonicalizeAgent`, so sessions join progress and handoffs.
- **API:** `GET /api/usage/summary`, `/sessions` (each with the nearest progress or handoff event as "what it did"),
  `/mix` and `/trends`. Trends cover week over week, cache-hit ratio, tokens per commit, tokens before first edit,
  and tokens per North Star point.
- **Views:** a Hub **Usage** tab (Swift Charts), a `/usage` page in the web console, and `narada usage`, a
  plain-language weekly summary.
- **Done when:** ingesting twice adds no rows, and per-agent totals match the source files (Grok `usage.json`,
  Codex's last `token_count`, Claude de-duplicated by `message.id`). The owner can answer "what did each agent do
  yesterday, and what did it cost" from the Usage tab in under a minute.
- 2026-11-29: Not done. No Usage tab, no `agent_sessions` persist, no `pricing.toml`, no trends. Capacity headroom is a
  different screen. The owner still cannot answer yesterday's cost from a Usage tab. Score stays 4/10. The owner
  still must add a real docs page and confirm the purpose sentence.

### Spec phases 0–3 (status, 2026-11-29)

These lines are about `docs/superpowers/specs/2026-11-24-agent-operations-design.md`. They are not a claim that the
north-star score is 10.

- Phase 0: the coordinator already deployed `main` at `313708d` on 2026-11-24. This branch is not deployed. The agent
  does not update `~/.config/narada`.
- Phase 1: the AgentsView adapter and the Antigravity transcript parser are on `agent/north-star`. The 2026-11-24
  coverage note in the spec was not re-checked against a live daemon in this session.
- Phase 2: capacity rows, Claude live readings, estimates from `plans.toml`, the Hub Capacity tab, and
  `narada capacity` exist. Today's spend is not shown. The live Hub with real readings was not opened.
- Phase 3: `narada route` suggests an agent from headroom and rank and can write an assignment with `--yes`. A live
  owner confirmation was not run.

### 6. Feel
- Apply the existing brand in `brand.md` and `DESIGN.md`. Motion and empty states on every Hub
  screen. The first-run wizard ends with one project adopted and one brief built.
- **Done when:** the owner accepts a screen recording of first run and of scenario 3.

## Rules for agents

- Local only: loopback, bearer token, no telemetry. Nothing in this plan changes that.
- Do not invent another agent's log format, hook mechanism or config location. Read its
  documentation or its files on this machine first, and record what you found in `docs/`.
- The brief has a token budget. A change that makes it bigger must show it makes agents cheaper.
- Never claim a saving that was not measured. Show the before and after numbers.
- `bun test` green before every commit. Work on a branch off `main`; record progress in
  `docs/BACKLOG.md` and tick the workstream here.
- Use Narada on Narada: fetch the brief first, write learnings back.

## Needs the owner

- Confirm the one-sentence purpose in workstream 0.
- Pick the two real projects to measure on (suggested: Maya and Hiranyagarbha, which already have
  the most events).
- Review the Hub's plain-language view; only the owner can say whether it reads right.

## Scoring

One point per item, ten in all: baseline measured (1); brief built and stable (1); scenario 1 on
two agents (2); tokens before first edit halved (2); automatic write-back (1); all three agents
start from the brief (1); scenario 3 (1); owner accepts the feel (1).

Today: 4 on plumbing alone, 0 on the measured outcome.

## Status check, 2026-11-13

Work since this plan was written (10 and 11 November) went into the Hub: type foundations, motion
gaps, performance of the menu bar app, and port and health handling. That is workstream 6 (feel).

Workstreams 0 to 5 have not started:
- `PRODUCT.md` still describes a background runner for developers (workstream 0).
- Nothing measures tokens yet (workstream 1).
- The project brief, automatic write-back and the per-agent check do not exist (workstreams 2 to 4).

Agent use since 10 November: Claude Code 14 events, Grok 3, the owner 24. Still thin.

Next agent: start at workstream 0, then 1. Do not do more Hub polish until workstream 2 has
passed its "Done when"; the polish is on screens whose content will change once the brief and the
token numbers exist.

Score: unchanged at 4.

## Coordinator decisions, 2026-11-16 (made on the owner's instruction to settle open product calls)

- The one-sentence purpose stands.
- The session-start hook also delivers pending assignments (same framing, caps and safety text as `narada_get_context`). Done: `lib/hooks.ts`.
- Antigravity's binary conversation blobs are not decoded; it stays out of the token baseline.
- Unresolved worktree rows are folded only through an owner-editable alias map (`[project_aliases]` in config.toml, seeded empty, never guessed). Done: `lib/config.ts`, `lib/tokens.ts`.
