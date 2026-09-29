# Projection: the store is the source of truth

Since this change `NARADA_PROJECTION=store` is the default. The SQLite event store (`~/.narada/narada.db`) holds the history;
`01-Dashboard.md`, `02-Handoff.md`, `03-Timeline.md` and `04-Issues.md` in each project folder are generated from it. `00-PRD.md`,
screenshots and every other file are never touched.

Escape hatch: `NARADA_PROJECTION=markdown` (or `NARADA_SKIP_STORE=1`) restores the markdown-first writers. `narada rebuild
<project>|--all` regenerates the four files on demand (and imports legacy markdown first). Switching back and forth is safe for
data, but the markdown writers edit generated files in place, so the next store projection will back them up as "hand-edited".

## Write path (how every append reaches the markdown)

One design, implemented in `lib/store.ts` + `lib/projection.ts`: **a store-level post-commit hook that projects synchronously,
serialised per project by the existing directory lock.**

* `Store.appendEvent`, `openIssue`, `closeIssue`, `claimTask`, `releaseClaim`, lease expiry sweeps and `postEventWithClaim` all mark
  the project dirty. When the outermost transaction commits, registered hooks run once per dirty project. The hook is never called
  inside a transaction. `Store.quiet()` suppresses it for bulk work (the importer).
* `lib/projection.ts` registers the hook. It runs `projectProject`, which takes `<project>/.narada.lock` (now re-entrant inside a
  process), imports legacy markdown if this project has never been projected, renders all four files from the whole store, and writes
  only those that differ, via temp file + rename.
* Because it re-renders from the entire store rather than applying a delta, concurrent writers converge: whichever projection runs
  last has seen every earlier commit, so the final bytes are the same regardless of interleaving. Two writers can never interleave
  inside a file because writes are rename-atomic and serialised by the lock.
* `narada log`, `claim/unclaim/issue`, MCP tool writes, supervisor/executor events and ingest all go through `Store`, so none of them
  needed changes. `logProgress`, `createHandoff`, `initProject` and `addSnapshot` bypass the hook (`withoutProjectionHook`) and project
  explicitly to the vault path they were given.
* The hook only projects for the live store (`store.file === storePath()`), only when the project folder already exists in the
  vault (events for a project with no folder are kept but no folder is invented; archived projects are not resurrected), and only in
  store mode. Under `bun test` (NODE_ENV=test) it additionally requires `OBSIDIAN_VAULT_PATH` to be set, so a test that forgot to
  isolate its vault cannot write into a real one.
* **Failure never fails the append.** A projection error is written to stderr, recorded as an info issue
  (`Projection failed: ...`, one open at a time) and in meta `projection_error:<project>`; the event stays committed. The next
  successful projection closes that issue. `narada rebuild <project>` retries by hand.

Why not a debounce timer: CLI invocations are short-lived processes, a timer would be lost at exit, and a background flusher in the
bridge would leave every other process's writes unprojected. Synchronous projection costs one re-render (milliseconds for
hundreds of events) and gives read-your-writes for agents that immediately read the dashboard. Test:
`lib/projection.hook.test.ts` runs 200 events from 5 processes and checks every entry is present exactly once, no torn entry, no
`.tmp`/`.bak`/lock leftovers, no false "hand-edited" issue, and that a further projection is a no-op.

## Fidelity: what the store carries

Status-bearing events (`progress`, `blocked`, `needs_review`, `done`, `cycle_started` with `init`) carry
`payload.status` (`planning|in_progress|blocked|needs_review|completed`), read back exactly; the event `type` mapping
(`planning`/`in_progress` -> `progress`, `completed` -> `done`) is unchanged for attention queries. Payloads also carry `stamp`,
`pm_summary`, `label` (`Summary` or `PM Summary`), `blockers`, `files`, `focus`. Handoffs carry `to`, `from`, `next_steps`, `notes`,
`stamp`. `last_updated`, `last_agent` and the handoff target are derived from the newest feed entry / handoff.

The importer (`lib/importer.ts`) parses real-format files, including multi-line field values, archived `<details>` handoff blocks,
`🤝 Handoff from X to Y` feed entries, the archived "awaiting initial agent" template, and `03-Timeline.md`. Rules that keep it
lossless:

* Actors and handoff targets are imported verbatim (no re-canonicalisation).
* Entries are given event times that preserve file order even when the file's own stamps are not monotonic; displayed stamps come
  from `payload.stamp`, not from the event time.
* Feed entries and handoff blocks are paired (stamp, from/to, headline). A handoff that exists only in `02-Handoff.md` is kept in the
  archive but flagged `feed:false`, so it does not appear in the dashboard feed; a feed entry with no block gets notes `None`.
* After parsing, each entry is re-rendered; if the structured fields do not reproduce the source text exactly (custom bullet, odd
  status word, hand edit, unparsable block) the original text is stored verbatim (`raw_feed`, `raw_block`, timeline `raw`) and
  rendered back unchanged. Unparsable blocks are folded into a neighbouring entry rather than dropped.
* The dashboard "Active Focus" line is stored in meta `import_focus:<project>` and used until a newer event carries a focus.
* Non-standard timeline headers are kept in meta `timeline_header:<project>`.
* Entries already present as live events (markdown-mode logging also recorded them) are matched by stamp, actor and headline and not
  duplicated. Events written by the older, lossy importer (`payload.v < 2`) are replaced on re-import.
* Idempotent by `client_event_id` (`imp2:<project>:<kind>:<stamp>:<digest>:<n>`, `n` distinguishes genuinely identical entries).

