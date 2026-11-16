# Narada UI fix package — for Gemini (Antigravity)

Written 2026-11-15 by Claude after a live audit. The previous UI pass (commit `a70f2ca`)
self-graded "96% / A+" while its own screenshots showed the defects below. This package
replaces self-assessment with pass/fail checks a reviewer can verify from screenshots.

## Rules (read before touching code)

1. **No scores, no grades, no "compliant" tables.** Report each item as PASS/FAIL with a
   before and after screenshot. A reviewer (Claude) will check every screenshot against
   the "Pass when" line. Anything without a screenshot counts as FAIL.
2. **Screenshot the real installed app**, not `StateRenderer` output. Build and install with
   `scripts/build-app.sh`, then capture windows. Only one instance runs now (single-instance
   guard), so quit Narada before reinstalling.
3. **Build and test must stay green.** This Mac has Command Line Tools only; plain
   `swift build` fails on the 27.2 SDK (missing SwiftUIMacros). Use:
   ```bash
   cd menubar && swift test --sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
   ```
   Baseline: 125 tests pass. `bun test lib/` baseline: 398 pass. Both must still pass.
4. **One commit per item**, message `fix(menubar): <item title>`. Do not push.
   The working tree already has uncommitted fixes by someone else (`lib/connect.ts`,
   `lib/connect.test.ts`, `AppDelegate.swift`, `BridgeClient.swift`, `HubWindow.swift`,
   `SettingsWindow.swift`, `SingleInstance.swift`, three new test files). Never use
   `git add -A` or `git commit -a`. Stage only the files you changed for that item, by path.
   If an item needs a file from that list (e.g. `SettingsWindow.swift` for items 4 and 8),
   use `git add -p` and stage only your hunks.
5. **Scope is this list only.** No motion retuning, no palette changes, no refactors.
   If you think something else is broken, list it at the end; do not fix it.
6. Do not edit `BridgeClient.swift` SSE code, `SingleInstance.swift`, or `lib/connect.ts`:
   those were just fixed and are covered by tests.

## Items, in order

### 1. Every project shows an orange attention dot
- **Cause:** `isStale` (`menubar/Sources/Narada/Formatters.swift:19`) marks any project with
  no handoff in 48h as stale, and `ProjectItem.needsAttention` (`Models.swift:299`) treats
  stale as needing attention. Every dormant project lights up, so the dot means nothing.
  The bridge itself only flags 2 projects (`GET /api/attention`).
- **Fix:** a stale handoff alone must not set `needsAttention` or count toward the
  attention badge. Keep staleness visible as muted secondary text only (e.g. the existing
  meta line), never orange.
- **Pass when:** with today's data, only projects that have an approval, blocked/needs-review
  status, or bridge attention reasons show the orange dot. Dormant projects show no dot.

### 2. Bridge attention is ignored when name case differs
- **Cause:** `ProjectStore.needsAttentionEffective` (`ProjectStore.swift:331`) compares
  `$0.project == project.name`. The bridge reports `"narada"`; the project is `"Narada"`,
  so its open **error** issue never surfaces.
- **Fix:** compare with `caseInsensitiveCompare(...) == .orderedSame`, as the rest of the
  file already does. Add a unit test for the mismatch.
- **Pass when:** the test passes and the Narada project shows the attention dot.

### 3. Sidebar header reads "Projects 6 6"
- **Where:** `HubSidebarView.swift:46-60`. Total count and attention count sit side by side
  with no label.
- **Fix:** show the total in muted text, and show attention only as a labelled badge
  (e.g. "2 need attention") or drop it from the header; it already appears on the
  Attention tab.
- **Pass when:** the header is unambiguous to someone who has never seen the app.

### 4. Blue system focus ring on Settings tabs
- **Where:** Settings tab buttons, `SettingsWindow.swift` around line 90–113
  (`TactileButtonStyle`). The previous pass added `.focusEffectDisabled()` to Hub
  components but not here. The ring is visible on "General" in its own screenshot
  `02_settings_general.png` / `03_settings_coding_agents.png`.
- **Fix:** disable the system focus effect and use the shared `.naradaFocusRing` modifier
  like `FilterPill` in `Components.swift`.
- **Pass when:** screenshot of Settings shows no blue rectangle on any tab, and Tab-key
  focus still shows the hairline ring (keyboard focus must remain visible).

### 5. Blank event row with raw `**Antigravity**`
- **Where:** event rows in `ActivityTabViews.swift` (`Text(event.summary)` ~line 582 and
  ~426). One event on AI-Workflow-Automation has an empty summary and actor
  `**Antigravity**` with literal asterisks.
- **Fix:** if summary is empty, show a readable fallback from the event type
  (e.g. "Progress update"); strip Markdown emphasis from actor names.
- **Pass when:** that project's Event Stream has no empty title and no literal `**`.

### 6. Attention tab is filled with info-level noise
- **Where:** `AttentionTabViews.swift:240-253` lists every open issue. On
  AI-Workflow-Automation the only items are "Legacy 02-Handoff.md was backed up…" at
  severity Info.
- **Fix:** Attention shows warn/error only. Info issues stay reachable (e.g. a collapsed
  "Info (2)" disclosure or the Issues list) but do not count toward the attention badge.
- **Pass when:** AI-Workflow-Automation's Attention tab shows no info items by default and
  its tab badge does not count them.

### 7. Dispatch bar text clipped at the window bottom
- **Where:** `DispatchSection`, `ActivityTabViews.swift:700-830`. At the default 840×540
  window, "No open task (supervisor will pla…" truncates and the red
  "claude is not logged in" line is cut off by the window edge.
- **Fix:** shorten the copy ("No open task"), and make the not-ready line fit inside the
  bar (one line, with the fix command as a copy button) at minimum window size.
- **Pass when:** screenshot at 840×540 shows the whole bar, nothing cut by the window edge.

### 8. Settings shows "CLI Missing" while it is still checking
- **Where:** `CodingAgentsSettingsSection` default rows, `SettingsWindow.swift:242-247`.
  Status loading takes ~5 s (it runs `bun` plus four auth probes); until then every agent
  reads "Missing", which is false.
- **Fix:** add a loading state; rows show "Checking…" (muted) until `loadAgentStatus`
  returns, then the real values.
- **Pass when:** a screenshot within 1 s of opening the tab shows "Checking…", and one after
  10 s shows Claude Code / Codex / Grok as Installed.

## Report format

For each item: `N. Title — PASS|FAIL`, commit hash, before screenshot path, after screenshot
path, one sentence on what changed. Then test counts (Swift and bun). Then "Noticed but not
fixed" list. Nothing else.
