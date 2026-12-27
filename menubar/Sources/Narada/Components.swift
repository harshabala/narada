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
        let radius = max(NaradaTheme.radiusSm, size * 0.28)
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(NaradaTheme.canvasCard)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
            VeenaSwapShape()
                .stroke(NaradaTheme.ink, style: StrokeStyle(lineWidth: 1.75, lineCap: .round))
                .frame(width: size * 0.66, height: size * 0.66)
            Circle()
                .fill(NaradaTheme.accentSunset)
                .frame(width: max(3, size * 0.13), height: max(3, size * 0.13))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct ObsidianShard: View {
    var body: some View {
        ZStack {
            Diamond()
                .fill(NaradaTheme.accentDusk.opacity(0.85))
            Diamond()
                .fill(Color.white.opacity(0.35))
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
                    .fill(NaradaTheme.accentSunset.opacity(0.75))
                    .frame(width: 2, height: 2)
                    .accessibilityHidden(true)
            }
            Rectangle()
                .fill(NaradaTheme.hairline)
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

private struct NaradaChromeShape: InsettableShape {
    var hubChrome: Bool
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> NaradaChromeShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        if hubChrome {
            return RoundedRectangle(
                cornerRadius: max(0, NaradaChrome.shapeRadius(hubChrome: true) - insetAmount),
                style: .continuous
            ).path(in: insetRect)
        }
        return Capsule().path(in: insetRect)
    }
}

struct StatusBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.naradaHubChrome) private var hubChrome
    let status: ProjectStatus
    var attention: Bool = false

    @ViewBuilder
    private var statusIcon: some View {
        if NaradaTheme.isDifferentiateWithoutColor {
            if attention {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(status.color)
                    .accessibilityHidden(true)
            } else {
                switch status {
                case .blocked:
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(status.color)
                        .accessibilityHidden(true)
                case .needsReview:
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(status.color)
                        .accessibilityHidden(true)
                case .inProgress:
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(status.color)
                        .accessibilityHidden(true)
                case .completed:
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(status.color)
                        .accessibilityHidden(true)
                case .planning:
                    Image(systemName: "circle.dashed")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(status.color)
                        .accessibilityHidden(true)
                case .unknown:
                    Circle()
                        .fill(status.color)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                }
            }
        } else {
            Circle()
                .fill(status.color)
                .frame(width: attention ? 7 : 6, height: attention ? 7 : 6)
                .accessibilityHidden(true)
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            statusIcon
            Text(status.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(NaradaTheme.ink)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, attention ? 10 : 8)
        .padding(.vertical, attention ? 4 : 3)
        .background(
            NaradaChromeShape(hubChrome: hubChrome)
                .fill(NaradaTheme.canvasSoft)
        )
        .overlay(
            NaradaChromeShape(hubChrome: hubChrome)
                .stroke(
                    attention ? NaradaTheme.accentSunset.opacity(0.4) : NaradaTheme.adaptiveHairline,
                    lineWidth: 1
                )
        )
        .fixedSize()
        .animation(Motion.animation(.state), value: status)
        .animation(Motion.animation(.state), value: attention)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(attention ? "Status: \(status.label), requires attention" : "Status: \(status.label)")
    }
}

struct AttentionBadge: View {
    @Environment(\.naradaHubChrome) private var hubChrome
    let count: Int

    var body: some View {
        if count > 0 {
            Text("\(count)")
                .font(NaradaType.monoSmall)
                .monospacedDigit()
                .foregroundStyle(NaradaTheme.accentSunset)
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(NaradaChromeShape(hubChrome: hubChrome).fill(NaradaTheme.accentSunset.opacity(0.14)))
                .overlay(
                    NaradaChromeShape(hubChrome: hubChrome)
                        .strokeBorder(NaradaTheme.accentSunset.opacity(0.28), lineWidth: 1)
                )
                .contentTransition(.numericText())
                .animation(Motion.animation(.state), value: count)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(count == 1 ? "1 item requiring attention" : "\(count) items requiring attention")
        }
    }
}

struct MetricChip: View {
    @Environment(\.naradaHubChrome) private var hubChrome
    let label: String
    let value: String
    var tint: Color? = nil

