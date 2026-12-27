import AppKit
import SwiftUI

// MARK: - Glisse-inspired Liquid Glass surfaces (floating chrome only)
// Uses native macOS 26 Liquid Glass (`glassEffect`) when available, with a
// calibrated translucent dark material + specular top rim fallback on macOS 14–25.
// Never stack glass-on-glass inside flat list cards.

enum NaradaGlassStyle {
    case regular
    case interactive
    case tinted(Color)
    case bar
}

struct NaradaGlassModifier: ViewModifier {
    var cornerRadius: CGFloat
    var style: NaradaGlassStyle
    var drawRim: Bool
    var elevated: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency {
            content
                .background(NaradaTheme.canvasSoft, in: shape)
                .overlay(rimOverlay(shape: shape))
                .shadow(color: elevated ? Color.black.opacity(0.45) : .clear, radius: elevated ? 18 : 0, y: elevated ? 8 : 0)
        } else if #available(macOS 26.0, *) {
            content
                .background {
                    // Subtle obsidian tint beneath native refraction so contrast stays >= 4.5:1 on dark content
                    shape.fill(tintFill)
                }
                .glassEffect(resolvedGlass, in: shape)
                .overlay(rimOverlay(shape: shape))
                .shadow(color: elevated ? Color.black.opacity(0.42) : .clear, radius: elevated ? 22 : 0, y: elevated ? 10 : 0)
        } else {
            content
                .background {
                    ZStack {
                        GlassBackdropView(material: backdropMaterial)
                            .clipShape(shape)
                        shape.fill(tintFill)
                    }
                }
                .overlay(rimOverlay(shape: shape))
                .shadow(color: elevated ? Color.black.opacity(0.44) : .clear, radius: elevated ? 20 : 0, y: elevated ? 9 : 0)
        }
    }

    @available(macOS 26.0, *)
    private var resolvedGlass: Glass {
        switch style {
        case .regular:
            return .regular
        case .interactive:
            return .regular.interactive()
        case .tinted(let color):
            return .regular.tint(color.opacity(0.18))
        case .bar:
            return .regular
        }
    }

    private var tintFill: Color {
        switch style {
        case .tinted(let color):
            return color.opacity(0.11)
        case .bar:
            return NaradaTheme.canvasCard.opacity(0.78)
        case .regular, .interactive:
            return NaradaTheme.canvasSoft.opacity(0.66)
        }
    }

    private var backdropMaterial: NSVisualEffectView.Material {
        switch style {
        case .bar: return .hudWindow
        case .regular, .interactive, .tinted: return .popover
        }
    }

    @ViewBuilder
    private func rimOverlay(shape: RoundedRectangle) -> some View {
        if drawRim {
            shape.strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(0.20), location: 0.0),
                        .init(color: Color.white.opacity(0.08), location: 0.42),
                        .init(color: Color.white.opacity(0.04), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            )
            .allowsHitTesting(false)
        }
    }
}

/// Capsule Liquid Glass helper for compact floating badges, chips, and toast pills.
struct NaradaGlassCapsuleModifier: ViewModifier {
    var interactive: Bool
    var tint: Color?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(NaradaTheme.canvasSoft, in: Capsule())
                .overlay(Capsule().strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1))
        } else if #available(macOS 26.0, *) {
            let base: Glass = tint.map { .regular.tint($0.opacity(0.18)) } ?? .regular
            content
                .background {
                    Capsule().fill((tint ?? NaradaTheme.canvasSoft).opacity(tint == nil ? 0.56 : 0.14))
                }
                .glassEffect(interactive ? base.interactive() : base, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.22), Color.white.opacity(0.06)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
                )
        } else {
            content
                .background {
                    ZStack {
                        GlassBackdropView(material: .popover).clipShape(Capsule())
                        Capsule().fill((tint ?? NaradaTheme.canvasSoft).opacity(tint == nil ? 0.65 : 0.18))
                    }
                }
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.20), Color.white.opacity(0.06)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
                )
        }
    }
}

/// Native group container so sibling Liquid Glass pills refract & morph together cleanly on macOS 26+.
struct NaradaGlassGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

/// Internal behind-content AppKit translucency bridge for macOS 14–25 fallback.
private struct GlassBackdropView: NSViewRepresentable {
    var material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .withinWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
    }
}

extension View {
    func naradaGlass(
        cornerRadius: CGFloat = NaradaTheme.radiusCard,
        style: NaradaGlassStyle = .regular,
        drawRim: Bool = true,
        elevated: Bool = false
    ) -> some View {
        modifier(NaradaGlassModifier(cornerRadius: cornerRadius, style: style, drawRim: drawRim, elevated: elevated))
    }

    func naradaGlassCapsule(interactive: Bool = false, tint: Color? = nil) -> some View {
        modifier(NaradaGlassCapsuleModifier(interactive: interactive, tint: tint))
    }
}
