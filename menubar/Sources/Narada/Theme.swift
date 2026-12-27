import AppKit
import SwiftUI

// Narada design tokens — synthesized from Google Stitch (Obsidian & Ice Blue + Crisp Cobalt Light).
// Adaptive Light & Dark semantic palette with strict >= 4.5:1 WCAG AA contrast in both modes.
// Verified by scripts/check_design.py.

enum NaradaTheme {
    // MARK: - Canonical Hex Constants (Dark & Light, audited by scripts/check_design.py)
    enum DarkHex {
        static let rail: UInt32 = 0x0B0C0E
        static let canvas: UInt32 = 0x101114
        static let card: UInt32 = 0x15171C
        static let elevated: UInt32 = 0x1B1E25
        static let hover: UInt32 = 0x22262F
        static let ink: UInt32 = 0xF4F4F5
        static let body: UInt32 = 0xA1A7B3
        static let muted: UInt32 = 0x8C94A3
        static let accent: UInt32 = 0x60A5FA
        static let accentHover: UInt32 = 0x7DB6FC
        static let onAccent: UInt32 = 0x0B0C0E
        static let success: UInt32 = 0x34D399
        static let warning: UInt32 = 0xFBBF24
        static let danger: UInt32 = 0xF87171
    }

    enum LightHex {
        static let rail: UInt32 = 0xF3F4F6
        static let canvas: UInt32 = 0xFFFFFF
        static let card: UInt32 = 0xFAFAFB
        static let elevated: UInt32 = 0xF1F3F5
        static let hover: UInt32 = 0xE5E7EB
        static let ink: UInt32 = 0x111827
        static let body: UInt32 = 0x3F4856
        static let muted: UInt32 = 0x525B69
        static let accent: UInt32 = 0x1D4ED8
        static let accentHover: UInt32 = 0x1E40AF
        static let onAccent: UInt32 = 0xFFFFFF
        static let success: UInt32 = 0x046C4E
        static let warning: UInt32 = 0x9A4A04
        static let danger: UInt32 = 0xB91C1C
    }

