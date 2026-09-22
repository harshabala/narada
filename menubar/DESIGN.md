# Narada design system

Menubar popover for a single operator. Dark-mode first, appearance-aware. The job is to scan project state, copy context or a handoff, and open the matching note in Obsidian.

## World

Warm ink on a parchment-dark surface. One saturated accent — cinnabar (`#C24A3A`) — for live state and the primary action. Status color is semantic, not decorative. No Cursor orange, no gold/turquoise mythology palette, no IDE-timeline pastels.

## Type

SF Pro only. 14/semibold titles, 12/regular body, 11/medium chrome. Tracking default. Mono is not used as costume.

## Color

| Role | Dark | Light |
| --- | --- | --- |
| Accent | `#C24A3A` | same |
| Success | `#3F7A64` | same |
| Blocked | `#C23B3B` | same |
| Needs review | `#6B6FA8` | same |
| Planning | `#C08A4A` | same |
| Surfaces | system popover + control background | same, inverted by appearance |

## Layout

Popover 420pt wide. Card inner padding 16. Control height ≥ 32 including icon padding. Icons sit in a 14×14 slot so SF Symbols are not clipped. Badges are capsules with 10×5 padding and `fixedSize()`. Primary actions are labeled; the Obsidian path is a named button, not a corner arrow.

## Journeys

1. Open the menu — Active projects, blocked and stale first inside Attention.
2. Copy context into the next agent session.
3. Copy the live handoff.
4. Open this project in Obsidian (`obsidian://open` on `My Projects/<name>/01-Dashboard.md`).
5. Open the whole vault in Obsidian from the footer.
6. Archive a finished project so it leaves the hub.
7. Optional: Open Narada at login (off until you turn it on).

## Icon

Menubar: `arrow.triangle.swap` at 13pt, template. Brand mark in the header uses the same symbol on a cinnabar tile.
