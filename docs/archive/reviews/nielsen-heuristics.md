# Usability Review: Jakob Nielsen's 10 Heuristics

Evaluation of Narada Hub against Jakob Nielsen's 10 Usability Heuristics for User Interface Design.

---

## 1. Visibility of System Status
- **Score:** 8.5 / 10
- **Assessment:** The Hub header features a live connection pill showing exact heartbeat recency (`Live (2s)`). During dispatch, a live streaming waveform, elapsed timer, and SSE activity line indicate ongoing progress, replacing mysterious spinners. In-banner notification action buttons remain on the backlog (B-03).

## 2. Match Between System and the Real World
- **Score:** 8.5 / 10
- **Assessment:** Terminology matches developer workflows: "Export directory", "Folder reveal in Finder", "Task lease", "Handoff", and "Autonomous Dispatch", without forcing Obsidian or proprietary metaphors.

## 3. User Control and Freedom
- **Score:** 9 / 10
- **Assessment:** All agent setup actions feature reversible undo (`narada connect --undo`). Running dispatches have a prominent, responsive **Stop** button that kills the underlying process group. Destructive project archiving is protected by a native confirmation alert.

## 4. Consistency and Standards
- **Score:** 8.5 / 10
- **Assessment:** Follows macOS Human Interface Guidelines: standard split view navigation, AppKit menus with standard key equivalents (`⌘N`, `⌘W`, `⌘,`, `⌘R`, `⌥⌘S`), standard toolbar buttons, and activation policy management.

## 5. Error Prevention
- **Score:** 8.5 / 10
- **Assessment:** Dispatch is disabled when an executor is not authenticated, preventing failed executions before they happen. All tool config edits generate timestamped backups (`.narada.bak.<ts>`) before touching disk.

## 6. Recognition Rather Than Recall
- **Score:** 8.5 / 10
- **Assessment:** When an agent CLI is not logged in, the UI displays the exact copyable fix command (`claude /login`, `grok login`) directly on the card, rather than expecting the user to search external documentation.

## 7. Flexibility and Efficiency of Use
- **Score:** 8 / 10
- **Assessment:** Power users can perform everything via CLI (`narada dispatch`, `narada connect`, `narada approve`) or keyboard shortcuts (`⌘1`-`⌘6` for tab switching, `⌘N` for new project). Casual users can rely on the visual Hub interface. Inline task and goal creation are available.

## 8. Aesthetic and Minimalist Design
- **Score:** 8 / 10
- **Assessment:** Clutter has been removed. Empty states provide a single concise sentence and relevant actions. Information hierarchy prioritizes open attention items and recent activity; 88 full-window state renders confirm aesthetic consistency.

## 9. Help Users Recognize, Diagnose, and Recover from Errors
- **Score:** 8.5 / 10
- **Assessment:** Replaced cryptic raw ISO timestamps with clear error categories (`needs_login`, `executor_missing`, `timeout`). Each error card provides a concrete next step and diagnostic CLI command.

## 10. Help and Documentation
- **Score:** 8 / 10
- **Assessment:** All 13 core user flows are documented in `docs/flows/` with honest distinctions between automated test passes and real-host deployment status. Contextual hints and CLI snippets are provided inline across empty and error states.

---

## Overall Nielsen Score: 84 / 100
**Verdict: Solid usability rating with strong recovery affordances and status transparency.**
