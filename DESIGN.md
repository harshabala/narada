---
name: Narada
description: Warm ink on parchment macOS background supervisor and approval console for CLI coding agents
colors:
  primary: "#C24A3A"
  primary-pressed: "#A63D31"
  parchment: "#F7F1EA"
  parchment-dark: "#1C1814"
  dark-ink: "#F4EDE4"
  light-ink: "#1C1814"
  shard: "#7C5CDB"
  status-success: "#3F7A64"
  status-blocked: "#C23B3B"
  status-review: "#6B6FA8"
  status-planning: "#C08A4A"
  ink-planning-light: "#7A4E20"
  ink-review-light: "#4A4E7A"
  ink-accent-light: "#9B3A2E"
  ink-success-light: "#2F5C4C"
  ink-blocked-light: "#8F2E2E"
  ink-planning-dark: "#D4A056"
  ink-review-dark: "#9498CC"
  ink-accent-dark: "#D95A4A"
  ink-success-dark: "#5EAA8A"
  ink-blocked-dark: "#D95D5D"
typography:
  title:
    fontFamily: "SF Pro, -apple-system, BlinkMacSystemFont, system-ui, sans-serif"
    fontSize: "15px"
    fontWeight: 600
    lineHeight: 1.33
    letterSpacing: "-0.2px"
  headline:
    fontFamily: "SF Pro, -apple-system, BlinkMacSystemFont, system-ui, sans-serif"
    fontSize: "14px"
    fontWeight: 600
    lineHeight: 1.3
    letterSpacing: "-0.2px"
  body:
    fontFamily: "SF Pro, -apple-system, BlinkMacSystemFont, system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: 400
    lineHeight: 1.4
    letterSpacing: "0em"
  label:
    fontFamily: "SF Pro, -apple-system, BlinkMacSystemFont, system-ui, sans-serif"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: 1.25
    letterSpacing: "0.2px"
  caption:
    fontFamily: "SF Pro, -apple-system, BlinkMacSystemFont, system-ui, sans-serif"
    fontSize: "10px"
    fontWeight: 400
    lineHeight: 1.2
    letterSpacing: "0.4px"
  mono:
    fontFamily: "SF Mono, ui-monospace, Menlo, monospace"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: 1.25
    letterSpacing: "0em"
rounded:
  sm: "4px"
  md: "8px"
  pill: "999px"
spacing:
  xs: "4px"
  sm: "8px"
  md: "16px"
  lg: "24px"
components:
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "#FFFFFF"
    rounded: "{rounded.md}"
    padding: "0px 10px"
    height: "28px"
  button-primary-pressed:
    backgroundColor: "{colors.primary-pressed}"
    textColor: "#FFFFFF"
    rounded: "{rounded.md}"
    padding: "0px 10px"
    height: "28px"
  button-secondary:
    backgroundColor: "rgba(28, 24, 20, 0.07)"
    textColor: "{colors.light-ink}"
    rounded: "{rounded.md}"
    padding: "0px 10px"
    height: "28px"
  icon-button:
    backgroundColor: "rgba(28, 24, 20, 0.06)"
    textColor: "{colors.light-ink}"
    rounded: "{rounded.md}"
    padding: "7px 7px"
    size: "28px"
  card:
    backgroundColor: "transparent"
    textColor: "{colors.light-ink}"
    rounded: "{rounded.md}"
    padding: "16px 16px"
  status-badge:
    backgroundColor: "rgba(63, 122, 100, 0.12)"
    textColor: "{colors.ink-success-light}"
    rounded: "{rounded.pill}"
    padding: "4px 9px"
  kolam-rule:
    padding: "2px 16px 8px 16px"
    height: "11px"
  veena-mark:
    backgroundColor: "{colors.primary}"
    rounded: "{rounded.md}"
    size: "28px"
---

# Design System: Narada

## Overview

**Creative North Star: "The Cosmic Operator Console"**

