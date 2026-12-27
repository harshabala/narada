# Design System: Narada

**Stitch Project:** `Narada` (`projects/11116018149233574236`)
**Aesthetic:** Obsidian & Ice Blue (Dark) · Crisp Cobalt (Light) — quiet, surgical, Cursor/Linear-grade macOS instrument with strict grid alignment, progressive disclosure, and zero vibe-coded chrome.
**Deep Reference:** See [INTERACTIONS_AND_RESPONSIVENESS.md](docs/stitch/INTERACTIONS_AND_RESPONSIVENESS.md) for the full layout matrix, motion curves, glass vs opaque rules, super-hover, annotations, procedural audio, contrast matrix, and 81-icon inventory.

## 1. Visual Theme & Atmosphere
- Calm, flat-stepped neutral surfaces with whisper-thin `1px` hairlines (`6%` white in dark, `9%` black in light) and a specular top `lip` (`8%` white dark / `90%` white light) instead of heavy drop shadows or glowing blobs.
- High-discipline typography inspired by Benji Taylor's weight hierarchy: regular & medium for nearly all UI chrome, semibold reserved strictly for primary titles and section headers, tabular monospace (`SF Mono` / `JetBrains Mono`) for metrics, timestamps, hashes, and CLI commands.
- Status lives inline inside actionable rows and aligned table columns—never as loose floating chips next to window titles.
-   **Sidebar Footer (Profile + Settings Gear):** Bottom-left holds the user's **Profile & Preferences** trigger (`Personal` / workspace account); bottom-right holds a clean **gear icon button (`⚙`)** with a `"Settings"` hover tooltip (`title="Settings"`), keeping the footer uncluttered while keeping appearance switching, local sync health, diagnostics, and app version inside Settings.
-   **Plain-English Copy & 1-Click Progressive Disclosure:** Primary surfaces use familiar, everyday AI language (`Active`, `Timed out`, `System health check`, `Local sync`, `Usage limit`, `Next step`) so any user understands what is happening at a glance. Dense technical details (raw diffs, step traces, CLI logs, doctor output, lease TTLs) sit one click away inside expandable disclosure drawers.
-   **Narada Brand Story & Harmonic Wave (`wav`) Accents:** Honoring Narada—the wandering sage who carries knowledge between realms and sparks reflection—key surfaces use subtle, geometric lotus/veena-inspired hairline emblems and gentle animated harmonic context waves (`narada-wav-track`) to show knowledge flowing across AI tools and surface actionable optimization insights.
-   **Unified 248px Sidebar Shell:** Top bar houses macOS traffic lights + `Narada` icon (`images/narada-icon-dark.png` / `images/narada-icon-light.png`) & app title; directly below sits the primary 4-column switcher (`Projects` · `Digest` · `Skills` · `Logs`), followed by a `32px` (`h-8`) context-aware search bar with an embedded lighter-weight `⌘K` trigger inside its right edge and an equal-height `32×32px` filter button beside it.
-   **6px Squircle Hub Chrome:** All Hub filter tabs, category badges, and action buttons use `6px` squircles (`radiusChrome = 6`, `rounded-md`). `rounded-full` pills are reserved strictly for status indicator dots and Menu Bar Popover controls.

## 2. Color Palette & Roles (WCAG AA >= 4.5:1 Verified Both Modes)

Verified automatically by `scripts/check_design.py` against every surface and status wash (`12%` dark / `10%` light).