Auto-import: the first time projection touches a project (any path above, or `narada rebuild`), any marker-less (legacy) dashboard,
handoff or timeline is imported first, then `imported:<project>` is set. History is never regenerated from an empty store. Legacy
files are copied to `<file>.bak-<ts>` with an info issue before their first regeneration.

`03-Timeline.md` is projected from `artifact` events with `payload.kind = "snapshot"`; images are stored under `screenshots/`
exactly as before. Existing timelines are imported once and reproduced (test: identical apart from the generated marker).

## Hand edits

Generated files start with `<!-- generated by narada; edit via narada -->`. If a generated file no longer matches what narada last
wrote (or is a legacy file without the marker), it is copied to `<file>.bak-<timestamp>`, an info issue records the backup path, and
the file is regenerated. The disk is re-read immediately before the atomic write, so an edit that lands during projection is backed up
too (tested with a seam that edits between render and write).

**Limitation, deliberately not solved:** there is no user-owned region inside generated files. Text a human adds to
`01-Dashboard.md`/`02-Handoff.md`/`03-Timeline.md`/`04-Issues.md` is preserved only in the `.bak` file, not merged back. A
"preserve everything after marker X" scheme would need to survive Obsidian and iCloud rewrites and agents that regenerate the
frontmatter, and a wrong guess silently duplicates or drops content, so notes belong in other files in the project folder (never
touched). Content outside the recognised structure of a legacy dashboard (extra headings between the focus and the feed) is likewise
preserved only in the backup.

## Menubar compatibility

`lib/swift-compat.test.ts` ports the app's parsers from `menubar/Sources/Narada/Formatters.swift` and `ProjectStore.swift` to
TypeScript and runs them on projected files: `field()` (the unanchored `key:\s*"?([^\n\r"]+)"?` regex for `status`, `last_updated`,
`last_agent`, `to_agent`), `focusLine()` (`## 🎯 Active Focus\n(...)`, bare `\n`), `parseTimestamp`, the status raw-value mapping, the
handoff `last_updated` fallback and `copyHandoff` (split at `## 📜 Handoff Archive`). The Swift tests were **not** run (they cannot
run here); the ports reproduce the Swift regexes by reading the source. Not executed, checked by reading only: that NSRegularExpression
(ICU) and JS agree on these simple patterns, `NaradaPaths` layout, `ProjectStatus`/attention logic (uses only the raw status string),
that nothing in the app reads `03-Timeline.md` or `04-Issues.md` (Hub "Timeline" uses bridge events), and that `copyContext` pastes the
files verbatim (the generated marker comment is included in copied prompts).

## Soak on a copy of the real vault

Source `~/Library/Mobile Documents/iCloud~md~obsidian/Documents/My Projects` was copied with `cp -R` (source untouched, `.git`
dropped) into a scratch vault with a scratch `NARADA_HOME`. It contains six project folders (`AI-Workflow-Automation`, `Narada`,
`Subsume` plus `Alpha`, `Beta-2`, `Gamma Project`, which earlier test runs had already projected). `narada import` (113 entries
parsed and inserted), projection of all six, then `narada rebuild --all` twice:

* `listProjects()` before vs after: **0 differences** in any field for all six (status, lastUpdated, lastAgent, activeFocus,
  handoffTarget, handoffUpdated, staleHandoff). Feed entry counts equal (7/4/2/1/55/36), handoff block counts equal
  (2/2/1/1/4/5). The second rebuild changed nothing.
* 768 non-blank content lines from the 01/02/03 files were checked against the regenerated files: all present except 6
  archive `<summary>` headers (see below) and one `Handed off by: PM` line in `Beta-2/02-Handoff.md`, which was a placeholder from an
  earlier hard-coded projection (the project's init agent is Cursor, now used).
* Per file (final run): `01-Dashboard.md` of `AI-Workflow-Automation`, `Narada`, `Subsume`: only the generated marker line added,
  one blank line after the feed marker, trailing blank line dropped; `Alpha`, `Beta-2`, `Gamma Project` dashboards byte-identical
  (already projected). `02-Handoff.md` of `AI-Workflow-Automation`, `Narada`, `Subsume`: marker added; archived blocks no longer end
  with a stray `---`; the archive `<summary>` shows the block's own stamp and target (the old writer put the superseding handoff's
  stamp there and older files had no target); the archived init template blocks are kept. `Beta-2/02-Handoff.md`: one line differs
  (placeholder `Handed off by: PM` becomes the init agent, Cursor). `03-Timeline.md` (Narada): identical except marker and two
  trailing blank lines. `04-Issues.md` created for `AI-Workflow-Automation`, `Narada`, `Subsume` (they hold the backup notices).
* 7 new `.bak-<ts>` legacy backups (one per legacy generated file that changed: AI-Workflow 2, Narada 3, Subsume 2) and one info
  issue each; nothing else changed (`00-PRD.md`, `UI-UX-review-*.md`, screenshots untouched).

## Known gaps

* Events appended without a `stamp` (direct `narada log`, MCP, supervisor) show a minute derived from the event time in the
  *renderer's* local timezone; a timezone change (travel, DST) re-renders those historical stamps. Events written through
  `logProgress`/`createHandoff`/`addSnapshot`/`initProject` store their stamp and are immune.
* Per-append projection re-renders the whole project; for projects with tens of thousands of events this becomes a noticeable cost.
* A handoff whose dashboard entry and handoff block disagree keeps both texts (raw), but tools reading only fields see the block.
* The hook does not project for projects without a folder in the vault.