Narada runs CLI coding agents in the background and pings you only when they need approval or break tests. Operating locally on macOS, the visual system marries an archival **warm ink on parchment** aesthetic with the quiet geometric discipline of Indian classical motifs—distilled into restrained, native macOS desktop chrome. It functions as an ergonomic instrument panel for operators supervising parallel autonomous agents (Claude Code, OpenAI Codex, xAI Grok, Google Antigravity) with zero cloud reliance and absolute operational clarity.

Rather than adopting generic AI product styling—neon drop-shadows, hyperactive glowing gradients, or heavy card containers—Narada embraces typographic restraint and tactile materiality. The interface rests upon Apple's native vibrancy material (`NSVisualEffectView`), layered with warm paper tones, deep charcoal carbon inks, and cinnabar red accents reserved strictly for attention and active execution. Indian classical geometry enters not as ornamental illustration, but as functional chrome: the **Veena mark** (a two-stroke resonant string crossover with a central bindu point) acts as the operational heartbeat, while the **Kolam rule** (three fine cinnabar bindu points resolving into a hairline stroke) establishes rhythmic horizontal section boundaries.

**Key Characteristics:**
- **Warm Parchment & Archival Inks**: Organic, unbleached paper tones (`#F7F1EA` light, `#1C1814` dark) paired with deep carbon typography, replacing cold digital grays.
- **Classical Motif as Native Chrome**: Veena strings and Kolam bindu dots abstracted into vector rules, status indicators, and menu bar marks.
- **High-Density Operator Ergonomics**: Compact 420x600 menubar popover and 840x540 multi-tab Hub window designed for keyboard-driven navigation, rapid glanceability, and monospaced timestamp precision.
- **Quiet Dignity & Zero Vendor Glitz**: Completely free of third-party branding, cloud trackers, and decorative noise; designed to feel like a timeless macOS utility.

## Colors

The Narada palette is grounded in warm, organic neutrals accented by mineral pigments. Colors are strictly functional: every hue signals a distinct operational state in the multi-agent coordination lifecycle.

### Primary
- **Cinnabar Red** (`#C24A3A`): The operational focal point. Used exclusively for active supervisor execution, unread attention badges, primary action triggers, and the Veena mark.
- **Cinnabar Pressed** (`#A63D31`): The tactile active/pressed state for primary buttons.

### Secondary
- **Linked Export Indicator** (`#7C5CDB`): Reserved specifically for external knowledge-base integrations and markdown projections.

### Neutral
- **Parchment Light (Paper)** (`#F7F1EA`): The warm, unbleached paper surface for light mode and parchment appearance.
- **Parchment Dark** (`#1C1814`): The deep soot-black surface used for dark mode backgrounds and light mode ink.
- **Dark Ink** (`#F4EDE4`): Warm bone-white text tone for dark backgrounds, avoiding harsh pure `#FFFFFF`.
- **Light Ink** (`#1C1814`): Archival carbon-black text tone for light parchment backgrounds.

### Semantic Status
Every status color pairs with a calibrated, high-contrast ink counterpart to guarantee WCAG 2.1 AA compliance (≥ 4.5:1 contrast ratio) across both light and dark materials:

- **Success / Done / Live** (`#3F7A64` base):
  - *Light Mode Ink*: `#2F5C4C` (Contrast 6.79:1 on `#F7F1EA`)
  - *Dark Mode Ink*: `#5EAA8A` (Contrast 6.38:1 on `#1C1814`)
  - *Context*: Signals completed tasks, healthy daemon heartbeats, and passing goal checks.
- **Blocked / Expired / Error** (`#C23B3B` base):
  - *Light Mode Ink*: `#8F2E2E` (Contrast 7.21:1 on `#F7F1EA`)
  - *Dark Mode Ink*: `#D95D5D` (Contrast 4.77:1 on `#1C1814`)
  - *Context*: Unresolved blocking issues, expired task leases, and bridge connection failures.
- **Needs Review / Info** (`#6B6FA8` base):
  - *Light Mode Ink*: `#4A4E7A` (Contrast 7.03:1 on `#F7F1EA`)
  - *Dark Mode Ink*: `#9498CC` (Contrast 6.40:1 on `#1C1814`)
  - *Context*: Human-in-the-loop review gates, supervisor approvals, and non-blocking notifications.