### Dark Mode (Obsidian & Ice Blue — `NaradaTheme.DarkHex`)
| Role | Token | Hex | Usage |
|---|---|---|---|
| Rail / Sidebar | `NaradaTheme.chrome` | `#0B0C0E` | Recessed left navigation rail |
| Canvas | `NaradaTheme.canvas` | `#101114` | Primary workspace background |
| Card | `NaradaTheme.canvasCard` | `#15171C` | Content cards, tables, goal check row |
| Elevated | `NaradaTheme.canvasSoft` | `#1B1E25` | Inputs, secondary controls, recessed bars |
| Hover | `NaradaTheme.canvasHover` | `#22262F` | Interactive hover/selected fills |
| Primary Ink | `NaradaTheme.ink` | `#F4F4F5` | Titles, primary values, key actions |
| Secondary Body | `NaradaTheme.body` | `#A1A7B3` | Readable prose and secondary labels |
| Muted Meta | `NaradaTheme.muted` | `#8C94A3` | Column headers, timestamps, hints |
| Ice Blue Accent | `NaradaTheme.accent` | `#60A5FA` | Active selection, focus rings, primary CTAs |
| Accent Hover | `NaradaTheme.accentHover` | `#7DB6FC` | Hover state for primary accent |
| On Accent | `NaradaTheme.onAccent` | `#0B0C0E` | Text/icon on filled Ice Blue buttons |
| Live / Success | `NaradaTheme.success` | `#34D399` | Passing checks, synced commits, active |
| Warning | `NaradaTheme.warning` | `#FBBF24` | Approvals needed, stale leases, caution |
| Danger | `NaradaTheme.danger` | `#F87171` | Failed checks, blocked, destructive |

### Light Mode (Crisp Cobalt — `NaradaTheme.LightHex`)
| Role | Token | Hex | Usage |
|---|---|---|---|
| Rail / Sidebar | `NaradaTheme.chrome` | `#F3F4F6` | Recessed left navigation rail |
| Canvas | `NaradaTheme.canvas` | `#FFFFFF` | Primary workspace background |
| Card | `NaradaTheme.canvasCard` | `#FAFAFB` | Content cards, tables, goal check row |
| Elevated | `NaradaTheme.canvasSoft` | `#F1F3F5` | Inputs, secondary controls, recessed bars |
| Hover | `NaradaTheme.canvasHover` | `#E5E7EB` | Interactive hover/selected fills |
| Primary Ink | `NaradaTheme.ink` | `#111827` | Titles, primary values, key actions |
| Secondary Body | `NaradaTheme.body` | `#3F4856` | Readable prose and secondary labels |
| Muted Meta | `NaradaTheme.muted` | `#525B69` | Column headers, timestamps, hints |
| Cobalt Accent | `NaradaTheme.accent` | `#1D4ED8` | Active selection, focus rings, primary CTAs |
| Accent Hover | `NaradaTheme.accentHover` | `#1E40AF` | Hover state for primary accent |
| On Accent | `NaradaTheme.onAccent` | `#FFFFFF` | Text/icon on filled Cobalt buttons |
| Live / Success | `NaradaTheme.success` | `#046C4E` | Passing checks, synced commits, active |
| Warning | `NaradaTheme.warning` | `#9A4A04` | Approvals needed, stale leases, caution |
| Danger | `NaradaTheme.danger` | `#B91C1C` | Failed checks, blocked, destructive |

## 3. Typography, Accessibility & Hierarchy
- **UI Sans (Locked Across All Surfaces):** `Inter` / `SF Pro` (`-apple-system`, `BlinkMacSystemFont`, `sans-serif`) for all navigation, headings, body copy, buttons, and chips.
- **Monospace (Locked Across All Metrics & Code):** `JetBrains Mono` / `SF Mono` (`tabular-nums`) for all numbers, timers, timestamps, byte/token counts, span IDs, hashes, and CLI commands via `NaradaType.readout(_:)`.
- **Pinned test contract values (`NaradaLogicTests`):** `NaradaType.windowTitleSize = 15`, `NaradaType.trackingEm = -1.0 / 75.0` (`-0.2pt` at `15pt`), `NaradaTheme.radiusChrome = 6` (`NaradaChrome.shapeRadius(hubChrome: true)`).
- **Minimum readable size:** **`11pt` (`11px`) strict floor everywhere** — never render `10px` or `9px` micro-labels (enforced by `design-checker` and tests).
- **Accessibility:** Dynamic observation via `MotionAccessibilityObserver` for Reduce Motion (collapses curves to `0.05s` linear, transitions to opacity-only), High Contrast (`adaptiveHairline*`), Differentiate Without Color (`StatusBadge` swaps dots for distinct SF Symbols), and Reduce Transparency (opaque `canvasSoft` fallback for `naradaGlass`).

