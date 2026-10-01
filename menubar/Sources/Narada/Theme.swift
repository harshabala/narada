import AppKit
import SwiftUI

// Narada design tokens: warm ink on parchment-dark surfaces, cinnabar for live/action.
// Operate mode — scan, copy, open in Obsidian. System type. No Cursor branding.

enum NaradaTheme {
    static let accent = Color(hex: 0xC24A3A)
    static let accentPressed = Color(hex: 0xA63D31)
    static let success = Color(hex: 0x3F7A64)
    static let blocked = Color(hex: 0xC23B3B)
    static let review = Color(hex: 0x6B6FA8)
    static let planning = Color(hex: 0xC08A4A)
    static let warning = planning
    static let info = review

    // Light mode inks (≥ 4.5:1 on #F7F1EA)
    static let planningInk = Color(hex: 0x7A4E20)     // 6.37:1
    static let reviewInk = Color(hex: 0x4A4E7A)       // 7.03:1
    static let accentInk = Color(hex: 0x9B3A2E)       // 6.16:1
    static let successInk = Color(hex: 0x2F5C4C)      // 6.79:1
    static let blockedInk = Color(hex: 0x8F2E2E)      // 7.21:1

    // Dark mode inks (≥ 4.5:1 on #1C1814)
    static let planningInkDark = Color(hex: 0xD4A056) // 7.53:1
    static let reviewInkDark = Color(hex: 0x9498CC)   // 6.40:1
    static let accentInkDark = Color(hex: 0xD95A4A)   // 4.63:1
    static let successInkDark = Color(hex: 0x5EAA8A)  // 6.38:1
    static let blockedInkDark = Color(hex: 0xD95D5D)  // 4.77:1
    static let parchmentDark = Color(hex: 0x1C1814)
    static let paper = Color(hex: 0xF7F1EA)
    static let darkInk = Color(hex: 0xF4EDE4)
    static let lightInk = Color(hex: 0x1C1814)
    static let obsidian = Color(hex: 0x7C5CDB)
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
    static let statusIdle = Color.secondary

    // Spacing Tokens
    static let spaceXs: CGFloat = 4
    static let spaceSm: CGFloat = 8
    static let spaceMd: CGFloat = 16
    static let spaceLg: CGFloat = 24

    // Radii Tokens
    static let radiusSm: CGFloat = 4
    static let radiusMd: CGFloat = 8
    static let radiusPill: CGFloat = 999

    // NSColor bridges
    static let nsAccent = NSColor(srgbRed: 0xC2 / 255.0, green: 0x4A / 255.0, blue: 0x3A / 255.0, alpha: 1.0)
    static let nsPaper = NSColor(srgbRed: 0xF7 / 255.0, green: 0xF1 / 255.0, blue: 0xEA / 255.0, alpha: 1.0)
    static let nsParchmentDark = NSColor(srgbRed: 0x1C / 255.0, green: 0x18 / 255.0, blue: 0x14 / 255.0, alpha: 1.0)

    static func statusInk(for status: ProjectStatus, colorScheme: ColorScheme) -> Color {
        let isDark = colorScheme == .dark
        switch status {
        case .blocked: return isDark ? blockedInkDark : blockedInk
        case .needsReview: return isDark ? reviewInkDark : reviewInk
        case .inProgress: return isDark ? accentInkDark : accentInk
        case .completed: return isDark ? successInkDark : successInk
        case .planning: return isDark ? planningInkDark : planningInk
        case .unknown: return Color.secondary
        }
    }
}

enum NaradaAppearance: String, CaseIterable, Identifiable {
    case system, light, dark, parchment
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        case .parchment: return "Parchment"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light, .parchment: return .light
        case .dark: return .dark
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

extension NSPasteboard {
    static func copyText(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
