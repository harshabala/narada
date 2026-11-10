import Foundation

/// Pure helpers for turning `AttentionEntry` lists into notification keys,
/// and for formatting task-lease countdowns. Kept free of ProjectStore/UI so
/// they're directly unit-testable.
enum AttentionEngine {
    /// One key per (project, reason) pair, e.g. "Subsume:blocked".
    static func keys(from entries: [AttentionEntry]) -> Set<String> {
        var keys = Set<String>()
        for entry in entries {
            for reason in entry.reasons {
                keys.insert("\(entry.project):\(reason)")
            }
        }
        return keys
    }

    /// Keys present in `current` but not `previous` — i.e. newly-fired attention.
    static func newKeys(previous: Set<String>, current: Set<String>) -> Set<String> {
        current.subtracting(previous)
    }

    static func project(fromKey key: String) -> String {
        String(key.split(separator: ":", maxSplits: 1).first ?? "")
    }

    static func reason(fromKey key: String) -> String {
        let parts = key.split(separator: ":", maxSplits: 1)
        return parts.count > 1 ? String(parts[1]) : ""
    }

    static let reasonTitles: [String: String] = [
        "blocked": "is blocked",
        "needs_review": "needs review",
        "stale_handoff": "handoff is stale",
        "approval_pending": "has a pending approval",
        "lease_expired": "task lease expired",
        "goal_failed": "goal check failed",
        "executor_failed": "executor run failed",
    ]

    static func title(for reason: String) -> String {
        reasonTitles[reason] ?? "needs attention (\(reason))"
    }

    static func notificationTitle(project: String, reason: String) -> String {
        if let known = reasonTitles[reason] {
            return "\(project) \(known)"
        }
        return "\(project) needs attention (\(reason))"
    }
}

/// ISO-ish "YYYY-MM-DD HH:MM:SS" (the store's timestamp format) parsing +
/// lease countdown formatting, kept pure/testable.
enum LeaseFormatter {
    private static let isoFractional: ISO8601DateFormatter = {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return iso
    }()

    private static let isoStandard: ISO8601DateFormatter = {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        return iso
    }()

    private static let standardDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private static let isoDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter
    }()

    static func parse(_ stamp: String) -> Date? {
        if let date = isoFractional.date(from: stamp) { return date }
        if let date = isoStandard.date(from: stamp) { return date }
        if let date = standardDateFormatter.date(from: stamp) { return date }
        if let date = isoDateFormatter.date(from: stamp) { return date }
        return nil
    }

    /// Formats the remaining time until `claimUntil`, relative to `now`.
    /// Returns "expired" once the lease has passed.
    static func countdown(claimUntil: String, now: Date) -> String {
        guard let until = parse(claimUntil) else { return "—" }
        let remaining = until.timeIntervalSince(now)
        if remaining <= 0 { return "expired" }
        let totalSeconds = Int(remaining.rounded())
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        if minutes >= 60 {
            let hours = minutes / 60
            let remMinutes = minutes % 60
            return String(format: "%dh %02dm", hours, remMinutes)
        }
        return String(format: "%dm %02ds", minutes, seconds)
    }

    static func isExpired(claimUntil: String, now: Date) -> Bool {
        guard let until = parse(claimUntil) else { return false }
        return until <= now
    }
}
