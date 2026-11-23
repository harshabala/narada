import AppKit
import SwiftUI

// Narada design tokens. Pinned palette is menubar/DESIGN.md (x.ai dark canvas).
// Strict dark canvas hierarchy, crisp hairline borders, and restrained accents
// (accentSunset reserved strictly for urgent/active attention).

enum NaradaTheme {
    // MARK: - Core Palette Tokens
    /// Deepest window / canvas background (#0A0A0A)
    static let canvas = Color(hex: 0x0A0A0A)
    /// Secondary recessed surface / sidebar / search field (#1A1C20)
    static let canvasSoft = Color(hex: 0x1A1C20)
    /// Elevated card surface (#16171A)
    static let canvasCard = Color(hex: 0x16171A)
    /// Crisp, subtle 1px structural hairline border (#212327)
    static let hairline = Color(hex: 0x212327)
    /// Ultra-subtle hairline for layered borders (white 6% opacity)
    static let hairlineSubtle = Color.white.opacity(0.06)

    // MARK: - Inclusive Design & Accessibility Tokens
    /// High contrast mode detection from macOS System Settings
    static var isHighContrast: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }
    /// Differentiate without color preference from macOS System Settings
    static var isDifferentiateWithoutColor: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor
    }
    /// Adaptive hairline that boosts boundary contrast in High Contrast mode
    static var adaptiveHairline: Color {
        isHighContrast ? Color(hex: 0x4B5563) : hairline
    }
    /// Adaptive subtle hairline
    static var adaptiveHairlineSubtle: Color {
        isHighContrast ? Color.white.opacity(0.20) : hairlineSubtle
    }
    /// Minimum pointer target size (WCAG 2.2 AA SC 2.5.8)
    static let minPointerTarget: CGFloat = 24
    /// Recommended pointer target size on macOS
    static let recommendedPointerTarget: CGFloat = 28
    /// Primary high-contrast text (#FFFFFF)
    static let ink = Color(hex: 0xFFFFFF)
    /// Secondary text (#DADBDF)
    static let body = Color(hex: 0xDADBDF)
    /// Tertiary metadata & placeholder text (#8E9298)
    static let muted = Color(hex: 0x8E9298)
    /// Sunset accent (#FF7A17), used for attention, stale, and warning
    static let accentSunset = Color(hex: 0xFF7A17)
    /// Dusk accent (#7C3AED). Body-size dusk text uses twilight, not this.
    static let accentDusk = Color(hex: 0x7C3AED)
    /// Success indicator (#3FB950)
    static let success = Color(hex: 0x3FB950)
    /// Danger indicator (#EF4444)
    static let danger = Color(hex: 0xEF4444)
    /// Pinned twilight for dusk-colored text (#C4B5FD). Not a measured contrast.
    static let twilight = Color(hex: 0xC4B5FD)

    // MARK: - Aliases and Compatibility Tokens
    static let accent = accentSunset
    static let accentPressed = Color(hex: 0xE05E00)
    static let blocked = danger
    static let review = accentDusk
    static let planning = accentSunset
    static let warning = accentSunset
    static let info = accentDusk

    static let planningInk = accentSunset
    static let reviewInk = accentDusk
    static let accentInk = accentSunset
    static let successInk = success
    static let blockedInk = danger

    static let planningInkDark = accentSunset
    static let reviewInkDark = twilight
    static let accentInkDark = accentSunset
    static let successInkDark = success
    static let blockedInkDark = danger

    static let parchmentDark = canvas
    static let paper = canvasCard
    static let darkInk = ink
    static let lightInk = ink
    static let obsidian = accentDusk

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

    // MARK: - Spacing Tokens
    static let spaceXs: CGFloat = 4
    static let spaceSm: CGFloat = 8
    static let spaceMd: CGFloat = 12
    static let spaceLg: CGFloat = 16
    static let spaceXl: CGFloat = 24

    // MARK: - Radii Tokens
    static let radiusSm: CGFloat = 4
    static let radiusChrome: CGFloat = 6
    static let radiusMd: CGFloat = 8
    static let radiusCard: CGFloat = 10
    static let radiusPill: CGFloat = 9999

    // MARK: - NSColor Bridges
    static let nsCanvas = NSColor(srgbRed: 0x0A / 255.0, green: 0x0A / 255.0, blue: 0x0A / 255.0, alpha: 1.0)
    static let nsCanvasSoft = NSColor(srgbRed: 0x1A / 255.0, green: 0x1C / 255.0, blue: 0x20 / 255.0, alpha: 1.0)
    static let nsCanvasCard = NSColor(srgbRed: 0x16 / 255.0, green: 0x17 / 255.0, blue: 0x1A / 255.0, alpha: 1.0)
    static let nsHairline = NSColor(srgbRed: 0x21 / 255.0, green: 0x23 / 255.0, blue: 0x27 / 255.0, alpha: 1.0)
    static let nsHairlineSubtle = NSColor.white.withAlphaComponent(0.06)
    static let nsInk = NSColor.white
    static let nsBody = NSColor(srgbRed: 0xDA / 255.0, green: 0xDB / 255.0, blue: 0xDF / 255.0, alpha: 1.0)
    static let nsMuted = NSColor(srgbRed: 0x8E / 255.0, green: 0x92 / 255.0, blue: 0x98 / 255.0, alpha: 1.0)
    static let nsAccent = NSColor(srgbRed: 0xFF / 255.0, green: 0x7A / 255.0, blue: 0x17 / 255.0, alpha: 1.0)
    static let nsAccentSunset = nsAccent
    static let nsAccentDusk = NSColor(srgbRed: 0x7C / 255.0, green: 0x3A / 255.0, blue: 0xED / 255.0, alpha: 1.0)
    static let nsSuccess = NSColor(srgbRed: 0x3F / 255.0, green: 0xB9 / 255.0, blue: 0x50 / 255.0, alpha: 1.0)
    static let nsDanger = NSColor(srgbRed: 0xEF / 255.0, green: 0x44 / 255.0, blue: 0x44 / 255.0, alpha: 1.0)
    static let nsPaper = nsCanvasCard
    static let nsParchmentDark = nsCanvas

    static func statusInk(for status: ProjectStatus, colorScheme: ColorScheme? = nil) -> Color {
        switch status {
        case .blocked: return danger
        case .needsReview: return twilight
        case .inProgress: return success
        case .completed: return success
        case .planning: return accentSunset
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

/// Type roles. Dense Apple-grade product UI with strict SF Pro / SF Mono scale:
/// - Titles & Headings: 15pt windowTitle, 13pt listTitle / listTitleActive, 12pt sidebarHeading, 12pt section
/// - Controls: 12pt tab, 12pt chrome (buttons >= 12pt)
/// - Content: 13pt body, 11pt meta / listMeta
/// - Monospace: 11pt mono (ports, diffs, paths), 10pt monoSmall (status tags, eyebrow metadata)
enum NaradaType {
    /// Sidebar section ("Projects") — 12pt semibold
    static let sidebarHeading = Font.system(size: 12, weight: .semibold)
    /// List row project title — 13pt regular
    static let listTitle = Font.system(size: 13, weight: .regular)
    /// Active / selected list row project title — 13pt medium
    static let listTitleActive = Font.system(size: 13, weight: .medium)
    /// List secondary metadata — 11pt regular
    static let listMeta = Font.system(size: 11, weight: .regular)

    /// In-window project name — 15pt semibold, tracking -0.2
    static let windowTitleSize: CGFloat = 15
    static let windowTitle = Font.system(size: windowTitleSize, weight: .semibold)
    /// Tracking as a fraction of em (point size). Equals −0.2pt at 15pt (-0.2 / 15 = -1 / 75).
    static let trackingEm: CGFloat = -1.0 / 75.0
    static let windowTitleTracking: CGFloat = windowTitleSize * trackingEm

    /// Section headings within content cards / detail views — 12pt semibold
    static let section = Font.system(size: 12, weight: .semibold)
    /// Tab bar labels — 12pt medium
    static let tab = Font.system(size: 12, weight: .medium)
    /// Button labels and interactive chrome controls (all >=12pt) — 12pt medium
    static let chrome = Font.system(size: 12, weight: .medium)
    static let iconChrome = Font.system(size: 12, weight: .medium)

    /// Body content text — 13pt regular
    static let body = Font.system(size: 13, weight: .regular)
    /// Secondary metadata / timestamps / captions — 11pt regular
    static let meta = Font.system(size: 11, weight: .regular)

    /// Code, paths, ports, timestamps, diffs — 11pt monospaced
    static let mono = Font.system(size: 11, weight: .regular, design: .monospaced)
    /// Secondary metadata tags, small badges, eyebrow tags — 10pt monospaced
    static let monoSmall = Font.system(size: 10, weight: .regular, design: .monospaced)
}

enum NaradaAppearance: String, CaseIterable, Identifiable {
    /// Only dark is supported. Legacy values (system, light, parchment) are
    /// retained for Codable round-trips only; they all resolve to dark.
    case dark, system, light, parchment
    var id: String { rawValue }
    var label: String { "Dark" }
    /// Only expose Dark in any UI picker.
    static var pickerCases: [NaradaAppearance] { [.dark] }
    var colorScheme: ColorScheme? { .dark }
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

extension NSPasteboard {
    static func copyText(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
