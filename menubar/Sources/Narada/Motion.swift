import AppKit
import Foundation
import SwiftUI

enum MotionToken: String, CaseIterable, Equatable {
    /// Micro interactions: 100-120 ms (hover, focus, press)
    case micro
    /// State changes: 160-180 ms (badge/status change, tab switch)
    case state
    /// Snappy feedback: 220 ms fluid bounce-free spring
    case snappy
    /// Panel transitions: 240-280 ms critically damped spring (sheets, Hub open)
    case panel
    /// Ambient pulse: 750 ms opacity fade only ("new event" highlight)
    case ambient

    var baseDurationSeconds: TimeInterval {
        switch self {
        case .micro: return 0.10
        case .state: return 0.18
        case .snappy: return 0.22
        case .panel: return 0.24
        case .ambient: return 0.75
        }
    }

    var isLayoutAffecting: Bool {
        self != .ambient
    }
}

enum Motion {
    /// Testable override for reduce-motion preference.
    nonisolated(unsafe) static var forceReduceMotion: Bool?
    /// Testable override for motion scale.
    nonisolated(unsafe) static var forceScale: Double?

    static let reducedBaseDuration: TimeInterval = 0.05
    static let panelEntranceScale: CGFloat = 0.97

    static func parseScale(from environment: [String: String] = ProcessInfo.processInfo.environment) -> Double {
        if let raw = environment["NARADA_MOTION_SCALE"],
           let parsed = Double(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
           parsed > 0 {
            return parsed
        }
        return 1.0
    }

    static var scale: Double {
        if let override = forceScale, override > 0 {
            return override
        }
        return parseScale()
    }

    static var reduce: Bool {
        if let override = forceReduceMotion {
            return override
        }
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    static func effectiveDuration(
        _ token: MotionToken,
        reduceMotion: Bool? = nil,
        scale: Double? = nil
    ) -> TimeInterval {
        let shouldReduce = reduceMotion ?? reduce
        let effectiveScale = scale ?? Self.scale
        if shouldReduce {
            return reducedBaseDuration * effectiveScale
        }
        return token.baseDurationSeconds * effectiveScale
    }

    // MARK: - Apple-Grade Fluid Springs & Easing Curves

    /// Snappy fluid spring: duration 0.22s, no bounce
    static var snappy: Animation {
        if reduce {
            return .linear(duration: reducedBaseDuration * scale)
        }
        return .snappy(duration: 0.22 * scale, extraBounce: 0.0)
    }

    /// Panel entrance/exit spring: response 0.28s, damping 0.86
    static var panel: Animation {
        if reduce {
            return .linear(duration: reducedBaseDuration * scale)
        }
        return .spring(response: 0.28 * scale, dampingFraction: 0.86)
    }

    /// State change animation: easeInOut 0.16s
    static var state: Animation {
        if reduce {
            return .linear(duration: reducedBaseDuration * scale)
        }
        return .easeInOut(duration: 0.16 * scale)
    }

    /// Micro hover/press animation: easeInOut 0.12s
    static var micro: Animation {
        if reduce {
            return .linear(duration: reducedBaseDuration * scale)
        }
        return .easeInOut(duration: 0.12 * scale)
    }

    /// Press-on-down. Fluid physical response, 0.18s spring.
    static var press: Animation {
        if reduce {
            return .linear(duration: reducedBaseDuration * scale)
        }
        return .spring(response: 0.18 * scale, dampingFraction: 0.82)
    }

    /// Hover feedback: crisp ease-out curve (Emil + Jakub restraint)
    static var hover: Animation {
        if reduce {
            return .linear(duration: reducedBaseDuration * scale)
        }
        return .timingCurve(0.23, 1, 0.32, 1, duration: 0.14 * scale)
    }

    /// Sliding active pill / super-hover highlight glide: critically damped spring
    static var glide: Animation {
        if reduce {
            return .linear(duration: reducedBaseDuration * scale)
        }
        return .spring(response: 0.24 * scale, dampingFraction: 0.88)
    }

    /// Command palette entrance spring
    static var palette: Animation {
        if reduce {
            return .linear(duration: reducedBaseDuration * scale)
        }
        return .spring(response: 0.22 * scale, dampingFraction: 0.86)
    }

    /// Floating toast entrance/exit spring
    static var toast: Animation {
        if reduce {
            return .linear(duration: reducedBaseDuration * scale)
        }
        return .spring(response: 0.26 * scale, dampingFraction: 0.84)
    }

    static func animation(_ token: MotionToken) -> Animation {
        let s = scale
        if reduce {
            return .linear(duration: reducedBaseDuration * s)
        }
        switch token {
        case .micro:
            return .easeInOut(duration: 0.12 * s)
        case .state:
            return .easeInOut(duration: 0.16 * s)
        case .snappy:
            return .snappy(duration: 0.22 * s, extraBounce: 0.0)
        case .panel:
            return .spring(response: 0.28 * s, dampingFraction: 0.86)
        case .ambient:
            return .easeOut(duration: token.baseDurationSeconds * s)
        }
    }

    static func transition(_ token: MotionToken) -> AnyTransition {
        if reduce {
            return .opacity
        }
        switch token {
        case .micro, .state, .snappy, .ambient:
            return .opacity
        case .panel:
            return .opacity.combined(with: .scale(scale: panelEntranceScale))
        }
    }
}

/// Enforces max one animation per 250 ms window so a burst of store events
/// never thrashes layout.
struct EventAnimationBatcher: Equatable {
    let windowSeconds: TimeInterval
    private(set) var lastAnimatedAt: Date?

    init(windowSeconds: TimeInterval = 0.25) {
        self.windowSeconds = windowSeconds
    }

    mutating func shouldAnimate(at now: Date = Date()) -> Bool {
        if let last = lastAnimatedAt, now.timeIntervalSince(last) < windowSeconds {
            return false
        }
        lastAnimatedAt = now
        return true
    }

    mutating func reset() {
        lastAnimatedAt = nil
    }
}

/// Formats lease countdown seconds and classifies urgency tiers (<60s warning, <=0 expired).
enum LeaseCountdownFormatter {
    enum UrgencyTier: String, Equatable, CaseIterable {
        case normal
        case warning
        case expired
    }

    static let warningThresholdSeconds: TimeInterval = 60

    static func urgency(remainingSeconds: TimeInterval) -> UrgencyTier {
        if remainingSeconds <= 0 {
            return .expired
        }
        if remainingSeconds < warningThresholdSeconds {
            return .warning
        }
        return .normal
    }

    static func urgency(claimUntil: String, now: Date = Date()) -> UrgencyTier {
        guard let until = LeaseFormatter.parse(claimUntil) else { return .normal }
        return urgency(remainingSeconds: until.timeIntervalSince(now))
    }

    static func format(remainingSeconds: TimeInterval) -> (text: String, urgency: UrgencyTier) {
        let tier = urgency(remainingSeconds: remainingSeconds)
        if tier == .expired {
            return ("expired", .expired)
        }
        let totalSeconds = Int(remainingSeconds.rounded())
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        if minutes >= 60 {
            let hours = minutes / 60
            let remMinutes = minutes % 60
            return (String(format: "%dh %02dm", hours, remMinutes), tier)
        }
        return (String(format: "%dm %02ds", minutes, seconds), tier)
    }

    static func format(claimUntil: String, now: Date = Date()) -> (text: String, urgency: UrgencyTier) {
        guard let until = LeaseFormatter.parse(claimUntil) else {
            return ("—", .normal)
        }
        return format(remainingSeconds: until.timeIntervalSince(now))
    }
}

// MARK: - Dynamic System Accessibility Observation

@MainActor
final class MotionAccessibilityObserver: ObservableObject {
    static let shared = MotionAccessibilityObserver()
    @Published var reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    @Published var increaseContrast: Bool = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    @Published var differentiateWithoutColor: Bool = NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor

    init() {
        DistributedNotificationCenter.default().addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                self?.increaseContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
                self?.differentiateWithoutColor = NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor
            }
        }
    }
}