- **Planning / Stale / Warning** (`#C08A4A` base):
  - *Light Mode Ink*: `#7A4E20` (Contrast 6.37:1 on `#F7F1EA`)
  - *Dark Mode Ink*: `#D4A056` (Contrast 7.53:1 on `#1C1814`)
  - *Context*: Tasks in planning phase, stale handoffs (>24h), and approaching lease timeouts (<60s).

### Named Rules
**The Cinnabar Rarity Rule.** Cinnabar (`#C24A3A`) is reserved strictly for active execution, urgent attention states, and definitive primary user actions. It must never appear on more than 10% of any view.
**The Dual-Mode Ink Calibration Rule.** Status text must never use the raw badge fill color; it must strictly bind to `statusInk(for:colorScheme:)` to preserve the mandatory 4.5:1 accessibility threshold.

## Typography

Narada relies entirely on Apple's San Francisco system font family (`SF Pro` and `SF Mono`). Typographic hierarchy is tightly structured with subtle negative tracking on headings to provide crisp, compact density in native macOS popovers.

**Display & Body Font:** `SF Pro` (`-apple-system, BlinkMacSystemFont, "SF Pro Text", "SF Pro", system-ui, sans-serif`)  
**Data & Timestamp Font:** `SF Mono` (`"SF Mono", ui-monospace, Menlo, monospace`)

**Character:** Quiet, editorial, and utilitarian. It emulates precision technical manuals and instruments, prioritizing legible information density over decorative expression.

### Hierarchy
- **Title** (Semibold 600, 15px, Line Height 1.33, Tracking -0.2px): Used for window header bars, sheet headers (`LayerHeader`), and primary modal titles.
- **Headline** (Semibold 600, 14px, Line Height 1.3, Tracking -0.2px): Primary project names on cards and section headings.
- **Body** (Regular 400, 12px, Line Height 1.4, Tracking 0.0px): Project descriptions, active focus statements, explanatory copy, and secondary buttons.
- **Chrome / Meta / Label** (Medium 500, 11px, Line Height 1.25, Tracking +0.2px): Status badges, agent attributions, relative time metadata, action button labels, and segmented tabs.
- **Caption / Micro** (Regular 400 / Semibold 600, 10px, Line Height 1.2, Tracking +0.4px): Metric chips, category subheaders (`PROJECTS (N)`), and counter badges.
- **Monospaced Data** (Medium 500, 11px, Line Height 1.25, Tracking 0.0px): Live CLI activity banners, terminal error outputs, lease countdown timers, and numeric progress counts.

### Named Rules
**The Monospaced Digit Rule.** Any text presenting timestamps, countdowns, lease durations, or numeric counters must use `.monospacedDigit()` or `SF Mono` to eliminate visual layout shifting during ticks.
**The Restrained Weight Rule.** Bold weights are strictly forbidden on body copy; hierarchy is established via size differential (15px / 12px / 11px / 10px) and foreground opacity (`.primary` vs. `.secondary`).

## Layout

Narada provides two primary viewport surfaces designed for distinct operational workflows: the **Menubar Popover** (quick glances and immediate dispatch) and the **Hub Window** (deep supervision, live event logs, and settings).

### Surfaces & Dimensions
- **Menubar Popover**: Fixed at **420px width × 600px height**. It provides an instant vertical stack of active projects, quick status filters, and one-click dispatch/copy controls.
- **Hub Window**: Minimum **840px width × 540px height** (ideal 1080px × 680px). Implements a two-column `NavigationSplitView`:
  - *Sidebar Column*: Width min 220px, ideal 250px, max 320px. Contains searchable project roster with attention status dots and global actions.
  - *Detail View*: Flexible width. Hosts the 8-tab supervisory workspace (Timeline, Claims, Issues, Approvals, Goal, Agents, Audit, Settings).
- **Modal Sheets / Wizards**: Fixed 620px width × 500px height for multi-step wizards; 420px width for quick sheets (New Project, Archive).