    // MARK: - Dynamic NSColor Helpers (react immediately to Dark / Light / System)
    private static func dynamicColor(dark: UInt32, light: UInt32, darkAlpha: CGFloat = 1, lightAlpha: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            if match == .aqua {
                return NSColor(hex: light, alpha: lightAlpha)
            }
            return NSColor(hex: dark, alpha: darkAlpha)
        }
    }

    private static func dynamicAlpha(darkWhite: CGFloat, lightBlack: CGFloat) -> NSColor {
        NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            if match == .aqua {
                return NSColor.black.withAlphaComponent(lightBlack)
            }
            return NSColor.white.withAlphaComponent(darkWhite)
        }
    }

    // MARK: - Core Adaptive Surface Tokens
    /// Recessed sidebar & rail (#0B0C0E dark / #F3F4F6 light)
    static let nsChrome = dynamicColor(dark: DarkHex.rail, light: LightHex.rail)
    /// Primary workspace canvas (#101114 dark / #FFFFFF light)
    static let nsCanvas = dynamicColor(dark: DarkHex.canvas, light: LightHex.canvas)
    /// Elevated card surface (#15171C dark / #FAFAFB light)
    static let nsCanvasCard = dynamicColor(dark: DarkHex.card, light: LightHex.card)
    /// Secondary control / input / recessed bar (#1B1E25 dark / #F1F3F5 light)
    static let nsCanvasSoft = dynamicColor(dark: DarkHex.elevated, light: LightHex.elevated)
    /// Hovered row or raised interactive control (#22262F dark / #E5E7EB light)
    static let nsCanvasHover = dynamicColor(dark: DarkHex.hover, light: LightHex.hover)

    static let nsHairline = dynamicAlpha(darkWhite: 0.06, lightBlack: 0.09)
    static let nsHairlineSubtle = dynamicAlpha(darkWhite: 0.04, lightBlack: 0.06)
    static let nsHairlineStrong = dynamicAlpha(darkWhite: 0.12, lightBlack: 0.16)
    static let nsLip = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .aqua
            ? NSColor.white.withAlphaComponent(0.90)
            : NSColor.white.withAlphaComponent(0.08)
    }

    static let chrome = Color(nsColor: nsChrome)
    static let canvas = Color(nsColor: nsCanvas)
    static let canvasCard = Color(nsColor: nsCanvasCard)
    static let canvasSoft = Color(nsColor: nsCanvasSoft)
    static let canvasHover = Color(nsColor: nsCanvasHover)

    /// Crisp 1px structural hairline border
    static let hairline = Color(nsColor: nsHairline)
    /// Ultra-subtle layered divider
    static let hairlineSubtle = Color(nsColor: nsHairlineSubtle)
    /// Focused / raised structural hairline
    static let hairlineStrong = Color(nsColor: nsHairlineStrong)
    /// Subtle specular top edge catching overhead light
    static let lip = Color(nsColor: nsLip)
    /// Soft hover wash across list rows
    static let hoverWash = Color(nsColor: dynamicAlpha(darkWhite: 0.045, lightBlack: 0.04))
    /// Subtle selection wash (Ice Blue / Cobalt tint)
    static let selectionWash = Color(nsColor: dynamicColor(dark: DarkHex.accent, light: LightHex.accent, darkAlpha: 0.12, lightAlpha: 0.09))
    /// Modal / Command Palette scrim
    static let scrim = Color(nsColor: dynamicAlpha(darkWhite: 0.0, lightBlack: 0.0).blended(withFraction: 0.50, of: .black) ?? .black.withAlphaComponent(0.45))

    // MARK: - Inclusive Design & Accessibility Tokens
    static var isHighContrast: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }
    static var isDifferentiateWithoutColor: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor
    }
    static var adaptiveHairline: Color {
        isHighContrast ? Color(nsColor: dynamicColor(dark: 0x525866, light: 0x64748B)) : hairline
    }
    static var adaptiveHairlineSubtle: Color {
        isHighContrast ? hairlineStrong : hairlineSubtle
    }
    static var adaptiveHairlineStrong: Color {
        isHighContrast ? Color(nsColor: dynamicColor(dark: 0x71717A, light: 0x475569)) : hairlineStrong
    }
    static let minPointerTarget: CGFloat = 24
    static let recommendedPointerTarget: CGFloat = 28

    // MARK: - Text Roles (all >= 4.5:1 on every dark AND light surface)
    static let nsInk = dynamicColor(dark: DarkHex.ink, light: LightHex.ink)
    static let nsBody = dynamicColor(dark: DarkHex.body, light: LightHex.body)
    static let nsMuted = dynamicColor(dark: DarkHex.muted, light: LightHex.muted)

    static let ink = Color(nsColor: nsInk)
    static let body = Color(nsColor: nsBody)
    static let muted = Color(nsColor: nsMuted)
    static let faint = Color(nsColor: nsMuted)

    // MARK: - Brand & Semantic Accents (Obsidian & Ice Blue / Crisp Cobalt)
    static let nsAccent = dynamicColor(dark: DarkHex.accent, light: LightHex.accent)
    static let nsAccentHover = dynamicColor(dark: DarkHex.accentHover, light: LightHex.accentHover)
    static let nsOnAccent = dynamicColor(dark: DarkHex.onAccent, light: LightHex.onAccent)
    static let nsSuccess = dynamicColor(dark: DarkHex.success, light: LightHex.success)
    static let nsWarning = dynamicColor(dark: DarkHex.warning, light: LightHex.warning)
    static let nsDanger = dynamicColor(dark: DarkHex.danger, light: LightHex.danger)

    /// Primary Ice Blue (#60A5FA dark) / Cobalt (#1D4ED8 light)
    static let accent = Color(nsColor: nsAccent)
    static let accentHover = Color(nsColor: nsAccentHover)
    static let accentPressed = Color(nsColor: nsAccentHover)
    static let onAccent = Color(nsColor: nsOnAccent)
    static let accentSubtle = Color(nsColor: dynamicColor(dark: DarkHex.accent, light: LightHex.accent, darkAlpha: 0.11, lightAlpha: 0.08))
    static let accentBorder = Color(nsColor: dynamicColor(dark: DarkHex.accent, light: LightHex.accent, darkAlpha: 0.28, lightAlpha: 0.24))

    /// Live / Passing green (#34D399 dark / #046C4E light)
    static let success = Color(nsColor: nsSuccess)
    /// Warning / Attention amber (#FBBF24 dark / #9A4A04 light)
    static let warning = Color(nsColor: nsWarning)
    /// Danger / Blocked red (#F87171 dark / #B91C1C light)
    static let danger = Color(nsColor: nsDanger)
    static let dangerStrong = Color(nsColor: dynamicColor(dark: 0xEF4444, light: 0xB91C1C))

    // MARK: - Compatibility Aliases (existing SwiftUI views keep compiling cleanly)
    static let accentSunset = warning
    static let accentDusk = accent
    static let nsAccentSunset = nsWarning
    static let nsAccentDusk = nsAccent
    static let twilight = accent

    static let blocked = danger
    static let review = accent
    static let planning = warning
    static let info = accent

    static let planningInk = warning
    static let reviewInk = accent
    static let accentInk = accent
    static let successInk = success
    static let blockedInk = danger

    static let planningInkDark = warning
    static let reviewInkDark = accent
    static let accentInkDark = accent
    static let successInkDark = success
    static let blockedInkDark = danger

    static let parchmentDark = canvas
    static let paper = canvasCard
    static let darkInk = ink
    static let lightInk = ink
    static let obsidian = accent
    static let nsPaper = nsCanvasCard
    static let nsParchmentDark = nsCanvas

    // MARK: - Dimensions
    static let popoverWidth: CGFloat = 420
    static let popoverHeight: CGFloat = 600
    static let buttonHeight: CGFloat = 28
    static let iconSlot: CGFloat = 14
    static let markCorner: CGFloat = 8

    // MARK: - Semantic Status Tokens
    static let statusActive = accent
    static let statusSuccess = success
    static let statusBlocked = blocked
    static let statusReview = review
    static let statusPlanning = planning
    static let statusIdle = muted

    // MARK: - Spacing Tokens (4px scale)
    static let spaceXs: CGFloat = 4
    static let spaceSm: CGFloat = 8
    static let spaceMd: CGFloat = 12
    static let spaceLg: CGFloat = 16
    static let spaceXl: CGFloat = 24

    // MARK: - Radii Tokens (continuous squircles, concentric nesting)
    static let radiusSm: CGFloat = 4
    static let radiusChrome: CGFloat = 6
    static let radiusMd: CGFloat = 8
    static let radiusCard: CGFloat = 12
    static let radiusPanel: CGFloat = 16
    static let radiusSheet: CGFloat = 20
    static let radiusPill: CGFloat = 9999

    static func concentric(outer: CGFloat, padding: CGFloat) -> CGFloat {
        max(radiusSm, outer - padding)
    }

    static func statusInk(for status: ProjectStatus, colorScheme: ColorScheme? = nil) -> Color {
        switch status {
        case .blocked: return danger
        case .needsReview: return warning
        case .inProgress: return accent
        case .completed: return success
        case .planning: return warning
        case .unknown: return muted
        }
    }
}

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

