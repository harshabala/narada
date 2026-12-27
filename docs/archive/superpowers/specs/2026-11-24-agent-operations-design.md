# Narada agent operations: provenance, capacity, routing, recipes and cache

Design, 2026-11-24. Agreed with the owner in conversation; approach A chosen. Builder: Grok (Narada is Grok's project),
with the coordinator reviewing.

## Intent: why this exists

The owner is a product manager who builds 13 products with four coding agents on four separate plans:
- Claude Code (paid);
- Codex (paid, little used since September);
- Grok;
- Antigravity/Gemini (free).

In the owner's words, once they know how their agents work they want:

1. **Repeatable workflows:** "ask them to execute work based on something that's already done."
2. **Many agents on one project:** make it easy for several agents to work on the same project, "so I can use my token
   limits across these different plans more effectively. That is the ultimate thing."
3. **Efficient use of cache and limits:** "I want cache and token limits to be hit in a more efficient manner."
4. **Provenance:** "If I have a question, oh, I built this thing with this product: what did the agent do? How did
   that happen? I would like that to be visible."

This sharpens Narada's existing North Star (tokens before the first useful edit, halved, with no loss of quality) and
its second measure (the owner can say what every agent did yesterday, and why, in under a minute). Narada scores 4/10
today because the saving has never been measured and the owner's view is thin.

## Finding that comes first: the live Narada is out of date (2026-11-24)

Every agent's MCP connection and the `narada` CLI run from `~/.config/narada`, which is at `8962f5e` (2026-11-17), 22
commits behind `origin/main`. The compact brief (workstream 2), write-back (3) and reference pages (3b) are merged but
not live.

The installed `narada_get_context` returns the full view: about 96,000 characters, roughly 24,000 tokens, of which the
dashboard alone is 84k. Every project's CLAUDE.md tells agents to call it first, so **Narada currently adds tokens to
every session start**, the opposite of its North Star.

Step zero of this work:
1. Deploy `main` to `~/.config/narada`, with the owner's approval, and restart the daemon.
2. Confirm `narada_get_context` returns the brief within its budget.
3. Add a `narada doctor` check that warns when the live copy is behind `main`.

## Goals

- **G1 Provenance.** From a commit, a file and line, a feature, or a product, show which agent did it, in which
  session, at whose request (the instruction package or task), what it did (tools, files, checks) and why (decisions
  and dead ends). One click from Narada into the full transcript.
- **G2 Capacity.** For each agent and plan: how much of each limit window is used, when it resets, and what it spent
  today and this week. Live where the agent reports it; estimated otherwise, and labelled so.
- **G3 Routing.** For a task in a project, Narada suggests which agent should take it now, based on headroom, fit and
  cost. It writes the hand-off so the next agent starts warm, and records it as an assignment.
- **G4 Recipes.** Work that was done once (a security pass, a design polish pass, a public-document test case, an
  end-of-day review and merge) becomes a named recipe. Any agent can run it on any project. Narada tracks each run's
  cost and outcome.
- **G5 Cache efficiency.** Measure and improve cache hits and tokens before the first edit:
  - a stable brief;
  - flags on sessions that re-read heavily or start cold when they could resume;
  - a weekly "where tokens were wasted" view.

## Non-goals

- Rebuilding a session archive, a transcript viewer or a cost reporter. AgentsView and ccusage do that.
- Running agents automatically. Narada suggests and prepares; the owner (or an agent the owner started) acts.
- Sharing one vendor's prompt cache with another vendor. Impossible: caches live on each vendor's servers.
- Team or cloud features. Single owner, single Mac.

## Anti-goals: what makes this a failure even if it works

- Any conversation text, prompt or code leaving the Mac. The default is local-only. Nothing is published.
- Numbers presented as exact when they are estimates (cost, Grok and Antigravity limits).
- Narada becoming another thing the owner must babysit: more services to start, more Docker, more config.
- Agents spending more tokens talking to Narada than Narada saves them.
- Routing that silently moves work to a weaker agent and lowers quality.

## Constraints

- **macOS, local only.** No Docker; the owner does not run it. Narada is Bun, SQLite at `~/.narada/narada.db`, a
  daemon with an HTTP relay (port 4040), MCP, a CLI, and the Swift Hub (`menubar/`, built with
  `SDKROOT=…/MacOSX26.sdk`).
- **Agent folders are read-only** (`~/.claude`, `~/.codex`, `~/.gemini`, `~/.grok`). Never open credential files.
- **Changing an agent's config** (turning on OpenTelemetry in Claude Code settings or Codex `config.toml`, or adding a
  status line) needs the owner's explicit approval each time. Narada prints the exact change and does not apply it
  itself.