### Spacing Rhythm
Narada adheres to a strict 4pt / 8pt spatial grid:
- **Extra Small (`xs`)** (`4px`): Micro padding between icons and text, pill vertical margins, and tight stack spacing.
- **Small (`sm`)** (`8px`): Standard gap between action buttons, card header elements, and list items.
- **Medium (`md`)** (`16px`): Standard content padding inside cards, sheet margins, and section dividers.
- **Large (`lg`)** (`24px`): Layout gutters, wizard section gaps, and modal outer padding.

### Named Rules
**The Popover Enclosure Rule.** Content inside the 420x600 menubar popover must never cause horizontal scrolling or frame resizing. Heavy logs, deep terminal output, and full configuration editors belong strictly in the detached Hub window.
**The Consistent Margin Rule.** All scrollable lists and cards align to a 16px horizontal gutter (`.padding(.horizontal, 16)`), with hairline rules spanning edge-to-edge.

## Elevation & Depth

Narada avoids artificial drop shadows, floating card elevations, and blurred heavy skeuomorphism. Depth is established through **flat tonal layering** atop macOS native translucent materials.

### Depth Grammar
- **Base Canvas**: Powered by native `NSVisualEffectView` with `.popover` material and `.behindWindow` blending mode. The interface inherits the ambient wallpaper luminescence of macOS while maintaining archival warmth.
- **Surface Layering**: Secondary containers (cards, hover fills, banner strips) use flat alpha fills of `Color.primary`:
  - *Resting Card*: Transparent (`Color.clear`).
  - *Hover / Selected Card*: `NaradaTheme.accent.opacity(0.06)` or `Color.primary.opacity(0.04)`.
  - *Active Banner / Banner Strip*: Accent tint at `0.08` opacity.
  - *Button Backgrounds*: Primary filled with solid Cinnabar; Secondary filled with `Color.primary.opacity(0.07)`.
- **Hairline Demarcation**: Content boundaries and card divisions are delimited by 1px hairline dividers (`Color.primary.opacity(0.10)`) rather than drop shadows.
- **Focus Rings**: Active keyboard focus is communicated via an explicit 2px continuous stroke in Cinnabar (`#C24A3A`) with an 8px corner radius.

### Named Rules
**The Flat-By-Default Rule.** Surfaces never cast structural drop shadows. Depth is communicated strictly via tonal contrast, background translucency, and hairline border strokes.
**The Ghost Hover Rule.** Interactive rows and list items maintain transparent backgrounds at rest and reveal subtle 4%–6% tonal fills exclusively on pointer hover or keyboard focus.

## Shapes

The geometric identity balances modern Apple rounded rectangles with organic, classical Indian motifs.

### Form Vocabulary
- **Corner Radii**:
  - `sm` (`4px`): Metric chips, mini progress bars, search input backgrounds, and live activity banners.
  - `md` (`8px`): Action buttons, icon buttons, card selection outlines, focus rings, and input fields.
  - `pill` (`999px`): Status badges, filter chips, attention counters, and connection pills.
- **Continuous Curves**: All rounded rectangles use Apple's smooth continuous corner style (`style: .continuous`).

### Classical Motif Primitives
- **The Veena Mark**: An iconographic 28×28px mark featuring two intersecting sinusoidal strokes (`VeenaSwapShape`) representing the resonating strings of a veena, converging upon a solid central 3px circular bindu dot.
- **The Kolam Rule**: A horizontal divider consisting of three 2px circular bindu dots spaced by 6px in Cinnabar (`#C24A3A` at 0.75 opacity), resolving into a 1px hairline rule across the container.
- **The Linked Export Mark**: A 10×14px faceted diamond shape with a 38% offset inner highlight facet, symbolizing structured knowledge links.

### Named Rules
**The Pure Geometry Rule.** Classical cultural motifs must always be rendered as austere vector geometry (continuous bezier paths and circular dots) rather than illustrative or ornate clip-art.

## Components

