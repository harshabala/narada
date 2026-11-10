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
| Muted Text | `muted` | `#7D8187` | Captions, timestamps, secondary labels, eyebrows |
| Accent Sunset | `accentSunset` | `#FF7A17` | x.ai sunset accent for attention, stale, and warning states |
| Accent Dusk | `accentDusk` | `#7C3AED` | Twilight / purple accent for secondary signals |
| Success | `success` | `#3FB950` | Live status, connected services, passing checks |
| Danger | `danger` | `#EF4444` | Blocked states, failures, errors |

## 2. Shapes & Surfaces

- **Pills (`rounded: 9999px`)**: All buttons, badges, chips, tabs, search fields are pills (`Capsule()`).
- **Cards**: `8px` or `10px` corner radius with `1px` solid `#212327` hairline border (`NaradaTheme.hairline`).
- **Outline Buttons**: 1px border (`rgba(255, 255, 255, 0.2)`), white text (`#FFFFFF`), hover to `rgba(255, 255, 255, 0.35)`.
- **Primary Buttons (sparingly)**: White filled pill (`#FFFFFF`), `#0A0A0A` black text.
- **Surfaces**: No drop shadows or blurry glow effects. Hierarchy is established strictly via borders, background tones, and typography.

## 3. Typography & Hierarchy

- **Eyebrows**: Monospaced uppercase with positive tracking: `.font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1.4)` in `#7D8187`.
- **Headings**: Regular/medium weight with subtle negative tracking (e.g. 18pt medium, -0.4 tracking; 14pt medium, -0.2 tracking).
- **Body**: 13pt regular in `#DADBDF`.
- **Mono Details**: 11pt monospaced for paths, ports, tokens, timestamps.
- Dark-canvas only (`#0A0A0A`).
