# Narada UI inventory

Counted on `design/full`, cut from `main` at `9b41b77`. This is a code count, not a viewed screen. The Capacity tab and later Hub work live on `agent/north-star` and are not in this branch.

## Counts

- Swift UI files under `menubar/Sources/Narada`: 27.
- `Button(` calls in those files: 114.

## Screens named in `design/README.md`

The existing `design/narada.fig` has four pages: Tokens, Motion, States, Screens. Components and Flows are not pages yet.

## Controls found in this pass

- `HubWindow.swift` holds the Hub tab enum.
- `HubSidebarView.swift`: Copy Context, Copy Handoff, Reveal in Finder, Archive.
- `Sheets.swift`: Cancel, Archive, Quit.
- `SystemTabViews.swift`: Save Settings.
- `ProjectCard.swift`: action buttons on a project card.

A full per-button table with every line is the next pass. Do not treat this file as complete coverage.