## 4. Information Architecture & Empty-State Map
- **Top-level Sidebar Nav Tabs:** `Projects` · `Digest` · `Skills` · `Logs` inside a fixed `248px` rail (with traffic lights + `Narada` kartal icon & title bar above, `32px` search bar with embedded `⌘K` + `32×32px` filter button below). Sidebar footer holds **Profile & Workspace** (`R` / `Rishi` / `Personal`) at bottom-left and the **Settings** gear icon (`⚙`, `title="Settings"`) at bottom-right.
- **Per-Project Workspace Tabs:** `Live` · `Attention` · `Activity` · `Story` · `Recipes` · `Memory` · `Usage` · `Capacity` · `Settings` (clean single-line labels; keyboard shortcuts `⌘1`–`⌘9` live in Settings → Shortcuts and the `⌘K` Command Palette).
- **Standalone & Overlay Surfaces:** `Command Palette` (`⌘K`), `Menu Bar Popover` (`420 × 600`), `Profile & Workspace Popover` (`340 × 360`), and `Welcome Wizard` (`Step 1–3: Local sync → AI tools → Project`).
- **App Settings (2-row header):**
  - Row 1: Breadcrumb back button (`< Projects / Settings`).
  - Row 2: Horizontal non-wrapping underline tab strip (`General`, `AI tools`, `Shortcuts`, `Local sync & Security`, `About`) with `matchedGeometryEffect("hubSettingsUnderline")`.
  - **Local sync & Security:** Local HTTP Bridge (`127.0.0.1:<port>`), Bearer Token `Reveal`/`Hide` · `Copy` · `Rotate`, Security & Activity history (`~/.narada/audit.jsonl`), and a **2×2 `Observability Doctor` grid**.
  - **About Tab:** Displays the theme-matched `Narada` kartal emblem (`images/narada-icon-dark.png` / `images/narada-icon-light.png`), version metadata, and the Sage Narada & *kartal* philosophy (two hand clappers meeting in resonance to carry shared context across AI tools).
- **Empty-State Map (Kartal & Harmonic Convergence Motif):**
  - `EmptyProjects`: Sidebar empty card + centered Kartal Harmonic Convergence emblem and `Add project` CTA when no workspaces are registered.
  - `ProjectAttention`: Resolved empty banner with Kartal motif when zero pending approvals remain.
  - `WelcomeWizard`: Step 1 Kartal Harmonic Convergence emblem introducing local AI tool sync.
- **Features Wired to Real Local Data:**
  - `AgentPipeline`: 5-stage horizontal pipeline (`Read context` → `Build` → `Test` → `Review` → `Finish`) + interactive **Execution Trace Waterfall (`run_4f91a`)** with parent-child span bars, Kartal sync span (`handoff_ctx`), and clickable **Span & Tool-Call Payload Inspector** + Stage 04 Approval Gate.
  - `ProjectSettings`: Local Git/GitHub status inspection (`remote`, `branch`, `ahead/behind`, `pushed vs local`), `Sync now` (`git fetch`), sync ledger, and supervisor config.
  - `SkillsLibrary`: Scans real `~/.agents/skills` & `~/.gemini/antigravity/skills` `SKILL.md` files, category bar chart, view/edit/copy/create/delete.
  - `GlobalLogs`: Cross-project columnar event log with animated 24h volume chart and `Open project →`.
  - `ProjectMetaStore`: Local About, Product Type, Goals, and editable PRD per project (`~/.narada/project-meta/<slug>.json`).

