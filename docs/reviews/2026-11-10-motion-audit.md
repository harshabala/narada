# Narada motion audit — 2026-11-10

Menu extra + Hub. Emil Kowalski primary, Jakub Krehel secondary, Apple springs for sheets, Jhey only on first-run wizard.

`Motion.swift` already defines tokens (`micro` 100ms, `state` 180ms, `panel` 240ms, `ambient` 750ms) plus reduce-motion. Most of the UI ignored them: 24 call sites used `.spring(response: 0.32, dampingFraction: 0.86)`.

## Critical (fixed)

- Token bypass on filters, sheets, tabs, badges, cards
- 4s poll wrapped in `withAnimation` (Hub + popover)
- Dual reduce-motion paths
- BreathingStatusDot 2s scale loop; StreamingPulseDot 0.9s scale+blur
- Dispatch ripple 450ms on a high-frequency action

## Design spells

| Spell | Verdict |
|---|---|
| Symbol morph | Quiet: `.replace` without `downUp` |
| Breathing status dot | Quiet: opacity only |
| Shimmer skeletons | Keep, one shared phase |
| Dispatch ripple | Remove |
| Typewriter wizard | Keep; do not restart on Back |
| StreamingPulseDot | Remove; reuse quiet breathing dot |

Full file:line list is in the session motion-audit subagent report.
