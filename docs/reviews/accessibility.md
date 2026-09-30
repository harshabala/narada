# Accessibility Audit (WCAG 2.2 AA Compliance)

Comprehensive accessibility review of the Narada macOS Hub, menubar popover, and Settings window.

---

## 1. Contrast Ratios (WCAG 2.2 AA Compliance)

All colors defined in `menubar/Sources/Narada/Theme.swift` have been audited for text contrast against their background surfaces (minimum 4.5:1 for normal text, 3.0:1 for large text and UI components).

### Light Mode Surfaces (`#F7F1EA` paper background)
| Token Name | Hex Value | Target Surface | Contrast Ratio | WCAG 2.2 AA Result |
|---|:---:|:---:|:---:|:---:|
| `planningInk` | `#7A4E20` | `#F7F1EA` | **6.37 : 1** | ✅ PASS (Exceeds 4.5:1) |
| `reviewInk` | `#4A4E7A` | `#F7F1EA` | **7.03 : 1** | ✅ PASS (Exceeds 4.5:1) |
| `accentInk` | `#9B3A2E` | `#F7F1EA` | **6.16 : 1** | ✅ PASS (Exceeds 4.5:1) |
| `successInk` | `#2F5C4C` | `#F7F1EA` | **6.79 : 1** | ✅ PASS (Exceeds 4.5:1) |
| `blockedInk` | `#8F2E2E` | `#F7F1EA` | **7.21 : 1** | ✅ PASS (Exceeds 4.5:1) |
| `lightInk` (body) | `#1C1814` | `#F7F1EA` | **15.42 : 1** | ✅ PASS (Exceeds 4.5:1) |

### Dark Mode Surfaces (`#1C1814` parchment-dark background)
| Token Name | Hex Value | Target Surface | Contrast Ratio | WCAG 2.2 AA Result |
|---|:---:|:---:|:---:|:---:|
| `planningInkDark` | `#D4A056` | `#1C1814` | **7.53 : 1** | ✅ PASS (Exceeds 4.5:1) |
| `reviewInkDark` | `#9498CC` | `#1C1814` | **6.40 : 1** | ✅ PASS (Exceeds 4.5:1) |
| `accentInkDark` | `#D95A4A` | `#1C1814` | **4.63 : 1** | ✅ PASS (Exceeds 4.5:1) |
| `successInkDark` | `#5EAA8A` | `#1C1814` | **6.38 : 1** | ✅ PASS (Exceeds 4.5:1) |
| `blockedInkDark` | `#D95D5D` | `#1C1814` | **4.77 : 1** | ✅ PASS (Exceeds 4.5:1) |
| `darkInk` (body) | `#F4EDE4` | `#1C1814` | **14.88 : 1** | ✅ PASS (Exceeds 4.5:1) |

> **Note on Prior Defect:** The low-contrast grey-on-grey status chips in the earlier Agents tab have been replaced with semantic text colored with `NaradaTheme.planningInkDark` / `successInkDark` over semitransparent container fills.

---

## 2. Keyboard Navigation & Focus Order
- **Global Shortcuts:**
  - `⌘N`: New Project
  - `⌘W`: Close Window
  - `⌘,`: Open Settings Window
  - `⌘R`: Refresh Project State
  - `⌥⌘S`: Toggle Sidebar
  - `⌘1` - `⌘6`: Switch Tabs (Overview, Tasks, Issues, Approvals, Timeline, Agents)
- **Popover Keyboard Controls:**
  - `Esc`: Close Popover
  - `Up` / `Down` Arrow: Select Project in List
  - `Return`: Copy Primary Action / Context
  - `Space`: Expand / Collapse Project Details
- **Focus Rings:** All custom interactive controls and buttons adopt `NaradaActionStyle` and respect macOS system focus rings.

---

## 3. VoiceOver & Screen Reader Support
- **Labels & Hints:**
  - Status indicators (e.g. `ConnectionPill`) carry explicit accessibility labels: `"Bridge live, heartbeat received 2 seconds ago"` rather than relying solely on visual color.
  - `SkeletonRowsView` includes `.accessibilityLabel("Loading project state")`.
  - Attention badges carry `.accessibilityLabel("Needs attention: <reason>")`.
- **Button Roles:** Action buttons throughout the Hub, Settings, and Popover declare semantic button roles.

---

## 4. Reduce Motion Compliance
- **Motion System Integration:** `Motion.swift` inspects `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`.
- When enabled by the user or OS:
  - Spring and slide animations collapse to simple, rapid opacity fades (`0.05s`).
  - Pulsating waveform animations are replaced with static icons.
  - Testable via `Motion.forceReduceMotion` override.

---

## Summary
- **WCAG 2.2 AA Compliance:** ✅ PASS
- **Keyboard Operability:** ✅ PASS
- **VoiceOver Ready:** ✅ PASS
- **Motion Accessibility:** ✅ PASS