    var body: some View {
        HStack(spacing: 5) {
            Text(label)
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.muted)
            Text(value)
                .font(NaradaType.legend)
                .monospacedDigit()
                .foregroundStyle(tint ?? NaradaTheme.body)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(NaradaChromeShape(hubChrome: hubChrome).fill(NaradaTheme.canvasSoft))
        .overlay(NaradaChromeShape(hubChrome: hubChrome).strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1))
    }
}

typealias FilterPillStyle = TactileButtonStyle

struct TactileButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .scaleEffect(pressed ? scale : 1.0)
            .opacity(pressed ? 0.88 : 1.0)
            .animation(Motion.press, value: pressed)
    }
}

struct FilterPill: View {
    let title: String
    let isSelected: Bool
    var count: Int? = nil
    let action: () -> Void
    @Environment(\.naradaHubChrome) private var hubChrome
    @FocusState private var isFocused: Bool
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.body : NaradaTheme.muted))
                if let count = count, count > 0 {
                    AttentionBadge(count: count)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                NaradaChromeShape(hubChrome: hubChrome)
                    .fill(isSelected ? NaradaTheme.canvasSoft : (isHovered ? NaradaTheme.hoverWash : Color.clear))
            )
            .overlay(
                NaradaChromeShape(hubChrome: hubChrome)
                    .strokeBorder(
                        isSelected ? NaradaTheme.adaptiveHairlineStrong : (isHovered ? NaradaTheme.adaptiveHairline : Color.clear),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(FilterPillStyle())
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .naradaFocusRing(isFocused: isFocused, cornerRadius: NaradaChrome.shapeRadius(hubChrome: hubChrome))
        .onHover { isHovered = $0 }
        .animation(Motion.animation(.state), value: isSelected)
        .animation(Motion.animation(.micro), value: isHovered)
    }
}

struct NaradaFocusRing: ViewModifier {
    var isFocused: Bool
    var cornerRadius: CGFloat = NaradaTheme.radiusPill

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(isFocused ? NaradaTheme.accent.opacity(0.6) : Color.clear, lineWidth: 1.25)
                    .allowsHitTesting(false)
            )
            .animation(Motion.animation(.micro), value: isFocused)
    }
}

extension View {
    func naradaFocusRing(isFocused: Bool, cornerRadius: CGFloat = NaradaTheme.radiusPill) -> some View {
        modifier(NaradaFocusRing(isFocused: isFocused, cornerRadius: cornerRadius))
    }
}

enum ActionKind { case primary, secondary, ghost, destructive }

struct ActionButton: View {
    let title: String
    var systemName: String? = nil
    var icon: NaradaIconName? = nil
    let kind: ActionKind
    let action: () -> Void
    @Environment(\.naradaHubChrome) private var hubChrome
    @FocusState private var isFocused: Bool

    init(title: String, systemName: String? = nil, icon: NaradaIconName? = nil, kind: ActionKind, action: @escaping () -> Void) {
        self.title = title
        self.systemName = systemName
        self.icon = icon
        self.kind = kind
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    NaradaIcon(icon, size: NaradaIconSize.compact)
                        .frame(width: NaradaTheme.iconSlot, height: NaradaTheme.iconSlot)
                } else if let systemName, !systemName.isEmpty {
                    Image(systemName: systemName)
                        .font(NaradaType.iconChrome)
                        .frame(width: NaradaTheme.iconSlot, height: NaradaTheme.iconSlot)
                        .contentTransition(Motion.reduce ? .identity : .symbolEffect(.replace))
                        .animation(Motion.animation(.micro), value: systemName)
                }
                Text(title)
                    .font(NaradaType.chrome)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: NaradaTheme.buttonHeight)
        }
        .buttonStyle(NaradaActionStyle(kind: kind))
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .naradaFocusRing(isFocused: isFocused, cornerRadius: NaradaChrome.shapeRadius(hubChrome: hubChrome))
    }
}

