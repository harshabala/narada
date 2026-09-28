# Narada — ChatGPT image brief (UI/UX)

Paste this file into ChatGPT (or Projects). Attach:

1. `before-obsidian-pm.png` in this folder — the original “Obsidian PM / Cursor Agent Hub” popover (the rejected UI).
2. A **live screenshot of today’s Narada popover** — click the swap-arrows icon in the macOS menu bar. There is no trustworthy current screenshot in the vault; an earlier “after polish” image is a solid coral square, not the app.

Ask ChatGPT to **generate macOS menubar popover mockups** (not a marketing site, not a full window). Keep the information architecture. Improve hierarchy, spacing, contrast, and glanceability.

---

## Copy-paste prompt

Use this as the ChatGPT message after attaching the images and this file:

> You are redesigning Narada, a personal macOS menu-bar popover. Read the attached brief. The “before” screenshot is the rejected Cursor-cloned UI. Reconstruct the **current** UI from the “Current UI (as built)” section, then produce improved mockups.
>
> Generate **separate images**, one screen per image, 9:16 or a tall 420×640 px popover on a light gray / dark gray desktop with a macOS menu bar and a small swap-arrows status icon the popover is attached to.
>
> Screens (do all of them, dark mode first, then the same four in light mode):
> 1. Active filter, three real project cards (data below).
> 2. Attention filter, blocked + stale cards obvious at a glance.
> 3. Empty vault.
> 4. New project sheet over the hub.
>
> Constraints: keep the card list, filters (Attention / Active / All / Done), Copy context, Copy handoff, Open in Obsidian, Archive, Open vault, Live/Bridge pill, New project. Do not add pages, onboarding, search, or settings windows. Do not use Cursor orange `#F54E00`. Accent is cinnabar `#C24A3A`. SF Pro. Utility popover, not a product landing page. Motion implied only as still frames.
>
> Fix: too many equal-weight buttons per card; footer settings competing with the vault action; `:4040` as chrome; stale/blocked not louder than “In progress”; chips overflowing; cramped two-row actions; clipped icons in the before shot must never return.
>
> After the images, list the specific visual decisions (spacing, type, color, button ranking) so an engineer can implement them in SwiftUI.

---

## What Narada is

Narada is a **personal, local, single-user** relay between coding agents (Grok, Claude Code, Cursor, Antigravity, …) and an Obsidian vault.

It is **not** a multi-user product, a website, or an IDE. The operator glances at the menu bar several times a day to:

1. See which projects need attention (blocked, needs review, stale handoff).
2. Copy project context into the next agent session.
3. Copy the live handoff.
4. Open that project’s dashboard in Obsidian.
5. Optionally start/pause the local HTTP bridge, add a project, archive a finished one.

Each project is markdown in `My Projects/<name>/`:

| File | Role |
| --- | --- |
| `00-PRD.md` | Goal and requirements |
| `01-Dashboard.md` | Live status + activity feed |
| `02-Handoff.md` | Who has the baton |
| `03-Timeline.md` | Screenshot history |

Three non-visual surfaces already exist and must stay in sync: CLI (`narada`), HTTP bridge on `127.0.0.1:4040`, MCP stdio. This brief is **only** for the menubar popover the human looks at.

Namesake: a messenger between realms. Visual world: **warm ink on a parchment-dark surface**, one saturated accent for live/action. Quiet utility, not mythology kitsch.

---

## What is already done (do not re-litigate)

Shipped on `feat/path-to-10` / GitHub PR #1, plus the earlier rename:

| Area | Status |
| --- | --- |
| Rename Obsidian PM → Narada, bundle `com.harshabalakrishnan.Narada`, app `~/Applications/Narada.app` | Done |
| Kill Cursor branding (`#F54E00`, “Cursor Agent Hub”, `cursorarrow.rays`) | Done in code |
| Design tokens rewritten (`menubar/DESIGN.md`) | Done |
| Card actions no longer a clipped icon row — labeled buttons, 14×14 icon slots, 16pt card padding | Done in code, **not visually verified** |
| “Open in Obsidian” is a named button, not a corner arrow | Done |
| Filters: Attention / Active / All / Done; blocked + stale sorted first | Done |
| Archive, login-item toggle (off by default), notify-on-blocked/stale (on by default) | Done |
| Bridge Live pill only after `/health` succeeds; bind `127.0.0.1` only | Done |
| QMD search, snapshots, vault git recovery | Done (not in this popover) |

