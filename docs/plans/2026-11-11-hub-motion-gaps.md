# Hub Motion Gaps Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Close the four motion gaps from the 2026-11-11 find-animation-opportunities report. Tokens already exist; transitions and a few call sites do not use them.

**Architecture:** `Motion` is the only motion vocabulary. Panel layers scale+fade. Copy feedback and settings panes use `.state`. Status banners enter/exit the top edge. Reduce-motion stays 50ms linear / `.opacity`. Do not invent durations, springs, or bounce.

**Tech Stack:** Swift 5, SwiftUI/AppKit, Swift Testing, `scripts/ci-local.sh menubar` (SDK MacOSX26.5.sdk).

**Spec:** find-animation-opportunities report 2026-11-11 Part 1 rows 1–4; `menubar/Sources/Narada/Motion.swift`; Emil Kowalski restraint (UI under 250ms except ambient).

## Global Constraints

- Live tree `~/.config/narada`. Do not create a git worktree. Daemon is bound to this checkout.
- Swift 5 language mode. AppKit `@main`. No SwiftUI `@State` macros.
- Motion tokens only: `.micro` 100ms ease-out, `.state` 180ms ease-in-out, `.panel` spring response 0.24 dampingFraction 1.0, `Motion.press` 120ms ease-out, reduce 50ms linear. Animate `transform` and `opacity` only. No bounce. No full-width 420pt slide.
- `Motion.transition(.panel)` when motion is on: `.opacity.combined(with: .scale(0.97))`. Reduce: `.opacity`.
- Do not animate NSPopover show/close, Hub/Settings `NSWindow` `showWindow`, or Hub `.sheet(item:)` (AppKit owns those).
- Do not add BreathingStatusDot pulse, filter/tab travel, wizard bounce, empty-state stagger, or Archive hold-to-confirm.
- Do not implement Pathfinder U2–U8. Do not pop `style/hub-anti-slop` stash. Do not rewrite DESIGN.md beyond one motion sentence if a task lists it.
- Commit only the files listed in the current task. Conventional commit `type(scope): Subject [skip ci]`. Never `git add -A`. Never commit on `main`. Never push.
- Tests: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk bash ~/.config/narada/scripts/ci-local.sh menubar`
- TDD: failing test first, watch RED, then implement, then GREEN. Source-read tests via `#filePath` are allowed when SwiftUI modifiers cannot be asserted in XCTest.

## Review Focus

- Panel transition is scale 0.97 + opacity, not a slide, not `scale(0)`.
- Copy → Copied uses `.state` (180ms), not `.panel` or ambient.
- Banners exit the same top edge they enter.
- Settings panes fade only; no horizontal slide.
- Reduce-motion still maps every token to 50ms linear and `.opacity` transitions.

---

### Task 1: Panel transition scale + opacity

**Files:**
- Modify: `menubar/Sources/Narada/Motion.swift`
- Test: `menubar/Tests/NaradaTests/NaradaLogicTests.swift`

**Interfaces:**
- Consumes: existing `Motion.transition(_:)`, `Motion.reduce`
- Produces: `Motion.panelEntranceScale: CGFloat = 0.97`. When `!reduce` and token is `.panel`, `transition` is `.opacity.combined(with: .scale(panelEntranceScale))`. All other tokens stay `.opacity`. Reduce stays `.opacity` for every token including `.panel`.
- HubView already applies `.transition(Motion.transition(.panel))` on Settings / Archive / New project / project cards and `.animation(Motion.animation(.panel), value: store.activeSheet)`. Do not edit HubView in this task.

- [ ] **Step 1: Write the failing tests** in `NaradaLogicTests.swift`:

```swift
@Test func testPanelEntranceScaleIsPointNineSeven() {
    #expect(abs(Motion.panelEntranceScale - 0.97) < 0.0001)
}

@Test func testPanelTransitionSourceUsesScaleWhenMotionOn() throws {
    let src = try motionSwiftSource()
    #expect(src.contains(".opacity.combined(with: .scale("))
    #expect(src.contains("panelEntranceScale"))
}

private func motionSwiftSource() throws -> String {
    let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    let menubar = testsDir.deletingLastPathComponent().deletingLastPathComponent()
    let url = menubar.appendingPathComponent("Sources/Narada/Motion.swift")
    return try String(contentsOf: url, encoding: .utf8)
}
```

If the test file already has a source-read helper, reuse it instead of duplicating.

- [ ] **Step 2: Run menubar tests. Expect those two tests FAIL** (`panelEntranceScale` missing; transition switch still returns `.opacity` for `.panel`).

Run: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk bash ~/.config/narada/scripts/ci-local.sh menubar`

- [ ] **Step 3: Implement.** Add `static let panelEntranceScale: CGFloat = 0.97` on `Motion`. Change `transition(_:)` so the `.panel` case (when `!reduce`) returns `.opacity.combined(with: .scale(panelEntranceScale))`. Leave `.micro`, `.state`, `.ambient` as `.opacity`. Keep the reduce early-return `.opacity`. Do not change `animation(_:)`, `press`, or `EventAnimationBatcher`.

- [ ] **Step 4: Re-run menubar tests. Expect pass.**

- [ ] **Step 5: Commit only the two files.** Message: `fix(menubar): Scale panel layers in at 0.97 [skip ci]`

---

### Task 2: Copy → Copied state animation

**Files:**
- Modify: `menubar/Sources/Narada/ProjectStore.swift`
- Modify: `menubar/Sources/Narada/ProjectCard.swift`
- Test: `menubar/Tests/NaradaTests/NaradaLogicTests.swift`

**Interfaces:**
- Consumes: `copiedFeedbackId`, `triggerFeedback(id:)`, `Motion.animation(.state)`
- Produces: `triggerFeedback` wraps the `copiedFeedbackId = id` assignment (and the delayed clear) in `withAnimation(Motion.animation(.state))`. `ActionButtonGroup` adds `.animation(Motion.animation(.state), value: store.copiedFeedbackId)` and the Copy/Copied `Text` titles use `.contentTransition(.opacity)`. Keep the 1.2s clear and haptic. Do not use `.panel` or bounce.

- [ ] **Step 1: Write the failing tests** that read source:

```swift
@Test func testTriggerFeedbackAnimatesCopiedFeedbackId() throws {
    let src = try projectStoreSwiftSource()
    #expect(src.contains("withAnimation(Motion.animation(.state))"))
    #expect(src.contains("copiedFeedbackId = id"))
}

