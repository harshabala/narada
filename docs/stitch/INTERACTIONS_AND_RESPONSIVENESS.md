# Narada Interactions, Design System & Responsiveness Specification

**Source of Truth:** `/Users/harshabalakrishnan/.config/narada/menubar/Sources/Narada/`
**Verified Against:** `Theme.swift`, `StitchPrimitives.swift`, `Motion.swift`, `Squircle.swift`, `GlassSurface.swift`, `SuperHover.swift`, `NeatAnnotation.swift`, `NaradaSound.swift`, `NaradaIcon.swift`, `IconName.swift`, `Components.swift`, `HubWindow.swift`, `HubSidebarView.swift`, `HubDetailView.swift`, `HubView.swift`, `CommandPalette.swift`, `SettingsWindow.swift`, `ActivityTabViews.swift`, `AttentionTabViews.swift`, `OwnerOverviewTab.swift`, `CapacityTabView.swift`, `PipelineTabView.swift`, `ProjectSettingsTabView.swift`, `SkillsLibraryView.swift`, `GlobalLogsView.swift`, `WelcomeWizard.swift`, `scripts/check_design.py`, and `NaradaLogicTests.swift`.

---

## 1. Exact Responsive & Fixed Layout Matrix

### 1.1 Windows, Popovers & Sheets

| Surface | Default / Ideal Size | Minimum Size | Resizable | Autosave Key | Key Structural Notes |
|---|---|---|---|---|---|
| **Menu Bar Popover** (`HubView.swift`, `AppDelegate.swift`) | `420 × 600` (`NaradaTheme.popoverWidth × popoverHeight`) | Fixed `420 × 600` | No | — | Uses `NSVisualEffectView` (`.popover`, `.behindWindow`) |
| **Narada Hub Window** (`HubWindow.swift`) | `1040 × 680` | `880 × 560` | Yes (`.titled`, `.closable`, `.miniaturizable`, `.resizable`, `.fullSizeContentView`) | `NaradaHubWindow` | Transparent hidden titlebar; brand mark tucked below traffic lights (`top: 38pt`) |
| **Standalone Settings Window** (`SettingsWindow.swift`) | `640 × 520` | Fixed `640 × 520` | No (`.titled`, `.closable`) | `NaradaSettingsWindow` | Separate from in-Hub `App settings` view |
| **Welcome Wizard Sheet** (`WelcomeWizard.swift`) | Ideal `640 × 540` | `620 × 500` | Sheet-constrained | — | Step body max-widths `420pt`–`480pt` |
| **New Project Sheet** (`HubWindow.swift`) | `440 × 320` | Fixed | No | — | Attached to `HubRootView` |
| **Settings Sheet Layer** (`HubWindow.swift`) | `580 × 460` | Fixed | No | — | Attached to `HubRootView` |
| **Archive Confirm Sheet** (`HubWindow.swift`) | `400 × 260` | Fixed | No | — | Attached to `HubRootView` |
| **Command Palette Overlay** (`CommandPalette.swift`) | Width `560pt`, top offset `56pt`, input row `50pt`, footer `34pt` | Fixed width `560pt` | Overlay | — | Hidden `⌘K` keyboard trigger only (`HubWindow.swift:968`); **no visible `⌘K` button** in sidebar chrome |

### 1.2 Shell & Workspace Content Max-Widths

