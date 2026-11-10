# Narada Design System — x.ai Edition

Strict, near-black canvas engineered for autonomous coding agents.
All surfaces adhere to the x.ai design language: pure dark canvas, crisp white typography, hairline borders, and pill-shaped controls.

## 1. Palette

| Role | Token | Hex | Usage |
| --- | --- | --- | --- |
| Canvas | `canvas` | `#0A0A0A` | Pure dark canvas for windows, popover, panels |
| Canvas Soft | `canvasSoft` | `#1A1C20` | Hover states, input backgrounds, active pills |
| Canvas Card | `canvasCard` | `#16171A` | Card backgrounds (`#16171A` / `#191919`) |
| Hairline Border | `hairline` | `#212327` | 1px solid borders for cards, dividers, outlines (NO drop shadows!) |
| Ink (High Contrast) | `ink` | `#FFFFFF` | Titles, high-contrast labels, primary buttons |
| Body Text | `body` | `#DADBDF` | Primary descriptions, body text |
| Muted Text | `muted` | `#8E9298` | Captions, timestamps, secondary labels, eyebrows |
| Accent Sunset | `accentSunset` | `#FF7A17` | x.ai sunset accent for attention, stale, and warning states |
| Accent Dusk | `accentDusk` | `#7C3AED` | Twilight / purple accent for secondary signals |
| Success | `success` | `#3FB950` | Live status, connected services, passing checks |
| Danger | `danger` | `#EF4444` | Blocked states, failures, errors |

## 2. Shapes & Surfaces

- **Pills (`rounded: 9999px`)**: Menu extra only — action buttons, filter pills, status badges in the 420pt popover.
- **Hub chrome**: Rectilinear. Search, rows, and footer use `radiusChrome` 6pt. Tabs are underline text, not nested capsules. Connection status is a 6pt static dot + 11pt label, no pill.
- **Cards**: `8px` or `10px` corner radius with `1px` solid `#212327` hairline border (`NaradaTheme.hairline`).
- **Outline Buttons**: 1px border (`rgba(255, 255, 255, 0.2)`), white text (`#FFFFFF`), hover to `rgba(255, 255, 255, 0.35)`.
- **Primary Buttons (sparingly)**: White filled pill (`#FFFFFF`), `#0A0A0A` black text.
- **Surfaces**: No drop shadows or blurry glow effects. Hierarchy is established strictly via borders, background tones, and typography.

## 3. Typography & Hierarchy

- **One scale (`NaradaType`)**: dense Hub UI, body 13, major-second steps 11 / 12 / 13 / 15. Sidebar heading 13/semibold, list 13/regular (medium when selected), window title 15/semibold tracking −1/75 em (−0.2pt at 15pt), tabs/chrome/filter 12/medium, body 13, meta/section 11. Actionable copy stays ≥12. Counts use lining tabular figures (`monospacedDigit`). No 10pt tracked mono costume on Hub chrome.
- **Eyebrows (popover only)**: Monospaced uppercase 10/semibold tracking 1.4 in muted.
- **Mono**: 11pt only for paths, ports, tokens, timestamps.
- Dark-canvas only (`#0A0A0A`).
- **Hub hierarchy**: Window title bar says Narada Hub. Sidebar heading “Projects” is 13pt. Selected project in the detail pane is 15pt. Do not jump to 18pt display. Accents (sunset) appear on attention dots and counts only — never as a row of competing pills.