**Still open (this image pass):** Task 6 craft — spacing, contrast in light *and* dark, empty-state copy, Attention/stale glanceability, truncation, footer clutter. Treat the current SwiftUI as a **working first identity**, not a finished look.

---

## Rejected “before” UI (the attached PNG)

Light-gray rounded popover, ~macOS menu extra:

- Header: orange-red rounded square + sunburst/`cursorarrow.rays`, title **Obsidian PM**, subtitle **Cursor Agent Hub**, green **:4040 LIVE** pill, `+`.
- Cards on white: title, one-line goal, pastel status chips (**EDITING** lilac, **THINKING** peach — these are not real Narada statuses).
- Meta row: `>_` agent chip, clock, orange handoff target.
- Actions: fat **Copy Context** filled orange, outline **Copy Handoff**, lonely **↗** for Obsidian. Icons and card corners **clip**. Uneven padding. Footer: Open Vault, refresh, power. No filters, no archive, no settings.

User rejection (paraphrased): unprofessional, sloppy spacing, clipped icons/text, unclear Open-in-Obsidian journey, looks like a Cursor clone.

---

## Current UI (as built in SwiftUI)

Source of truth: `menubar/Sources/Narada/NaradaApp.swift`. Popover `NSPopover`, width **420pt**, content height **560pt**, `NSVisualEffectView` material `.popover`, appearance-aware. Menubar icon: SF Symbol `arrow.triangle.swap` at 13pt, template.

### Tokens

| Role | Hex |
| --- | --- |
| Accent / in-progress / primary button | `#C24A3A` cinnabar |
| Accent pressed | `#A63D31` |
| Success / Live / Done | `#3F7A64` |
| Blocked | `#C23B3B` |
| Needs review | `#6B6FA8` |
| Planning / stale chip / bridge-off | `#C08A4A` |
| Surfaces | system popover + `controlBackgroundColor` |

Type: **SF Pro only**. Titles 14/semibold, body 12/regular, chrome 11/medium. No costume monospace.

### Layout (top → bottom)

```
┌─ 420 ──────────────────────────────────────┐
│  [28² cinnabar + swap]  Narada             │
│                          Relay for your    │  Header, 16 pad
│                          agents            │
│                     [● Live :4040]  [+]    │
├────────────────────────────────────────────┤
│  (Attention) (Active) (All) (Done)         │  Filter capsules
├────────────────────────────────────────────┤
│  ┌─ card, r=14, pad 16 ─────────────────┐  │
│  │  Project name              ● Status  │  │
│  │  Active focus, 2 lines               │  │
│  │  [agent] [time] [→ target] [Stale]   │  │
│  │  [Copy context] [Copy handoff]       │  │  two action rows
│  │  [Open in Obsidian] [Archive]        │  │
│  └──────────────────────────────────────┘  │
│  … more cards, 12pt gap …                  │  scroll, max 460
├────────────────────────────────────────────┤
│  Open vault in Obsidian     [↻] [⏻]        │
│  ☐ Open Narada at login                    │  Footer, 16/12 pad
│  ☑ Notify when blocked or stale            │
└────────────────────────────────────────────┘
```

**Header.** 28×28 cinnabar tile, white `arrow.triangle.swap` 12pt. Title “Narada”. Subtitle “Relay for your agents”. Bridge control is a capsule: 7pt dot (green if live, amber if off) + “Live :4040” or “Bridge off”. Plus = new project.

**Filters.** Capsules. Selected = cinnabar fill 16% + cinnabar text. Unselected = 5% primary fill + secondary text.

**Card.** Hover: fill 0.92 vs 0.72, 1pt stroke cinnabar 45%. Status badge = 6pt dot + label in a capsule (`In progress`, `Done`, `Blocked`, `Needs review`, `Planning`, `Idle`). Meta chips 10pt icons in 12×12: person, clock, arrow.right (cinnabar), exclamation “Stale” (planning amber).

**Actions.** Primary = filled cinnabar, white 12/medium, icon 14×14. Secondary/ghost = 7%/4% fill + 1pt 12% stroke. Labels change to “Copied” + checkmark after copy.

**Empty vault.** Swap icon, “Nothing in the vault yet”, two-sentence explanation, New project + Open vault.

**Empty filter.** “Nothing needs attention right now.” / “No completed projects.”

**New project sheet.** 360pt. Name + Goal fields. Cancel / Create in Obsidian.