| Region | Width / Sizing Constraint | Scroll Axes | Layout & Responsive Notes |
|---|---|---|---|
| **Hub Sidebar** (`HubSidebarView.swift`) | Fixed `248pt` + `1pt` vertical hairline divider | Vertical (`showsIndicators: false`) on projects list | Top segmented switcher: `Projects` · `Skills` · `Logs` (using `scroll` icon for Logs); **no visible `⌘K` button** (`SidebarCommandButton` is dead/unrendered); bottom-left footer holds **only** `App settings` (`⌘,`) |
| **Hub Detail Container** (`HubDetailView.swift`) | `maxWidth: .infinity`, `maxHeight: .infinity` | Per-view (see below) | Switches between `App settings` and `HubNavSection` (`.projects`, `.skills`, `.logs`) |
| **App Settings (In-Hub)** (`HubDetailView.swift`) | Body `maxWidth: 820pt`, left-aligned, `24pt` padding | Tab strip: horizontal (`showsIndicators: false`); Body: vertical | **2-row responsive header:** Row 1 = Back breadcrumb (`< Projects / App settings`), Row 2 = non-wrapping underline tab strip (`General`, `Coding Agents`, `Storage & Vault`, `Bridge & Security`, shortcuts `⌘1`–`⌘4`) with `matchedGeometryEffect("hubSettingsUnderline")` |
| **Bridge & Security Diagnostics Grid** (`SettingsWindow.swift`) | 2×2 `LazyVGrid` (`2` flexible columns, `spacing: 10`) | Raw doctor output drawer: vertical (`maxHeight: 160pt`) | Card 1: Local HTTP Bridge (unformatted endpoint `127.0.0.1:<port>`, Bearer Token `Reveal`/`Hide` · `Copy` · two-step `Rotate` → `Cancel` / `Confirm rotate`). Card 2: Security & Audit Log (`~/.narada/audit.jsonl`). Card 3: `Diagnostics & Doctor` 2×2 live grid (`Local HTTP Bridge`, `Bearer Token & Auth`, `Audit Log Stream`, `Agent CLI Binaries`) |
| **Activity Tab** (`ActivityTabViews.swift`) | `maxWidth: 920pt`, left-aligned | Outer vertical (`showsIndicators: true`); embedded detail/run lists vertical | Uses `SuperHoverRegion("activityHover")` |
| **Attention Tab** (`AttentionTabViews.swift`) | `maxWidth: 880pt`, left-aligned | Outer vertical; diff/log card `[.horizontal, .vertical]` | Uses `SuperHoverRegion("attentionHover")` |
| **Overview Tab** (`OwnerOverviewTab.swift`) | `maxWidth: 880pt`, left-aligned | Outer vertical (disabled during offscreen `StateRenderer`) | Uses `SuperHoverRegion("overviewHover")` |
| **Capacity Tab** (`CapacityTabView.swift`) | `maxWidth: 880pt`, left-aligned | Outer vertical | Uses `SuperHoverRegion("capacityHover")` |
| **Pipeline Tab** (`PipelineTabView.swift`) | `maxWidth: 960pt`, left-aligned | Outer vertical; stage rail horizontal (`showsIndicators: false`, inner `minWidth: 820pt`, stage tiles `minWidth: 128, maxWidth: 160`); trace viewer `[.horizontal, .vertical]` | 6-stage pipeline (`Context` → `Claim` → `Execute` → `Gate` → `Verify` → `Handoff`) |
| **Project Settings Tab** (`ProjectSettingsTabView.swift`) | `maxWidth: 920pt`, left-aligned | Outer vertical | Git/GitHub inspection, `Sync now`, sync ledger, supervisor config |
| **Skills Library** (`SkillsLibraryView.swift`) | `maxWidth: 980pt`, left-aligned | Outer vertical; category filter strip horizontal (`showsIndicators: false`) | Adaptive card grid: `LazyVGrid` `GridItem(.adaptive(minimum: 320, maximum: 520), spacing: 12)`; editor min heights `360pt` / `200pt` |
| **Global Change Logs** (`GlobalLogsView.swift`) | `maxWidth: 980pt`, left-aligned | Outer vertical; filter strip horizontal (`showsIndicators: false`) | Search field fixed `210pt`; displays up to `150` rows |

### 1.3 Columnar Table Axes (`NaradaMetricColumnHeader`)

All columnar tables use `NaradaMetricColumnHeader` with `HStack(spacing: 12)`, `padding(.horizontal, 12)`, `padding(.vertical, 7)`, `NaradaTheme.chrome` background, and a bottom `1pt` hairline.

| Table & File | Columns `(Title · Width · Alignment)` | Truncation / Wrapping |
|---|---|---|
| **Recent trail** (`ActivityTabViews.swift:768`) | `Time` (`92`, `.leading`) · `Agent` (`104`, `.leading`) · `Event / Action` (`.infinity`, `.leading`) · `Status` (`88`, `.trailing`) | Time `lineLimit(1)`, Agent `lineLimit(1)` tail truncation, Event `lineLimit(2)`, Status `lineLimit(1)` |
| **Live TPM Readings** (`CapacityTabView.swift:424`) | `Agent` (`120`, `.leading`) · `Window` (`72`, `.leading`) · `Source` (`.infinity`, `.leading`) · `Age` (`80`, `.trailing`) · `Reading` (`110`, `.trailing`) | Single-line metrics with `.monospacedDigit()` |
| **Global Change Logs** (`GlobalLogsView.swift:337`) | `Time` (`110`, `.leading`) · `Project` (`120`, `.leading`) · `Agent` (`100`, `.leading`) · `Event` (`.infinity`, `.leading`) · `Action` (`84`, `.trailing`) | All columns `lineLimit(1)` |
| **Pipeline Stage Events** (`PipelineTabView.swift:518`) | `Time` (`112`, `.leading`) · `Agent` (`104`, `.leading`) · `Type` (`108`, `.leading`) · `Summary` (`.infinity`, `.leading`) | Time/Agent/Type `lineLimit(1)`; up to `12` rows |
| **Pipeline Handoff Ledger** (`PipelineTabView.swift:587`) | `Time` (`112`, `.leading`) · `From → To` (`170`, `.leading`) · `Summary` (`.infinity`, `.leading`) · `Status` (`92`, `.trailing`) | Time/From→To `lineLimit(1)`, Summary `lineLimit(2)` |
| **GitHub Sync Ledger** (`ProjectSettingsTabView.swift:284`) | `Commit` (`88`, `.leading`) · `Message` (`.infinity`, `.leading`) · `Time` (`120`, `.leading`) · `Sync` (`108`, `.trailing`) | Commit/Message/Time/Sync `lineLimit(1)`; repo/remote paths use `.truncationMode(.middle)` |

