import AppKit
import SwiftUI

// Shared Stitch design primitives:
// - NaradaInfoTip: clean embedded info icon with calm popover explanation
// - NaradaTimeFormat: Claude/ChatGPT-style readable timestamps
// - NaradaAnimatedBar: load-on-open interactive progress bar respecting Reduce Motion
// - NaradaColumnHeader: aligned table column headers for logs/trails/ledgers

struct NaradaInfoTip: View {
    let text: String
    @State private var isOpen = false
    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            NaradaSound.shared.play(.select)
            isOpen.toggle()
        } label: {
            NaradaIcon(.info, size: 12)
                .foregroundStyle(isOpen ? NaradaTheme.accent : (isHovered ? NaradaTheme.ink : NaradaTheme.muted))
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .help(text)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    NaradaIcon(.info, size: 12)
                        .foregroundStyle(NaradaTheme.accent)
                    Text("Details")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(NaradaTheme.muted)
                }
                Text(text)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.ink)
                    .lineSpacing(3)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 264, alignment: .leading)
            .padding(12)
            .background(NaradaTheme.canvasCard)
            .presentationBackground(NaradaTheme.canvasCard)
            .presentationCompactAdaptation(.popover)
            .environment(\.colorScheme, colorScheme)
        }
    }
}

enum NaradaTimeFormat {
    static func human(_ iso: String?, now: Date = Date()) -> String {
        guard let iso, !iso.isEmpty, let date = LeaseFormatter.parse(iso) else { return "—" }
        return human(date, now: now)
    }

    static func human(_ date: Date, now: Date = Date()) -> String {
        let delta = max(0, now.timeIntervalSince(date))
        if delta < 45 { return "Just now" }
        if delta < 3600 { return "\(Int(delta / 60))m ago" }
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            let f = DateFormatter()
            f.dateFormat = "h:mm a"
            return f.string(from: date)
        }
        if cal.isDateInYesterday(date) {
            let f = DateFormatter()
            f.dateFormat = "'Yesterday' h:mm a"
            return f.string(from: date)
        }
        let f = DateFormatter()
        f.dateFormat = "MMM d, h:mm a"
        return f.string(from: date)
    }
}

struct NaradaAnimatedBar: View {
    let fraction: Double
    var color: Color = NaradaTheme.accent
    var height: CGFloat = 6
    var showThresholdTicks: Bool = false
    @State private var appeared = false

    private var clamped: Double {
        max(0, min(1, fraction))
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let active = (Motion.reduce || appeared) ? clamped : 0
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                    .fill(NaradaTheme.canvasSoft)
                    .frame(height: height)

                RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                    .fill(color)
                    .frame(width: max(clamped > 0 && active > 0 ? height : 0, w * active), height: height)

                if showThresholdTicks {
                    Rectangle()
                        .fill(NaradaTheme.hairlineStrong)
                        .frame(width: 1, height: height)
                        .offset(x: w * 0.50)
                    Rectangle()
                        .fill(NaradaTheme.hairlineStrong)
                        .frame(width: 1, height: height)
                        .offset(x: w * 0.80)
                }
            }
        }
        .frame(height: height)
        .onAppear {
            if Motion.reduce {
                appeared = true
            } else {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
                    appeared = true
                }
            }
        }
        .onChange(of: fraction) { _, _ in
            if !Motion.reduce {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                    appeared = true
                }
            }
        }
    }
}

struct NaradaMetricColumnHeader: View {
    let columns: [(title: String, width: CGFloat?, alignment: Alignment)]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(columns.enumerated()), id: \.offset) { _, col in
                if let width = col.width {
                    Text(col.title)
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                        .frame(width: width, alignment: col.alignment)
                } else {
                    Text(col.title)
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: col.alignment)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(NaradaTheme.chrome)
        .overlay(alignment: .bottom) {
            NaradaHairline(subtle: false)
        }
    }
}

struct NaradaHairlineCard<Content: View>: View {
    var padding: CGFloat = 14
    var cornerRadius: CGFloat = NaradaTheme.radiusCard
    var fill: Color = NaradaTheme.canvasCard
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .naradaSquircle(
                cornerRadius: cornerRadius,
                fill: fill,
                strokeColor: NaradaTheme.adaptiveHairline,
                litTop: true
            )
    }
}

