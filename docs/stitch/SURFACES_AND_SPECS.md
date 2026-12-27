# Narada macOS App — Exhaustive UI Surfaces & Specifications

> **Source of truth:** Audited line-by-line from `/Users/harshabalakrishnan/.config/narada/menubar/Sources/Narada/*.swift` (SwiftUI, macOS 14–26, Phosphor Icons 2.1.1).  
> **Scope:** Every real, user-facing surface, modal, sheet, popover, menu, tab, table, tooltip, empty/error state, icon name, color mapping, and known UX/code gap. Zero fabricated features, copy, or metrics.

---

## Table of Contents

1. [Global Design System, Tokens & Primitives](#1-global-design-system-tokens--primitives)
2. [Menu Bar Status Item, Context Menu, Main Menu Bar & Notifications](#2-menu-bar-status-item-context-menu-main-menu-bar--notifications)
3. [Menu Bar Popover (`HubView`)](#3-menu-bar-popover-hubview)
4. [Popover Project Card (`ProjectCard`)](#4-popover-project-card-projectcard)
5. [Hub Window Shell & Navigation Architecture (`HubWindow` / `HubDetail`)](#5-hub-window-shell--navigation-architecture-hubwindow--hubdetail)
6. [Hub Sidebar (`HubSidebar`)](#6-hub-sidebar-hubsidebar)
7. [Project Tab — Activity (`ActivityTab`)](#7-project-tab--activity-activitytab)
8. [Project Tab — Pipeline (`PipelineTabView`)](#8-project-tab--pipeline-pipelinetabview)
9. [Project Tab — Overview (`OwnerOverviewTab`)](#9-project-tab--overview-owneroverviewtab)
10. [Project Tab — Capacity (`CapacityTabView`)](#10-project-tab--capacity-capacitytabview)
11. [Project Tab — Attention (`AttentionTab`)](#11-project-tab--attention-attentiontab)
12. [Project Tab — Settings (`ProjectSettingsTabView`)](#12-project-tab--settings-projectsettingstabview)
13. [Top-Level Section — Skills Library (`SkillsLibraryView`)](#13-top-level-section--skills-library-skillslibraryview)
14. [Top-Level Section — Global Change Logs (`GlobalLogsView`)](#14-top-level-section--global-change-logs-globallogsview)
15. [In-Hub App Settings (`HubSettingsDetailView`)](#15-in-hub-app-settings-hubsettingsdetailview)
16. [Standalone Settings Window (`SettingsWindowController` / `SettingsRootView`)](#16-standalone-settings-window-settingswindowcontroller--settingsrootview)
17. [Command Palette (`⌘K`) & Floating Toast Overlay (`CommandPalette.swift`)](#17-command-palette-k--floating-toast-overlay-commandpaletteswift)
18. [Welcome Wizard (`WelcomeWizardSheet`)](#18-welcome-wizard-welcomewizardsheet)
19. [Modal Sheets & Popover Layers (`Sheets.swift`)](#19-modal-sheets--popover-layers-sheetsswift)
20. [Shared Empty, Error & Loading States (`StateView`)](#20-shared-empty-error--loading-states-stateview)
21. [Legacy / Superseded Views & Cross-Cutting Audit Summary](#21-legacy--superseded-views--cross-cutting-audit-summary)

---

## 1. Global Design System, Tokens & Primitives

Files: `Theme.swift`, `IconName.swift`, `NaradaIcon.swift`, `StitchPrimitives.swift`, `GlassSurface.swift`, `Squircle.swift`, `Components.swift`, `NeatAnnotation.swift`, `Motion.swift`, `NaradaSound.swift`.

### 1.1 Color Tokens (Adaptive Dark / Light; strict WCAG AA ≥ 4.5:1)

| Token | Dark (`DarkHex`) | Light (`LightHex`) | Role |
|---|---|---|---|
| `chrome` / `rail` | `#0B0C0E` | `#F3F4F6` | Recessed sidebar, tab tracks, table headers |
| `canvas` | `#101114` | `#FFFFFF` | Primary workspace canvas |
| `canvasCard` / `card` | `#15171C` | `#FAFAFB` | Elevated cards |
| `canvasSoft` / `elevated` | `#1B1E25` | `#F1F3F5` | Inputs, secondary buttons, recessed bars |
| `canvasHover` / `hover` | `#22262F` | `#E5E7EB` | Hovered rows / raised controls |
| `ink` | `#F4F4F5` | `#111827` | Primary text |
| `body` | `#A1A7B3` | `#3F4856` | Secondary / body text |
| `muted` / `faint` | `#8C94A3` | `#525B69` | Tertiary / metadata text (both map to `nsMuted`) |
| `accent` | `#60A5FA` | `#1D4ED8` | Primary brand accent (Ice Blue / Cobalt) |
| `accentHover` | `#7DB6FC` | `#1E40AF` | Hovered accent |
| `onAccent` | `#0B0C0E` | `#FFFFFF` | Text on accent fill |
| `success` | `#34D399` | `#046C4E` | Passing / live / done |
| `warning` | `#FBBF24` | `#9A4A04` | Attention / stale / pending / upper bound |
| `danger` | `#F87171` | `#B91C1C` | Error / blocked / destructive (`dangerStrong`: `#EF4444` dark / `#B91C1C` light) |
| `hairline` | white 6% | black 9% | Structural 1px divider |
| `hairlineSubtle` | white 4% | black 6% | Layered divider |
| `hairlineStrong` | white 12% | black 16% | Focused / raised border |
| `lip` | white 8% | white 90% | Top specular edge highlight on squircles |
| `hoverWash` | white 4.5% | black 4% | Row hover wash |
| `selectionWash` | accent 12% | accent 9% | Selected row/pill wash |
| `accentSubtle` | accent 11% | accent 8% | Accent chip background |
| `accentBorder` | accent 28% | accent 24% | Selected/accent border |
| `scrim` | black ~50% | black ~45% | Modal / Command Palette backdrop |

High Contrast (`accessibilityDisplayShouldIncreaseContrast`) overrides `adaptiveHairline` to `#525866` (dark) / `#64748B` (light), `adaptiveHairlineSubtle` to `hairlineStrong`, and `adaptiveHairlineStrong` to `#71717A` (dark) / `#475569` (light).

Compatibility aliases: `accentSunset` = `warning`, `accentDusk` = `accent`, `twilight` = `accent`, `blocked` = `danger`, `review` = `accent`, `planning` = `warning`, `info` = `accent`.

### 1.2 Appearance Modes (`NaradaAppearance`)

Picker cases (`NaradaAppearance.pickerCases`): `Dark`, `Light`, `System`. Legacy raw value `parchment` maps to label `"Light"` and `.light` color scheme.

### 1.3 Typography (`NaradaType`, minimum 11pt everywhere)

| Role | Font Spec |
|---|---|
| `windowTitle` | 15pt, `.semibold`, tracking `-0.2pt` (`-1/75 em`) |
| `readout(size)` | `size`pt, `.medium`, `.monospacedDigit()` |
| `sectionLarge` | 13pt, `.medium` |
| `section` | 12pt, `.semibold` |
| `sidebarHeading` | 12pt, `.medium` |
| `listTitle` / `body` | 13pt, `.regular` |
| `listTitleActive` / `bodyEmphasis` | 13pt, `.medium` |
| `tab` / `chrome` / `iconChrome` | 12pt, `.medium` |
| `listMeta` / `meta` | 11pt, `.regular` |
| `legend` | 11pt, `.medium` |
| `mono` | 11pt, `.regular`, `.monospaced` |
| `monoSmall` | 11pt, `.medium`, `.monospaced` |

### 1.4 Spacing, Radii & Dimensions

- **Spacing (4px scale):** `spaceXs` 4, `spaceSm` 8, `spaceMd` 12, `spaceLg` 16, `spaceXl` 24.
- **Radii (continuous squircle):** `radiusSm` 4, `radiusChrome` 6, `radiusMd` 8, `radiusCard` 12, `radiusPanel` 16, `radiusSheet` 20, `radiusPill` 9999.
- **Concentric helper:** `max(4, outer - padding)`.
- **Controls:** `buttonHeight` 28, `iconSlot` 14, `markCorner` 8, `minPointerTarget` 24, `recommendedPointerTarget` 28.
- **Popover:** `420×600`.
- **Hub chrome shape rule:** `naradaHubChrome == true` renders continuous rounded rects (`6px` radius) for `StatusBadge`, `AttentionBadge`, `MetricChip`, `FilterPill`, `ActionButton`; `false` (Popover) renders `Capsule()` pills.

### 1.5 Icon System (`NaradaIconName` — Phosphor Icons 2.1.1)

Sizes (`NaradaIconSize`): `small` 12, `compact` 14, `regular` 16, `large` 20. Auto-selects bold stroke at `<= 12pt`.

Complete enum (81 cases): `appWindow`, `archive`, `arrowClockwise`, `arrowDown`, `arrowLeft`, `arrowRight`, `arrowUp`, `arrowUpRight`, `arrowsClockwise`, `bell`, `bellSlash`, `brain`, `broadcast`, `caretDown`, `caretLeft`, `caretRight`, `caretUpDown`, `check`, `checkCircle`, `circle`, `clipboard`, `clock`, `clockCounterClockwise`, `code`, `command`, `compass`, `copy`, `cornersOut`, `cpu`, `dotsThree`, `eye`, `eyeSlash`, `flagCheckered`, `folder`, `folderOpen`, `gauge`, `gearSix`, `gitBranch`, `graph`, `hardDrive`, `hourglass`, `info`, `key`, `lightning`, `link`, `listBullets`, `listChecks`, `lockSimple`, `magnifyingGlass`, `minus`, `paperPlaneRight`, `pencilSimple`, `play`, `plugs`, `plus`, `power`, `pulse`, `pushPin`, `pushPinSlash`, `question`, `scroll`, `sealCheck`, `shareNetwork`, `shieldCheck`, `shieldWarning`, `slidersHorizontal`, `speakerHigh`, `speakerSlash`, `stethoscope`, `stop`, `target`, `terminal`, `textAlignLeft`, `trash`, `tray`, `warning`, `warningCircle`, `waveform`, `wifiSlash`, `x`, `xCircle`.

### 1.6 Shared Primitives

- **`NaradaInfoTip`**: `16×16` hit target around `12pt` `.info` icon; click toggles popover (`maxWidth: 240`, `padding: 12`, `canvasCard`, `arrowEdge: .bottom`); also sets `.help(text)`.
- **`NaradaTimeFormat.human`**: `"Just now"` (<45s), `"{m}m ago"` (<1h), `"h:mm a"` (today), `"'Yesterday' h:mm a"`, `"MMM d, h:mm a"`, fallback `"—"`.
- **`NaradaAnimatedBar`**: height `6` default; track `canvasSoft`, fill animated on appear via spring `(response: 0.55, dampingFraction: 0.85)`; optional `showThresholdTicks` draws 1px `hairlineStrong` ticks at `50%` and `80%`.
- **`NaradaMetricColumnHeader`**: `HStack(spacing: 12)`, `padding(.horizontal, 12)`, `padding(.vertical, 7)`, `chrome` background, bottom `hairline`.
- **`NaradaHairlineCard`**: default `padding: 14`, `cornerRadius: 12`, `fill: canvasCard`, `litTop: true`.
- **`NaradaGlass` / `NaradaGlassCapsule`**: native macOS 26 `.glassEffect` with `NSVisualEffectView` (`.popover`/`.hudWindow`) fallback on macOS 14–25 and solid `canvasSoft` when Reduce Transparency is enabled. Used on floating chrome (dispatch dock, toast/glass groups).
- **`VeenaMark`**: squircle card containing double-crossing bezier curves + `accentSunset` (warning amber) center dot.
- **`ObsidianShard`**: purple/accent diamond glyph used for Obsidian buttons.
- **`StatusBadge`**: dot (or SF Symbol when Differentiate Without Color is on) + `status.label`. `ProjectStatus` mapping:
  - `.inProgress` → `"In progress"` / `accent`
  - `.completed` → `"Done"` / `success`
  - `.blocked` → `"Blocked"` / `danger`
  - `.needsReview` → `"Needs review"` / `warning` (note: `ProjectStatus.color` uses `review` = `accent`, while `NaradaTheme.statusInk` uses `warning`!)
  - `.planning` → `"Planning"` / `warning`
  - `.unknown` → `"Idle"` / `muted`
- **`BreathingStatusDot`**: `6×6` circle; pulses opacity `1.0 → 0.45` over `1.6s` repeating when `isLive && !reduceMotion`.
- **`NaradaCommandChip`**: monospace command + `.copy` icon (`height: 24`), swaps to `.check` + `"Copied"` for `1.5s`.
- **`ActionButton`**: `height: 28`, `padding(.horizontal, 12)`, kinds: `.primary` (`ink` fill / `canvas` text — note: NOT Ice Blue!), `.secondary` (`canvasSoft` fill / `ink` text), `.ghost` (transparent / `body` text), `.destructive` (`danger` 12% fill / `danger` text).
- **`NaradaSound`**: 8 procedural PCM cues (`Select`, `Toggle`, `Copy`, `Dispatch`, `Approve`, `Deny`, `Complete`, `Error`), default enabled `true`, volume `0.40`, muted in tests/headless.
- **`Motion`**: `micro` 0.12s, `state` 0.16s, `snappy` 0.22s, `panel` spring(0.28, 0.86), `press` spring(0.18, 0.82), `hover` timingCurve(0.23,1,0.32,1) 0.14s, `glide` spring(0.24, 0.88), `palette` spring(0.22, 0.86), `toast` spring(0.26, 0.84). Reduce Motion uses `0.05s` linear.

### 1.7 Known Visual/UX Notes (System-Wide)

- `ActionButton(kind: .primary)` uses inverted ink (`ink` bg, `canvas` text — white on obsidian in dark mode, near-black on white in light mode), NOT `accent` (`#60A5FA` / `#1D4ED8`).
- `ProjectStatus.needsReview.color` returns `NaradaTheme.statusReview` (`accent` blue), whereas `NaradaTheme.statusInk(for: .needsReview)` returns `warning` (amber).
- `NaradaTheme.faint` is an alias for `NaradaTheme.muted` (same color value).

---

## 2. Menu Bar Status Item, Context Menu, Main Menu Bar & Notifications

File: `AppDelegate.swift`, `Components.swift` (`menubarMarkImage()`).

1. **Purpose & Host Frame**
   - Always-resident `NSStatusItem` (`NSStatusItem.variableLength`) hosting `18×18` template `menubarMarkImage()` (double-curve Veena mark + center dot, accessibility description `"Narada"`).
   - macOS top main menu bar with 5 menus: `Narada`, `File`, `View`, `Window`, `Help`.
   - `UNUserNotificationCenter` approval category `narada.approval`.
   - Custom URL scheme `narada://`: `narada://hub`, `narada://open`, `narada://project/<name>` (copies context), `narada://handoff/<name>` (copies handoff).
2. **Exact Hierarchy, Layout & Responsiveness**
   - Standard AppKit `NSMenu`s; no custom sizing.
   - Right-click (or Ctrl-click) on status bar item opens context menu; left-click toggles `NSPopover`.
   - Activation policy switches dynamically between `.accessory` (menu bar only) and `.regular` (Dock icon visible when `showInDock`, Hub window open, or Settings window open).
3. **Exact Visible Text & Labels**
   - **Status item right-click context menu:**
     - Active project (first non-completed, else first):
       - `"Copy Context — {project.name}"`
       - `"Copy Handoff — {project.name}"`
       - `"Open Folder — {project.name}"`
       - `"Open in Obsidian — {project.name}"` *(only if `enableObsidianIntegration && NaradaPaths.isObsidianConfigured`)*
     - Up to 3 other non-completed projects as submenus titled `"{project.name}"`, each containing: `"Copy Context"`, `"Copy Handoff"`, `"Open Folder"`, optional `"Open in Obsidian"`.
     - `"Open Export Folder"`
     - `"Open Hub"`
     - `"Settings…"` (`⌘,`)
     - `"Quit Narada"` (`⌘Q`)
   - **Main Menu Bar:**
     - **Narada:** `"About Narada"`, `"Settings…"` (`⌘,`), `"Services"` submenu, `"Hide Narada"` (`⌘H`), `"Hide Others"` (`⌥⌘H`), `"Show All"`, `"Quit Narada"` (`⌘Q`)
     - **File:** `"New Project…"` (`⌘N`), `"Close Window"` (`⌘W`)
     - **View:** `"Activity"` (`⌘1`), `"Attention"` (`⌘2`), `"Capacity"` (`⌘4`), `"Refresh"` (`⌘R`), `"Toggle Sidebar"` (`⌥⌘S`)
     - **Window:** `"Minimize"` (`⌘M`), `"Zoom"`, `"Bring All to Front"`
     - **Help:** `"Welcome Tour…"`, `"Narada Help"` (`⌘?`, opens `https://github.com/harshabala/narada`)
   - **Notification Actions (`narada.approval`):** `"Approve"` (`.authenticationRequired`), `"Deny"` (`.destructive`).
4. **Icons & Status Indicators**
   - Template `18×18` `menubarMarkImage()` (no badge count or status dot on the menu bar icon itself).
5. **Interactive Flows & States**
   - Left-click toggles popover, refreshes store, syncs bridge status, updates popover `behavior` (`.applicationDefined` if pinned, `.transient` otherwise).
   - `Esc` inside popover first calls `store.dismissLayer()`; if no active sheet, closes popover.
   - Global mouse-down monitor closes popover when unpinned.
   - Notification default click opens Hub on project's `Attention` tab.
   - On launch: if `!welcomeWizardCompleted && store.projects.isEmpty`, opens Hub with Welcome Wizard; else if first launch, empty projects, or `--open-hub`, opens Hub.
6. **Current Known Visual/UX Notes**
   - Main **View** menu omits `Overview` (`⌘3`), `Pipeline` (`⌘5`), and `Settings` (`⌘6`) — only `Activity` (`⌘1`), `Attention` (`⌘2`), and `Capacity` (`⌘4`) appear.
   - `Toggle Sidebar` (`⌥⌘S`) sends `NSSplitViewController.toggleSidebar(_:)`, but the Hub uses a custom `HStack` with fixed `248px` sidebar rather than `NSSplitViewController`, so the shortcut has no effect.

---

## 3. Menu Bar Popover (`HubView`)

File: `HubView.swift`.

1. **Purpose & Host Frame**
   - Quick-triage menu bar popover anchored to `NSStatusItem` (`preferredEdge: .minY`).
   - **Fixed dimensions:** `420×600` (`NaradaTheme.popoverWidth × popoverHeight`). Scroll area capped at `maxHeight: 460`.
   - Outer `1px` `adaptiveHairline` border, `canvas` background, `naradaHubChrome = false` (uses capsule pills).
2. **Exact Hierarchy, Layout & Responsiveness**
   - Root `VStack(spacing: 0)`: if `activeSheet` is `.archiveConfirm`, `.settings`, or `.newProject`, replaces entire popover contents with that layer (Section 19). Otherwise:
     1. `HeaderBar`: `padding(horizontal: 14, top: 14, bottom: 10|6)`. Left: `VeenaMark(26)` + title stack (`"Narada"`, `"Shared project memory"`). Right: `HeaderBridgeStatusButton` + 4 `IconButton`s (`28×28` circles, `4pt` spacing). Optional inline `"Notice"` error card below header.
     2. `FilterBar`: horizontal pill track (`padding: 3`, `chrome` fill, `radiusMd`), `padding(horizontal: 14, top: 2, bottom: 10)`, bottom subtle hairline. Trailing `Spacer()`.
     3. `ScrollView(.vertical, showsIndicators: false)` (`maxHeight: 460`): `LazyVStack(spacing: 8)` with `padding(vertical: 10, horizontal: 12)` containing `ProjectCard`s, OR `StateView` (`loadingSkeleton`), `EmptyVault`, or `EmptyFilter`.
     4. Subtle `NaradaHairline`.
     5. `FooterBar`: `padding(horizontal: 14, vertical: 10)`, `chrome` background. Left: `"Open folder"` button + optional `"Open notes"` button (only if `NaradaPaths.isObsidianConfigured`). Right: `Refresh` and `Quit` `IconButton`s.
   - No horizontal resizing; titles truncate with `.tail`; card descriptions wrap up to 2 lines.
3. **Exact Visible Text & Labels**
   - Title: `"Narada"` / Subtitle: `"Shared project memory"`
   - Bridge button: `"Live"` (help: `"Pause the local HTTP bridge"`, a11y: `"Pause bridge"`) or `"Off"` (help: `"Start the local HTTP bridge"`, a11y: `"Start bridge"`). Help shows `store.lastError` if non-nil.
   - Header icon button tooltips: `"Open Hub"`, `"Unpin (auto-close on click away)"` / `"Pin (stay open until closed)"`, `"New project"`, `"Settings (⌘,)"`.
   - Error banner: `"Notice"`, `error` (max 2 lines, mono), button `"Dismiss"`.
   - Filter segments (`ProjectFilter.allCases`): `"Attention"` (with numeric count badge if `> 0`), `"Active"`, `"All"`, `"Done"`.
   - Footer buttons: `"Open folder"` (help: `"Reveal project folder in Finder"`), `"Open notes"` (help: `"Open notes in Obsidian"`, conditional), refresh icon (help: `"Refresh"`), power icon (help: `"Quit Narada"`).
   - Empty filter states: see Section 20.
4. **Icons & Status Indicators**
   - Header icon buttons: `.appWindow`, `.pushPin` / `.pushPinSlash`, `.plus`, `.gearSix`.
   - Bridge dot: `BreathingStatusDot` — `success` (`isLive: true`) or `muted` (`isLive: false`).
   - Error banner: `.warning` (`warning` color).
   - Footer: `.folder`, `ObsidianShard()`, `.arrowClockwise`, `.power`.
5. **Interactive Flows & States**
   - Clicking `Live`/`Off` calls `store.toggleBridge()`.
   - Clicking pin toggles `isPopoverPinned` (switches `NSPopover.behavior`).
   - Filter pill transition uses `matchedGeometryEffect(id: "activeFilterPill")`.
   - Loading state shows 3 shimmer skeleton cards (`StateView(.loadingSkeleton)`).
   - Empty vault shows onboarding 4-step checklist (`StateView(.firstRunNoProjects)`).
   - Empty `Attention` filter shows `"All clear. No open issues or pending approvals. Last activity {time}."` + `"Show all"`.
   - Hover tracking uses `SuperHoverRegion(name: "popoverHover")`.
6. **Current Known Visual/UX Notes**
   - Uses capsule pills (`naradaHubChrome = false`), contrasting with the Hub's `6px` squircle chrome.
   - Popover `Settings` button opens the standalone `SettingsWindow` (via `store.openSettings()`), whereas `SettingsLayer` in `Sheets.swift` is only shown if `store.activeSheet == .settings`.

---

## 4. Popover Project Card (`ProjectCard`)

Files: `ProjectCard.swift`, `CardActionStateMachine.swift`.

1. **Purpose & Host Frame**
   - Single project triage card inside the `420×600` popover scroll list (~`396px` wide minus `24px` horizontal padding).
2. **Exact Hierarchy, Layout & Responsiveness**
   - `VStack(alignment: .leading, spacing: 10)`, `padding: 14`, `radiusCard` (`12`), `canvasCard` fill (or `canvasSoft` on hover), `litTop: true`.
   - Rows:
     1. Top meta row: human timestamp (`lineLimit(1)`) + optional `"Stale"` `NeatMarker` + `Spacer` + `StatusBadge`.
     2. Title & focus block: project name (`14pt semibold`, `-0.2pt` tracking, `lineLimit(1)`, `.tail`) + optional `activeFocus` (`12pt`, `body`, `lineLimit(2)`).
     3. Agent handoff row: `lastAgent` (mono, `muted`) + optional `.arrowRight` (`11pt`) + `handoffTarget` (monoSmall, `accent`).
     4. Optional `StreamingActivityBanner` (only when `store.isExecutorRunning(for: project)`).
     5. `ActionButtonGroup`: state-driven primary/secondary buttons + `Spacer` + `28×28` circular `•••` menu button.
3. **Exact Visible Text & Labels**
   - Optional marker: `"Stale"` (amber marker pill).
   - `StreamingActivityBanner`: `activityText` (default `"Supervisor running…"`), elapsed tag `"+{s}s"` (<60s) or `"MM:SS"`, help `"Open live stream in Hub"`.
   - Action button states (`CardActionStateMachine.resolve` priority order):
     1. `.approveDeny` (pending approval exists): `"Approve"` (primary), `"Deny"` (secondary), `"Inspect"` (secondary).
     2. `.openIssue` (status `blocked` or `needsReview`): `"Open issues"` (secondary), `"Copy context"` / `"Copied"` (secondary).
     3. `.watch` (executor running): `"Watch"` (secondary), `"Stop"` (destructive).
     4. `.dispatch` (not completed, has `handoffTarget`, supervisor not running): `"Dispatch"` (primary), `"Copy context"` / `"Copied"` (secondary).
     5. `.open` (fallback): `"Open Hub"` (secondary).
   - Overflow menu (`•••`, help `"More actions for {project.name}"`):
     - `"Handoff to…"` submenu: `"Claude Code"`, `"Codex"`, `"Grok"`, `"Antigravity"`
     - `"Copy handoff"` / `"Copied handoff"`
     - `"Copy context"` / `"Copied context"`
     - `"Open project folder"`
     - `"Open in Obsidian"` *(only if `NaradaPaths.isObsidianConfigured`)*
     - `"Archive {project.name}…"` (destructive)
4. **Icons & Status Indicators**
   - Handoff arrow: `.arrowRight` (`11pt`).
   - Running banner: `BreathingStatusDot(accent, live: true)` + `.caretRight` (`11pt`).
   - Action icons: `.shieldCheck`, `.x`, `.sealCheck`, `.warningCircle`, `.copy`/`.checkCircle`, `.play`, `.pulse`, `.stop`, `.appWindow`, `.dotsThree`.
5. **Interactive Flows & States**
   - Focusable card: pressing `Return` opens Hub focused on that project.
   - Tapping `StreamingActivityBanner` opens Hub on `.activity` tab.
   - `"Handoff to…"` calls both `recordHandoff` and `dispatch`.
   - `"Approve"` / `"Deny"` resolve immediately (no 2-step confirm in popover, unlike Hub `ApprovalCard`).
6. **Current Known Visual/UX Notes**
   - Popover `Approve` / `Deny` buttons execute immediately without confirmation, whereas Hub `AttentionTab` uses a 2-step inline confirmation.
   - `Open in Obsidian` check in `ProjectCard` checks only `NaradaPaths.isObsidianConfigured`, without checking `store.enableObsidianIntegration` (unlike `HubSidebar`, `HubDetail`, and `AppDelegate`).

---

## 5. Hub Window Shell & Navigation Architecture (`HubWindow` / `HubDetail`)

Files: `HubWindow.swift`, `HubDetailView.swift`.

1. **Purpose & Host Frame**
   - Primary detached desktop workspace window (`NSWindow`, title `"Narada Hub"` hidden, `titlebarAppearsTransparent = true`, `fullSizeContentView`, autosave `"NaradaHubWindow"`).
   - **Default size:** `1040×680`.
   - **Minimum size:** `880×560` (resizable; no max size).
   - Sets `environment(\.naradaHubChrome, true)`.
2. **Exact Hierarchy, Layout & Responsiveness**
   - `ZStack`:
     1. Base `HStack(spacing: 0)`:
        - `HubSidebar`: **fixed `248px` width**, full height, clipped.
        - `1px` vertical `adaptiveHairline` divider.
        - `HubDetail`: flexible (`maxWidth: .infinity, maxHeight: .infinity`), clipped.
     2. Hidden keyboard-only `⌘K` button (`opacity: 0`, `0×0`, `allowsHitTesting: false`, `accessibilityHidden: true`).
     3. Floating `NaradaToastOverlay` aligned `.top` (`padding(.top, 14)`, `zIndex: 50`).
     4. `CommandPaletteOverlay` (`zIndex: 100`) when `isCommandPaletteOpen`.
   - `HubDetail` routes:
     - `isShowingSettings == true` → `HubSettingsDetailView` (Section 15)
     - Else `navSection == .projects` → `HubProjectDetailView`
     - Else `navSection == .skills` → `SkillsLibraryView` (Section 13)
     - Else `navSection == .logs` → `GlobalLogsView` (Section 14)
   - `HubProjectDetailView` vertical stack:
     1. Header row (`padding: horizontal 24, top 18, bottom 12`): project title (`15pt semibold`, `lineLimit(1)`, `.tail`) + `26×26` `•••` options menu + `Spacer`.
     2. Conditional **Bridge down/reconnecting banner** (hidden when `.live`). Checked every `2s` via `TimelineView`.
     3. Conditional **Projection issue banner** (shown when an open issue title contains `"Projection"` or `"cannot write iCloud"`).
     4. Conditional **Inline error banner** (shown when `hubStore.lastError != nil`; never unmounts workspace).
     5. `HubWorkspaceTabBar` (`padding: horizontal 24, bottom 10`).
     6. Subtle `NaradaHairline`.
     7. Tab content (or `StateView(.loadingSkeleton)` while loading with empty tasks & events).
   - Window-level `.sheet` host for: `.welcomeWizard`, `.newProject` (`440×320`), `.settings` (`580×460` legacy `SettingsLayer`), `.archiveConfirm` (`400×260`).
   - Background polling: `HubStore` refreshes selected project every `4.0s` + live SSE updates via `HubStreamBridge` (`down` if heartbeat age > 20s).
3. **Exact Visible Text & Labels**
   - Empty project selection title: `"No project selected"`.
   - Header options menu (`•••`, help `"Project options"`):
     - `"Copy Context"` → toast `"Copied context for {name}"`
     - `"Copy Handoff"` → toast `"Copied handoff for {name}"`
     - `"Reveal in Finder"`
     - `"Open in Obsidian"` *(only if `enableObsidianIntegration && NaradaPaths.isObsidianConfigured`)*
     - `"Archive Project…"` (destructive)
   - Archive alert: title `"Archive '{selectedProject}'?"`, message `"Archiving removes this project from your active sidebar. Its events and handoff history remain intact in the local store."`, buttons `"Archive Project"` (destructive), `"Cancel"`.
   - Bridge banner status labels: `"Live"` / `"Live · {age}s ago"` (hidden), `"Reconnecting…"`, `"Bridge Down"` (+ button `"Start bridge"`).
   - Projection issue banner: `projectionIssue.title`, optional `evidence`, button `"View Issues"` (switches to Attention tab).
   - Inline error banner: `hubStore.lastError` (e.g., `"Authentication failed."`, `"Could not reach the bridge."`, `"Failed to save supervisor settings."`, `"Failed to resolve approval."`), button `"Retry"`, close icon (a11y `"Dismiss error"`).
4. **Icons & Status Indicators**
   - Header menu: `.dotsThree`.
   - Bridge banner: `.arrowsClockwise` (reconnecting) / `.wifiSlash` (down).
   - Projection banner: `.warning` (`warning` color).
   - Error banner: `.xCircle` (`danger` color), dismiss `.x`.
   - Unused `ConnectionPill` helper also exists in `HubDetailView.swift` (`.checkCircle`, `.arrowsClockwise`, `.wifiSlash` in Differentiate Without Color mode).
5. **Interactive Flows & States**
   - `⌘K` toggles `CommandPaletteOverlay`.
   - `HubStore` defaults to `.overview` tab on first open unless persisted in `UserDefaults` (`narada.hubSelectedTab`).
   - `HubWorkspaceTabBar` shortcuts: `⌘1` Activity, `⌘2` Attention (hidden shortcut stays active when tab is hidden), `⌘3` Overview, `⌘4` Capacity, `⌘5` Pipeline, `⌘6` Settings.
   - `Retry` repeats the specific failed operation (`HubErrorRetry`: `.reloadToken`, `.saveSettings`, `.resolveApproval`, `.startBridge`).
6. **Current Known Visual/UX Notes**
   - **`⌘K` has NO visible button** anywhere in the window chrome — it is strictly keyboard-only (hidden `0×0` button in `HubRootView`).
   - Tab shortcut digits are **out of visual left-to-right order**: visible order is `Activity (⌘1) · [Attention (⌘2)] · Pipeline (⌘5) · Overview (⌘3) · Capacity (⌘4) · Settings (⌘6)`.
   - `Attention` tab is **hidden** unless `attentionCount > 0` or currently selected (pressing `⌘2` still switches to it).
   - `HubStore` also initializes `selectedTab` from `UserDefaults`, while `selectedWorkspaceTab` always starts at `.overview` (not persisted across launches).
   - `Archive` alert in `HubDetailView` uses a native macOS `.alert`, whereas `HubSidebar` right-click uses `projectStore.pendingArchive` (`ArchiveConfirmLayer` sheet).

---

## 6. Hub Sidebar (`HubSidebar`)

File: `HubSidebarView.swift`.

1. **Purpose & Host Frame**
   - Persistent left navigation rail inside Hub window.
   - **Fixed width:** `248px`, full window height, background `chrome` (`#0B0C0E` dark / `#F3F4F6` light).
2. **Exact Hierarchy, Layout & Responsiveness**
   - `VStack(alignment: .leading, spacing: 0)`:
     1. **Brand row** (`padding: horizontal 14, top 38, bottom 12` — clears macOS traffic lights): `VeenaMark(20)` + `"Narada"` (`13pt semibold`).
     2. **Top-level segmented nav switcher** (`padding: 3`, `canvasSoft` fill, `radiusMd`, `padding: horizontal 12, bottom 12`): 3 equal-width (`maxWidth: .infinity`, `height: 24`) segments: `Projects`, `Skills`, `Logs`.
     3. **Conditional body:**
        - **When `navSection == .projects`:**
          - Search input (`height: 28`, `canvasCard` fill, `radiusChrome`, `padding: horizontal 12, bottom 14`) with `.magnifyingGlass`, placeholder `"Filter projects"`, optional clear button (`20×20`).
          - Section header (`padding: horizontal 14, bottom 6`): `"Projects"` + count (mono) + `Spacer` + `24×24` `+` button.
          - `ScrollView(.vertical, showsIndicators: false)` (`padding: horizontal 8, bottom 10`) containing `SidebarProjectRow`s (each `padding: horizontal 9, vertical 7`, `radiusChrome`, `SuperHoverRegion(name: "sidebarHover")`), OR centered empty text (`"No projects tracked"` / `"No matching projects"`).
          - Projects sort with `needsAttentionEffective` first, then alphabetical case-insensitive.
        - **When `navSection == .skills` or `.logs`:**
          - Quiet description block (`padding: horizontal 14, top 4`, pinned top-leading). Logs also shows `"Refresh logs"` secondary button (`height: 26`).
     4. Subtle `NaradaHairline`.
     5. **Footer** (`padding: 8`): strictly one full-width button `"App settings"` (`height: 28`, `radiusChrome`).
3. **Exact Visible Text & Labels**
   - Brand: `"Narada"`
   - Nav segments: `"Projects"`, `"Skills"`, `"Logs"`
   - Search placeholder: `"Filter projects"` (clear help: `"Clear search"`)
   - Section header: `"Projects"`, `"{count}"`, `+` button (help: `"New project (⌘N)"`)
   - Row status subtitle: `"Needs attention"` (amber, when `needsAttn`), else `project.activeFocus` (1 line, tail-truncated, when non-empty).
   - Empty list states: `"No projects tracked"`, `"No matching projects"`.
   - Skills quiet panel: `"Skills library"` / `"Browse, inspect, and sync reusable agent skills across your connected tools."`
   - Logs quiet panel: `"Global logs"` / `"Review recent events and agent actions across every tracked project."` / button `"Refresh logs"`.
   - Footer: `"App settings"` (help: `"App settings (⌘,)"`).
   - Row context menu: `"Copy Context"`, `"Copy Handoff"`, `"Reveal in Finder"`, `"Open in Obsidian"` *(conditional)*, `"Archive Project…"` (destructive).
4. **Icons & Status Indicators**
   - Nav segment icons (`11pt`): `Projects` → `.folder`, `Skills` → `.code`, `Logs` → `.scroll`.
   - Search: `.magnifyingGlass` (`12pt`, `accent` when focused), clear `.xCircle` (`12pt`).
   - Add project: `.plus` (`12pt`).
   - Project row indicator (`11×11` slot): `6×6` dot — `warning` if `needsAttn`, `accent` if selected, `muted@35%` otherwise (switches to `.warning` icon when Differentiate Without Color is on).
   - Footer: `.gearSix` (`14pt`).
5. **Interactive Flows & States**
   - Switching to `Logs` triggers `hubStore.refreshGlobalLogs()`.
   - Clicking a project row selects it, switches `navSection = .projects`, closes `App settings`, and uses `matchedGeometryEffect(id: "activeSidebarRow")`.
   - Selected segment uses `matchedGeometryEffect(id: "sidebarNavSegmentThumb")`.
   - On appear / projects change, auto-selects first filtered project if current selection is invalid.
   - Hover state driven by `SuperHoverRegion` (`"sidebarHover"`).
   - Copy actions show floating toast (`"Copied context for {name}"` / `"Copied handoff for {name}"`).
6. **Current Known Visual/UX Notes**
   - Footer is **strictly just `App settings`** — no version label, no bridge status dot, no appearance switch, no `⌘K` button (all live in App settings or keyboard).
   - `SidebarCommandButton` (`⌘K` pill) is defined as a `private struct` in `HubSidebarView.swift:318`, but is **unused / never mounted**.
   - **No project search clear keyboard shortcut** and no `⌘F` focus binding.
   - `Logs` nav segment uses Phosphor `.scroll` (not a terminal/list icon).

---

## 7. Project Tab — Activity (`ActivityTab`)

File: `ActivityTabViews.swift`.

1. **Purpose & Host Frame**
   - Primary live execution tab for the selected project: live streaming status, goal verification bar, active task claims/leases, chronological event table, and floating dispatch dock.
   - Content scrolls inside Hub detail pane (`maxWidth: 920`, `padding: horizontal 24, top 16, bottom 108`).
   - Floating bottom dispatch dock pinned with `padding: horizontal 20, bottom 14` over a `92pt` vertical fade gradient (`canvas` transparent → 85% → 100%).
2. **Exact Hierarchy, Layout & Responsiveness**
   - `ZStack(alignment: .bottom)`:
     - `ScrollView(.vertical, showsIndicators: true)` with `SuperHoverRegion(name: "activityHover")` and `LazyVStack(alignment: .leading, spacing: 20)`:
       1. Optional `StreamingActivityBanner` (shown when `isDispatching` or executor activity exists).
       2. **Goal check bar**: single-row `NaradaSquircle` card (`padding: h 14, v 10`, `radiusCard`, `litTop: true`). When editing, expands a second card below with command input + optional `maxHeight: 120` scrollable output tail.
       3. **Active claims & leases**: header (`"Active claims & leases"`, count, `NaradaInfoTip`, `Spacer`, `"Add task"`/`"Cancel"` button). Optional inline new-task row. Either quiet empty card OR grouped card of rows, each with title (`lineLimit(1)`), agent chip, live `LeaseCountdownText`, right-aligned `"Done"` button (`width: 74, height: 26`), and `4pt`-tall `NaradaAnimatedBar` TTL bar.
       4. **Recent trail**: header (`"Recent trail"`, count, `NaradaInfoTip`) + `TimelineTab` card (up to `1000` events).
     - Gradient fade mask (`height: 92`, `allowsHitTesting: false`).
     - **Floating Liquid Glass Dispatch Dock (`DispatchSection`)**:
       - Optional expandable `DispatchHistorySection` above dock (last 10 dispatches, `naradaGlass(.bar, elevated: true)`).
       - Optional `dispatchOutcome` banner (`naradaGlass(.tinted(...), elevated: true)`).
       - Main dock bar (`padding: h 10, v 8`, `radiusPanel - 2` = `14`, `.bar` glass, `elevated: true`): Executor `Menu` (`layoutPriority(2)`) · status dot + label (`layoutPriority(2)`) · optional `NaradaCommandChip` fix command OR live activity / `nextTaskTitle` (`minWidth: 24`, flex) · optional history icon button (`28×28`) · either `"Dispatch"` primary button OR `ProgressView` + elapsed `"{s}s"` + `"Stop"` destructive button.
   - **Table Columns — `Recent trail` (`TimelineTab`):**
     | Column | Width | Alignment | Content |
     |---|---|---|---|
     | `Time` | `92pt` fixed | leading | `NaradaTimeFormat.human(event.ts)`, mono, tabular |
     | `Agent` | `104pt` fixed | leading | Stripped markdown `event.actor`, monoSmall, tail-truncated |
     | `Event / Action` | flex (`∞`) | leading | `event.summary` (or fallback type label), `lineLimit(2)` |
     | `Status` | `88pt` fixed | trailing | Derived status word (colored) |
3. **Exact Visible Text & Labels**
   - Goal check bar: `"Goal check"`, tip `"Verification command the supervisor runs after agent work to confirm builds, tests, or project goals pass."`, status capsules `"Not configured"` / `"Passing"` / `"Failing"`, optional `"exit {code}"`, buttons `"Set check"` / `"Edit check"` / `"Close"`.
   - Goal editor: `"Command run by the supervisor to verify project completion"`, placeholder `"e.g. bun test or ./scripts/check.sh"`, button `"Save & run"`.
   - Active claims header: `"Active claims & leases"`, tip `"Tasks currently leased by an agent. Leases expire automatically if the agent stops reporting."`, buttons `"Add task"` / `"Cancel"`.
   - Add task inline: placeholder `"New task title"`, button `"Add"`.
   - Claims empty: `"No active claims. Agents acquire a lease automatically on dispatch."`
   - Claim row: `"Lease {countdown}"` (e.g. `"Lease 12m 34s"`, `"Lease 1h 02m"`, `"Lease expired"`), button `"Done"` (help: `"Mark task complete"` / `"Task complete"`).
   - Recent trail header: `"Recent trail"`, tip `"Chronological record of agent progress, artifacts, claims, handoffs, and goal checks for this project."`.
   - Trail status labels: `goal_check` → `"Passing"` / `"Failing"`, `issue_opened` → `"Issue"`, `issue_closed` → `"Resolved"`, `claim`/`claimed` → `"Claimed"`, `handoff` → `"Handoff"`, `done` → `"Done"`, `needs_review` → `"Review"`, `artifact` → `"Artifact"`, default → `"Logged"`.
   - Dispatch dock: executor choices `"Claude Code"`, `"Codex"`, `"Grok"`, `"Antigravity"`; status badges `"Checking…"`, `"Not installed"`, `"Log in required"`, `"Auth unknown"`, `"Ready"`; fallback task text `"No open task"`; buttons `"Dispatch"` (help: `"Run narada supervise --once"` / `"Resolve agent status to dispatch"`), `"Stop"` (help: `"Stop the running agent"`), `"Review"`, `"Retry"`.
   - Dispatch history: `"Recent dispatches ({count})"`, `"Clear"` → inline `"Confirm clear"` / `"Cancel"`.
   - Empty events: `StateView(.projectNoEvents)` → `"No events recorded yet. When agents start working, their trail will appear here."` + `"Log a test event"`.
4. **Icons & Status Indicators**
   - Goal check: `.target` (`muted`), `.checkCircle` (`success`), `.xCircle` (`danger`), `.pencilSimple`/`.x`.
   - Claims: `.plus`/`.x`, `.checkCircle` (empty), `.check` (`Done` btn). TTL bar & countdown urgency: `normal` (≥60s: `accent` bar / `muted` text), `warning` (<60s: `warning`), `expired` (≤0s: `danger`).
   - Dispatch dock: `.cpu` (`accent`), `.caretUpDown`, `.waveform` (running), `.caretDown`/`.clockCounterClockwise` (history), `.play` (`Dispatch`). Outcome: `.checkCircle` (`success`), `.shieldWarning` (`warning`), `.warningCircle` (`danger`).
   - History rows: `.checkCircle` (`passed`/`success`), `.minus` (`stopped`/`muted`), `.xCircle` (`failed`/`danger`).
5. **Interactive Flows & States**
   - Goal check `"Save & run"` calls `POST /api/goal` with `runNow: true`.
   - `"Add"` calls `POST /api/tasks`; `"Done"` calls `POST /api/tasks/complete` + toast `"Task marked done"`.
   - Dispatch runs `narada supervise <project> --once --executor <executor>`, polls events every `300ms` during execution, records up to 10 history items in `UserDefaults`.
   - Readiness disables `Dispatch` when no project selected, `hasLiveClaim == true`, CLI not installed, or `authStatus == .no` (`authStatus == .unknown` is allowed).
   - Newly ingested SSE events highlight with `selectionWash` (`highlightedEventId`).
   - Note: `activeClaims` only shows tasks where `status == "claimed"` or (`claimOwner != nil && status != "done"`). Unclaimed open tasks are NOT listed in the Claims card (only the first open/claimed task title shows in the dispatch dock!).
6. **Current Known Visual/UX Notes**
   - **No `Release` / `Unclaim` button** on active claim rows — only `Done` exists, because `BridgeClient` lacks an unclaim/release endpoint.
   - **Open (unclaimed) tasks have no list UI** in the current Hub — only active claims appear in `Active claims & leases`, while `ClaimsTab` (which listed all tasks) is legacy/unmounted.

---

## 8. Project Tab — Pipeline (`PipelineTabView`)

File: `PipelineTabView.swift`.

1. **Purpose & Host Frame**
   - Visualizes the 6-stage agent execution cycle, surfaces an actionable inline approval gate when pending, shows the event trace for the selected stage, and lists agent handoffs.
   - Scrollable column, `maxWidth: 960`, `padding: 24`, `VStack(spacing: 20)`.
2. **Exact Hierarchy, Layout & Responsiveness**
   - Vertical stack:
     1. **Header row**: Title `"Execution pipeline"` + `NaradaInfoTip`, subtitle `"{project} · {events.count} recorded events · {tasks.count} tasks"`. Right: optional status capsule (`"Running"` or `"{n} approval pending"`) + `"Refresh"` button (`height: 26`).
     2. **6-Stage interactive pipeline strip** (`NaradaHairlineCard`, `padding: 16`, `radiusPanel`): header (`"Cycle stages"` / `"Select a stage to inspect its trace"`) + horizontal `ScrollView` (`minWidth: 820`) of 6 stage cards (`minWidth: 128, maxWidth: 160` each) connected by `18pt` connector arrows.
     3. **Conditional Approval gate card** (shown when `!hubStore.approvals.isEmpty`; shows first pending approval with warning tint fill `warning@6%`, border `warning@32%`, optional diff scroll `maxHeight: 140`, buttons `"Approve & resume"` and `"Reject"`).
     4. **Inline Step trace card** (`NaradaHairlineCard`, `padding: 0`, `radiusCard`): header + optional claimed-tasks mini-list (only when `selectedStage == .taskClaimed && !claimedTasks.isEmpty`) + up to `12` matching events table (`prefix(12)`).
     5. **Agent handoffs section**: `NaradaQuietSectionHeader("Agent handoffs", count)` + table card of all `handoff` events.
   - **Table Columns — `Step trace`:**
     | Column | Width | Alignment | Content |
     |---|---|---|---|
     | `Time` | `112pt` | leading | `NaradaTimeFormat.human(event.ts)`, mono |
     | `Agent` | `104pt` | leading | `event.actor` (or `"—"`), `listMeta`, `lineLimit(1)` |
     | `Type` | `108pt` | leading | `event.type`, monoSmall, `accent` |
     | `Summary` | flex | leading | `event.summary` (wraps freely) |
   - **Table Columns — `Agent handoffs`:**
     | Column | Width | Alignment | Content |
     |---|---|---|---|
     | `Time` | `112pt` | leading | `NaradaTimeFormat.human(record.event.ts)`, mono |
     | `From → To` | `170pt` | leading | `fromAgent` → `toAgent`, `listMeta` |
     | `Summary` | flex | leading | `record.event.summary`, `lineLimit(2)` |
     | `Status` | `92pt` | trailing | Capsule `"Stale"` (`warning`) or `"Recorded"` (`success`) |
3. **Exact Visible Text & Labels**
   - Stages (default selected: `Executing`):
     1. `"Context loaded"` (empty: `"No context events have been recorded yet for this project."`)
     2. `"Task claimed"` (empty: `"No tasks are currently claimed or completed."`)
     3. `"Executing"` (empty: `"No active dispatch or execution progress events yet."`)
     4. `"Approval gate"` (empty: `"No approval gates have been requested or resolved."`)
     5. `"Goal check"` (empty: `"No goal check has been run for this project yet."`)
     6. `"Handoff"` (empty: `"No handoff events have been logged yet."`)
   - Stage state labels: `"Done"`, `"Active"`, `"Waiting"`, `"Blocked"`, `"Skipped"`, `"Passed"`, `"Failed"`, `"Stale"`.
   - Approval gate card: `"Approval gate waiting"`, agent capsule, timestamp, summary, diff, `"Approve & resume"`, `"Reject"`, optional `"+{n} more pending"`.
   - Handoffs header caption: `"Recorded transfers of context and ownership between agents."`, empty `"No agent handoffs recorded yet for this project."`.
   - Header tip: `"Tracks each stage of the active agent cycle from context loading through verification and handoff."`.
4. **Icons & Status Indicators**
   - Stage icons: `.folder`, `.listChecks`, `.pulse`, `.shieldWarning`, `.target`, `.gitBranch`.
   - Stage state badge icons: `done`/`passed` → `.checkCircle` (`success`), `active` → `BreathingStatusDot` (`accent`), `waiting` → `.clockCounterClockwise` (`muted`), `blocked` → `.shieldWarning` (`warning`), `skipped` → `.caretRight` (`muted`), `failed` → `.xCircle` (`danger`), `stale` → `.warning` (`warning`).
   - Connectors: `accent@55%` when preceding stage is `done`/`passed`/`active`, `warning@60%` when `blocked`, `adaptiveHairlineStrong` otherwise.
   - Approval actions: `.shieldCheck` (`Approve & resume`), `.xCircle` (`Reject`).
   - Refresh: `.arrowsClockwise` (spins continuously while `isRefreshing && !Motion.reduce`).
5. **Interactive Flows & States**
   - Clicking any of the 6 stage nodes updates the inline Step trace card immediately.
   - Handoff `isStale` is derived live: older than `48h` AND no later event with matching target actor.
   - Approval gate `"Approve & resume"` / `"Reject"` resolve immediately without 2-step inline confirmation (unlike `AttentionTab`'s `ApprovalCard`).
   - Stage trace is capped at 12 rows (`prefix(12)`).
6. **Current Known Visual/UX Notes**
   - Approval gate card inside `PipelineTabView` executes **immediately** on click (no 2-step confirmation), whereas `AttentionTab` requires 2-step confirmation.
   - Pipeline strip forces `minWidth: 820`, so at the Hub's minimum `880px` width (minus `248px` sidebar = `632px` detail pane), the 6-stage strip **scrolls horizontally**.
   - `Pipeline` shows only the first pending approval inline (`hubStore.approvals.first`).

---

## 9. Project Tab — Overview (`OwnerOverviewTab`)

Files: `OwnerOverviewTab.swift`, `ProjectMetaStore.swift`.

1. **Purpose & Host Frame**
   - Plain-language owner summary of the project: editable About/Product type/Goals/PRD card (local JSON in `~/.narada/project-meta/<slug>.json`), shared brief & startup token hero metrics, agent/surface token breakdown, inter-agent assignments, and latest agent reports.
   - Default tab on first open (`selectedWorkspaceTab = .overview`).
   - Scrollable column, `maxWidth: 880`, `padding: 24`, `VStack(spacing: 20)`.
2. **Exact Hierarchy, Layout & Responsiveness**
   - `SuperHoverRegion(name: "overviewHover")` wrapping `ScrollView`:
     1. **`OverviewAboutCard`** (`NaradaSquircle`, `radiusCard`, `canvasCard`, `litTop: true`), divided by subtle hairlines into 3 sections:
        - **About**: header (`"About"`, optional `"Saved"` capsule, product-type dropdown menu) + multiline `TextField` (`lineLimit(1...4)`) + conditional `"Save"` button (only when dirty).
        - **Goals** (collapsible, default collapsed): toggle row (`caret`, `"Goals"`, `"{done}/{total}"` or `"0"`, `"Add goals"`/`"Expand"`/`"Hide"`). Expands to checkable rows with remove `×` buttons + inline `"Add goal"` trigger/input.
        - **PRD** (collapsible, default collapsed): toggle row (`caret`, `"PRD"`, `"Empty"` or `"{n} lines"`) + conditional `"Edit PRD"` button when expanded. Expands to selectable markdown text OR `TextEditor` (`minHeight: 140`) with `"Cancel"` / `"Save"`.
     2. **Phase state** (polls `/api/owner-view` every `3s` until `tokens.ready`):
        - `.loading`: `"Loading the overview…"` + 2 skeleton rows.
        - `.failed`: `"Could not load the overview. The local Narada bridge may be offline."` + `"Try again"` button.
        - `.loaded`:
          - **`OverviewHeroCard`** (`padding: 18`, `radiusPanel`, `shadow: false`): horizontal 3-stat readout (`spacing: 28`, `24pt` tabular numerals): `Shared project summary`, `Median first-edit cost`, `Reporting agents`. Below: `NaradaAnimatedBar` (`showThresholdTicks: true`, warning if `> 85%`, else success) + plain sentence.
          - **Agent & surface breakdown card** (`padding: 18`, `radiusCard`): header + `NaradaInfoTip` + 2-segment toggle (`"By agent"` / `"By surface"`).
            - *By agent:* one row per agent — name (`112pt` fixed, monoSmall), optional `"upper bound"` + tip, right-aligned token line (`lineLimit(1)`), `6pt` bar (`accent` if exact, `warning` if upper bound), caption `"Based on {n} session(s)"`.
            - *By surface:* up to 3 rows (`"Shared project brief"`, `"Fresh startup tokens"`, `"Re-read context tokens"`) with `6pt` bars and tips.
          - **Instructions passed between agents**: `NaradaQuietSectionHeader` + rows (`"{from} asked {to}: {goal}"`, optional result, trailing `NaradaStatusCapsule`).
          - **What each agent last reported**: `NaradaQuietSectionHeader` + rows (`agent`, `summary`, trailing relative timestamp).
3. **Exact Visible Text & Labels**
   - Product types (`NaradaProductType`): `"macOS App"`, `"Chrome Extension"`, `"Web App"`, `"CLI Tool"`, `"Library"`, `"Backend / Service"`, `"Other"`.
   - About placeholder: `"Add a concise description of what this project does…"`.
   - Goals placeholder: `"New goal…"`; button `"Add goal"`.
   - PRD empty: `"No PRD written yet. Click Edit PRD to capture scope, constraints, and acceptance criteria."`; button `"Edit PRD"`.
   - Hero labels: `"Shared project summary"` (`"{n} tokens"`, tip `"Size of the shared brief injected into newly started agent sessions."`), `"Median first-edit cost"` (`"{n} new"`), `"Reporting agents"`.
   - Brief sentence: `"A new agent starts from a summary of about {n} tokens (the limit is {budget})."` or `"No summary has been built for this project yet."`.
   - Breakdown title: `"Agent & surface breakdown"`, modes: `"By agent"`, `"By surface"`.
   - Breakdown empty/loading: `"Reading past sessions…"`, `"No past sessions with an edit were found for this project."`.
   - Token line: `"{fresh} new tokens, {total} counting everything re-read"` (+ `" (an upper bound: this agent only reports per turn)"` if `!exact`), or `"No measurement yet"`.
   - Assignment states: `pending` → `"Waiting to be picked up"`, `picked_up` → `"In progress"`, `done` → `"Done"`, `declined` → `"Declined"`, `superseded` → `"Replaced or withdrawn"`.
   - Empty lists: `"No instructions have been left for other agents yet."`, `"No agent has reported on this project yet."`.
4. **Icons & Status Indicators**
   - Collapsibles: `.caretDown` / `.caretRight`. Goals: `.checkCircle` (`success`) / `.circle` (`muted`), delete `.x` (`11pt`), add `.plus` (`11pt`).
   - Dropdown: `.caretUpDown` (`11pt`).
   - Notes: `.hourglass`, `.wifiSlash`, `.tray`, `.arrowClockwise`.
   - Assignment status capsule colors: `done` → `success`, `declined` → `warning`, `picked_up` → `accent`, other → `muted`.
5. **Interactive Flows & States**
   - Metadata saves atomically to `~/.narada/project-meta/<slug>.json` with `0600` permissions; flashes `"Saved"` capsule for `1.8s`.
   - Breakdown segmented control uses `matchedGeometryEffect(id: "overviewBreakdownThumb")`.
   - PRD displays raw markdown as plain `Text` (NOT rendered markdown formatting) when collapsed from edit mode.
6. **Current Known Visual/UX Notes**
   - PRD viewer renders raw text (`Text(m.prdMarkdown)`), not styled Markdown headings/lists.
   - `OverviewAboutCard` metadata is **local-only JSON** and is not synced to the SQLite bridge store.
   - `"Save"` button for `About` only appears once edited (`aboutDirty`).

---

## 10. Project Tab — Capacity (`CapacityTabView`)

File: `CapacityTabView.swift`.

1. **Purpose & Host Frame**
   - Cross-agent quota/headroom routing dashboard backed by `GET /api/capacity`.
   - Scrollable column, `maxWidth: 880`, `padding: 24`, `VStack(spacing: 20)`.
2. **Exact Hierarchy, Layout & Responsiveness**
   - `SuperHoverRegion(name: "capacityHover")` wrapping `ScrollView`:
     1. **Routing summary card** (`padding: 18`, `radiusPanel`, `litTop: true`, `shadow: false`): 2 side-by-side columns separated by `1px × 50pt` vertical divider:
        - Left: `"Best for heavy work"` + tip + `22pt` readout (`payload.heavy ?? "none"`) + optional `"Recommended"` capsule (`success`) + caption.
        - Right: `"Best for standard work"` + tip + `22pt` readout (`payload.standard ?? "none"`) + caption.
     2. **Plan windows / Live throughput section**: header + `NaradaInfoTip` + 2-segment toggle (`"Daily quota"` / `"Live TPM"`).
        - **Daily quota mode:** stacked agent cards (`padding: 14`, `radiusCard`). Each card shows agent name, optional plan pill, optional `"Best headroom"` (`success`) or `"Standard pick"` (`accent`) capsule, and one `windowRow` per window (`window` `48pt` mono, value, `NaradaInfoTip`, source capsule, `6pt` `NaradaAnimatedBar` with 50%/80% ticks, reset countdown + `"Ticks at 50% · 80%"` caption).
        - **Live TPM mode:** structured table card + footer note.
   - **Table Columns — `Live TPM`:**
     | Column | Width | Alignment | Content |
     |---|---|---|---|
     | `Agent` | `120pt` | leading | `row.agent`, monoSmall |
     | `Window` | `72pt` | leading | `row.window`, mono |
     | `Source` | flex | leading | source capsule + optional `row.note` (`lineLimit(1)`) |
     | `Age` | `80pt` | trailing | `"{m}m"` or `"—"`, mono |
     | `Reading` | `110pt` | trailing | `windowValue` if `live && !stale`, else `"No live TPM"` |
3. **Exact Visible Text & Labels**
   - Loading: `"Loading capacity…"`
   - Error: `"Could not load capacity. The local Narada bridge may be offline."`
   - Summary labels: `"Best for heavy work"` / `"Most available headroom right now"`, `"Best for standard work"` / `"Suited for routine tasks and edits"`, missing plan fallback `"Add your plan to ~/.narada/plans.toml"`.
   - Toggle labels: `"Daily quota"` (heading `"Plan windows"`), `"Live TPM"` (heading `"Live throughput"`).
   - Window value formatting: stale non-unknown → `"stale, {age} min old"`; unknown/nil → `"unknown"`; numeric → `"{pct}%"`.
   - Reset line: `"reset passed"`, `"resets in {h} h {m} m"`, or `"resets in {m} m"`.
   - Live TPM footer: `"Live TPM updates appear here when an agent hook emits token-per-minute telemetry."`
4. **Icons & Status Indicators**
   - Error/loading: `.wifiSlash`, `.hourglass`; Live TPM footer: `.info`.
   - Bar colors: stale or `unknown` → `warning` (width 0); `>= 85%` → `danger`; `>= 65%` → `warning`; `estimated` → `muted`; `live` → `accent`.
   - Source capsules: `live` (not stale) → `success` with breathing dot; `stale` or `estimated` → `warning`; other → `muted`.
5. **Interactive Flows & States**
   - Loads once on `.task` mount (no automatic polling timer or manual refresh button inside this tab!).
   - Mode toggle uses `matchedGeometryEffect(id: "capacityModeThumb")`.
   - Stale/unknown bars intentionally plot at `0%` width so unverified data is never misrepresented as exact.
6. **Current Known Visual/UX Notes**
   - **No Refresh button** and **no periodic polling** in `CapacityTabView` — only loads once on view appearance.
   - `Live TPM` mode does not display true TPM numbers; it displays the same percentage window reading or `"No live TPM"` (explicitly documented in its tooltip as not fabricating TPM data).

---

## 11. Project Tab — Attention (`AttentionTab`)

File: `AttentionTabViews.swift`.

1. **Purpose & Host Frame**
   - Human-in-the-loop inbox for pending approval requests (with diff preview + 2-step confirmation) and open non-info issues, plus collapsible info issues.
   - Conditional tab in `HubWorkspaceTabBar` (hidden when empty unless selected or triggered via `⌘2`).
   - Scrollable column, `maxWidth: 880`, `padding: 24`, `VStack(spacing: 24)`.
2. **Exact Hierarchy, Layout & Responsiveness**
   - **When empty (no pending approvals and no warn/error issues):** `AttentionAllClearView` (`padding: 24`, `.checkCircle`, `"All clear"`, `"No pending approvals or open issues..."`, `"View activity"` button) + optional bottom `DisclosureGroup("Info ({n})")` (`maxHeight: 140`).
   - **When non-empty:** `SuperHoverRegion(name: "attentionHover")` + `ScrollView`:
     1. **Approvals section** (`NaradaQuietSectionHeader("Approvals", count)`): list of `ApprovalCard`s (`padding: 16`, `radiusCard`, `litTop: true`; primary card `idx == 0` has `shadow: true`).
        - Top row: summary (`bodyEmphasis`) + metadata (`agent` mono chip, live expiration countdown or resolved timestamp, and visual `"⌘↩ approve"` hint on primary pending card). Right: status badge (`Pending`/`Approved`/`Denied`/`Expired`) + action controls (`Deny`, `Approve` → 2-step confirm `Cancel` + `Confirm approve`/`Confirm deny` → `Resolving…` spinner).
        - Optional `DiffPreviewView`: toggle header + optional risk marker pill + `"Copy diff"` button + scrollable diff (`maxHeight: 200`, `28pt` right-aligned line numbers, syntax-colored `+`/`-`/`@@` lines, capped at 100 rendered lines).
     2. **Issues section** (`NaradaQuietSectionHeader("Issues", count)`): list of `IssueRow`s (`6×6` severity dot, title `lineLimit(2)`, severity + status meta, tooltip `.help(issue.evidence ?? "")`).
     3. **Optional Info issues** (`DisclosureGroup("Info ({n})")`, default collapsed).
3. **Exact Visible Text & Labels**
   - All clear: `"All clear"`, `"No pending approvals or open issues. Last activity {time}."` (or without timestamp), button `"View activity"`.
   - Approval status badges: `"Pending"`, `"Approved"`, `"Denied"`, `"Expired"`.
   - Approval timestamps: `"Expires in {countdown}"` (pending), `"Resolved {human}"` (resolved).
   - Approval buttons: `"Deny"`, `"Approve"`, `"Cancel"`, `"Confirm approve"`, `"Confirm deny"`, `"Resolving…"`.
   - Diff preview: `"Hide diff"` / `"Show diff ({totalCount} lines)"`, `"Copy diff"` / `"Copied"`, overflow `"… {n} more lines collapsed"`.
   - Auto-detected risk cues (`NeatMarker`, danger tone): `"recursive delete"` (`rm -rf`), `"force flag"` (`--force` / ` -f `), `"elevated privilege"` (`sudo `), `"destructive SQL"` (`drop table` / `delete from`), `"touches credential"` (`api_key` / `secret` / `token=`).
4. **Icons & Status Indicators**
   - Status dots: `Approved` → `success`, `Denied` → `danger`, `Expired` → `muted`, `Pending` → `warning`.
   - Actions: `.x`, `.shieldCheck`, `.caretDown`/`.caretRight`, `.copy`/`.check`, `.checkCircle`, `.pulse`.
   - Issue severity dot: `error` → `danger`, `warn` → `warning`, else `muted`.
   - `ApprovalCard` border highlights `danger@35%` during confirm-deny and `accent@45%` during confirm-approve.
5. **Interactive Flows & States**
   - `DiffPreviewView` defaults to expanded if `lineCount <= 100`, collapsed if `> 100`.
   - 2-step confirmation guards both `Approve` and `Deny` on Hub cards.
   - `Resolving…` spinner shows for at least `280ms` while dispatching `resolveApproval`.
   - Clicking `"View activity"` sets `hubStore.selectedTab = .activity`.
6. **Current Known Visual/UX Notes**
   - **Visual bug:** `AttentionAllClearView`'s `"View activity"` button sets `hubStore.selectedTab = .activity` directly instead of calling `hubStore.selectWorkspaceTab(.activity)`, so the visible tab (`selectedWorkspaceTab`) does **not** actually switch away from `Attention`!
   - **Unwired shortcut hint:** The primary pending `ApprovalCard` renders a `NaradaKeycap("⌘↩")` `"approve"` hint, but **no `.keyboardShortcut` handler for `⌘↩`** exists anywhere in `Sources/Narada/`.
   - **No resolve/close button on `IssueRow`** (read-only display; `evidence` only shown on hover tooltip).

---

## 12. Project Tab — Settings (`ProjectSettingsTabView`)

File: `ProjectSettingsTabView.swift`, `GitRepoService.swift`.

1. **Purpose & Host Frame**
   - Per-project local git repository linking, commit sync ledger, and supervisor runtime config persisted to `.narada/project.toml` via bridge `POST /api/project/supervisor`.
   - Scrollable column, `maxWidth: 920`, `padding: 24`, `VStack(spacing: 20)`.
2. **Exact Hierarchy, Layout & Responsiveness**
   - Vertical stack:
     1. **Header**: `"Project settings"` + `NaradaInfoTip`, subtitle `"Repository sync and supervisor guardrails for {projectName}"`.
     2. **Repository card** (`NaradaHairlineCard`, `padding: 16`, `radiusPanel`):
        - Top row: `34×34` icon box (`.gitBranch`), repo slug/remote URL (or `"Not linked"`), tip, `"Connected"`/`"Unlinked"` capsule, path/error line; right buttons: optional `"GitHub"` link (`ghost`), `"Path"`/`"Link path"` (`secondary`), `"Sync now"`/`"Syncing…"` (`primary`, disabled if unlinked/syncing).
        - If connected: horizontal row of `repoStatChip`s (`Branch`, `Working tree`, `Ahead / Behind`, optional `Last fetch`).
        - If unlinked OR editing path: inline `"Local repository path"` input (`height: 30`, mono, placeholder `"~/Developer/my-repo"`) + `"Save path"` + optional `"Cancel"`.
     3. **Execution & GitHub sync ledger** (`NaradaQuietSectionHeader` + table card): recent commits compared against tracked upstream.
     4. **Supervisor settings card** (`NaradaHairlineCard`, `padding: 16`, `radiusCard`):
        - Switch toggle: `"Auto-start supervisor"`.
        - 3 equal-width numeric fields (`HStack(spacing: 16)`): `"Max cycles"`, `"Max minutes"`, `"Claim TTL (sec)"` (`height: 30`, mono).
        - `"Default executor"` row with `Picker` (`width: 180`, 4 `DispatchExecutor` cases).
        - Footer: `"Save settings"` primary button + transient `"Saved"` indicator (`2.5s`).
   - **Table Columns — `Execution & GitHub sync ledger`:**
     | Column | Width | Alignment | Content |
     |---|---|---|---|
     | `Commit` | `88pt` | leading | clickable `shortHash` (monoSmall, `accent`) + `.copy` icon |
     | `Message` | flex | leading | `commit.subject` (`lineLimit(1)`) + `commit.author` (meta, `lineLimit(1)`) |
     | `Time` | `120pt` | leading | `NaradaTimeFormat.human(commit.dateISO)`, mono |
     | `Sync` | `108pt` | trailing | capsule `"Pushed"` (`success`) or `"Local only"` (`warning`) |
3. **Exact Visible Text & Labels**
   - Header tip: `"Configure the linked local git repository and supervisor execution limits for this project."`
   - Repo card tip: `"Reads local git status and remote URLs without modifying files. Sync now runs git fetch --prune."`
   - Unlinked helper: `"No local git repository detected automatically. Paste a path below to link one."`
   - Ledger header: `"Execution & GitHub sync ledger"`, caption `"Recent commits compared against the tracked upstream branch."`.
   - Ledger empty: `"No commits found in this repository yet."` (connected) / `"Link a local git repository above to inspect commit sync status."` (unlinked).
   - Supervisor card: `"Supervisor settings"`, caption `"Runtime limits and default executor saved to the Narada bridge for this project."`.
   - Toggle: `"Auto-start supervisor"` / `"Automatically launch a cycle when pending tasks exist for this project."`.
   - Numeric captions: `"Runs per session"`, `"Wall-clock cap"`, `"{mins}m lease"` / `"{sec}s lease"` / `"Task lease duration"`.
   - Executor row: `"Default executor"` / `"Agent CLI invoked for automated supervisor cycles."`.
4. **Icons & Status Indicators**
   - `.gitBranch`, `.arrowUpRight`, `.pencilSimple`, `.arrowsClockwise` (spins during sync), `.check`, `.copy`, `.checkCircle` (`Saved`).
   - Working tree chip tint: `success` (`Clean`) / `warning` (`{n} dirty`); Ahead/Behind tint: `warning` if `ahead > 0`, else `body`.
5. **Interactive Flows & States**
   - `"Sync now"` runs `git fetch --prune` locally and shows toast `"Synced with remote"` or `"Git fetch failed: …"`.
   - Clicking a commit hash copies full SHA hash and shows toast `"Copied commit {shortHash}"`.
   - Custom repo path saves into `ProjectMetaStore` (`~/.narada/project-meta/<slug>.json`).
   - `"Save settings"` clamps `max_cycles >= 1`, `max_minutes >= 1`, `claim_ttl_s >= 30`, calls `POST /api/project/supervisor`.
6. **Current Known Visual/UX Notes**
   - Repo stat chips are in a plain `HStack` (not `ScrollView` or wrapping grid); long branch names could squeeze chips on narrow Hub widths (`880px` window → `632px` detail pane).
   - No Finder folder picker (`NSOpenPanel`) for repo path — paste-only text field.
   - No UI button to push/pull commits — `"Sync now"` is strictly `git fetch --prune`.

---

## 13. Top-Level Section — Skills Library (`SkillsLibraryView`)

Files: `SkillsLibraryView.swift`, `SkillLibraryStore.swift`.

1. **Purpose & Host Frame**
   - Discover, filter, create, inspect, edit, copy, and Trash local `SKILL.md` files from `~/.agents/skills` and `~/.gemini/antigravity/skills` (scan capped at `150` skills).
   - Scrollable column, `maxWidth: 980`, `padding: 24`, `VStack(spacing: 20)`.
   - Two child sheets: `SkillMarkdownEditorSheet` (`680×500`) and `NewSkillSheet` (`600×470`).
2. **Exact Hierarchy, Layout & Responsiveness**
   - Vertical stack:
     1. **Header row**: `"Skills Library"` + `NaradaInfoTip`, subtitle `"{count} installed skills across local agent roots"`. Right: search input (`width: 210, height: 28`, `"Search skills…"`), refresh `IconButton` (`28×28`), `"New skill"` primary `ActionButton`.
     2. **Category filter pills**: horizontal `ScrollView` of capsule pills (`All`, `UI & Frontend`, `Backend & Arch`, `Code Quality`, `Brand & Theming`, `Workflow`, `Other`) with counts.
     3. **Category breakdown card** (`NaradaHairlineCard`, `padding: 16`): horizontal clickable bar rows (`label` `118pt` leading, `7pt` `NaradaAnimatedBar`, `count` `30pt` trailing, `pct%` `38pt` trailing).
     4. **Skills grid**: `LazyVGrid(columns: [GridItem(.adaptive(minimum: 320, maximum: 520), spacing: 12)], spacing: 12)` — 1 column at min Hub width (`632px` detail pane − `48px` padding = `584px` → 1 col), 2 columns at wider sizes.
        - Each card (`padding: 14`, `radiusCard`): title (`lineLimit(1)`), `"Updated {human}"` or `"Local SKILL.md"`, category capsule, description (`lineLimit(2)`, `minHeight: 34`), subtle hairline, footer (`byteCount` e.g. `"2.4 KB"`, `"Edit MD"` secondary `24pt`, `"Copy"` ghost `24pt`, trash icon destructive `24×24`).
   - **`SkillMarkdownEditorSheet` (`680×500`):** header (`.code`, name, middle-truncated path), `TextEditor` (`minHeight: 360`, mono), optional error row, footer (`"Copy MD"` ghost, `"Cancel"`, `"Save SKILL.md"` primary).
   - **`NewSkillSheet` (`600×470`):** header (`.plus`, `"New skill"`, `"Saves to ~/.agents/skills/<name>/SKILL.md"`), Name input, row of Description input + Category Picker (`width: 150`), Markdown body `TextEditor` (`minHeight: 200`, mono), optional error row, footer (`"Cancel"`, `"Create skill"` primary disabled if name empty).
3. **Exact Visible Text & Labels**
   - Header tip: `"Lists local SKILL.md definitions discovered in ~/.agents/skills and ~/.gemini/antigravity/skills. New skills are created in ~/.agents/skills."`
   - Breakdown title: `"Most used skill categories"`, tip `"Counts of installed skills grouped by category. Click any bar to filter the list below."`, total `"{n} total"`.
   - Grid section: `"Installed skills"`, caption `"All discovered SKILL.md definitions"` or `"Filtered by {category}"`.
   - Empty states: `"Scanning local skill directories…"`, `"No skills match this category."`, `"No skills match \"{query}\"."`, `"No description provided in frontmatter."`.
   - Delete confirmation dialog: `"Move {name} to Trash?"`, message `"The skill directory will be moved to the macOS Trash and can be restored there."`, buttons `"Move to Trash"` (destructive), `"Cancel"`.
   - New skill defaults: placeholder `"e.g. api-guidelines"`, `"When should agents invoke this skill?"`, body `"# Overview\n\nDescribe when and how agents should use this skill.\n"`.
4. **Icons & Status Indicators**
   - `.magnifyingGlass`, `.arrowsClockwise`, `.plus`, `.code`, `.hourglass`, `.pencilSimple`, `.copy`, `.trash`, `.check`, `.warningCircle`.
   - Category bar/pill colors: `UI & Frontend` → `accent`, `Backend & Arch` → `success`, `Code Quality` → `warning`, `Brand & Theming` → `accentHover`, `Workflow` → `body`, `Other`/`All` → `muted`.
5. **Interactive Flows & States**
   - Clicking a category breakdown bar toggles that category filter (`isActive ? .all : item.category`).
   - Creating a skill sanitizes name into slug, refuses to overwrite existing dir, writes YAML frontmatter + body atomically, rescans, and toasts `"Created skill {name}"`.
   - Deleting moves the skill directory to macOS Trash (only if direct child of an allowed root).
   - Copying copies full raw `SKILL.md` markdown and toasts `"Copied {name} markdown"`.
6. **Current Known Visual/UX Notes**
   - Breakdown title says `"Most used skill categories"` — it actually measures **installed skill counts per category**, NOT runtime usage frequency.
   - `SkillLibraryStore` caps scanning at **150 skills total** across both roots (first root fills quota first).
   - At `minWidth: 880` (`632px` detail pane), `adaptive(minimum: 320)` drops the grid to 1 column (`2×320 + 12 = 652 > 584`).

---

## 14. Top-Level Section — Global Change Logs (`GlobalLogsView`)

File: `GlobalLogsView.swift`.

1. **Purpose & Host Frame**
   - Cross-project audit stream of the latest `250` store events from `GET /api/store-events`, with 24h volume chart and jump-to-project action.
   - Scrollable column, `maxWidth: 980`, `padding: 24`, `VStack(spacing: 20)`.
2. **Exact Hierarchy, Layout & Responsiveness**
   - Vertical stack:
     1. **Header row**: `"Global Change Logs"` + `NaradaInfoTip`, subtitle `"Cross-project event ledger synced from the local Narada bridge"` cleanly below title. Right: search input (`width: 210, height: 28`, `"Filter events…"`) + `"Refresh"` button (`height: 28`).
     2. **Project filter pills**: horizontal `ScrollView` with `"All projects"` + one pill per project name (with event counts).
     3. **24h event volume bar chart card** (`NaradaHairlineCard`, `padding: 16`): header (`"24h event volume"` + tip + right-aligned summary or hovered bucket pill), `88pt`-tall bar chart of **12 × 2h buckets** (`HStack(spacing: 8)`), hairline, X-axis labels (`"24h ago"`, `"12h ago"`, `"Now"`).
     4. **Event ledger card** (`NaradaHairlineCard`, `padding: 0`): displays up to **`150` rows** (`prefix(150)`).
   - **Table Columns — `Event ledger`:**
     | Column | Width | Alignment | Content |
     |---|---|---|---|
     | `Time` | `110pt` | leading | `NaradaTimeFormat.human(event.ts)`, mono |
     | `Project` | `120pt` | leading | pill (`canvasSoft`, `radiusSm`), `lineLimit(1)` |
     | `Agent` | `100pt` | leading | `event.actor` (or `"—"`), `listMeta`, `lineLimit(1)` |
     | `Event` | flex | leading | `6×6` colored dot + `event.type` (monoSmall) + `event.summary` (`lineLimit(1)`) |
     | `Action` | `84pt` | trailing | ghost `"Open →"` button (`height: 24`) |
3. **Exact Visible Text & Labels**
   - Header tip: `"Aggregates the latest 250 store events across all projects from the local Narada bridge."`
   - Chart tip: `"Real event counts grouped into twelve 2-hour buckets across the past 24 hours. Hover any bar to inspect the window."`
   - Chart summary: `"{total} event(s) · peak {peak}/2h"` or hover pill `"{ha–ha} · {count} event(s)"`.
   - Ledger header: `"Event ledger"`, caption `"Showing events for {project}"` or `"Showing events across all projects"`.
   - Empty states: `"Loading global event logs…"`, `"No events have been recorded by the bridge yet."`, `"No events match the current filter."`.
4. **Icons & Status Indicators**
   - `.magnifyingGlass`, `.arrowsClockwise` (spins while loading), `.hourglass`, `.scroll`, `.arrowRight`.
   - Event type colors: `done`/`goal_check` → `success`; `blocked`/`error`/`executor_failed` → `danger`; `needs_review`/`approval_requested`/`approval` → `warning`; `handoff`/`progress`/`artifact` → `accent`; default → `muted`.
5. **Interactive Flows & States**
   - Clicking `"Open →"` calls `hubStore.select(project: event.project, tab: .activity)`.
   - Hovering a chart bar highlights it (`accentHover` + `ink@28%` border) and swaps header right pill to the bucket window + count.
   - Chart bars animate height on appear unless Reduce Motion is on.
6. **Current Known Visual/UX Notes**
   - Fetches max `250` events and renders max `150` rows — no pagination / "Load more" or CSV/JSON export.
   - Search input has no clear `×` button.
   - At `minWidth: 880` (`584px` inner width), fixed columns total `110+120+100+84 + 4×12 = 462px`, leaving only **`~98px`** for the flex `Event` column (`dot + type + summary`) before clipping/tight truncation!

---

## 15. In-Hub App Settings (`HubSettingsDetailView`)

Files: `HubDetailView.swift`, `SettingsWindow.swift` (shared section views).

1. **Purpose & Host Frame**
   - Primary in-window App settings surface opened from the Hub sidebar footer (`"App settings"`) or `⌘K` → `"Open Settings"`. Replaces the Hub detail pane while keeping the `248px` sidebar visible.
   - Content scrolls inside `maxWidth: 820`, `padding: 24`.
2. **Exact Hierarchy, Layout & Responsiveness**
   - **2-row header** (explicitly designed so title and tabs never collide on narrow widths):
     - **Row 1** (`padding: h 24, top 18, bottom 10`): breadcrumb back pill (`< {navSection.rawValue}`, `height: 26`, `canvasSoft`) + `"/"` + `"App settings"` (`15pt semibold`).
     - **Row 2**: horizontal `ScrollView` underline tab strip (`spacing: 20`, `padding: horizontal 24`), `2pt` `accent` bottom capsule indicator (`matchedGeometryEffect(id: "hubSettingsUnderline")`), followed by `1px` `hairline`.
   - Tabs (`AppSettingsTab.allCases`, `⌘1`–`⌘4`):
     1. **General** (`.gearSix`) — `GeneralSettingsSection`:
        - *Appearance:* `"Theme"` + 3-way `AppearanceSegmentedPicker` (`Dark` / `Light` / `System`).
        - *Supervisor Bridge:* live dot (`Running`/`Paused`), `127.0.0.1:{port}` chip, `v{appVersion}` chip, buttons `"Pause bridge"`/`"Start bridge"`, `"Re-index context"`/`"Re-indexing…"`, `"Copy workspace ID"`/`"Copied ID"`.
        - *Startup & System:* checkboxes `"Open Narada automatically at login"`, `"Show Narada in the Dock and App Switcher (⌘-Tab)"`.
        - *Notifications:* checkbox `"Notify when a project needs attention or a task completes"`, link `"Open macOS Notification Settings…"`.
        - *Interface Sound:* checkbox `"Play synthesized cues on actions (dispatch, approve, copy, complete)"`, icon + volume `Slider` (`maxWidth: 220`) + `%`, 6 audition buttons (`Select`, `Copy`, `Dispatch`, `Approve`, `Deny`, `Complete`).
     2. **Coding Agents** (`.cpu`) — `CodingAgentsSettingsSection`:
        - *Coding Agent Integrations:* description, `"Connect All Agents"` primary button, 4 agent rows (`Claude Code`, `Codex`, `Grok`, `Antigravity` — each `120pt` name + 3 `MetricChip`s: `CLI`, `Auth`, `MCP`, plus `NaradaCommandChip` fix command when installed & not logged in).
        - *Global Supervisor Defaults:* `"Max cycles"` (`74pt` field + `Stepper` 1…1000), `"Max minutes"` (`74pt` field + `Stepper` 1…2880).
        - *Background Daemon:* `"Install LaunchAgent"` / `"Uninstall LaunchAgent"` + raw CLI output.
     3. **Storage & Vault** (`.hardDrive`) — `StorageSettingsSection`:
        - *Storage Architecture:* SQLite path `~/.narada/narada.db` + `"Copy"`.
        - *Export Directory:* `NaradaPaths.exportDir` + `"Source: {vaultSource}"` + `"Choose Folder…"` (`NSOpenPanel`) + `"Reveal in Finder"`.
        - *Projection Mode:* 2 radio-style cards: `"Store Mode (Default)"` (`store`), `"Off (Database Only)"` (`off`).
        - *Markdown Shortcuts* *(only if `NaradaPaths.isObsidianConfigured`)*: `"Vault storage configured"`, `"Unlink Vault"`, checkbox `"Enable integration shortcuts in UI"`.
     4. **Bridge & Security** (`.lockSimple`) — `BridgeSecuritySettingsSection`:
        - *Local HTTP Bridge* card: `Online`/`Offline` pill, `Endpoint` (`127.0.0.1:{port}`, unformatted — no comma) + `"Copy"`, `Bearer Token` (`••••••••••••{last4}` or revealed) + `"Reveal"`/`"Hide"` + `"Copy"` + `"Rotate"` (2-step `"Cancel"` / `"Confirm rotate"`).
        - *Security & Audit Log* card: `~/.narada/audit.jsonl` + `"Copy path"`.
        - *Diagnostics & Doctor* card: `"Last checked {human}"`, `"Run Doctor"`/`"Running…"` primary button, `2×2` health grid (`Local HTTP Bridge`, `Bearer Token & Auth`, `Audit Log Stream`, `Agent CLI Binaries`), collapsible `"View raw doctor output"` (`maxHeight: 160`, selectable mono).
3. **Exact Visible Text & Labels**
   - Breadcrumb back help: `"Back to {navSection.rawValue} (Esc)"` (`keyboardShortcut(.cancelAction)`).
   - Appearance subtitle: `"Obsidian & Ice Blue dark, Crisp Cobalt light, or match macOS."`.
   - Dock helper: `"When disabled, Narada lives quietly in your menu bar until you open the Hub."`.
   - Bridge & Security tooltips:
     - Bridge: `"Loopback-only HTTP + SSE server authenticating local CLI, MCP, and menu bar requests. Never binds to external interfaces."`
     - Audit: `"Append-only log recording security events, tool calls, and auth checks with SHA-256 token fingerprints."`
     - Doctor: `"Verifies local HTTP bridge reachability, bearer token permissions, writable audit log, and installed agent CLIs."`
   - Agent `MetricChip` values: CLI (`Checking…`/`Installed`/`Missing`), Auth (`Checking…`/`Ready`/`Not logged in`/`Can't verify`), MCP (`Checking…`/`Connected`/`Unregistered`).
4. **Icons & Status Indicators**
   - Back: `.caretLeft` (`12pt`). Tabs: `.gearSix`, `.cpu`, `.hardDrive`, `.lockSimple`.
   - Sound: `.speakerHigh`/`.speakerSlash`. Bridge: `BreathingStatusDot` (`success`/`muted`).
   - Security: `.eye`/`.eyeSlash`, `.copy`/`.check`, `.arrowsClockwise`, `.stethoscope`, `.checkCircle` (`success`), `.warning` (`warning`), `.caretDown`/`.caretRight`.
   - Note: `CodingAgentsSettingsSection` uses SF Symbol `"link.badge.plus"` on `"Connect All Agents"`, and `StorageSettingsSection` uses SF Symbols `"largecircle.fill.circle"` / `"circle"` for radio cards.
5. **Interactive Flows & States**
   - `Esc` closes App settings back to previous `navSection`.
   - `⌘1`–`⌘4` switch App settings tabs.
   - `Run Doctor` executes `narada doctor` off the main thread and refreshes the 2×2 check grid.
   - `Rotate` uses 2-step confirmation, executes `narada token rotate`, hides token again, refreshes checks.
6. **Current Known Visual/UX Notes**
   - **Global Supervisor Defaults (`Max cycles`, `Max minutes`) are NOT persisted!** They hold local `@State` only with no Save button or bridge call.
   - `BridgeSecuritySettingsSection` health check `"Agent CLI Binaries"` only checks `["claude", "codex", "grok"]` — it omits `"agy"`.
   - `Sound` audition row omits `.toggle` and `.error` patches (shows 6 of 8).
   - `CodingAgentsSettingsSection` and `StorageSettingsSection` still mix SF Symbols (`link.badge.plus`, `largecircle.fill.circle`) with Phosphor icons.
   - In-Hub App settings uses **2-row underline tabs**, whereas the standalone Settings window (Section 16) uses **1-row pill tabs**.

---

## 16. Standalone Settings Window (`SettingsWindowController` / `SettingsRootView`)

File: `SettingsWindow.swift`.

1. **Purpose & Host Frame**
   - Separate fixed-size `NSWindow` opened from menu bar (`Settings…` `⌘,`), popover gear icon, or AppDelegate.
   - **Fixed size:** `640×520`, **non-resizable** (`styleMask: [.titled, .closable]`, autosave `"NaradaSettingsWindow"`, title `"Narada Settings"`).
2. **Exact Hierarchy, Layout & Responsiveness**
   - `VStack(spacing: 0)`:
     1. **Single-row pill tab bar** (`HStack(spacing: 6)`, `padding: h 16, top 14, bottom 12`): 4 `SettingsTabButton`s (`height: 28`, `radiusChrome`, `canvasHover` when selected).
     2. `1px` `hairline`.
     3. `ScrollView` (`padding: 24`) rendering the **exact same 4 sections** documented in Section 15 (`GeneralSettingsSection`, `CodingAgentsSettingsSection`, `StorageSettingsSection`, `BridgeSecuritySettingsSection`).
3. **Exact Visible Text & Labels**
   - Window title: `"Narada Settings"`.
   - Tabs (`⌘1`–`⌘4`): `"General"`, `"Coding Agents"`, `"Storage & Vault"`, `"Bridge & Security"`.
   - Body copy: identical to Section 15.
4. **Icons & Status Indicators**
   - Same Phosphor icons as Section 15 (`.gearSix`, `.cpu`, `.hardDrive`, `.lockSimple`).
5. **Interactive Flows & States**
   - `⌘1`–`⌘4` switch tabs; closing updates `AppDelegate.updateActivationPolicy()`.
6. **Current Known Visual/UX Notes**
   - **Visual inconsistency with In-Hub App settings:** standalone window uses a 1-row pill bar at `640×520`, whereas the In-Hub version uses a 2-row breadcrumb + underline strip inside `maxWidth: 820`.
   - Having two separate Settings surfaces (`HubSettingsDetailView` + `SettingsWindowController`) plus a third legacy `SettingsLayer` (Section 19) is redundant and a prime consolidation target for Stitch.

---

## 17. Command Palette (`⌘K`) & Floating Toast Overlay (`CommandPalette.swift`)

File: `CommandPalette.swift`.

1. **Purpose & Host Frame**
   - Raycast/Linear-style floating command launcher over the Hub window (`zIndex: 100`) and top-center pill toast (`zIndex: 50`).
   - Palette card: **fixed `560px` width**, anchored top-center (`padding(.top, 56)`), `canvasCard`, `radiusPanel` (`16`), `adaptiveHairlineStrong`, `shadow: true`, over full-window `NaradaTheme.scrim`.
   - Search header: `height: 50`; results scroll area: `maxHeight: 340`; footer hints: `height: 34`.
2. **Exact Hierarchy, Layout & Responsiveness**
   - `CommandPaletteOverlay`:
     1. Search row (`padding(.horizontal, 16)`, `height: 50`): `.magnifyingGlass` + `TextField` (`14pt`) + optional clear `.xCircle` + `NaradaKeycap("esc")`.
     2. `NaradaHairline`.
     3. Results list (`SuperHoverRegion("paletteHover")`, `padding: 10`, grouped sections with `12pt` spacing) OR empty state (`"No matching commands"` / `"Try searching a project name, tab, or action."`).
     4. Subtle `NaradaHairline`.
     5. Footer (`padding(.horizontal, 14)`, `height: 34`): keycap hints `↑↓ Move`, `↩ Run`, `esc Close`, `Spacer`, `"Narada"`.
   - `NaradaToastOverlay`: `Capsule` (`canvasCard`, border `adaptiveHairlineStrong` or `tone.color@35%`, shadow `radius: 16, y: 6`), icon + message (`lineLimit(2)`) + optional action pill (`height: 22`) + dismiss `×` (`22×22`). Auto-dismisses after `3.2s`.
3. **Exact Visible Text & Labels**
   - Search placeholder: `"Jump to project, view, or command…"`
   - Grouped entries:
     - **View:** `"Go to Activity"` (`⌘1`), `"Go to Attention"` (`⌘2`), `"Go to Overview"` (`⌘3`), `"Go to Capacity"` (`⌘4`), `"Pipeline"` (`"Git & supervisor workflow for current project"`), `"Skills Library"` (`"Browse and manage agent skills"`), `"Global Change Logs"` (`"All events across every project"`).
     - **Actions** (project-scoped if selected): `"Dispatch next cycle"` / `"Stop running agent"`, `"Copy context"`, `"Copy handoff"`, `"Reveal project folder in Finder"`; global: `"New project"` (`⌘N`), `"Refresh project state"` (`⌘R`), `"Open Settings"` (`⌘,`).
     - **Preferences:** `"Switch to Dark appearance"` (`"Obsidian & Ice Blue"`) / `"Switch to Light appearance"` (`"Crisp Cobalt"`), `"Mute interface sounds"` / `"Enable interface sounds"`.
     - **Projects:** one entry per project (`name` + `activeFocus` subtitle).
   - Active indicator text: `"Current"` (`accent`).
4. **Icons & Status Indicators**
   - Palette icons: `tab.phosphorIcon`, `.gitBranch`, `.code`, `.scroll`, `.play`/`.stop`, `.copy`, `.paperPlaneRight`, `.folderOpen`, `.plus`, `.arrowClockwise`, `.gearSix`, `.slidersHorizontal`, `.speakerSlash`/`.speakerHigh`, `.warningCircle` (attention project) / `.gitBranch`.
   - Toast tone icons: `.info` (`neutral`), `.checkCircle` (`success`), `.warningCircle` (`warning`), `.xCircle` (`danger`).
5. **Interactive Flows & States**
   - `↑` / `↓` navigate items and auto-scroll via `ScrollViewReader`; `↩` runs selected entry; `esc` or scrim tap closes.
   - Selected row uses `matchedGeometryEffect(id: "paletteSelection")`.
   - Substring case-insensitive filter across `title`, `section`, and `subtitle`.
6. **Current Known Visual/UX Notes**
   - **No visible trigger button** in the Hub to discover `⌘K` — keyboard-only.
   - View entries omit `"Go to Pipeline"` shortcut (`⌘5`) and `"Project Settings"` (`⌘6`) entirely.
   - `"Go to Activity/Attention/Overview/Capacity"` updates `hubStore.selectedTab`, **NOT `hubStore.selectedWorkspaceTab`**, so those 4 palette entries do NOT switch the visible tab in the Hub! (Only `"Pipeline"`, `"Skills Library"`, `"Global Change Logs"`, and `"Open Settings"` update the active Stitch navigation properties correctly.)

---

## 18. Welcome Wizard (`WelcomeWizardSheet`)

File: `WelcomeWizard.swift`.

1. **Purpose & Host Frame**
   - 3-step first-run onboarding modal sheet hosted by Hub window (`Help → Welcome Tour…` or auto-launched on first run when no projects exist).
   - **Dimensions:** `minWidth: 620, idealWidth: 640, minHeight: 500, idealHeight: 540`. Background: `VisualEffect()`.
2. **Exact Hierarchy, Layout & Responsiveness**
   - `VStack(spacing: 0)`:
     1. `wizardHeader` (`padding: h 20, top 16, bottom 10`): `VeenaMark(26)` + `"Welcome to Narada"` (`15pt bold`) / `"Step {n} of 3 · {title}"` + `"Skip"` button.
     2. `KolamRule`.
     3. `stepProgressIndicator` (`padding: h 24, top 14, bottom 16`): 3 numbered circles (`20×20`) + labels (`Bridge`, `Agents`, `Project`) connected by `2pt` bars.
     4. `WelcomeWizardStepContainer` (`ScrollView`, slide transition right→left).
     5. `KolamRule`.
     6. `wizardFooter` (`padding: h 20, v 12`): `"Back"` button + `Spacer` + `"Next"` (steps 1–2) or `"Get Started"` (step 3) primary button (`defaultAction`).
3. **Exact Visible Text & Labels**
   - **Step 1 — Bridge:** `NaradaProductCopy.sentence`, status card (`"Bridge Online"` / `"Bridge Offline"`, `"127.0.0.1:{port}"`, typewriter description), buttons `"Refresh Connection"` / `"Start Bridge"`, footer trust line `"Zero telemetry · Binds strictly to 127.0.0.1 · All state is local"`.
   - **Step 2 — Agents:** `"Detected Coding Agents"`, `"Narada hooks into your CLI agents to track context and coordinate autonomous tasks."`, `2×2` `LazyVGrid` (`Claude Code`, `Codex`, `Grok`, `Antigravity` — each showing command, `"Found"` / `"Not Found"` capsule, binary path or `"CLI not detected in search path"`), bottom `"Rescan Agents"` button + `"{x} of {y} agents installed"`.
   - **Step 3 — First project:** `"Set Up Your First Project"`, `"Adopt an existing Git repository or create a new project in your local Narada store."`, 2 equal side-by-side cards:
     - Left: `"Adopt Existing Repository"`, `"Select a local Git folder. Narada will install git session hooks, PRD templates, and track handoffs."`, button `"Adopt Git Repository…"` (`NSOpenPanel`).
     - Right: `"Create New Project"`, `"Name"` (`"e.g. athena-core"`), `"Goal"` (`"What should the next agent ship?"`), button `"Create Project"`.
     - Footer note: `"You can also add or adopt projects at any time from the Hub."` (or green/red status pill).
4. **Icons & Status Indicators**
   - Uses **SF Symbols** (not Phosphor): `network`, `network.slash`, `play.fill`, `arrow.clockwise`, `checkmark`, `chevron.left`, `chevron.right`, `arrow.right`, `lock.shield`, `brain`, `chevron.left.forwardslash.chevron.right`, `bolt.fill`, `compass`, `folder.badge.gearshape`, `folder`, `plus.rectangle.on.rectangle`, `plus`, `checkmark.circle.fill`, `exclamationmark.triangle.fill`.
5. **Interactive Flows & States**
   - Scans agents and syncs bridge status on appear.
   - `"Skip"` or `"Get Started"` sets `UserDefaults["narada.welcomeWizardCompleted"] = true` and focuses created/adopted project in Hub.
   - `"Get Started"` auto-creates the project if `projectNameInput` is non-empty and not yet created.
   - Typewriter effect (`ImmediateOrTypedText`) renders immediately under Reduce Motion.
6. **Current Known Visual/UX Notes**
   - Still uses **legacy visual chrome**: `VisualEffect()`, `KolamRule()` (3 amber dots + line), raw `Color.primary.opacity(...)` fills, and **SF Symbols** instead of `NaradaTheme.canvas`, `NaradaHairline`, and Phosphor icons.

---

## 19. Modal Sheets & Popover Layers (`Sheets.swift`)

File: `Sheets.swift`.

1. **Purpose & Host Frame**
   - Three modal layers reused inside BOTH the `420×600` Popover (full-panel replacement) AND Hub Window (`.sheet`):
     - `NewProjectSheet`: `440×320` as Hub sheet (`420×600` in popover).
     - `ArchiveConfirmLayer`: `400×260` as Hub sheet (`420×600` in popover).
     - `SettingsLayer` (legacy): `580×460` as Hub sheet (`420×600` in popover).
2. **Exact Hierarchy, Layout & Responsiveness**
   - Shared `LayerHeader` (`padding: h 16, top 16, bottom 10`): `IconButton("chevron.left", help: "Back")` + `15pt semibold` title + `KolamRule()`.
   - **`NewProjectSheet`**: `padding: 20`, description, `"Name"` field (`placeholder "Subsume"`, `height: 32`), `"Goal"` field (`placeholder "What should the next agent ship?"`, `height: 32`), optional error text, `Spacer`, footer (`"Cancel"`, `"Create project"` primary, disabled when name empty).
   - **`ArchiveConfirmLayer`**: `padding: 20`, project name (`14pt semibold`), description, optional error, `Spacer`, footer (`"Cancel"`, `"Archive Project"` default button).
   - **`SettingsLayer`** (legacy): `ScrollView`, `padding: 16`, `VStack(spacing: 22)`: `General` (2 checkboxes), `Appearance` (hardcoded `"Dark"` label + bar), `Project Folder` (path + `"Open project folder"` + optional `"Open in Obsidian"`), `About` (`"Narada {version}"`, `"Local. No telemetry."`), `"Quit Narada"`.
3. **Exact Visible Text & Labels**
   - `NewProjectSheet`: `"New project"`, `"Creates a project in your local Narada store and syncs markdown notes."`, `"Name"`, `"Goal"`, `"Cancel"`, `"Create project"`.
   - `ArchiveConfirmLayer`: `"Archive"`, `"{project.name}"`, `"Moves this project to the archive and hides it from the Hub. Events and context remain safe in the local store."`, `"Cancel"`, `"Archive Project"`.
   - `SettingsLayer`: `"Settings"`, `"Open Narada at login"`, `"Notify when a project needs attention"`, `"Dark"`, `"Sunset accent on a dark canvas."`, `"Project Folder"`, `"Open project folder"`, `"Open in Obsidian"`, `"About"`, `"Narada {appVersion}"`, `"Local. No telemetry."`, `"Quit Narada"`.
4. **Icons & Status Indicators**
   - SF Symbols: `"chevron.left"`, `"plus"`, `"folder"`, plus `ObsidianShard()`.
5. **Interactive Flows & States**
   - All 3 handle `.onExitCommand` (Esc) to dismiss.
   - `NewProjectSheet` focuses Name field on appear; `Return` submits, `Esc` cancels.
   - `ArchiveConfirmLayer` uses plain SwiftUI `Button("Archive Project")` (not `ActionButton(.destructive)`).
6. **Current Known Visual/UX Notes**
   - **Stale copy in `SettingsLayer`**: still says `"Sunset accent on a dark canvas."` and has no Light/System picker — pre-dates the Obsidian & Ice Blue / Crisp Cobalt redesign.
   - Still uses `KolamRule()` and SF Symbols instead of `NaradaHairline` and Phosphor icons.

---

## 20. Shared Empty, Error & Loading States (`StateView`)

File: `StateView.swift`.

1. **Purpose & Host Frame**
   - Canonical reusable state component (`padding: 16`, `maxWidth: .infinity`, `.leading`).
2. **Exact Hierarchy, Layout & Responsiveness**
   - `.loadingSkeleton` renders `SkeletonRowsView(rowCount: 3)`: 3 shimmer cards mimicking `ProjectCard` (eyebrow `80×8`, title `∞×14`, subtitle `200×11`, two button bones `90×28` + `110×28`).
   - All other states render `HStack(alignment: .top, spacing: 9)` icon + sentence, plus optional 4-step checklist (`firstRunNoProjects`) OR single secondary `ActionButton`.
3. **Exact Visible Text, Icons & Actions (`NaradaEmptyState`)**

| Case | Phosphor Icon | Verbatim Copy | Primary Action |
|---|---|---|---|
| `firstRunNoProjects` | `.listChecks` | `"Narada gives all your coding agents one shared memory of each project, so a new session starts from a short brief instead of re-reading everything."` | Checklist: `"Bridge running"` (`Start bridge`), `"Agent connected"` (`Connect agents`), `"First project created"` (`New project`), `"First event logged"` (`Log a test event`) |
| `noProjectsMatchFilter` | `.slidersHorizontal` | `"No projects match this filter. Try adjusting your search query."` | `"Show all"` |
| `noActiveProjects` | `.slidersHorizontal` | `"No projects in progress. Select a project from the sidebar to get started."` | `"Show all"` |
| `noCompletedProjects` | `.slidersHorizontal` | `"No completed projects yet. Every milestone starts with a first commit."` | `"Show all"` |
| `allClear(lastActivity)` | `.checkCircle` | `"All clear. No open issues or pending approvals. Last activity {lastActivity}."` (or `"All clear. Enjoy the quiet before the next dispatch cycle."`) | `"Show all"` |
| `projectNoEvents` | `.clockCounterClockwise` | `"No events recorded yet. When agents start working, their trail will appear here."` | `"Log a test event"` |
| `noTasks(hasGoal)` | `.tray` | `"No tasks queued. The supervisor will plan the next task on dispatch."` / `"No tasks queued. Add a task to start tracking work."` | `nil` / `"Add task"` |
| `noIssues` | `.shieldCheck` | `"No open issues. Everything is quiet — or nobody has run the tests yet."` | `nil` |
| `noAuditEntries` | `.listBullets` | `"No tool calls recorded. Agents haven't run any tools on this project yet."` | `nil` |
| `noGoalCheckSet` | `.flagCheckered` | `"No goal check configured. Add a test command in .narada/project.toml to verify builds automatically."` | `"Set a goal check"` |
| `bridgeDown` | `.wifiSlash` | `"Bridge is offline. The local daemon isn't running. Click Start bridge to connect."` | `"Start bridge"` |
| `bridgeAuthFailed` | `.key` | `"Authentication failed. The bridge token is invalid or expired. Click Re-sync token to refresh."` | `"Re-sync token"` |
| `storeIntegrityFailed` | `.hardDrive` | `"Database error. The SQLite store failed its integrity check. Click Rebuild from events to restore state."` | `"Rebuild from events"` |
| `exportDirMissing` | `.folderOpen` | `"Export folder not found. The target directory is missing or not writable. Select a new folder in Settings."` | `"Choose folder"` |
| `notificationsDenied` | `.bellSlash` | `"Notifications blocked. macOS is muting alert banners. Open System Settings to allow Narada notifications."` | `"Open System Settings"` |
| `executorNotReady(cmd)` | `.terminal` | `"Agent not ready. The CLI is missing or not logged in. Run \`{cmd}\` in your terminal."` | `cmd` |
| `loadingSkeleton` | `.hourglass` | `"Fetching project state from local store…"` (renders shimmer bones) | `nil` |

4. **Icons & Status Indicators:** `allClear` uses `success` ink; all others use `accent`. Checklist rows use `.checkCircle` (`success`) or `.circle` (`faint`).
5. **Interactive Flows & States:** Shimmer uses `TimelineView` at 30fps with `1.4s` period (switches to `.redacted(reason: .placeholder)` under Reduce Motion).
6. **Current Known Visual/UX Notes:** `StateView`'s `.allClear` primary action is `"Show all"` even when used outside filter views (overridden cleanly in `AttentionTab` by custom `AttentionAllClearView`).

---

## 21. Legacy / Superseded Views & Cross-Cutting Audit Summary

### 21.1 Legacy Views Still in Source (Unmounted in Live Hub, Retained for `StateRenderer` / Tests)

| Struct | File | Superseded By | Notes |
|---|---|---|---|
| `GoalTab` | `ActivityTabViews.swift` | Goal check bar in `ActivityTab` | Standalone goal view |
| `ClaimsTab` | `ActivityTabViews.swift` | `Active claims & leases` in `ActivityTab` | Listed ALL tasks (`open` + `claimed` + `done`) with completion checkboxes |
| `IssuesTab` | `AttentionTabViews.swift` | `AttentionTab` | Simple flat issue list |
| `ApprovalsTab` | `AttentionTabViews.swift` | `AttentionTab` | Flat approval list |
| `SystemTab` / `AgentsTab` / `AuditTab` / `SettingsTab` | `SystemTabViews.swift` | `HubSettingsDetailView` + `ProjectSettingsTabView` | **Note:** per-project **MCP Audit Log (`AuditTab`)** is no longer mounted anywhere in the live Hub UI! |
| `HubTabBar` / `HubTabBarItem` | `HubSidebarView.swift` | `HubWorkspaceTabBar` | 4-tab legacy bar for `StateRenderer` / `HubTabTests` |
| `SidebarCommandButton` | `HubSidebarView.swift` | *(unused)* | Defined `private` at line 318, never rendered |
| `ConnectionPill` | `HubDetailView.swift` | Bridge banner in `HubProjectDetailView` | Never mounted in live Hub |
| `SettingsLayer` | `Sheets.swift` | `HubSettingsDetailView` / `SettingsRootView` | Still reachable if `activeSheet == .settings` |

### 21.2 High-Value Cross-Cutting Gaps for Stitch Redesign

1. **No `Release` / `Unclaim` action** on active claims (`BridgeClient` lacks an unclaim endpoint; only `Done` exists).
2. **`⌘K` Command Palette is keyboard-only** (no visible trigger button anywhere; `SidebarCommandButton` exists unused).
3. **Broken `selectedTab` vs `selectedWorkspaceTab` routing** in two places:
   - `CommandPalette` entries `"Go to Activity/Attention/Overview/Capacity"` mutate `selectedTab` instead of `selectedWorkspaceTab`.
   - `AttentionAllClearView` `"View activity"` button mutates `selectedTab` instead of `selectedWorkspaceTab`.
4. **Inconsistent Approval confirmation**: Hub `AttentionTab` uses 2-step confirmation (`Approve` → `Confirm approve`), while Popover `ProjectCard` and Hub `PipelineTabView` execute immediately.
5. **Unwired `⌘↩` shortcut hint** on primary `ApprovalCard` (visual keycap only).
6. **Three divergent Settings UIs**: In-Hub 2-row underline tabs (`HubSettingsDetailView`), Standalone `640×520` 1-row pill tabs (`SettingsRootView`), and Legacy `SettingsLayer` (hardcoded `"Sunset accent on a dark canvas."`).
7. **Unpersisted controls**: `Max cycles` / `Max minutes` in `CodingAgentsSettingsSection` (Global Supervisor Defaults) have no Save button or persistence.
8. **Out-of-order workspace tab shortcuts**: `Activity (⌘1) · [Attention (⌘2)] · Pipeline (⌘5) · Overview (⌘3) · Capacity (⌘4) · Settings (⌘6)`, and App `View` menu omits `Overview`, `Pipeline`, and `Settings`.
9. **Narrow-width stress points (`880px` min Hub → `632px` detail pane)**:
   - `PipelineTabView` 6-stage strip (`minWidth: 820`) requires horizontal scrolling.
   - `GlobalLogsView` table leaves only `~98px` for the flex `Event` column after fixed widths (`110+120+100+84 + 48 = 462px`).
   - `SkillsLibraryView` grid drops to 1 column (`adaptive(min: 320)`).
   - `ProjectSettingsTabView` repo stat chips sit in a non-wrapping `HStack`.
10. **Lost live-Hub capability**: per-project `AuditTab` (MCP tool call log with `Failures only` filter) is unmounted after the Stitch tab consolidation.
11. **No open-task queue list**: unclaimed open tasks are invisible except for the single `nextTaskTitle` line in the Activity dispatch dock.
12. **Mixed legacy visual language**: `WelcomeWizard`, `Sheets.swift`, and parts of `CodingAgentsSettingsSection` / `StorageSettingsSection` still use SF Symbols, `KolamRule()`, and `VisualEffect()` rather than Phosphor icons and `NaradaTheme` squircles.
13. **Sidebar footer contract**: strictly just `App settings` (no version, bridge pill, appearance switch, or command palette trigger).
14. **Naming/data honesty notes**: `SkillsLibraryView` header `"Most used skill categories"` actually counts installed skills; `CapacityTabView` has no Refresh button or live polling and `"Live TPM"` displays percentage window values or `"No live TPM"`; `Overview` PRD renders raw text rather than formatted markdown.
