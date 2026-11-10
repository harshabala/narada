import AppKit
import SwiftUI

struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
    }
}

struct VeenaSwapShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.width * 0.16, y: rect.height * 0.34))
        p.addCurve(
            to: CGPoint(x: rect.width * 0.84, y: rect.height * 0.66),
            control1: CGPoint(x: rect.width * 0.38, y: rect.height * 0.02),
            control2: CGPoint(x: rect.width * 0.62, y: rect.height * 0.98)
        )
        p.move(to: CGPoint(x: rect.width * 0.16, y: rect.height * 0.66))
        p.addCurve(
            to: CGPoint(x: rect.width * 0.84, y: rect.height * 0.34),
            control1: CGPoint(x: rect.width * 0.38, y: rect.height * 0.98),
            control2: CGPoint(x: rect.width * 0.62, y: rect.height * 0.02)
        )
        return p
    }
}

struct VeenaMark: View {
    var size: CGFloat = 28
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: NaradaTheme.markCorner, style: .continuous)
                .fill(NaradaTheme.accent)
            VeenaSwapShape()
                .stroke(Color.white, style: StrokeStyle(lineWidth: 1.85, lineCap: .round))
                .frame(width: size * 0.68, height: size * 0.68)
            Circle()
                .fill(Color.white)
                .frame(width: 3, height: 3)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct ObsidianShard: View {
    var body: some View {
        ZStack {
            Diamond()
                .fill(Color.primary.opacity(0.55))
            Diamond()
                .fill(Color.white.opacity(0.28))
                .scaleEffect(x: 0.42, y: 0.38)
                .offset(x: -1.2, y: -1.6)
        }
        .frame(width: 10, height: 14)
        .frame(width: NaradaTheme.iconSlot, height: NaradaTheme.iconSlot)
        .accessibilityHidden(true)
    }
}

struct Diamond: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        p.closeSubpath()
        return p
    }
}

struct KolamRule: View {
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { _ in
                Circle()
                    .fill(NaradaTheme.accent.opacity(0.75))
                    .frame(width: 2, height: 2)
                    .accessibilityHidden(true)
            }
            Rectangle()
                .fill(Color.primary.opacity(0.10))
                .frame(height: 1)
        }
        .accessibilityHidden(true)
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }
}

func menubarMarkImage() -> NSImage {
    let size = NSSize(width: 18, height: 18)
    let image = NSImage(size: size, flipped: false) { rect in
        let inset = rect.insetBy(dx: 2, dy: 2)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: inset.minX, y: inset.minY + inset.height * 0.28))
        path.curve(
            to: NSPoint(x: inset.maxX, y: inset.minY + inset.height * 0.72),
            controlPoint1: NSPoint(x: inset.minX + inset.width * 0.32, y: inset.maxY + 1),
            controlPoint2: NSPoint(x: inset.minX + inset.width * 0.68, y: inset.minY - 1)
        )
        path.move(to: NSPoint(x: inset.minX, y: inset.minY + inset.height * 0.72))
        path.curve(
            to: NSPoint(x: inset.maxX, y: inset.minY + inset.height * 0.28),
            controlPoint1: NSPoint(x: inset.minX + inset.width * 0.32, y: inset.minY - 1),
            controlPoint2: NSPoint(x: inset.minX + inset.width * 0.68, y: inset.maxY + 1)
        )
        path.lineCapStyle = .round
        path.lineWidth = 1.4
        NSColor.black.setStroke()
        path.stroke()
        let bindu = NSBezierPath(ovalIn: NSRect(x: rect.midX - 1.1, y: rect.midY - 1.1, width: 2.2, height: 2.2))
        NSColor.black.setFill()
        bindu.fill()
        return true
    }
    image.isTemplate = true
    return image
}

struct StatusBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    let status: ProjectStatus
    var attention: Bool = false

    private var ink: Color {
        NaradaTheme.statusInk(for: status, colorScheme: colorScheme)
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(status.color)
                .frame(width: attention ? 7 : 6, height: attention ? 7 : 6)
                .accessibilityHidden(true)
            Text(status.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ink)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, attention ? 11 : 9)
        .padding(.vertical, attention ? 6 : 4)
        .background(Capsule(style: .continuous).fill(status.color.opacity(attention ? 0.18 : 0.12)))
        .fixedSize()
        .animation(Motion.animation(.state), value: status)
        .animation(Motion.animation(.state), value: attention)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(attention ? "Status: \(status.label), requires attention" : "Status: \(status.label)")
    }
}

struct AttentionBadge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text("\(count)")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(NaradaTheme.accent))
                .contentTransition(.numericText())
                .animation(Motion.animation(.state), value: count)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(count == 1 ? "1 item requiring attention" : "\(count) items requiring attention")
        }
    }
}

struct MetricChip: View {
    let label: String
    let value: String
    var tint: Color? = nil