/// Type roles — Benji Taylor-inspired weight discipline (regular & medium; semibold only for primary titles).
/// Minimum 11pt everywhere. All numeric counters use monospaced tabular digits.
enum NaradaType {
    static let sidebarHeading = Font.system(size: 12, weight: .medium)
    static let listTitle = Font.system(size: 13, weight: .regular)
    static let listTitleActive = Font.system(size: 13, weight: .medium)
    static let listMeta = Font.system(size: 11, weight: .regular)

    /// Pinned test contract: 15pt, tracking -1/75 em (-0.2pt at 15pt)
    static let windowTitleSize: CGFloat = 15
    static let windowTitle = Font.system(size: windowTitleSize, weight: .semibold)
    static let trackingEm: CGFloat = -1.0 / 75.0
    static let windowTitleTracking: CGFloat = windowTitleSize * trackingEm

    /// Hero readout numeral (Overview / Capacity) — clean wide tabular figures
    static func readout(_ size: CGFloat) -> Font {
        .system(size: size, weight: .medium).monospacedDigit()
    }
    static let section = Font.system(size: 12, weight: .semibold)
    static let sectionLarge = Font.system(size: 13, weight: .medium)
    static let tab = Font.system(size: 12, weight: .medium)
    static let chrome = Font.system(size: 12, weight: .medium)
    static let iconChrome = Font.system(size: 12, weight: .medium)

    static let body = Font.system(size: 13, weight: .regular)
    static let bodyEmphasis = Font.system(size: 13, weight: .medium)
    static let meta = Font.system(size: 11, weight: .regular)
    static let legend = Font.system(size: 11, weight: .medium)

    static let mono = Font.system(size: 11, weight: .regular, design: .monospaced)
    static let monoSmall = Font.system(size: 11, weight: .medium, design: .monospaced)
}

enum NaradaAppearance: String, CaseIterable, Identifiable {
    case dark, light, system, parchment
    var id: String { rawValue }
    var label: String {
        switch self {
        case .dark: return "Dark"
        case .light: return "Light"
        case .system: return "System"
        case .parchment: return "Light"
        }
    }
    static var pickerCases: [NaradaAppearance] { [.dark, .light, .system] }
    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light, .parchment: return .light
        case .system: return nil
        }
    }
    var nsAppearance: NSAppearance? {
        switch self {
        case .dark: return NSAppearance(named: .darkAqua)
        case .light, .parchment: return NSAppearance(named: .aqua)
        case .system: return nil
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}

extension NSPasteboard {
    static func copyText(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