**Statuses in data (not EDITING/THINKING):** `in_progress`, `completed`, `blocked`, `needs_review`, `planning`. Rank in Attention: blocked → needs review → (stale handoff also qualifies).

### Real sample data for mockups

Use these three cards so images match the operator’s actual hub:

1. **AI-Workflow-Automation** — In progress — “Automating multi-agent SDLC workflows” — SSE-Tester — 2026-09-03 18:44 — → Cursor-AI — **Stale**
2. **Narada** — Needs review — “Only Task 6 (menubar/CLI/docs craft pass) remains” — Claude Code — 2026-09-23 10:28 — → Claude Code
3. **Subsume** — Done — “Ship the best chrome extension for movies and books” — PM — 2026-09-22 22:24 — → PM

Attention filter should show (1) and (2). Active should hide Done unless the filter is All or Done.

---

## What is still wrong (this is the job)

Code already left Cursor orange. The popover still reads like a **correct first draft**:

1. **Four labeled buttons on every card** — Copy context, Copy handoff, Open in Obsidian, Archive all compete. Daily path is scan → copy context. Archive is rare. Open in Obsidian is important but secondary.
2. **Footer is a junk drawer** — primary “Open vault in Obsidian” sits next to refresh/quit **and** two checkbox settings. Settings do not belong on the scan surface.
3. **Implementation leaking into chrome** — “Live :4040” is for the builder, not the operator. “Live” / “Bridge off” is enough.
4. **Attention is not louder than Active** — four equal pills. Blocked/stale cards look like any other card plus a small amber “Stale” chip.
5. **Chips overflow** — agent strings like `Grok -> Claude Code` and long timestamps fight one horizontal row.
6. **Two action rows make cards tall** — three projects already force scroll in a 560pt popover.
7. **Light mode is unproven** — tokens say appearance-aware; the rejected screenshot was light; the new identity was designed dark-first. Need both.
8. **Empty states are thin** — one sentence, no illustration of the next click besides the two buttons in EmptyVault.
9. **New project sheet** is a stock SwiftUI sheet; it should feel like the same popover, not a detached dialog.
10. **Clipping must not return** — 14×14 icon frames and 16pt padding exist specifically because the before UI sliced SF Symbols and card corners.

Keep the IA. Do not invent a sidebar, tab bar, search field, timeline inside the popover, or a full Settings window. If settings move, a single discreet control (gear) that reveals the two toggles is the most that is in-scope.

---

## Journeys the mockups must make obvious

1. Open menu → blocked/stale first if anything is wrong.
2. Copy context into the next agent.
3. Copy the live handoff.
4. Open **this** project in Obsidian (`01-Dashboard.md`).
5. Open the whole vault from the footer.
6. Archive a finished project.
7. New project (name + goal).
8. Bridge on/off, glanceable.
9. Login + notification toggles exist, but they should not dominate.

Motion: still frames only. If you imply hover/press, keep it under a 250ms utility feel — no marketing motion.

---

## Image output spec

- **Device:** macOS menu bar extra popover, attached under a 13pt template `arrow.triangle.swap` in the right side of the menu bar.
- **Size:** popover ~420×560–640 CSS px. Show a sliver of desktop around it so it reads as a menu extra, not an iPhone card.
- **One screen per image.** Dark set, then light set.
- **Type:** SF Pro / San Francisco. No Inter, no Geist, no comic display faces.
- **Color:** cinnabar `#C24A3A` is the only loud color. Status colors are semantic, used on badges, not as card backgrounds.
- **No** Cursor orange, no gold/turquoise “mythology” palette, no IDE pastels (lilac EDITING / peach THINKING).
- **No** fake browser chrome, no traffic-light window buttons on the popover.
- Render **real English** from the sample data, not lorem, not “Project Name 1”.

### Optional extra frames (if quality is high)

- Card hover (cinnabar hairline).
- Just-copied “Copied” on the primary button.
- Bridge off state in the header.
- Blocked status badge at a size that reads from 60cm.

---

## After images: what to return besides pixels

A short implementable spec:

- Type sizes / weights / tracking
- Padding and gaps (pt)
- Button ranking (which is filled, which is text-only)
- Where settings live
- How stale/blocked is shown without a second row of chips
- Light vs dark surface values

That spec will be applied in SwiftUI (`HubView`, `HeaderBar`, `FilterBar`, `ProjectCard`, `FooterBar`, `NewProjectSheet`). Do not propose a web rewrite.
