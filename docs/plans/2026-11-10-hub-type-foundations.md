# Hub Type-Foundations Follow-Through Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Close the type-foundations findings on Hub: tracking relative to type size, Activity copy on the NaradaType ramp, Hub actions rectilinear.

**Architecture:** Keep `NaradaType` as role tokens over a 11/12/13/15 point ramp. Tracking is a fraction of the title size, not a bare point value. Hub vs popover shape is an environment flag on shared components, so the 420pt popover keeps Capsule pills.

**Tech Stack:** Swift 5, SwiftUI/AppKit, Swift Testing, `scripts/ci-local.sh menubar` (SDK MacOSX26.5.sdk).

**Spec:** `menubar/DESIGN.md` §2–3; type-foundations audit 2026-11-10 (point size = em square; tracking must not be an absolute unit; Hub chrome is not Capsule).

## Global Constraints

- Live tree `~/.config/narada`. Do not create a git worktree. Daemon is bound to this checkout.
- Swift 5 language mode. AppKit `@main`. No SwiftUI `@State` macros.
- x.ai dark tokens. SF Pro only. `NaradaType` ramp 11 / 12 / 13 / 15. Actionable copy ≥12. Mono 11 only for paths, ports, timestamps, diffs.
- Pills (`Capsule`, `radiusPill`) stay on the 420pt popover. Hub chrome uses `radiusChrome` 6pt.
- Do not implement Dynamic Type. Do not rewrite `brand.md`. Do not add a System tab. Do not replace `AppIcon.png` / `AppIcon.icns` (veena parchment squircle).
- Commit only the files listed in the current task. Conventional commit `type(scope): Subject`. Never `git add -A`. Never commit on `main`.
- Tests: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk bash ~/.config/narada/scripts/ci-local.sh menubar`

## Review Focus

- Tracking stays a fraction of title size if someone later changes 15pt.
- Activity feed never reintroduces 8/9/10pt for meaning-bearing copy.
- Popover `HubView` still uses Capsule after Hub chrome goes rectilinear.
- Shared `ActionButton` in Hub is 6pt rounded-rect; in popover it stays a pill.
- Veena icon files are untouched.

---

### Task 1: Relative title tracking

**Files:**
- Modify: `menubar/Sources/Narada/Theme.swift` (`NaradaType`)
- Modify: `menubar/DESIGN.md` (one tracking sentence)
- Test: `menubar/Tests/NaradaTests/NaradaLogicTests.swift`

**Interfaces:**
- Consumes: existing `NaradaType.windowTitle` / `windowTitleTracking`
- Produces: `NaradaType.windowTitleSize: CGFloat = 15`, `NaradaType.trackingEm: CGFloat = -1.0 / 75.0` (equals −0.2pt at 15pt), `NaradaType.windowTitleTracking` computed as `windowTitleSize * trackingEm`

- [ ] **Step 1: Write the failing test** `testWindowTitleTrackingIsRelativeToSize` in `NaradaLogicTests.swift`:

```swift
@Test func testWindowTitleTrackingIsRelativeToSize() {
    #expect(NaradaType.windowTitleSize == 15)
    #expect(abs(NaradaType.trackingEm - (-1.0 / 75.0)) < 0.0001)
    #expect(abs(NaradaType.windowTitleTracking - NaradaType.windowTitleSize * NaradaType.trackingEm) < 0.0001)
}
```

- [ ] **Step 2: Run it and confirm it fails** (constants missing or tracking still a bare −0.2).

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk bash ~/.config/narada/scripts/ci-local.sh menubar`

- [ ] **Step 3: Implement the constants on `NaradaType`.** Keep `windowTitle` as `Font.system(size: windowTitleSize, weight: .semibold)`. `HubDetailView` already uses `NaradaType.windowTitleTracking`.

- [ ] **Step 4: Re-run menubar tests. Expect pass.**

- [ ] **Step 5: Commit only the three files.** Message: `fix(menubar): Derive title tracking from em, not points`

---

### Task 2: Activity tab onto NaradaType

**Files:**
- Modify: `menubar/Sources/Narada/ActivityTabViews.swift`
- Test: `menubar/Tests/NaradaTests/NaradaLogicTests.swift`

**Interfaces:**
- Consumes: `NaradaType.body`, `chrome`, `meta`, `section`, `mono`, `iconChrome`
- Produces: no new API. Mapping: 8/9/10 → `meta` or `mono`; 11 regular → `meta`; 11 semibold → `section`; 12 → `chrome`; 13 → `body`; 14 → `body` (do not add a 14pt token). Counts keep `.monospacedDigit()`.

- [ ] **Step 1: Write failing test** `testActivityTabViewsHasNoOffScalePointSizes` that reads `menubar/Sources/Narada/ActivityTabViews.swift` via `#filePath` (three `deletingLastPathComponent` from `Tests/NaradaTests` to `menubar`) and asserts the file contains no `.system(size: 8`, `.system(size: 9`, `.system(size: 10`, or `.system(size: 14`.

- [ ] **Step 2: Run menubar tests. Expect that test FAIL.**

- [ ] **Step 3: Replace every `.font(.system(size: …))` in `ActivityTabViews.swift` with a `NaradaType` role per the mapping.** Diff preview / code lines use `NaradaType.mono`. Do not change layout, copy, or motion.

- [ ] **Step 4: Re-run menubar tests. Expect pass.**

- [ ] **Step 5: Commit only those two files.** Message: `fix(menubar): Put Activity tab type on the NaradaType ramp`

---

### Task 3: Hub-only rectilinear action chrome

**Files:**
- Modify: `menubar/Sources/Narada/Theme.swift` (add `NaradaChrome.shapeRadius(hubChrome:)`)
- Modify: `menubar/Sources/Narada/Components.swift` (`NaradaActionStyle`, `StatusBadge`, `MetricChip`, `AttentionBadge`, `FilterPill` read `@Environment(\.naradaHubChrome)` and use `RoundedRectangle` when true)
- Modify: `menubar/Sources/Narada/HubWindow.swift` (`HubRootView` sets `.environment(\.naradaHubChrome, true)`)
- Test: `menubar/Tests/NaradaTests/NaradaLogicTests.swift`

**Interfaces:**
- Consumes: `NaradaTheme.radiusChrome` (6), `NaradaTheme.radiusPill` (9999)
- Produces:

```swift
enum NaradaChrome {
    static func shapeRadius(hubChrome: Bool) -> CGFloat {
        hubChrome ? NaradaTheme.radiusChrome : NaradaTheme.radiusPill
    }
}

private struct NaradaHubChromeKey: EnvironmentKey {
    static let defaultValue = false
}
extension EnvironmentValues {
    var naradaHubChrome: Bool {
        get { self[NaradaHubChromeKey.self] }
        set { self[NaradaHubChromeKey.self] = newValue }
    }
}
```

Popover `HubView` must not set the environment (default false). Do not change `HubView.swift`.

- [ ] **Step 1: Write failing tests** `testChromeRadiusPopoverIsPill` (`shapeRadius(hubChrome: false) == NaradaTheme.radiusPill`) and `testChromeRadiusHubIsSix` (`shapeRadius(hubChrome: true) == 6`).

- [ ] **Step 2: Run menubar tests. Expect FAIL** (type missing).

- [ ] **Step 3: Add `NaradaChrome` + environment key. Wire listed components. Set the environment on `HubRootView` only.**

- [ ] **Step 4: Re-run menubar tests. Expect pass.** Confirm `HubView.swift` still contains `Capsule(`.

- [ ] **Step 5: Commit only the listed files.** Message: `fix(menubar): Use rectilinear Hub chrome, keep popover pills`
