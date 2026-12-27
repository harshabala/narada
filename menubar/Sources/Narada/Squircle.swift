import SwiftUI

// MARK: - Lisse (corne.rs) continuous squircle surfaces, concentric nested radii & lit top hairlines

/// Continuous superellipse surface with an optional top-lit specular hairline border.
struct SquircleSurfaceModifier: ViewModifier {
    var cornerRadius: CGFloat
    var fill: Color
    var strokeColor: Color?
    var litTop: Bool
    var shadow: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let border = strokeColor ?? NaradaTheme.adaptiveHairline
        content
            .background(fill, in: shape)
            .clipShape(shape)
            .overlay {
                // Keep a crisp, uniform 1px hairline on all four sides (never fade the top border in Light Mode).
                shape.strokeBorder(border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(
                color: shadow ? Color.black.opacity(0.32) : .clear,
                radius: shadow ? 18 : 0,
                y: shadow ? 7 : 0
            )
    }
}

/// Dark continuous-squircle text input replacing stock macOS Aqua `.roundedBorder` fields.
struct NaradaInputFieldModifier: ViewModifier {
    var focused: Bool
    var height: CGFloat
    var cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .textFieldStyle(.plain)
            .foregroundStyle(NaradaTheme.ink)
            .padding(.horizontal, 10)
            .frame(height: height)
            .background(NaradaTheme.canvasSoft, in: shape)
            .overlay(
                shape.strokeBorder(
                    focused ? NaradaTheme.accent.opacity(0.65) : NaradaTheme.adaptiveHairline,
                    lineWidth: focused ? 1.5 : 1
                )
            )
            .animation(Motion.hover, value: focused)
    }
}

/// Quiet section header with a hairline extending cleanly to the trailing edge (Linear / Maya floor craft).
struct NaradaQuietSectionHeader<Accessory: View>: View {
    let title: String
    var count: Int? = nil
    var caption: String? = nil
    @ViewBuilder let accessory: () -> Accessory

    init(title: String, count: Int? = nil, caption: String? = nil, @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() }) {
        self.title = title
        self.count = count
        self.caption = caption
        self.accessory = accessory
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                Text(title)
                    .font(NaradaType.sectionLarge)
                    .foregroundStyle(NaradaTheme.ink)
                    .accessibilityAddTraits(.isHeader)

                if let count {
                    Text("\(count)")
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.faint)
                }

                Rectangle()
                    .fill(NaradaTheme.adaptiveHairlineSubtle)
                    .frame(height: 1)

                accessory()
            }

            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Compact keycap hint rendered as a crisp concentric squircle (Linear / Raycast / Cursor craft).
struct NaradaKeycap: View {
    let label: String

    var body: some View {
        Text(label)
            .font(NaradaType.monoSmall)
            .foregroundStyle(NaradaTheme.muted)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 18)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                    .fill(NaradaTheme.canvasSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                    .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
            )
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// Subtle inline command-copy chip (monospaced CLI command + Phosphor copy icon + tactile sound feedback).
struct NaradaCommandChip: View {
    let command: String
    var help: String? = nil
    @State private var copied = false
    @State private var hovering = false

    var body: some View {
        Button {
            NSPasteboard.copyText(command)
            NaradaSound.shared.play(.copy)
            withAnimation(Motion.micro) { copied = true }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                withAnimation(Motion.micro) { copied = false }
            }
        } label: {
            HStack(spacing: 5) {
                NaradaIcon(copied ? .check : .copy, size: NaradaIconSize.small)
                    .foregroundStyle(copied ? NaradaTheme.success : NaradaTheme.muted)
                Text(copied ? "Copied" : command)
                    .font(NaradaType.monoSmall)
                    .foregroundStyle(copied ? NaradaTheme.success : (hovering ? NaradaTheme.ink : NaradaTheme.body))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm + 1, style: .continuous)
                    .fill(copied ? NaradaTheme.success.opacity(0.12) : (hovering ? NaradaTheme.canvasHover : NaradaTheme.canvasSoft))
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm + 1, style: .continuous)
                    .strokeBorder(copied ? NaradaTheme.success.opacity(0.35) : NaradaTheme.adaptiveHairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm + 1, style: .continuous))
        }
        .buttonStyle(TactileButtonStyle(scale: 0.96))
        .onHover { hovering = $0 }
        .help(help ?? "Copy \(command)")
        .accessibilityLabel(copied ? "Copied \(command)" : "Copy command \(command)")
        .animation(Motion.hover, value: hovering)
    }
}

/// Concise status capsule (dot + words, never color alone, >= 4.5:1 contrast).
struct NaradaStatusCapsule: View {
    let text: String
    let color: Color
    var showDot: Bool = true
    var live: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            if showDot {
                BreathingStatusDot(color: color, isLive: live)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(NaradaType.legend)
                .foregroundStyle(color)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(color.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.24), lineWidth: 1))
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// Reusable horizontal hairline divider matching our dark obsidian ramp.
struct NaradaHairline: View {
    var subtle: Bool = false
    var body: some View {
        Rectangle()
            .fill(subtle ? NaradaTheme.adaptiveHairlineSubtle : NaradaTheme.adaptiveHairline)
            .frame(height: 1)
    }
}

extension View {
    func naradaSquircle(
        cornerRadius: CGFloat = NaradaTheme.radiusCard,
        fill: Color = NaradaTheme.canvasCard,
        strokeColor: Color? = nil,
        litTop: Bool = false,
        shadow: Bool = false
    ) -> some View {
        modifier(
            SquircleSurfaceModifier(
                cornerRadius: cornerRadius,
                fill: fill,
                strokeColor: strokeColor,
                litTop: litTop,
                shadow: shadow
            )
        )
    }

    func naradaInputField(
        focused: Bool = false,
        height: CGFloat = 30,
        cornerRadius: CGFloat = NaradaTheme.radiusChrome
    ) -> some View {
        modifier(NaradaInputFieldModifier(focused: focused, height: height, cornerRadius: cornerRadius))
    }
}
