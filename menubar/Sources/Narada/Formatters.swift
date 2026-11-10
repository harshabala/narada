import Foundation
import SwiftUI

func parseTimestamp(_ stamp: String) -> Date? {
    let parts = stamp.split(whereSeparator: { $0 == " " || $0 == "T" })
    guard parts.count >= 2 else { return nil }
    let dateParts = parts[0].split(separator: "-").compactMap { Int($0) }
    let timeParts = parts[1].split(separator: ":").compactMap { Int($0) }
    guard dateParts.count == 3, timeParts.count >= 2 else { return nil }
    var comps = DateComponents()
    comps.year = dateParts[0]
    comps.month = dateParts[1]
    comps.day = dateParts[2]
    comps.hour = timeParts[0]
    comps.minute = timeParts[1]
    return Calendar.current.date(from: comps)
}

func isStale(_ stamp: String, status: ProjectStatus) -> Bool {
    if status == .completed { return false }
    guard let date = parseTimestamp(stamp) else { return false }
    return Date().timeIntervalSince(date) >= 48 * 3600
}

let relativeDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.setLocalizedDateFormatFromTemplate("d MMM")
    return formatter
}()

let timeDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "HH:mm"
    return formatter
}()

func relativeStamp(_ stamp: String) -> String {
    guard let date = parseTimestamp(stamp) else { return stamp }
    return relativeStamp(date)
}

func relativeStamp(_ date: Date) -> String {
    let diff = Date().timeIntervalSince(date)
    if diff < 60 {
        return "Just now"
    } else if diff < 3600 {
        return "\(max(1, Int(diff / 60)))m ago"
    } else if Calendar.current.isDateInToday(date) {
        return timeDateFormatter.string(from: date)
    }
    return relativeDateFormatter.string(from: date)
}

func parseMarkdown(_ markdown: String) -> AttributedString {
    (try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)
}

func readFile(_ path: String) -> String {
    (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
}

let fieldRegexes: [String: NSRegularExpression] = {
    var dict = [String: NSRegularExpression]()
    let keys = ["status", "last_updated", "last_agent", "to_agent"]
    for key in keys {
        if let regex = try? NSRegularExpression(pattern: "\(key):\\s*\"?([^\\n\\r\"]+)\"?") {
            dict[key] = regex
        }
    }
    return dict
}()

func field(_ content: String, _ key: String) -> String? {
    let regex: NSRegularExpression
    if let cached = fieldRegexes[key] {
        regex = cached
    } else if let dynamicRegex = try? NSRegularExpression(pattern: "\(key):\\s*\"?([^\\n\\r\"]+)\"?") {
        regex = dynamicRegex
    } else {
        return nil
    }
    let range = NSRange(content.startIndex..<content.endIndex, in: content)
    guard let match = regex.firstMatch(in: content, range: range),
          let swiftRange = Range(match.range(at: 1), in: content) else { return nil }
    return String(content[swiftRange]).trimmingCharacters(in: .whitespaces)
}

let focusLineRegex = try? NSRegularExpression(pattern: "## 🎯 Active Focus\\n([^\\n\\r]+)")

func focusLine(_ content: String) -> String {
    guard let regex = focusLineRegex else { return "" }
    let range = NSRange(content.startIndex..<content.endIndex, in: content)
    guard let match = regex.firstMatch(in: content, range: range),
          let swiftRange = Range(match.range(at: 1), in: content) else { return "" }
    return String(content[swiftRange]).trimmingCharacters(in: .whitespaces)
}