### 1.4 Truncation, Wrapping & Selection Rules
- **Single-line chrome:** Tab items, nav segments, window titles, status capsules, badges, and button labels enforce `.lineLimit(1)` (with `.fixedSize()` on tab items and capsules so labels never squeeze or wrap).
- **Middle truncation:** File paths, remote URLs, Bearer token display (`maskedTokenDisplay`), and diagnostics card details use `.truncationMode(.middle)`.
- **Tail truncation:** Project names in sidebar/header, agent names in trail, toast/dispatch bar messages use `.truncationMode(.tail)`.
- **Controlled multi-line wrapping:** Event summaries (`lineLimit(2)`), handoff summaries (`lineLimit(2)`), skill descriptions (`lineLimit(2)`), overview goals/about (`lineLimit(1...4)`), and `NaradaInfoTip` popover prose (`fixedSize(horizontal: false, vertical: true)`, `maxWidth: 240`).
- **Spacing scale (4pt base):** `spaceXs = 4`, `spaceSm = 8`, `spaceMd = 12`, `spaceLg = 16`, `spaceXl = 24`.

---

## 2. Motion & Physics

All motion tokens live in `Motion.swift`. Duration scales globally by `NARADA_MOTION_SCALE` (or test override `Motion.forceScale`).

### 2.1 `MotionToken` Enum

| Token | Base Duration | `isLayoutAffecting` | Default Transition (`Motion.transition`) | Curve (`Motion.animation`) |
|---|---|---|---|---|
| `.micro` | `0.10s` | `true` | `.opacity` | `.easeInOut(duration: 0.12 * s)` |
| `.state` | `0.18s` | `true` | `.opacity` | `.easeInOut(duration: 0.16 * s)` |
| `.snappy` | `0.22s` | `true` | `.opacity` | `.snappy(duration: 0.22 * s, extraBounce: 0.0)` |
| `.panel` | `0.24s` | `true` | `.opacity.combined(with: .scale(scale: 0.97))` | `.spring(response: 0.28 * s, dampingFraction: 0.86)` |
| `.ambient` | `0.75s` | `false` | `.opacity` | `.easeOut(duration: 0.75 * s)` |

### 2.2 Named Curves & Springs (`Motion`)

| Property | Curve / Spring Parameters | Usage |
|---|---|---|
| `Motion.micro` | `.easeInOut(duration: 0.12 * s)` | Copy confirmation, small state swaps, focus rings |
| `Motion.hover` | `.timingCurve(0.23, 1, 0.32, 1, duration: 0.14 * s)` | Hover washes, input focus border, button rim lift |
| `Motion.state` | `.easeInOut(duration: 0.16 * s)` | Tab/section content swaps, badge changes |
| `Motion.press` | `.spring(response: 0.18 * s, dampingFraction: 0.82)` | `TactileButtonStyle`, `NaradaActionStyle`, `IconButtonStyle` (`scaleEffect` `0.94`–`0.97`) |
| `Motion.snappy` | `.snappy(duration: 0.22 * s, extraBounce: 0.0)` | Bounce-free snappy transitions |
| `Motion.palette` | `.spring(response: 0.22 * s, dampingFraction: 0.86)` | Command Palette open/close (`scale: 0.97, anchor: .top`) |
| `Motion.glide` | `.spring(response: 0.24 * s, dampingFraction: 0.88)` | Sliding thumbs, `matchedGeometryEffect` glides, `SuperHoverCoordinator` |
| `Motion.toast` | `.spring(response: 0.26 * s, dampingFraction: 0.84)` | `NaradaToastOverlay` asymmetric entrance/exit |
| `Motion.panel` | `.spring(response: 0.28 * s, dampingFraction: 0.86)` | Sheets, dispatch outcome banner, recent runs card |