- **Free or cheap tools only.** AgentsView (MIT) and ccusage (MIT) are free.
- **Tests.** `bun test lib/` must stay green (427 today). Swift tests run with `SDKROOT` set.

## Approaches considered

- **A. Narada as the brain on top of existing tools (chosen).**
  - AgentsView is the session archive and provenance engine: 60+ agent formats including Claude Code, Codex, Gemini,
    Antigravity and Grok; `why`; a git hook that adds `Agent-Session:` trailers; a REST API; a read-only MCP server;
    usage reports.
  - ccusage is an independent cost cross-check.
  - Claude Code and Codex send live OpenTelemetry events to a small receiver inside Narada.
  - Narada adds only what nobody else has: recipes, capacity-aware routing, the shared brief, tokens saved, and the
    owner's views.
  - Fastest, lightest, and reuses mature work.
- **B. Narada builds it all.** It would extend `lib/tokens.ts` to everything AgentsView does: full control, but weeks
  spent rebuilding free tools. Rejected.
- **C. A full observability stack** (an OpenTelemetry Collector plus Grafana, Langfuse or SigNoz). That is four or
  five Docker services, built for teams running agents in production. It breaks the no-Docker and no-babysitting
  constraints. Rejected.

## Design

### Data layer (what feeds Narada)

