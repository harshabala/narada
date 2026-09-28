# Narada design system

Menubar extra for a single operator. The daily path is glance → copy context. Everything else is secondary or rare.

## World

Warm ink on parchment. One loud color — cinnabar (`#C24A3A`) — for live state and the primary action. Status color is semantic. No Cursor orange, no gold/turquoise mythology kit, no gods, no lotus wallpaper.

The mark is a two-stroke swap that can be read as a veena string, with a 2pt bindu at the crossing. It is a template at 13pt in the menu bar. Header chrome uses three 2pt dots and a hairline (kolam reduced to geometry).

## Type

SF Pro only. Titles 15/semibold, tracking −0.2. Project names 14/semibold. Body 12/regular, two lines max. Chrome/meta 11/medium. Buttons 12/medium.

## Color

| Role | Hex |
| --- | --- |
| Accent / primary | `#C24A3A` |
| Pressed | `#A63D31` |
| Live / Done | `#3F7A64` |
| Blocked | `#C23B3B` |
| Needs review | `#6B6FA8` |
| Stale / planning / bridge off | `#C08A4A` |
| Dark surface | `#1C1814` |
| Light / parchment surface | `#F7F1EA` |
| Dark ink | `#F4EDE4` |
| Light ink | `#1C1814` |
| Obsidian shard | `#7C5CDB` |

Appearance: System / Light / Dark / Parchment. Accent stays cinnabar.

## Layout

Popover 420 × 600. Radius on the popover, not on every project. List groups: 16pt vertical padding, 10pt inner gap, 1px 8% hairline between items. Header/footer pad 16. Button height 28. Icon frames 14×14 with 2pt optical padding. Mark tile corner 8.

## Hierarchy

- Primary on a card: filled cinnabar **Copy context**. After click → Copied + check for 1.2s.
- Secondary: text **Handoff** and **Open** (Obsidian shard, 14×14).
- Tertiary: `•••` opens an Archive confirm layer on the same 420pt surface.
- Footer: Open vault in Obsidian + refresh + quit. No checkboxes.
- Settings: gear in the header, in-popover layer with back chevron. Login, notify when a project needs attention, appearance, vault path, version, quit. Bridge lives only in the header (Live / Bridge off, never a port number). Escape backs a layer, then closes the extra.

## Attention

One predicate: blocked ∪ needs review ∪ stale handoff. That set is the tab count, the rails, the sort, and the notification. Rails appear only on that set. The status badge always names the project status (`In progress`, `Blocked`, …). Stale is a handoff flag on the meta line, once.

Landing: Attention when that count is > 0, otherwise Active.

## Meta

One line: `Agent · relative time · → target · Stale`. Long names truncate. Timestamp is `10:28` today or `3 Sep` otherwise. Status color is the dot; badge type uses darker inks so it reads on parchment.

## Journeys

1. Open the menu — Attention count visible; blocked and stale first inside that filter.
2. Copy context into the next agent session.
3. Copy the live handoff.
4. Open this project in Obsidian (`My Projects/<name>/01-Dashboard.md`).
5. Open the whole vault from the footer.
6. Archive from `•••`.
7. Settings for login, notifications, appearance, bridge.