### 2.3 Component-Specific Animations
- **`NaradaAnimatedBar`** (`StitchPrimitives.swift`): Load-on-open horizontal fill animated via `.spring(response: 0.55, dampingFraction: 0.85)` on `.onAppear`, and `.spring(response: 0.4, dampingFraction: 0.86)` on `.onChange(of: fraction)`. Optional threshold ticks drawn at `50%` and `80%`. Renders immediately at full value when `Motion.reduce` is `true`.
- **`BreathingStatusDot`** (`Components.swift`): `6×6pt` circle pulsing opacity `1.0 ↔ 0.45` with `.easeInOut(duration: 1.6).repeatForever(autoreverses: true)` when `isLive && !a11y.reduceMotion`.
- **`Shimmer`** (`Components.swift`): `TimelineView(.periodic(by: 1/30))` diagonal `15°` white highlight (`7%` opacity) sweeping with period `1.4s`; falls back to `.redacted(reason: .placeholder)` when `Motion.reduce`.
- **`TypewriterText`** (`Components.swift`): Character reveal at `charDelay: 0.025s` (memoized per string in `completedTexts`); shows full text immediately under Reduce Motion.
- **`NeatNote` Arrow Trim** (`NeatAnnotation.swift`): `HandDrawnArrowShape` trims `0 → 1` with `.timingCurve(0.23, 1, 0.32, 1, duration: 0.34)` (skips immediately to `1` under Reduce Motion).
- **`EventAnimationBatcher`** (`Motion.swift`): Throttles burst store events to max **1 animation per `250ms` window** (`windowSeconds: 0.25`) to prevent layout thrash.
- **`LeaseCountdownFormatter`** (`Motion.swift`): Urgency tiers `normal` (`>= 60s`), `warning` (`< 60s`), `expired` (`<= 0s`).

### 2.4 `matchedGeometryEffect` Inventory

| ID | File | Purpose |
|---|---|---|
| `"sidebarNavSegmentThumb"` | `HubSidebarView.swift:302` | Active `Projects` · `Skills` · `Logs` rail segment thumb |
| `"activeSidebarRow"` | `HubSidebarView.swift:517` | Selected project row highlight in sidebar |
| `"hubWorkspaceTabThumb"` | `HubSidebarView.swift:604` | Active workspace tab thumb |
| `"hubTabThumb"` | `HubSidebarView.swift:743` | Active `HubTab` thumb |
| `"hubSettingsUnderline"` | `HubDetailView.swift:156` | Sliding `2pt` cobalt/ice-blue underline in `App settings` |
| `"activeFilterPill"` | `HubView.swift:260` | Popover filter segment thumb |
| `"overviewBreakdownThumb"` | `OwnerOverviewTab.swift:629` | Overview breakdown switcher thumb |
| `"paletteSelection"` | `CommandPalette.swift:484` | Active command palette row highlight |
| `"appearancePill"` | `SettingsWindow.swift:486` | `Dark` / `Light` / `System` appearance selector thumb |

### 2.5 Reduce Motion Behavior
- Observed dynamically via `MotionAccessibilityObserver.shared` listening to `NSWorkspace.accessibilityDisplayOptionsDidChangeNotification` (`accessibilityDisplayShouldReduceMotion`), plus testable override `Motion.forceReduceMotion`.
- When Reduce Motion is enabled:
  - Every `Motion.*` curve collapses to `.linear(duration: 0.05 * scale)` (`Motion.reducedBaseDuration`).
  - Every `Motion.transition(_:)` collapses to pure `.opacity` (no scaling).
  - `ActionButton` symbol replacement switches to `.identity`.
  - `NaradaAnimatedBar`, `BreathingStatusDot`, `TypewriterText`, and `NeatNote` disable animated transitions and render steady state immediately.
  - `Shimmer` switches to static `.redacted(reason: .placeholder)`.

---

## 3. Materials & Surfaces

### 3.1 Glisse Liquid Glass vs Flat Opaque Surfaces