struct NaradaActionStyle: ButtonStyle {
    let kind: ActionKind
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled: Bool
    @Environment(\.isFocused) private var isFocused: Bool
    @Environment(\.naradaHubChrome) private var hubChrome

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .foregroundStyle(foregroundColor(pressed: pressed))
            .background(
                NaradaChromeShape(hubChrome: hubChrome)
                    .fill(backgroundColor(pressed: pressed))
            )
            .overlay(
                NaradaChromeShape(hubChrome: hubChrome)
                    .strokeBorder(strokeStyle(pressed: pressed), lineWidth: 1)
            )
            .scaleEffect((pressed && isEnabled) ? 0.97 : 1.0)
            .opacity((pressed && isEnabled) ? 0.9 : (!isEnabled ? 0.45 : 1.0))
            .onHover { isHovered = $0 }
            .animation(Motion.press, value: pressed)
            .animation(Motion.hover, value: isHovered)
            .animation(Motion.hover, value: isFocused)
            .animation(Motion.animation(.micro), value: isEnabled)
    }

    private func foregroundColor(pressed: Bool) -> Color {
        guard isEnabled else { return NaradaTheme.muted }
        switch kind {
        case .primary:
            return NaradaTheme.canvas
        case .secondary:
            return NaradaTheme.ink
        case .ghost:
            return isHovered ? NaradaTheme.ink : NaradaTheme.body
        case .destructive:
            return (isHovered || pressed) ? NaradaTheme.onAccent : NaradaTheme.danger
        }
    }

    private func backgroundColor(pressed: Bool) -> Color {
        guard isEnabled else { return NaradaTheme.canvasSoft.opacity(0.45) }
        switch kind {
        case .primary:
            return pressed ? NaradaTheme.ink.opacity(0.80) : (isHovered ? NaradaTheme.ink.opacity(0.88) : NaradaTheme.ink)
        case .secondary:
            return pressed ? NaradaTheme.canvasHover : (isHovered ? NaradaTheme.canvasHover : NaradaTheme.canvasSoft)
        case .ghost:
            return pressed ? NaradaTheme.canvasHover : (isHovered ? NaradaTheme.hoverWash : Color.clear)
        case .destructive:
            return (isHovered || pressed) ? NaradaTheme.danger : NaradaTheme.canvasCard
        }
    }

    private func strokeStyle(pressed: Bool) -> LinearGradient {
        if !isEnabled {
            return LinearGradient(colors: [NaradaTheme.adaptiveHairlineSubtle, NaradaTheme.adaptiveHairlineSubtle], startPoint: .top, endPoint: .bottom)
        }
        if isFocused {
            return LinearGradient(colors: [NaradaTheme.accent.opacity(0.75), NaradaTheme.accent.opacity(0.45)], startPoint: .top, endPoint: .bottom)
        }
        switch kind {
        case .primary:
            return LinearGradient(colors: [Color.clear, Color.clear], startPoint: .top, endPoint: .bottom)
        case .secondary:
            let border = isHovered ? NaradaTheme.adaptiveHairlineStrong : NaradaTheme.adaptiveHairline
            return LinearGradient(colors: [border, border], startPoint: .top, endPoint: .bottom)
        case .ghost:
            return LinearGradient(colors: [Color.clear, Color.clear], startPoint: .top, endPoint: .bottom)
        case .destructive:
            let color = (isHovered || pressed) ? NaradaTheme.danger : NaradaTheme.danger.opacity(0.32)
            return LinearGradient(colors: [color, color], startPoint: .top, endPoint: .bottom)
        }
    }
}

struct IconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled: Bool
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .scaleEffect((pressed && isEnabled) ? 0.94 : 1.0)
            .animation(Motion.press, value: pressed)
    }
}

struct IconButton: View {
    var systemName: String = ""
    var icon: NaradaIconName? = nil
    var help: String?
    let action: () -> Void
    @FocusState private var isFocused: Bool
    @State private var isHovered = false

    init(systemName: String, help: String? = nil, action: @escaping () -> Void) {
        self.systemName = systemName
        self.icon = nil
        self.help = help
        self.action = action
    }