@Test func testActionButtonGroupAnimatesCopiedFeedbackId() throws {
    let src = try projectCardSwiftSource()
    #expect(src.contains("value: store.copiedFeedbackId") || src.contains("value: copiedFeedbackId"))
    #expect(src.contains(".contentTransition(.opacity)"))
}
```

Resolve source URLs the same way as Task 1 (`Sources/Narada/ProjectStore.swift`, `ProjectCard.swift`).

- [ ] **Step 2: Run menubar tests. Expect those tests FAIL.**

- [ ] **Step 3: Implement.** In `triggerFeedback`, wrap both the set and the delayed clear (the clear already hops to main; wrap the assignment inside that hop with `withAnimation(Motion.animation(.state))`). In `ActionButtonGroup`, add the `.animation` modifier watching `copiedFeedbackId` (keep the existing `primaryAction` animation). Apply `.contentTransition(.opacity)` to the Copy/Copied title `Text`s (context buttons at the two `copiedContext` labels). Do not change Menu item titles in `moreActionsMenu` (NSMenu is not SwiftUI-animated).

- [ ] **Step 4: Re-run menubar tests. Expect pass.**

- [ ] **Step 5: Commit only the three files.** Message: `fix(menubar): Animate Copy to Copied with state token [skip ci]`

---

### Task 3: Status banners enter and exit the top edge

**Files:**
- Modify: `menubar/Sources/Narada/HubView.swift`
- Modify: `menubar/Sources/Narada/HubDetailView.swift`
- Test: `menubar/Tests/NaradaTests/NaradaLogicTests.swift`

**Interfaces:**
- Consumes: `store.lastError`, `hubStore.issues` projection chip, `Motion.animation(.state)`, `Motion.transition(.state)`
- Produces: popover Notice (`HubView` `if let error = store.lastError`) and Hub projection-issue chip (`HubDetailView` `if let projectionIssue = ...`) both use `.transition(.opacity.combined(with: .move(edge: .top)))` and `.animation(Motion.animation(.state), value: <presence>)`. Exit the same top edge. Reduce-motion: `Motion.animation(.state)` already becomes 50ms linear; do not add a second reduce branch in the views. Do not restyle the banners.

- [ ] **Step 1: Write the failing tests** reading both view files:

```swift
@Test func testHubViewErrorBannerUsesTopEdgeTransition() throws {
    let src = try hubViewSwiftSource()
    #expect(src.contains(".move(edge: .top)"))
    #expect(src.contains("Motion.animation(.state)"))
}

@Test func testHubDetailProjectionBannerUsesTopEdgeTransition() throws {
    let src = try hubDetailSwiftSource()
    #expect(src.contains(".move(edge: .top)"))
    #expect(src.contains("Motion.animation(.state)"))
}
```

- [ ] **Step 2: Run menubar tests. Expect FAIL.**

- [ ] **Step 3: Implement the two modifiers on the existing banner containers.** Animation value for HubView: `store.lastError`. Animation value for HubDetail: a boolean or the issue id presence (`projectionIssue != nil` equivalent). Do not wrap `dismiss` in extra animation beyond the implicit modifier.

- [ ] **Step 4: Re-run menubar tests. Expect pass.**

- [ ] **Step 5: Commit only the three files.** Message: `fix(menubar): Slide status banners from the top edge [skip ci]`

---

### Task 4: Settings tab panes fade

**Files:**
- Modify: `menubar/Sources/Narada/SettingsWindow.swift`
- Test: `menubar/Tests/NaradaTests/NaradaLogicTests.swift`

**Interfaces:**
- Consumes: `tabState.current`, existing tab-bar `withAnimation(Motion.animation(.state))`
- Produces: the pane `switch tabState.current` content is identified with `.id(tabState.current)`, uses `.transition(Motion.transition(.state))` (opacity), and `.animation(Motion.animation(.state), value: tabState.current)`. No `.move`, no `.slide`, no `.panel`. Tab chrome stays as-is.

- [ ] **Step 1: Write the failing test:**

```swift
@Test func testSettingsPaneUsesStateOpacityTransition() throws {
    let src = try settingsWindowSwiftSource()
    #expect(src.contains(".id(tabState.current)"))
    #expect(src.contains("Motion.transition(.state)"))
    #expect(src.contains("Motion.animation(.state)"))
    #expect(!src.contains("Motion.transition(.panel)"))
}
```

HubView/SettingsLayer appearance pickers already contain `Motion.animation(.state)` — this test is on `SettingsWindow.swift` only.

- [ ] **Step 2: Run menubar tests. Expect FAIL.**

- [ ] **Step 3: Attach `.id`, `.transition(Motion.transition(.state))`, and `.animation(Motion.animation(.state), value: tabState.current)` to the pane stack (the `VStack` inside `ScrollView` that switches sections). Do not convert underline/pill chrome. Do not add horizontal move.

- [ ] **Step 4: Re-run menubar tests. Expect pass.**

- [ ] **Step 5: Commit only the two files.** Message: `fix(menubar): Fade Settings panes on tab change [skip ci]`