| Modifier / Container | Surface Type | Actual Live Call Sites |
|---|---|---|
| `.naradaGlass(cornerRadius:style:drawRim:elevated:)` | Native macOS 26 `.glassEffect(...)` over calibrated tint fill; macOS 14–25 fallback uses `NSVisualEffectView` (`.hudWindow` for `.bar`, `.popover` otherwise, `withinWindow`, `.active`) + tint fill + directional top-lit rim | `ActivityTabViews.swift`: recent runs floating card (`.bar`, `elevated: true`, line `936`), dispatch outcome banner (`.tinted(...)`, `elevated: true`, line `1081`), main Dispatch Bar (`.bar`, `elevated: true`, line `1240`) |
| `NaradaGlassGroup(spacing:)` | Wraps sibling pills in native macOS 26 `GlassEffectContainer` so refraction/morphing composes cleanly (no-op passthrough on macOS 14–25) | `HubSidebarView.swift:783` (tab bar group), `HubView.swift:94` (popover header icon buttons), `HubView.swift:178` (popover filter pills) |
| `.naradaGlassCapsule(interactive:tint:)` | Defined helper for capsule Liquid Glass chips/toasts | Available in `GlassSurface.swift:201` |
| **Flat Opaque `NaradaHairlineCard` / `.naradaSquircle`** | Solid stepped surfaces (`canvasCard`, `canvasSoft`, `chrome`) + `1pt` adaptive hairline + optional `litTop` specular gradient | All main workspace cards, sidebar, tables, `App settings` cards, `Bridge & Security` 2×2 grid, `CommandPaletteOverlay` (`canvasCard` + `shadow: true`, line `526`), `NaradaToastOverlay` (`canvasCard` Capsule + `shadow`, line `89`) |

**Glass Style Tint Calibration (`GlassSurface.swift`):**
- `.regular` / `.interactive`: `canvasSoft.opacity(0.66)`
- `.bar`: `canvasCard.opacity(0.78)`
- `.tinted(color)`: `color.opacity(0.11)` (native glass tint `color.opacity(0.18)`)
- Rim stroke: linear gradient top→bottom white `0.20 → 0.08 → 0.04` (`1pt`, hit-testing disabled).

**Reduce Transparency (`@Environment(\.accessibilityReduceTransparency)`):**
- Both `NaradaGlassModifier` and `NaradaGlassCapsuleModifier` immediately disable `glassEffect` and `NSVisualEffectView`, substituting opaque `NaradaTheme.canvasSoft` plus `rimOverlay` / `adaptiveHairlineStrong` stroke.

### 3.2 Concentric Squircle Radii & Specular `lip`

All surfaces use `RoundedRectangle(cornerRadius:, style: .continuous)`.

| Token | Value | Usage |
|---|---|---|
| `radiusSm` | `4pt` | Keycaps, inner command chips (plus `1pt`), inline marker highlights |
| `radiusChrome` | `6pt` | **Pinned test contract.** Hub buttons, inputs, focus rings, filter pills when `naradaHubChrome == true` |
| `radiusMd` | `8pt` | Segmented nav containers, Diagnostics 2×2 grid tiles |
| `radiusCard` | `12pt` | Standard `NaradaHairlineCard`, floating dispatch outcome card |
| `radiusPanel` | `16pt` | `CommandPaletteOverlay` (`Dispatch Bar` uses `radiusPanel - 2 = 14pt`) |
| `radiusSheet` | `20pt` | Sheets |
| `radiusPill` | `9999pt` | Menu bar popover controls when `naradaHubChrome == false`, status capsules |

- **Concentric formula:** `NaradaTheme.concentric(outer:padding:) = max(radiusSm, outer - padding)` (e.g., `SidebarNavSegmentItem` inside `radiusMd` with `3pt` padding yields `5pt` inner radius).
- **Chrome shape rule (`NaradaChrome.shapeRadius`):** Returns `radiusChrome` (`6pt`) inside Hub windows (`naradaHubChrome == true`) and `radiusPill` (`9999pt`) inside the Menu Bar Popover (`false`). Verified by `NaradaLogicTests.testChromeRadiusPopoverIsPill` and `testChromeRadiusHubIsSix`.
- **Specular `lip` (`NaradaTheme.lip`):**
  - Dark mode: `white @ 8%`
  - Light mode: `white @ 90%`
  - Applied in `SquircleSurfaceModifier(litTop: true)` via a top→bottom `LinearGradient` stroke: `lip (0.0) → strokeColor/adaptiveHairline (0.35) → strokeColor/adaptiveHairline (1.0)`.

---

## 4. Super-Hover, Neat Annotations & Procedural Audio

### 4.1 Super-Hover (`SuperHover.swift`)
- Solves SwiftUI's dropped/frozen `.onHover` highlights when scrolling under a stationary cursor.
- **`SuperHoverCoordinator`** attaches an `NSEvent.addLocalMonitorForEvents` monitoring:
  - `.mouseMoved`
  - `.scrollWheel`
  - `.leftMouseDragged`
  - `.mouseExited` (clears `hoveredId` and `lastPointerInWindow`)
