import AppKit
import SwiftUI

// Narada design tokens: x.ai inspired strict dark canvas, white pills, hairline borders, and cosmic accents.
// Apple Design refinement: fluid springs, crisp contrast, pure dark surfaces, no drop shadows.

enum NaradaTheme {
    // x.ai Palette Tokens
    static let canvas = Color(hex: 0x0A0A0A)
    static let canvasSoft = Color(hex: 0x1A1C20)
    static let canvasCard = Color(hex: 0x16171A)
    static let hairline = Color(hex: 0x212327)
    static let ink = Color(hex: 0xFFFFFF)
    static let body = Color(hex: 0xDADBDF)
    static let muted = Color(hex: 0x8E9298)
    static let accentSunset = Color(hex: 0xFF7A17)
    static let accentDusk = Color(hex: 0x7C3AED)
    static let success = Color(hex: 0x3FB950)
    static let danger = Color(hex: 0xEF4444)

    // Aliases and Compatibility Tokens
    static let accent = accentSunset
    static let accentPressed = Color(hex: 0xE0670F)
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
    static let reviewInkDark = Color(hex: 0xC4B5FD)
    static let accentInkDark = accentSunset
    static let successInkDark = success
    static let blockedInkDark = danger

    static let parchmentDark = canvas
    static let paper = canvasCard
    static let darkInk = ink
    static let lightInk = ink
    static let obsidian = accentDusk

    // Dimensions
    static let popoverWidth: CGFloat = 420
    static let popoverHeight: CGFloat = 600
    static let buttonHeight: CGFloat = 28
    static let iconSlot: CGFloat = 14
    static let markCorner: CGFloat = 8

    // Semantic Status Tokens
    static let statusActive = accent
    static let statusSuccess = success
    static let statusBlocked = blocked
    static let statusReview = review
    static let statusPlanning = planning
    static let statusIdle = muted

    // Spacing Tokens
    static let spaceXs: CGFloat = 4
    static let spaceSm: CGFloat = 8
    static let spaceMd: CGFloat = 16
    static let spaceLg: CGFloat = 24

    // Radii Tokens
    static let radiusSm: CGFloat = 4
    static let radiusMd: CGFloat = 8
    static let radiusCard: CGFloat = 8
    static let radiusChrome: CGFloat = 6
    static let radiusPill: CGFloat = 9999

    // NSColor bridges
    static let nsCanvas = NSColor(srgbRed: 0x0A / 255.0, green: 0x0A / 255.0, blue: 0x0A / 255.0, alpha: 1.0)
    static let nsHairline = NSColor(srgbRed: 0x21 / 255.0, green: 0x23 / 255.0, blue: 0x27 / 255.0, alpha: 1.0)
    static let nsAccent = NSColor(srgbRed: 0xFF / 255.0, green: 0x7A / 255.0, blue: 0x17 / 255.0, alpha: 1.0)
    static let nsPaper = nsCanvas
    static let nsParchmentDark = nsCanvas

    static func statusInk(for status: ProjectStatus, colorScheme: ColorScheme? = nil) -> Color {
        switch status {
        case .blocked: return danger
        case .needsReview: return Color(hex: 0xC4B5FD)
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

/// Type roles. Hub chrome uses this scale; do not invent one-off sizes.
/// Dense product UI, body 13, major-second (~1.125) steps: 11 / 12 / 13 / 15.
enum NaradaType {
    /// Sidebar section ("Projects")
    static let sidebarHeading = Font.system(size: 13, weight: .semibold)
    static let listTitle = Font.system(size: 13, weight: .regular)
    static let listTitleActive = Font.system(size: 13, weight: .medium)
    static let listMeta = Font.system(size: 11)
    /// In-window project name
    static let windowTitleSize: CGFloat = 15
    static let windowTitle = Font.system(size: windowTitleSize, weight: .semibold)
    /// Tracking as a fraction of em (point size). Equals −0.2pt at 15pt.
    static let trackingEm: CGFloat = -1.0 / 75.0
    static let windowTitleTracking: CGFloat = windowTitleSize * trackingEm
    static let tab = Font.system(size: 12, weight: .medium)
    static let chrome = Font.system(size: 12, weight: .medium)
    static let iconChrome = Font.system(size: 12, weight: .medium)
    static let section = Font.system(size: 11, weight: .semibold)
    static let body = Font.system(size: 13)
    static let meta = Font.system(size: 11)
    /// Paths, ports, timestamps, diffs — 11pt only.
    static let mono = Font.system(size: 11, design: .monospaced)
}

enum NaradaAppearance: String, CaseIterable, Identifiable {
    case dark, system, light, parchment
    var id: String { rawValue }
    var label: String {
        switch self {
        case .dark: return "Dark"
        case .system: return "System"
        case .light: return "Light"
        case .parchment: return "Parchment"
        }
    }
    /// Parchment is a leftover alias of Dark; hide it from the picker.
    static var pickerCases: [NaradaAppearance] { [.dark, .system, .light] }
    var colorScheme: ColorScheme? {
        return .dark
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

extension NSPasteboard {
    static func copyText(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