## 5. Window Geometry, Max Constraints, Charts & Interaction Rules
- **Strict Window Geometry & Max Constraints (Do Not Over-Fluidify):**
  - **Main Hub Window:** Default `1280 × 884`, Minimum `1040 × 680`, **Maximum `1440 × 960`** (never stretch fluidly beyond `1440px` wide).
  - **Fixed Left Sidebar Rail:** Locked at **`248px`** (`w-[248px] shrink-0`), non-collapsible, non-resizable.
  - **Right Main Content Canvas:** Fluid within window bounds, strictly capped at **`max-w-[980px]`** with `28px` (`px-7`) horizontal outer padding so cards, tables, and grids never over-stretch on wide displays.
  - **Menu Bar Popover:** Fixed **`420 × 600`** (non-resizable).
  - **Profile & Workspace Popover:** Fixed **`340 × 360`** (non-resizable).
  - **Welcome Wizard:** Centered `680px` card inside the `1280 × 884` window (or `760 × 600` standalone sheet).
- **Charts, Graphs & Trace Waterfalls:** Use `1px` hairline gridlines, `tabular-nums` axis readouts, semantic status fills (`status-live`, `accent`, `status-warn`, `status-danger`), `4px` (`rounded`) or `6px` (`rounded-md`) bar caps, and zero decorative glow or gradient bloat.
- **Columnar Axis Alignment:** `NaradaMetricColumnHeader` aligns `Recent trail`, `Live TPM Readings`, `Global Change Logs`, `Pipeline Stage Events`, `Pipeline Handoff Ledger`, and `GitHub Sync Ledger`.
- **Inline Guidance:** `NaradaInfoTip` (`ⓘ`) explains non-obvious metrics (token bounds, lease TTL, first-edit cost, sync state, bridge security); `NeatMarker` highlights concise risk/stale cues (`AttentionTabViews`, `ProjectCard`).
- **Motion & Scroll-Accurate Hover:** `NaradaAnimatedBar` loads on tab open; `EventAnimationBatcher` caps burst animations to 1 per `250ms`; `SuperHoverRegion` tracks mouse/scroll events via local `NSEvent` monitor across Activity, Attention, Overview, Capacity, Sidebar, Popover, and Command Palette.
- **Procedural Audio:** `NaradaSound` synthesizes 8 whisper-quiet PCM micro-sounds (`.select`, `.toggle`, `.copy`, `.dispatch`, `.approve`, `.deny`, `.complete`, `.error`), automatically silenced in tests, `--render-states`, and `NARADA_DISABLE_SOUND=1`.
- **Materials & Radii:** Continuous squircles (`radiusSm = 4`, `radiusChrome = 6`, `radiusMd = 8`, `radiusCard = 12`, `radiusPanel = 16`, `radiusSheet = 20`) with concentric inner radii; never use arbitrary radii like `rounded-[5px]`.
- **Iconography:** **81** Phosphor Icons `2.1.1` (MIT) vectors in `IconName.swift`, auto-selecting `.bold` at `<= 12pt`.
- **Scroll Choreography, Sticky Pinning & Visual Cortex Contract:** Never wrap the window in one global `ScrollView`. Pin the Left Rail top (`Narada` bar + `Projects · Digest · Skills · Logs` + Search) and bottom (`Profile` + `Settings`), scrolling only the contextual middle list; pin the Right Workspace header (breadcrumb + 9-tab strip / global filter strip) and `NaradaMetricColumnHeader` table headers (`LazyVStack(pinnedViews: [.sectionHeaders])`) so scope and column axes never scroll out of view. Reserve `Shimmer` row heights upfront for zero layout shift (`CLS = 0`), preserve scroll position on live stream appends, and never stagger-animate rows on scroll. See [INTERACTIONS_AND_RESPONSIVENESS.md §7](docs/stitch/INTERACTIONS_AND_RESPONSIVENESS.md#7-scroll-choreography-sticky-pinning--spatial-mapping-visual-cortex-contract) for the full SwiftUI pinning matrix.