- Converts `NSEvent.mouseLocation` to SwiftUI top-left window coordinates (`contentHeight - winRect.origin.y`), checks `containerFrameInWindow.contains(point)`, and selects the **innermost matching registered rect** (smallest area wins on nesting) animated with `Motion.glide`.
- Hit-testing is coalesced to one async main-queue tick via `pendingHitTest`.
- **Live regions:** `"activityHover"` (`ActivityTabViews.swift`), `"attentionHover"` (`AttentionTabViews.swift`), `"capacityHover"` (`CapacityTabView.swift`), `"overviewHover"` (`OwnerOverviewTab.swift`), `"paletteHover"` (`CommandPalette.swift`), `"sidebarHover"` (`HubSidebarView.swift`), `"popoverHover"` (`HubView.swift`).

### 4.2 Neat Annotations (`NeatAnnotation.swift`)
- **`HandDrawnArrowShape`**: Pure SwiftUI quadratic Bézier curved arrow with open tangent-aligned arrowhead (`headLen = min(5.5, min(w, h) * 0.42)`, `spread = 0.58 rad`). Supports **8 directions**: `n`, `ne`, `e`, `se`, `s`, `sw`, `w`, `nw`.
- **`AnnotationTone`**: `neutral` (`muted`), `sunset` (`accentSunset` / `warning`), `success`, `twilight` (`accent`), `danger`. Marker fill `16%` opacity, underline stroke `45%` opacity.
- **`NeatMarker`**: Compact pill with soft marker wash + `1.5pt` bottom underline stroke. Live call sites: `AttentionTabViews.swift:48` (`.danger` risk cue), `ProjectCard.swift:40` (`"Stale"`, `.sunset`).
- **`NeatNote`**: Short label + animated `22×14pt` `HandDrawnArrowShape` (leading or trailing), hidden from VoiceOver (`.accessibilityHidden(true)`). Defined in `NeatAnnotation.swift` for sparse inline guidance.

### 4.3 Procedural UI Audio (`NaradaSound.swift`)
- Zero bundled audio files; synthesized lazily via `AVAudioEngine` + `AVAudioPlayerNode` (`44.1 kHz` mono PCM, cached per patch).
- Strictly causal: never triggered on hover or scroll.
- Output gain hard-capped at `volume * 0.65` (default `volume = 0.40`, `isEnabled = true`, persisted via `narada.soundEnabled` and `narada.soundVolume`).
- **Silencing rules:** Automatically muted when:
  - `--render-states` launch argument is present
  - `XCTestConfigurationFilePath` environment variable is set
  - `NARADA_DISABLE_SOUND=1` is set
  - `isEnabled == false` (unless `force: true`)
  - `volume <= 0.01`

| `NaradaSoundPatch` | Label | Tone Structure (`start → end Hz`, `duration`, `delay`, `gain`, `harmonic`) |
|---|---|---|
| `.select` | Select | Single crisp click: `680 → 420 Hz`, `22ms`, gain `0.16`, harmonic `0.12` |
| `.toggle` | Toggle | Wooden switch tick: `520 → 640 Hz`, `32ms`, gain `0.15`, harmonic `0.08` |
| `.copy` | Copy | Airy high snap (2 tones): `880 → 1120 Hz` (`28ms`, `0.11`) + `1320 Hz` (`45ms`, `+32ms`, `0.08`) |
| `.dispatch` | Dispatch | Soft ascending launch (2 tones): `392 → 440 Hz` (`75ms`, `0.14`) + `587 → 659 Hz` (`110ms`, `+55ms`, `0.12`) |
| `.approve` | Approve | Warm major fifth (2 tones): `523.25 Hz` (`120ms`, `0.13`) + `783.99 Hz` (`180ms`, `+55ms`, `0.11`) |
| `.deny` | Deny | Muted descending knock: `320 → 210 Hz`, `90ms`, gain `0.15`, harmonic `0.10` |
| `.complete` | Complete | Crystalline check chime (2 tones): `659.25 Hz` (`90ms`, `0.12`) + `987.77 Hz` (`160ms`, `+48ms`, `0.10`) |
| `.error` | Error | Restrained low double-tap (2 tones): `220 → 196 Hz` (`65ms`, `0.14`) + `185 → 165 Hz` (`95ms`, `+85ms`, `0.14`) |

---

## 5. Typography & Accessibility

### 5.1 `NaradaType` Token Table (`Theme.swift`)

Minimum font size across the entire codebase is **`11pt`** (enforced by `scripts/check_design.py` and `NaradaLogicTests.testActivityTabViewsHasNoOffScalePointSizes`).