/// Stitch-matched themed dropdown menu replacing default blue macOS Aqua `Picker` pop-up buttons.
struct NaradaSelectMenu<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    var width: CGFloat? = nil
    var accessibilityLabel: String = "Select option"
    @State private var isHovered = false

    private var currentLabel: String {
        options.first(where: { $0.value == selection })?.label ?? "Select…"
    }

    var body: some View {
        ZStack {
            // Visible Stitch-themed select button (never stripped by macOS NSPopUpButton cell)
            HStack(spacing: 8) {
                Text(currentLabel)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                NaradaIcon(.caretUpDown, size: 12)
                    .foregroundStyle(NaradaTheme.muted)
            }
            .padding(.horizontal, 10)
            .frame(height: NaradaTheme.buttonHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                    .fill(isHovered ? NaradaTheme.canvasHover : NaradaTheme.canvasSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                    .strokeBorder(isHovered ? NaradaTheme.adaptiveHairlineStrong : NaradaTheme.adaptiveHairline, lineWidth: 1)
            )
            .allowsHitTesting(false)

            // Native macOS Menu hit-target spanning the entire themed button
            Menu {
                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                    Button {
                        NaradaSound.shared.play(.select)
                        selection = option.value
                    } label: {
                        HStack {
                            Text(option.label)
                            if option.value == selection {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .opacity(0.015)
        }
        .frame(width: width, height: NaradaTheme.buttonHeight)
        .onHover { isHovered = $0 }
        .animation(Motion.hover, value: isHovered)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(currentLabel)
    }
}

/// Stitch pill switch toggle style (32×18 track, 14×14 thumb, respecting Reduce Motion).
struct NaradaSwitchToggleStyle: ToggleStyle {
    var trailingAligned: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        NaradaSwitchToggleView(configuration: configuration, trailingAligned: trailingAligned)
    }
}

private struct NaradaSwitchToggleView: View {
    let configuration: ToggleStyleConfiguration
    let trailingAligned: Bool
    @Environment(\.isEnabled) private var isEnabled: Bool
    @State private var isHovered = false

    private var switchAnimation: Animation? {
        Motion.reduce ? nil : .spring(response: 0.24, dampingFraction: 0.78)
    }

    var body: some View {
        HStack(spacing: 10) {
            configuration.label
            if trailingAligned {
                Spacer(minLength: 12)
            }
            ZStack {
                Capsule(style: .continuous)
                    .fill(configuration.isOn ? NaradaTheme.accent : NaradaTheme.canvasSoft)
                    .frame(width: 32, height: 18)
                Capsule(style: .continuous)
                    .strokeBorder(
                        configuration.isOn
                            ? Color.clear
                            : (isHovered ? NaradaTheme.adaptiveHairlineStrong : NaradaTheme.adaptiveHairline),
                        lineWidth: 1
                    )
                    .frame(width: 32, height: 18)
                Circle()
                    .fill(configuration.isOn ? NaradaTheme.onAccent : NaradaTheme.muted)
                    .frame(width: 14, height: 14)
                    .offset(x: configuration.isOn ? 7 : -7)
            }
            .animation(switchAnimation, value: configuration.isOn)
            .opacity(isEnabled ? 1.0 : 0.45)
        }
        .frame(maxWidth: trailingAligned ? .infinity : nil, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            guard isEnabled else { return }
            if let animation = switchAnimation {
                withAnimation(animation) {
                    configuration.isOn.toggle()
                }
            } else {
                configuration.isOn.toggle()
            }
        }
        .animation(Motion.hover, value: isHovered)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

/// Top-level sidebar navigation section (Stitch v2: Projects · Digest · Skills · Logs).
enum HubNavSection: String, CaseIterable, Identifiable {
    case projects = "Projects"
    case digest = "Digest"
    case skills = "Skills"
    case logs = "Logs"
    var id: String { rawValue }

    var icon: NaradaIconName {
        switch self {
        case .projects: return .folder
        case .digest: return .shareNetwork
        case .skills: return .code
        case .logs: return .scroll
        }
    }
}

/// Per-project Stitch v2 workspace tabs (9 tabs aligned 1:1 with ⌘1–⌘9; keeps HubTab untouched for HubTabTests!).
enum HubWorkspaceTab: String, CaseIterable, Identifiable {
    case live = "Live"
    case attention = "Attention"
    case activity = "Activity"
    case story = "Story"
    case recipes = "Recipes"
    case memory = "Memory"
    case usage = "Usage"
    case capacity = "Capacity"
    case settings = "Settings"
    var id: String { rawValue }

    // Backward-compatibility aliases
    static let pipeline: HubWorkspaceTab = .usage
    static let overview: HubWorkspaceTab = .story

    var icon: NaradaIconName {
        switch self {
        case .live: return .broadcast
        case .attention: return .shieldWarning
        case .activity: return .pulse
        case .story: return .clockCounterClockwise
        case .recipes: return .listChecks
        case .memory: return .brain
        case .usage: return .waveform
        case .capacity: return .gauge
        case .settings: return .gearSix
        }
    }

    var shortcutDigit: Character? {
        switch self {
        case .live: return "1"
        case .attention: return "2"
        case .activity: return "3"
        case .story: return "4"
        case .recipes: return "5"
        case .memory: return "6"
        case .usage: return "7"
        case .capacity: return "8"
        case .settings: return "9"
        }
    }
}

/// Locked geometry constraints from Google Stitch DESIGN.md.
enum NaradaLayout {
    static let hubDefaultWidth: CGFloat = 1280
    static let hubDefaultHeight: CGFloat = 884
    static let hubMinWidth: CGFloat = 1040
    static let hubMinHeight: CGFloat = 680
    static let hubMaxWidth: CGFloat = 1440
    static let hubMaxHeight: CGFloat = 960
    static let sidebarWidth: CGFloat = 248
    static let contentMaxWidth: CGFloat = 980
    static let contentHorizontalPadding: CGFloat = 28
    static let popoverWidth: CGFloat = 420
    static let popoverHeight: CGFloat = 600
    static let profilePopoverWidth: CGFloat = 340
    static let profilePopoverHeight: CGFloat = 360
    static let welcomeCardWidth: CGFloat = 680
}

/// Loads theme-matched kartal app icon artwork (`NaradaKartalIconDark.png` / `NaradaKartalIconLight.png`),
/// falling back cleanly to `NaradaKartalIcon.png` or vector `VeenaMark` if missing in unit tests.
enum NaradaArtwork {
    private static func loadPNG(name: String) -> NSImage? {
        if let url = Bundle.main.url(forResource: name, withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        let fallbackPaths = [
            "\(NaradaPaths.repoRoot)/menubar/Resources/\(name)-512.png",
            "\(NaradaPaths.repoRoot)/menubar/Resources/\(name).png",
            "\(NSHomeDirectory())/Applications/Narada.app/Contents/Resources/\(name).png",
            "/Applications/Narada.app/Contents/Resources/\(name).png",
        ]
        for path in fallbackPaths {
            if FileManager.default.fileExists(atPath: path), let img = NSImage(contentsOfFile: path) {
                return img
            }
        }
        return nil
    }

    static let kartalImage: NSImage? = loadPNG(name: "NaradaKartalIcon")
    static let kartalDarkImage: NSImage? = loadPNG(name: "NaradaKartalIconDark") ?? kartalImage
    static let kartalLightImage: NSImage? = loadPNG(name: "NaradaKartalIconLight") ?? kartalImage
}

struct KartalAppIcon: View {
    var size: CGFloat = 22
    var cornerRadius: CGFloat? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let radius = cornerRadius ?? max(NaradaTheme.radiusSm, size * 0.24)
        let image = (colorScheme == .dark ? NaradaArtwork.kartalDarkImage : NaradaArtwork.kartalLightImage)
            ?? NaradaArtwork.kartalImage
        if let img = image {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 0.75)
                )
                .accessibilityHidden(true)
        } else {
            VeenaMark(size: size)
        }
    }
}

/// Subtle geometric kartal-clappers + converging harmonic threads emblem
/// used across Empty States, Resolved Attention banners, Welcome Wizard, and About.
struct KartalHarmonicEmblem: View {
    var size: CGFloat = 44
    var tint: Color = NaradaTheme.accent

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let cx = w * 0.5
            let cy = h * 0.5

            // Converging harmonic threads
            let threadPaths: [(CGPoint, CGPoint, CGPoint)] = [
                (CGPoint(x: w * 0.14, y: h * 0.30), CGPoint(x: cx, y: h * 0.18), CGPoint(x: w * 0.86, y: h * 0.30)),
                (CGPoint(x: w * 0.14, y: h * 0.70), CGPoint(x: cx, y: h * 0.82), CGPoint(x: w * 0.86, y: h * 0.70)),
                (CGPoint(x: w * 0.18, y: h * 0.50), CGPoint(x: cx, y: cy), CGPoint(x: w * 0.82, y: h * 0.50)),
            ]
            for (p0, ctrl, p1) in threadPaths {
                var tp = Path()
                tp.move(to: p0)
                tp.addQuadCurve(to: p1, control: ctrl)
                ctx.stroke(tp, with: .color(tint.opacity(0.45)), style: StrokeStyle(lineWidth: max(1, w * 0.028), lineCap: .round))
            }

            // Left kartal clapper bar
            let barW = w * 0.14
            let barH = h * 0.56
            let leftBar = RoundedRectangle(cornerRadius: barW * 0.45, style: .continuous)
                .path(in: CGRect(x: w * 0.16, y: (h - barH) * 0.5, width: barW, height: barH))
            ctx.stroke(leftBar, with: .color(NaradaTheme.ink.opacity(0.85)), lineWidth: max(1.1, w * 0.032))

            // Right kartal clapper bar
            let rightBar = RoundedRectangle(cornerRadius: barW * 0.45, style: .continuous)
                .path(in: CGRect(x: w * 0.84 - barW, y: (h - barH) * 0.5, width: barW, height: barH))
            ctx.stroke(rightBar, with: .color(NaradaTheme.ink.opacity(0.85)), lineWidth: max(1.1, w * 0.032))

            // Center diamond resonance node (Bindu)
            let d = w * 0.13
            var diamond = Path()
            diamond.move(to: CGPoint(x: cx, y: cy - d))
            diamond.addLine(to: CGPoint(x: cx + d, y: cy))
            diamond.addLine(to: CGPoint(x: cx, y: cy + d))
            diamond.addLine(to: CGPoint(x: cx - d, y: cy))
            diamond.closeSubpath()
            ctx.fill(diamond, with: .color(tint))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Gentle animated harmonic wave strip inspired by Stitch `theme.css` `.narada-wav-track`.
/// Automatically pauses when Reduce Motion is enabled.
struct HarmonicWaveStrip: View {
    var height: CGFloat = 20
    var tint: Color = NaradaTheme.accent
    @ObservedObject private var a11y = MotionAccessibilityObserver.shared

    var body: some View {
        TimelineView(.animation(paused: a11y.reduceMotion || Motion.reduce)) { timeline in
            let t = (a11y.reduceMotion || Motion.reduce) ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
            let phase1 = t * 0.52
            let phase2 = t * 0.34 + 1.4
            Canvas { ctx, sz in
                let w = sz.width
                let h = sz.height
                let mid = h * 0.5
                func drawWave(phase: Double, amp: Double, freq: Double, opacity: Double, lw: CGFloat) {
                    var p = Path()
                    let step = max(2.0, Double(w) / 64.0)
                    var x = 0.0
                    while x <= Double(w) {
                        let nx = x / max(1, Double(w))
                        let env = sin(nx * .pi)
                        let y = Double(mid) + sin(nx * .pi * 2 * freq - phase) * amp * env
                        if x == 0 { p.move(to: CGPoint(x: x, y: y)) }
                        else { p.addLine(to: CGPoint(x: x, y: y)) }
                        x += step
                    }
                    ctx.stroke(p, with: .color(tint.opacity(opacity)), style: StrokeStyle(lineWidth: lw, lineCap: .round))
                }
                drawWave(phase: phase1, amp: Double(h) * 0.32, freq: 2.2, opacity: 0.45, lw: 1.2)
                drawWave(phase: phase2, amp: Double(h) * 0.22, freq: 3.1, opacity: 0.24, lw: 1.0)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
