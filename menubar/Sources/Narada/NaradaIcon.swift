import AppKit
import SwiftUI

enum NaradaIconSize {
    static let small: CGFloat = 12
    static let compact: CGFloat = 14
    static let regular: CGFloat = 16
    static let large: CGFloat = 20
}

/// Crisp vector icon rendered from Phosphor Icons 2.1.1 (MIT).
/// Small sizes automatically select the bold weight so optical stroke density matches UI type.
struct NaradaIcon: View {
    private let name: NaradaIconName
    private let size: CGFloat
    private let forceBold: Bool?

    init(_ name: NaradaIconName, size: CGFloat = NaradaIconSize.compact, bold: Bool? = nil) {
        self.name = name
        self.size = size
        self.forceBold = bold
    }

    var body: some View {
        let useBold = forceBold ?? (size <= NaradaIconSize.small)
        PhosphorShape(name: name, bold: useBold)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct NaradaIconLabel: View {
    let title: String
    let icon: NaradaIconName
    var iconSize: CGFloat = NaradaIconSize.compact
    var spacing: CGFloat = 6

    var body: some View {
        HStack(spacing: spacing) {
            NaradaIcon(icon, size: iconSize)
            Text(title)
        }
    }
}

struct PhosphorShape: Shape {
    var name: NaradaIconName
    var bold: Bool

    private static let grid: CGFloat = 256

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / Self.grid
        let dx = rect.minX + (rect.width - Self.grid * scale) / 2
        let dy = rect.minY + (rect.height - Self.grid * scale) / 2
        return PhosphorCache.path(name, bold: bold)
            .applying(CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale))
    }
}

enum PhosphorCache {
    private struct Key: Hashable {
        var name: NaradaIconName
        var bold: Bool
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var paths: [Key: Path] = [:]

    static func path(_ name: NaradaIconName, bold: Bool) -> Path {
        lock.lock()
        defer { lock.unlock() }
        let key = Key(name: name, bold: bold)
        if let known = paths[key] { return known }
        let source = PhosphorPaths.all[name]
        let parsed = parse((bold ? source?.bold : source?.regular) ?? "")
        paths[key] = parsed
        return parsed
    }

    static func parse(_ data: String) -> Path {
        var path = Path()
        var index = data.startIndex
        while index < data.endIndex {
            let command = data[index]
            let start = data.index(after: index)
            let end = data[start...].firstIndex(where: \.isLetter) ?? data.endIndex
            let n = data[start..<end].split(separator: " ").compactMap { Double($0) }
            switch (command, n.count) {
            case ("M", 2): path.move(to: CGPoint(x: n[0], y: n[1]))
            case ("L", 2): path.addLine(to: CGPoint(x: n[0], y: n[1]))
            case ("C", 6):
                path.addCurve(
                    to: CGPoint(x: n[4], y: n[5]),
                    control1: CGPoint(x: n[0], y: n[1]),
                    control2: CGPoint(x: n[2], y: n[3])
                )
            case ("Z", 0): path.closeSubpath()
            default:
                assertionFailure("Unreadable Phosphor path segment \(command) (\(n.count))")
            }
            index = end
        }
        return path
    }

    /// Renders a Phosphor vector icon into a crisp template NSImage for AppKit-backed Menu labels.
    static func nsImage(_ name: NaradaIconName, size: CGFloat = NaradaIconSize.compact, bold: Bool? = nil) -> NSImage {
        let useBold = bold ?? (size <= NaradaIconSize.small)
        let img = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            let scale = min(rect.width, rect.height) / 256.0
            let dx = rect.minX + (rect.width - 256.0 * scale) / 2.0
            let dy = rect.minY + (rect.height - 256.0 * scale) / 2.0
            let p = path(name, bold: useBold)
                .applying(CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale))
            NSColor.black.setFill()
            let ctx = NSGraphicsContext.current?.cgContext
            ctx?.addPath(p.cgPath)
            ctx?.fillPath()
            return true
        }
        img.isTemplate = true
        return img
    }
}