| Token | Size | Weight | Design | Tracking | Tabular Digits | Notes |
|---|---|---|---|---|---|---|
| `sidebarHeading` | `12pt` | `.medium` | System | default | — | Sidebar section labels |
| `listTitle` | `13pt` | `.regular` | System | default | — | Inactive list rows |
| `listTitleActive` | `13pt` | `.medium` | System | default | — | Selected list rows |
| `listMeta` | `11pt` | `.regular` | System | default | — | Secondary row metadata |
| `windowTitle` | **`15pt`** (`windowTitleSize`) | `.semibold` | System | **`-1/75 em` (`-0.2pt`)** | — | **Pinned test contract** (`NaradaLogicTests.swift:773–775`) |
| `readout(_ size:)` | caller | `.medium` | System | default | **`.monospacedDigit()`** | Hero numerals (Overview / Capacity) |
| `section` | `12pt` | `.semibold` | System | default | — | Compact card headers |
| `sectionLarge` | `13pt` | `.medium` | System | default | — | Section headers |
| `tab` | `12pt` | `.medium` | System | default | — | Workspace & settings tabs |
| `chrome` | `12pt` | `.medium` | System | default | — | Buttons, filters, inputs |
| `iconChrome` | `12pt` | `.medium` | System | default | — | Inline SF Symbol chrome fallback |
| `body` | `13pt` | `.regular` | System | default | — | Standard prose |
| `bodyEmphasis` | `13pt` | `.medium` | System | default | — | Emphasized body labels |
| `meta` | `11pt` | `.regular` | System | default | — | Timestamps, captions, tooltips |
| `legend` | `11pt` | `.medium` | System | default | — | Column headers, status pills |
| `mono` | `11pt` | `.regular` | `.monospaced` | default | inherent | Hashes, paths, raw output, counts |
| `monoSmall` | `11pt` | `.medium` | `.monospaced` | default | inherent | Keycaps, command chips, badges |

### 5.2 Accessibility Behaviors
- **High Contrast (`accessibilityDisplayShouldIncreaseContrast`):**
  - `adaptiveHairline` escalates to solid `#525866` (dark) / `#64748B` (light).
  - `adaptiveHairlineSubtle` escalates to `hairlineStrong`.
  - `adaptiveHairlineStrong` escalates to `#71717A` (dark) / `#475569` (light).
- **Differentiate Without Color (`accessibilityDisplayShouldDifferentiateWithoutColor`):**
  - `StatusBadge` (`Components.swift:158`) replaces bare color dots with distinct `11pt` bold SF Symbols: `exclamationmark.circle.fill` (attention), `xmark.circle.fill` (blocked), `clock.arrow.circlepath` (needsReview), `play.circle.fill` (inProgress), `checkmark.circle.fill` (completed), `circle.dashed` (planning).
- **Pointer Targets:** `minPointerTarget = 24pt`, `recommendedPointerTarget = 28pt` (`buttonHeight = 28pt`, `IconButton = 28×28pt`).
- **VoiceOver & Focus:** `AccessibilityAnnouncer.announce(_:)` posts `.announcementRequested` at `.high` priority. Decorative marks, keycaps, breathing dots, arrows, and `NaradaIcon` carry `.accessibilityHidden(true)`. Focus rings match `NaradaChrome.shapeRadius(hubChrome:)` (tested by `NaradaLogicTests.testActionChromeFocusRingsUseShapeRadius`).

### 5.3 Verified WCAG AA Contrast Ratios (`scripts/check_design.py`, all `>= 4.5:1`)

#### Dark Mode (`DarkHex` — Obsidian & Ice Blue)

| Token | Hex | `rail` (`#0B0C0E`) | `canvas` (`#101114`) | `card` (`#15171C`) | `elevated` (`#1B1E25`) | `hover` (`#22262F`) |
|---|---|---|---|---|---|---|
| `ink` | `#F4F4F5` | 17.80:1 | 17.18:1 | 16.31:1 | 15.17:1 | 13.78:1 |
| `body` | `#A1A7B3` | 8.10:1 | 7.82:1 | 7.42:1 | 6.91:1 | 6.27:1 |
| `muted` | `#8C94A3` | 6.41:1 | 6.19:1 | 5.87:1 | 5.46:1 | 4.96:1 |
| `accent` | `#60A5FA` | 7.70:1 | 7.43:1 | 7.05:1 | 6.56:1 | 5.96:1 |
| `success` | `#34D399` | 10.18:1 | 9.82:1 | 9.33:1 | 8.68:1 | 7.88:1 |
| `warning` | `#FBBF24` | 11.72:1 | 11.31:1 | 10.74:1 | 9.99:1 | 9.07:1 |
| `danger` | `#F87171` | 7.07:1 | 6.83:1 | 6.48:1 | 6.03:1 | 5.48:1 |