| Source | What Narada takes | How |
|---|---|---|
| AgentsView daemon | Sessions (agent, project, model, times, tokens, cost estimate, tools, files edited), `why` results, friction findings, daily insights | Its REST API on loopback (or the CLI `--json` where the API lacks a call). Narada stores only ids, numbers and short titles; transcripts stay in AgentsView. Links open its web UI. |
| AgentsView git hook | `Agent-Session: <agent>:<id>` trailer on every commit in the 13 product repos and Narada | `agentsview git-hook install` per repo. The owner approves once for all repos. |
| ccusage | Daily cost per agent, as a cross-check | `ccusage <agent> daily --json` once a day. A gap of more than 10% from AgentsView shows as a warning, not a number. |
| OpenTelemetry (Claude Code, Codex) | Live events: each model call (tokens, cache read and write, cost, duration), tool result, tool decision, API error | Narada adds an OTLP/HTTP receiver at `127.0.0.1:4318` (`/v1/logs`, `/v1/metrics`) that keeps only event names, numbers, tool names and session ids. Prompt logging stays off (`log_user_prompt = false`; Claude's default). |
| Claude Code status line | Live limits: `rate_limits.five_hour` and `seven_day` `used_percentage` and `resets_at`; context used | A tiny status-line script posts the JSON to `POST /api/capacity/claude` and prints the usual line. The owner approves the settings change. |
| Codex `token_count` | `rate_limits` primary and secondary used and resets | Already in its session files; read through AgentsView, or directly from the last `token_count` if AgentsView does not expose it. |
| Grok, Antigravity | No limit figures | Estimated from usage against plan limits the owner enters once in `~/.narada/plans.toml` (window length and allowance). Always labelled "estimated". |
| Narada itself | Events, tasks, claims, handoffs, assignments, roster, briefs | Unchanged. `actor` normalised with `canonicalizeAgent`. |

`lib/tokens.ts` stays as it is for `narada tokens`. New usage views read AgentsView, so there is one source of truth
for session numbers.

### G1 Provenance: "how was this built?"

- `narada why <file[:lines] | --commit sha | --feature "text" | --project name>`:
  - Runs `agentsview why` for files and commits. For a feature it searches commit messages, Narada events and
    AgentsView session titles.
  - Joins the sessions to Narada's own records for the same project and time:
    - the task or assignment and the instruction package that asked for it (`project-notes/north-star/handoff/*.md`,
      matched by date and project);
    - progress and handoff events;
    - decisions and dead ends from `lib/learnings.ts`;
    - the North Star score change.
  - Output is a short story: asked by, done by, what it did (tool mix, files, checks run), why, cost, and links to
    the AgentsView transcript.
- **Hub:** a **Story** view per project with a timeline of features and commits; each row opens the story.

### G2 Capacity

- `capacity` table: one row per agent and plan window, holding used percentage, reset time, tokens and cost today and
  this week, source (`live` or `estimated`), and updated_at.
- **Hub Capacity view:** one card per agent showing headroom, reset countdown and today's spend, plus "best agent to
  use now" for each tier (heavy reasoning, routine edits, design).

### G3 Routing

- `narada route <task text or task id> --project P`:
  - Scores each agent on headroom (G2), fit (from `agent_roster.suited_to` and `tier`, which the owner fills once,
    plus each agent's past recipe success in this project), and cost.
  - Proposes one agent with a one-line reason. It never chooses a lower-tier agent for a task marked heavy unless the
    owner overrides.
  - On confirmation it writes an `assignments` row, and a hand-off prompt made of the stable brief, the recipe (if
    any), the task and "Done when". The prompt is printed for the owner to paste, and offered through MCP to the
    agent itself.
- **Parallel work on one project:** existing task claims and leases stop two agents taking the same task. Routing
  adds a rule that two agents never get tasks touching the same files at once; files come from the recipe's scope or
  the task's declared paths.

### G4 Recipes

- A recipe is a Markdown file in `~/.narada/recipes/<name>.md` with front matter: name, purpose, inputs (project,
  scope), steps, skills to use, checks, "Done when", typical cost, and a tier.
- **Seeding:** the coordinator's existing packages are recipes in all but name. Convert six to start:
  - security pass (`SECURITY-2026-11-23.md`);
  - impeccable design pass;
  - UI-library pass (`UI-LIBRARIES.md`);
  - public-document test case (the B-SMILE case);
  - end-of-day review and merge;
  - owner sign-off pack.
- `narada recipe capture --from-session <id>` drafts a new recipe from an AgentsView session (tools, files, checks
  run). The owner edits and saves it.
- `narada recipe run <name> --project P [--agent A]` routes the work (G3) and records a `recipe_runs` row. The row
  gets its tokens, cost and outcome (checks passed, score change) when the session ends.
- **Hub Recipes view:** each recipe with runs, average cost, success rate, and the agent that does it best.

### G5 Cache efficiency

- **Brief stability:** the brief must be byte-identical between sessions unless the project changed. Narada records
  the brief's hash per session, and the Hub shows when it changed and why.
- **Per-session cache-hit ratio** (cache_read ÷ total input) from OpenTelemetry or AgentsView. Weekly view, per
  agent, of:
  - sessions with a low cache ratio;
  - sessions that read many files before the first edit;
  - new sessions started where a resume would have kept the cache;
  - near-duplicate work across agents (same files read by two agents on the same day).
- **North Star measurement:** compute tokens before the first edit for sessions that started from the brief against
  those that did not, per agent, for at least two real projects. This is the baseline that has been missing since
  2026-11-10.

### Owner views

- **Hub tabs:** Capacity, Story, Recipes, Usage (trends). Usage holds tokens and cost by agent, project and day; work
  mix by tool category; cache ratio; and tokens before first edit over time.
- **CLI:**
  - `narada morning`: a plain-language summary of yesterday per project, what each agent did and why, spend, and
    headroom now. This is the North Star's second measure.
  - `narada why`, `narada route`, `narada recipe`, `narada capacity`.
- **Deep reading** happens in AgentsView's web UI, linked from every story. Narada does not rebuild a transcript
  viewer.

### Setup, as the owner sees it

- `narada doctor observability` checks for, and prints the exact commands or settings to fix:
  - AgentsView installed and its daemon running;
  - ccusage installed;
  - git hooks in each repo;
  - Claude OpenTelemetry and status line configured;
  - the Codex `[otel]` block;
  - `plans.toml` filled in.
- The owner runs or approves each fix. Nothing changes silently.

## Decided by the owner

- Approach A.
- What matters: repeatable workflows; spreading work across all four plans' limits ("the ultimate thing"); efficient
  cache and limits; seeing how anything was built.

## Builder's calls (left to the builder, within the constraints)

- How Narada talks to AgentsView: REST or CLI `--json`, per call, whichever the installed version supports. Record
  this in `docs/agentsview.md`.
- Table schemas, migration details, and the receiver's internal format.
- Hub layout within `menubar/DESIGN.md`, Swift Charts for charts.
- The routing scoring formula, documented, with weights in config.

## Settled after the builder check (coordinator's calls, owner can overturn)

1. **Order.** The owner called spreading work across plan limits "the ultimate thing", so capacity and routing come
   right after the foundations:
   - Phase 0: deploy `main` to `~/.config/narada` and restart (see the finding above).
   - Phase 1: an AgentsView spike. Install it, confirm it reads all four agents with token figures, and record its
     REST/CLI surface and version in `docs/agentsview.md`. **The plan holds only if this passes.** For any agent
     AgentsView can't read with tokens, fall back to Narada's own parsers in `lib/tokens.ts`, plus a new Antigravity
     parser for `brain/*/transcript_full.jsonl`.
   - Phase 2: G2 Capacity.
   - Phase 3: G3 Routing.
   - Phase 4: G1 Provenance (needs the git hooks).
   - Phase 5: G4 Recipes.
   - G5's North Star baseline runs alongside from phase 1, because it only reads data.
2. **Antigravity has token data.** `~/.gemini/antigravity/brain/<id>/.system_generated/logs/transcript_full.jsonl`
   `PLANNER_RESPONSE` lines carry `input_tokens`, `output_tokens` and `cache_read_tokens` in 144 of 147 conversations
   (checked 2026-11-24). `docs/token-sources.md` is out of date on this; fix it.
3. **"Cost" in routing means the share of each plan's limit window a task would use, not dollars.** The owner wants
   their plans' limits used evenly. Dollar estimates are shown for information and never drive routing; with dollars,
   the free plan would always win.
4. **Task tier and paths.**
   - A recipe supplies its tier and file scope.
   - For a plain task, `narada route` asks one question (heavy, standard or light) and takes optional paths.
   - Missing paths produce a warning, not a block: parallel-safety is then only as good as the claims.
   - New nullable columns on `tasks`: `tier`, `paths` (JSON).
5. **Brief stability.** Split the brief into a **stable prefix** (purpose, layout map, how to build and test,
   decisions, dead ends) and a **changing tail** (in flight, open questions, instructions).
   - The prefix hash changes only when its own inputs change, so vendor caches hit on it.
   - The North Star comparison uses sessions that received the same prefix.
6. **Seed recipe sources:**

   | Recipe | Source |
   |---|---|
   | Security pass | `project-notes/north-star/handoff/SECURITY-2026-11-23.md` |
   | UI-library pass | `UI-LIBRARIES.md` |
   | Public-document test case | `dharma-kavach/apps/api/tests/cases/bsmile/README.md` |
   | End-of-day review and merge | `project-notes/north-star/reviews/2026-11-19.md` and `2026-11-23.md` |
   | Owner sign-off pack | `project-notes/north-star/review/sign-off.html` |
   | Design polish pass | written fresh from the `impeccable` skill and Antigravity's 2026-11-23 logs |

7. **Linking a recipe run to its session.**
   - The hand-off prompt carries a line `Narada-Run: <run-id>`, and asks the agent to call
     `narada_report_assignment` with that id when it finishes.
   - Narada matches the session by finding that marker through AgentsView search.
   - Project and time window are only a fallback, and runs matched that way are labelled "matched by time".
   - Per-run cost and success figures use exact matches only.
8. **Agent tiers are a ranked scale** (heavy > standard > light) per agent, plus a set of strengths (for example
   design, review, refactor, docs). The owner sets them once; see below.

## Owner's answers (2026-11-24)

- **Agents and plans:**
  - Claude Code, Pro plan.
  - Grok, the basic plan with coding-agent access.
  - Antigravity, free.
  - **No Codex:** drop Codex from routing and capacity. Its old sessions stay visible in history.
- **Tiers.** The owner did not rank the agents; this is the coordinator's proposal, which the owner can change in
  `narada roster`:
  - **Claude Code** (Pro): heavy reasoning, reviews, design and specs. Its limit is the smallest, so spend it where
    judgement matters.
  - **Grok** (basic): standard implementation in the repos it owns.
  - **Antigravity** (free): standard and light work, design polish, broad passes.
- **Deploy** `main` to the live Narada: approved.
- **AgentsView 0.48.0 and ccusage:** installed by the owner.

## Phase 0 and spike results (coordinator, 2026-11-24)

- **Deployed.**
  - The live copy `~/.config/narada` was fast-forwarded to `313708d` (`main`), after a database backup at
    `~/.narada/backups/narada-pre-deploy-20261124.db`.
  - The daemon was restarted with launchctl, and the Hub app (which runs the relay on :4040) was restarted.
  - `narada doctor`: all ok, schema v4.
- **The new brief is 310 tokens against the old ~24,000, but it is nearly empty.** It says "No repository registered
  for this project": the `projects` table has 0 rows, so it finds no purpose, layout or test commands.
- **Fix (owner runs it; the coordinator's write to the database was blocked):** `narada discover --root ~/Developer
  --add` registers 19 repos. `registerProject` maps names onto existing ones case-insensitively, so "subsume" becomes
  "Subsume". Narada itself is registered with root `~/.config/narada`. Making briefs useful is part of phase 1.
- **`narada context <name>`** (the CLI fallback that CLAUDE.md files name) still prints the full 93k-character
  dump. Make it default to the brief, with `--full` for the old output.
- **AgentsView 0.48.0 coverage** (`agentsview source list --json`):

  | Agent | Coverage |
  |---|---|
  | Claude Code | Everything: per-message tokens, tools, model, working directory, branch |
  | Antigravity | Per-message tokens, tools, model, working directory (no branch) |
  | Grok | Aggregate usage only: no tool calls, model or working directory |

  So Grok's tool mix and project come from Narada's own parser (`parseGrokSession` plus `events.jsonl`,
  `signals.json` and the session folder name).
- **ccusage, last 7 days:**
  - Claude Code: up to 57M tokens a day, 98% cache reads, about $22 a day at API prices (shown for information).
  - Antigravity: up to 211M tokens a day.
  - Grok: 0 days. ccusage does not read this Grok version's usage, so it cannot cross-check Grok.

## Theirs: needs the owner before building (answered above)

1. **How do you rank your agents, and what are your plans?**
   - For each of Claude Code, Codex, Grok and Antigravity: which tier of work you trust it with, what it's best at,
     and which plan you're on (for Claude, Pro or a Max tier).
   - Routing and capacity depend on this. Claude and Codex report their limits; Grok and Antigravity limits come
     from what you tell us.
2. **May the coordinator deploy `main` to the live Narada (`~/.config/narada`) and restart its daemon?** This is
   phase 0. Agents mid-session reconnect within seconds.
3. **Install AgentsView and ccusage** (the owner runs the installs; commands are in the package).