### ActionButton
- **Shape & Dimensions**: Continuous rounded rectangle (8px radius), fixed height 28px (`NaradaTheme.buttonHeight`), horizontal padding 10px.
- **Variants**:
  - *Primary*: Background `#C24A3A` (Pressed: `#A63D31`), text `#FFFFFF`, 11px semibold icon, 12px medium label.
  - *Secondary*: Background `Color.primary.opacity(0.07)`, text `Color.primary.opacity(0.9)`, border 1px `Color.primary.opacity(0.12)`.
  - *Ghost*: Background `Color.primary.opacity(0.04)`, text `Color.primary.opacity(0.9)`.
  - *Destructive*: Background `#C23B3B`, text `#FFFFFF`.
- **States**: 0.97 scale press feedback (disabled when Reduce Motion is enabled), 2px focus ring.

### IconButton
- **Shape & Dimensions**: 28×28px touch target with 14×14px centered icon slot (`NaradaTheme.iconSlot`), 7px internal padding.
- **Visuals**: Background `Color.primary.opacity(0.06)`, 1px border `Color.primary.opacity(0.10)`, expanding to 2px Cinnabar on focus. Full tooltip and accessibility labels mandatory.

### StatusBadge & AttentionBadge
- **StatusBadge**: Continuous capsule pill (999px radius), horizontal padding 9px (11px when attention required), vertical padding 4px (6px when attention required). Contains 6px filled circle dot and 11px semibold label rendered in calibrated accessible ink.
- **AttentionBadge**: Capsule pill with solid Cinnabar `#C24A3A` fill, `#FFFFFF` 10px semibold text with numeric text transitions.

### ProjectCard
- **Structure**: Vertical card with a 3px left status rail (`project.railColor`), 10px spacing between headline and metadata, and horizontal action toolbar.
- **Header**: 14px semibold project title with -0.2 tracking, 2-line active focus subtitle (12px secondary).
- **Streaming Activity Banner**: 11px monospaced live activity row with progress spinner, tinted in `accent.opacity(0.08)` with 4px corner radius.
- **Hover / Focus**: Tonal tint `accent.opacity(0.06)` with 2px Cinnabar focus border.

### Timeline Rows
- **Structure**: 6px status circle dot aligned with 3-line event summary (12px regular), followed by actor attribution and monospaced relative timestamp (10px secondary).
- **Ingestion Feedback**: 750ms ambient opacity fade (`MotionToken.ambient`) when newly ingested events arrive from the bridge stream.

### LayerHeader & Sheets
- **LayerHeader**: Compact navigation bar with back `IconButton` ("chevron.left"), 15px semibold title (-0.2 tracking), followed immediately by a `KolamRule` divider.
- **WelcomeWizard Sheets**: 620×500px modal featuring the `VeenaMark`, progressive Kolam rules, step indicator breadcrumbs, and smooth horizontal slide transitions.

## Do's and Don'ts

### Do:
- **Do** use San Francisco Pro (`SF Pro`) and `SF Mono` exclusively for all interface typography.
- **Do** verify all status text against the Dual-Mode Ink Calibration tokens to ensure ≥ 4.5:1 contrast against `#F7F1EA` and `#1C1814`.
- **Do** respect the four calibrated motion tokens: `micro` (100ms ease-out), `state` (180ms ease-in-out), `panel` (240ms spring), and `ambient` (750ms fade).
- **Do** honor the user's `reduceMotion` system preference by immediately falling back to 50ms linear fades.
- **Do** use `EventAnimationBatcher` (250ms rate limit) during high-throughput SSE event streams to avoid frame drops.
- **Do** format all countdowns and timestamps with monospaced digits to eliminate layout jitter.

### Don't:
- **Don't** introduce arbitrary accent colors, custom third-party brand colors, or vibrant neon gradients.
- **Don't** use heavy drop shadows or synthetic elevation blurs; rely strictly on native `NSVisualEffectView` materials and tonal fills.
- **Don't** crowd the 420x600 menubar popover with horizontal scrolling tables or unbound log streams.
- **Don't** place raw base status colors (`#3F7A64`, `#C23B3B`, `#6B6FA8`, `#C08A4A`) as text directly on light parchment without using their calibrated ink variants.
- **Don't** use decorative skeuomorphic illustrations; preserve the pure geometric abstraction of the Veena and Kolam motifs.
- **Don't** add off-box analytics, telemetry beacons, or third-party web font dependencies.