- `onAccent` (`#0B0C0E`) on `accent` (`#60A5FA`): **7.70:1**
- **12% status washes:** `accent` (`5.84:1` card / `5.37:1` elevated), `success` (`7.48:1` / `6.87:1`), `warning` (`8.42:1` / `7.73:1`), `danger` (`5.49:1` / `5.07:1`).

#### Light Mode (`LightHex` — Crisp Cobalt)

| Token | Hex | `rail` (`#F3F4F6`) | `canvas` (`#FFFFFF`) | `card` (`#FAFAFB`) | `elevated` (`#F1F3F5`) | `hover` (`#E5E7EB`) |
|---|---|---|---|---|---|---|
| `ink` | `#111827` | 16.12:1 | 17.74:1 | 17.01:1 | 15.95:1 | 14.33:1 |
| `body` | `#3F4856` | 8.40:1 | 9.24:1 | 8.86:1 | 8.31:1 | 7.46:1 |
| `muted` | `#525B69` | 6.24:1 | 6.86:1 | 6.58:1 | 6.17:1 | 5.54:1 |
| `accent` | `#1D4ED8` | 6.09:1 | 6.70:1 | 6.42:1 | 6.02:1 | 5.41:1 |
| `success` | `#046C4E` | 5.85:1 | 6.44:1 | 6.18:1 | 5.79:1 | 5.20:1 |
| `warning` | `#9A4A04` | 5.69:1 | 6.26:1 | 6.00:1 | 5.63:1 | 5.06:1 |
| `danger` | `#B91C1C` | 5.88:1 | 6.47:1 | 6.20:1 | 5.82:1 | 5.23:1 |

- `onAccent` (`#FFFFFF`) on `accent` (`#1D4ED8`): **6.70:1**
- **10% status washes:** `accent` (`5.51:1` card / `5.19:1` elevated), `success` (`5.33:1` / `5.01:1`), `warning` (`5.19:1` / `4.88:1`), `danger` (`5.25:1` / `4.93:1`).

---

## 6. Complete 81-Icon Inventory (`IconName.swift`)

Rendered via Phosphor Icons `2.1.1` (MIT) into `PhosphorPaths.swift` by `scripts/phosphor.py` on a `256 × 256` vector grid. Standard sizes in `NaradaIconSize`: `small = 12`, `compact = 14`, `regular = 16`, `large = 20`. Sizes `<= 12pt` automatically select the `.bold` weight (`forceBold ?? (size <= NaradaIconSize.small)`). Paths are cached thread-safely in `PhosphorCache`, and `PhosphorCache.nsImage(...)` emits template `NSImage` assets for AppKit menus.

### Navigation & Arrows (14)
`arrow-clockwise` · `arrow-down` · `arrow-left` · `arrow-right` · `arrow-up` · `arrow-up-right` · `arrows-clockwise` · `caret-down` · `caret-left` · `caret-right` · `caret-up-down` · `compass` · `corners-out` · `magnifying-glass`

### Actions & Editing (14)
`archive` · `clipboard` · `copy` · `dots-three` · `minus` · `paper-plane-right` · `pencil-simple` · `play` · `plus` · `push-pin` · `push-pin-slash` · `stop` · `trash` · `x`

### Status, Alerts & Verification (14)
`bell` · `bell-slash` · `check` · `check-circle` · `circle` · `flag-checkered` · `info` · `question` · `seal-check` · `shield-check` · `shield-warning` · `warning` · `warning-circle` · `x-circle`

### Files, Workspace & Docs (9)
`app-window` · `folder` · `folder-open` · `hard-drive` · `list-bullets` · `list-checks` · `scroll` *(used for Logs)* · `text-align-left` · `tray`

### Engineering, Agents & Bridge (16)
`brain` · `broadcast` · `code` · `command` · `cpu` · `gauge` · `git-branch` · `graph` · `lightning` · `link` · `plugs` · `power` · `pulse` · `share-network` · `terminal` · `waveform`

### Security, Visibility & Controls (11)
`eye` · `eye-slash` · `gear-six` · `key` · `lock-simple` · `sliders-horizontal` · `speaker-high` · `speaker-slash` · `stethoscope` · `target` · `wifi-slash`

### Time (3)
`clock` · `clock-counter-clockwise` · `hourglass`

**Total Count Check:** `14 + 14 + 14 + 9 + 16 + 11 + 3 = 81` distinct icons.