    var body: some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(tint != nil ? tint!.opacity(0.85) : .secondary)
            Text(value)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint ?? .primary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                .fill(tint != nil ? tint!.opacity(0.12) : Color.primary.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                .stroke(tint != nil ? tint!.opacity(0.25) : Color.primary.opacity(0.12), lineWidth: 1)
        )
    }
}

struct FilterPill: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let isSelected: Bool
    var count: Int? = nil
    let action: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                if let count = count, count > 0 {
                    AttentionBadge(count: count)
                }
            }
            .padding(.horizontal, NaradaTheme.spaceSm)
            .padding(.vertical, NaradaTheme.spaceXs)
            .background(
                Capsule()
                    .fill(isSelected ? NaradaTheme.accent.opacity(0.15) : Color.primary.opacity(0.05))
            )
            .foregroundStyle(isSelected ? (colorScheme == .dark ? NaradaTheme.accentInkDark : NaradaTheme.accentInk) : Color.secondary)
        }
        .buttonStyle(.plain)
        .focusable()
        .focused($isFocused)
        .naradaFocusRing(isFocused: isFocused, cornerRadius: 12)
        .animation(Motion.animation(.state), value: isSelected)
    }
}

struct NaradaFocusRing: ViewModifier {
    var isFocused: Bool
    var cornerRadius: CGFloat = NaradaTheme.radiusMd

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(isFocused ? NaradaTheme.accent : Color.clear, lineWidth: 2)
            )
            .animation(Motion.animation(.micro), value: isFocused)
    }
}

extension View {
    func naradaFocusRing(isFocused: Bool, cornerRadius: CGFloat = NaradaTheme.radiusMd) -> some View {
        modifier(NaradaFocusRing(isFocused: isFocused, cornerRadius: cornerRadius))
    }
}

enum ActionKind { case primary, secondary, ghost, destructive }

struct ActionButton: View {
    let title: String
    var systemName: String? = nil
    let kind: ActionKind
    let action: () -> Void
    @FocusState private var isFocused: Bool

    init(title: String, systemName: String? = nil, kind: ActionKind, action: @escaping () -> Void) {
        self.title = title
        self.systemName = systemName
        self.kind = kind
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemName = systemName, !systemName.isEmpty {
                    Image(systemName: systemName)
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: NaradaTheme.iconSlot, height: NaradaTheme.iconSlot)
                        .padding(2)
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 10)
            .frame(height: NaradaTheme.buttonHeight)
        }
        .buttonStyle(NaradaActionStyle(kind: kind))
        .focusable()
        .focused($isFocused)
        .naradaFocusRing(isFocused: isFocused)
    }
}

struct NaradaActionStyle: ButtonStyle {
    let kind: ActionKind
    @Environment(\.isEnabled) private var isEnabled: Bool
    @Environment(\.isFocused) private var isFocused: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let reduce = Motion.reduce
        configuration.label
            .foregroundStyle(
                !isEnabled
                    ? Color.primary.opacity(0.35)
                    : ((kind == .primary || kind == .destructive) ? Color.white : Color.primary.opacity(0.9))
            )
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                    .fill(!isEnabled ? Color.primary.opacity(0.06) : fill(pressed: pressed))
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                    .stroke(
                        !isEnabled
                            ? Color.primary.opacity(0.05)
                            : (isFocused ? (kind == .primary ? Color.white : NaradaTheme.accent) : (kind == .primary ? Color.clear : Color.primary.opacity(0.12))),
                        lineWidth: isFocused ? 2 : 1
                    )
            )
            .scaleEffect((pressed && !reduce && isEnabled) ? 0.97 : 1)
            .opacity(!isEnabled ? 0.6 : 1.0)
            .animation(Motion.animation(.micro), value: pressed)
            .animation(Motion.animation(.micro), value: isFocused)
            .animation(Motion.animation(.micro), value: isEnabled)
    }

    private func fill(pressed: Bool) -> Color {
        switch kind {
        case .primary:
            return pressed ? NaradaTheme.accentPressed : NaradaTheme.accent
        case .secondary:
            return Color.primary.opacity(0.07)
        case .ghost:
            return Color.primary.opacity(0.04)
        case .destructive:
            return pressed ? NaradaTheme.blocked.opacity(0.85) : NaradaTheme.blocked
        }
    }
}

struct IconButton: View {
    let systemName: String
    var help: String?
    let action: () -> Void
    @FocusState private var isFocused: Bool

    init(systemName: String, help: String? = nil, action: @escaping () -> Void) {
        self.systemName = systemName
        self.help = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: NaradaTheme.iconSlot, height: NaradaTheme.iconSlot)
                .padding(7)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .stroke(isFocused ? NaradaTheme.accent : Color.primary.opacity(0.10), lineWidth: isFocused ? 2 : 1)
                )
        }
        .buttonStyle(.plain)
        .focusable()
        .focused($isFocused)
        .help(help ?? systemName)
        .accessibilityLabel(help ?? systemName)
        .accessibilityAddTraits(.isButton)
        .animation(Motion.animation(.micro), value: isFocused)
    }
}
