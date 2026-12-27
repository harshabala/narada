# Narada UI Screenshots & State Rendering

Narada generates visual state artifacts to verify UI layouts across themes (light, dark) and display densities (@1x, @2x).

## Directory Structure

- `docs/screenshots/`: Individual state cards, connection pills, and flow component previews (180 total images).
- `docs/screenshots/full/`: 19 full-window states covering the Hub tabs (Activity, Attention, Overview, Capacity), connection states (Live, Reconnecting, Down), popover states, Settings tabs, and the first-run checklist (76 full-window PNGs).

## SwiftUI `ImageRenderer` Limitations in macOS AppKit

SwiftUI's `ImageRenderer` rasterizes SwiftUI views offscreen without an active `NSWindow`. In macOS AppKit, several system controls fail to render or render blank:

1. **`NavigationSplitView`**: Backed by `NSSplitViewController`. In headless or offscreen `ImageRenderer` contexts, AppKit cannot instantiate the split controller layout, causing `ImageRenderer` to output a generic yellow "no entry" sign placeholder.
2. **`VisualEffect` (`NSViewRepresentable`)**: `NSVisualEffectView` requires an active window compositor for vibrancy/blur effects. Without an active window, it renders completely transparent or fails.
3. **AppKit Controls (`Picker.pickerStyle(.segmented)`, `Menu`)**: Segmented controls (`NSSegmentedControl`) and menus (`NSPopUpButton` / `NSMenu`) depend on AppKit control cells that can fail to draw offscreen.
4. **`ScrollView` & `LazyVStack`**: `LazyVStack` lazily loads child views only when they enter the viewport of an active scroll container. In offscreen rendering, no viewport exists, so `LazyVStack` renders 0 items.

## How `StateRenderer.swift` Works Around These Limitations

To generate authentic, pixel-faithful screenshots without requiring screen recording permissions or GUI window captures:

1. **Pure SwiftUI Layout (`RenderableHubRootView`)**: Replaces `NavigationSplitView` with an `HStack(spacing: 0)` dividing the 240pt sidebar and the detail pane.
2. **Theme Canvas Backgrounds**: Replaces `VisualEffect` with solid, crisp background colors (`#1E1E1E` in dark mode, `#FDFDFD` in light mode).
3. **Pure SwiftUI Tab & Executor Controls**: Renders tab selection bars and executor selectors using styled SwiftUI capsules and buttons instead of AppKit `NSSegmentedControl` and `NSPopUpButton`.
4. **Eager `VStack` & `ForEach` Containers**: Uses standard `VStack` and `ForEach` for project lists, timeline events, tasks, issues, and approvals so all data rows are rendered offscreen.
5. **Deterministic Mock Stores (`polling: false`)**: Disables background refresh and lease countdown timers on `HubStore` and `HubStreamBridge` during rendering to ensure deterministic pixel output.

6. **`ScrollContainer` (`scrollable: false`)**: The popover, Settings and Activity views draw their content directly instead of in a `ScrollView`, clipped at the viewport.

Known gap: AppKit-backed toggles, menus, text fields and steppers still draw as small yellow "no entry" placeholders in the popover and Settings images.

## Regenerating

Each state must map to a distinct screen. `HubTab` keeps legacy aliases (`.claims`, `.goal`, `.audit`…) that resolve to current tabs, so listing both an alias and its tab produces duplicates. Use a neutral home and export folder so local paths do not end up in the images:

```bash
swift build --package-path menubar
BIN="$(swift build --package-path menubar --show-bin-path)/Narada"
H="$(mktemp -d)"
HOME="$H" CFFIXED_USER_HOME="$H" NARADA_HOME="$H/.narada" NARADA_EXPORT_DIR=/Users/you/NaradaExport "$BIN" --render-states docs/screenshots
bun run check:screenshots
```

## CI Verification Guard

Every screenshot build is guarded by `bun scripts/check-screenshots.ts` (configured as `bun run check:screenshots` in CI):
- Calculates SHA-256 for all PNGs in `docs/screenshots/full/`.
- Asserts that no two distinct state names share the exact same hash (catching unrendered views or placeholder errors).
- Asserts that known failure hashes (such as the ImageRenderer warning sign) never appear.