    init(icon: NaradaIconName, help: String? = nil, action: @escaping () -> Void) {
        self.systemName = icon.rawValue
        self.icon = icon
        self.help = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let icon {
                    NaradaIcon(icon, size: NaradaIconSize.compact)
                } else {
                    Image(systemName: systemName)
                        .font(.system(size: 11, weight: .semibold))
                }
            }
            .foregroundStyle(isHovered ? NaradaTheme.ink : NaradaTheme.body)
            .frame(width: 28, height: 28)
            .background(
                Circle()
                    .fill(isHovered ? NaradaTheme.canvasHover : NaradaTheme.canvasSoft.opacity(0.65))
            )
            .overlay(
                Circle()
                    .strokeBorder(
                        isFocused ? NaradaTheme.accent.opacity(0.65) : (isHovered ? NaradaTheme.adaptiveHairlineStrong : NaradaTheme.adaptiveHairline),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(IconButtonStyle())
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .help(help ?? systemName)
        .accessibilityLabel(help ?? systemName)
        .accessibilityAddTraits(.isButton)
        .onHover { isHovered = $0 }
        .animation(Motion.hover, value: isFocused)
        .animation(Motion.hover, value: isHovered)
    }
}

// MARK: - Spell 2: Breathing Status Dot

struct BreathingStatusDot: View {
    let color: Color
    let isLive: Bool
    @State private var dimmed = false
    @ObservedObject private var a11y = MotionAccessibilityObserver.shared

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .opacity(isLive && !a11y.reduceMotion && dimmed ? 0.45 : 1.0)
            .onAppear { startIfNeeded(isLive) }
            .onChange(of: isLive) { _, newValue in
                if newValue {
                    startIfNeeded(true)
                } else {
                    dimmed = false
                }
            }
            .onChange(of: a11y.reduceMotion) { _, reduce in
                if reduce {
                    dimmed = false
                } else if isLive {
                    startIfNeeded(true)
                }
            }
    }

    private func startIfNeeded(_ live: Bool) {
        guard live, !a11y.reduceMotion else {
            dimmed = false
            return
        }
        withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
            dimmed = true
        }
    }
}

// MARK: - Screen Reader Accessibility Announcer

enum AccessibilityAnnouncer {
    static func announce(_ message: String) {
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )
    }
}

// MARK: - Spell 3: Shimmer Skeleton

enum ShimmerClock {
    static let startedAt = Date()
    static let period: TimeInterval = 1.4
}

struct Shimmer: ViewModifier {
    func body(content: Content) -> some View {
        if Motion.reduce {
            content
                .redacted(reason: .placeholder)
        } else {
            TimelineView(.periodic(from: ShimmerClock.startedAt, by: 1.0 / 30.0)) { timeline in
                let elapsed = timeline.date.timeIntervalSince(ShimmerClock.startedAt)
                let unit = elapsed.truncatingRemainder(dividingBy: ShimmerClock.period) / ShimmerClock.period
                let phase = CGFloat(unit) * 3 - 1
                content
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: NaradaTheme.ink.opacity(0.07), location: 0.5),
                                .init(color: .clear, location: 1)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .rotationEffect(.degrees(15))
                        .offset(x: phase * 420)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
    }
}

extension View {
    func shimmer() -> some View {
        modifier(Shimmer())
    }
}

// MARK: - Spell 5: Typewriter Text

struct TypewriterText: View {
    let fullText: String
    let font: Font
    let color: Color
    let charDelay: TimeInterval

    @State private var revealed: Int = 0
    @State private var timer: Timer?
    @ObservedObject private var a11y = MotionAccessibilityObserver.shared

    private static var completedTexts: Set<String> = []

    init(
        fullText: String,
        font: Font = .system(size: 14, weight: .regular),
        color: Color = NaradaTheme.body,
        charDelay: TimeInterval = 0.025
    ) {
        self.fullText = fullText
        self.font = font
        self.color = color
        self.charDelay = charDelay
    }

    private var showImmediately: Bool {
        Motion.reduce || a11y.reduceMotion || Self.completedTexts.contains(fullText)
    }

    private var displayText: String {
        if showImmediately { return fullText }
        return String(fullText.prefix(revealed))
    }

    var body: some View {
        Text(displayText)
            .font(font)
            .foregroundStyle(color)
            .onAppear { syncMotion() }
            .onChange(of: a11y.reduceMotion) { _, _ in syncMotion() }
            .onChange(of: fullText) { _, _ in syncMotion() }
            .onDisappear {
                timer?.invalidate()
                timer = nil
            }
    }

    private func syncMotion() {
        if showImmediately {
            timer?.invalidate()
            timer = nil
            revealed = fullText.count
            return
        }
        revealed = 0
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: charDelay, repeats: true) { t in
            DispatchQueue.main.async {
                if Motion.reduce || MotionAccessibilityObserver.shared.reduceMotion {
                    revealed = fullText.count
                    Self.completedTexts.insert(fullText)
                    t.invalidate()
                    return
                }
                if revealed < fullText.count {
                    revealed += 1
                } else {
                    Self.completedTexts.insert(fullText)
                    t.invalidate()
                }
            }
        }
    }
}
