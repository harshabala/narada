import SwiftUI

// MARK: - neat-annotations (neat-annotations.syabro.com) inspired inline cues
// Pure SwiftUI hand-drawn curved arrows + subtle highlighter marker washes + quiet notes.
// Placed sparingly where pointing straight at an action or risk cue removes friction.

enum AnnotationDirection {
    case n, ne, e, se, s, sw, w, nw
}

enum AnnotationTone {
    case neutral
    case sunset
    case success
    case twilight
    case danger

    var ink: Color {
        switch self {
        case .neutral: return NaradaTheme.muted
        case .sunset: return NaradaTheme.accentSunset
        case .success: return NaradaTheme.success
        case .twilight: return NaradaTheme.twilight
        case .danger: return NaradaTheme.danger
        }
    }

    var markerFill: Color {
        ink.opacity(0.16)
    }

    var markerStroke: Color {
        ink.opacity(0.45)
    }
}

/// Subtle organic curved arrow pointing toward a neighboring control.
struct HandDrawnArrowShape: Shape {
    let direction: AnnotationDirection

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let (start, end, ctrl): (CGPoint, CGPoint, CGPoint) = {
            switch direction {
            case .e:
                return (CGPoint(x: 2, y: h * 0.62), CGPoint(x: w - 3, y: h * 0.44), CGPoint(x: w * 0.48, y: h * 0.16))
            case .w:
                return (CGPoint(x: w - 2, y: h * 0.62), CGPoint(x: 3, y: h * 0.44), CGPoint(x: w * 0.52, y: h * 0.16))
            case .n:
                return (CGPoint(x: w * 0.58, y: h - 2), CGPoint(x: w * 0.42, y: 3), CGPoint(x: w * 0.18, y: h * 0.48))
            case .s:
                return (CGPoint(x: w * 0.42, y: 2), CGPoint(x: w * 0.58, y: h - 3), CGPoint(x: w * 0.82, y: h * 0.52))
            case .ne:
                return (CGPoint(x: 3, y: h - 3), CGPoint(x: w - 3, y: 3), CGPoint(x: w * 0.25, y: h * 0.25))
            case .nw:
                return (CGPoint(x: w - 3, y: h - 3), CGPoint(x: 3, y: 3), CGPoint(x: w * 0.75, y: h * 0.25))
            case .se:
                return (CGPoint(x: 3, y: 3), CGPoint(x: w - 3, y: h - 3), CGPoint(x: w * 0.75, y: h * 0.25))
            case .sw:
                return (CGPoint(x: w - 3, y: 3), CGPoint(x: 3, y: h - 3), CGPoint(x: w * 0.25, y: h * 0.25))
            }
        }()

        var path = Path()
        path.move(to: start)
        path.addQuadCurve(to: end, control: ctrl)

        // Open arrowhead aligned with tangent at end
        let tx = end.x - ctrl.x
        let ty = end.y - ctrl.y
        let angle = atan2(ty, tx)
        let headLen: CGFloat = min(5.5, min(w, h) * 0.42)
        let spread: CGFloat = 0.58

        let left = CGPoint(
            x: end.x - headLen * cos(angle - spread),
            y: end.y - headLen * sin(angle - spread)
        )
        let right = CGPoint(
            x: end.x - headLen * cos(angle + spread),
            y: end.y - headLen * sin(angle + spread)
        )

        path.move(to: left)
        path.addLine(to: end)
        path.addLine(to: right)
        return path
    }
}

/// Marker-highlight pill backing inline callouts (e.g., recommended agent, unconfigured check, risky diff cue).
struct NeatMarker: View {
    let text: String
    var tone: AnnotationTone = .sunset

    var body: some View {
        Text(text)
            .font(NaradaType.legend)
            .foregroundStyle(tone.ink)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                        .fill(tone.markerFill)
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(tone.markerStroke)
                        .frame(height: 1.5)
                        .padding(.horizontal, 3)
                        .offset(y: -1)
                }
            )
            .fixedSize()
    }
}

/// Restrained inline annotation combining a short note and a crisp curved pointer arrow.
struct NeatNote: View {
    let text: String
    var direction: AnnotationDirection = .e
    var tone: AnnotationTone = .neutral
    var arrowLeading: Bool = false

    @State private var drawn = false
    @ObservedObject private var a11y = MotionAccessibilityObserver.shared

    var body: some View {
        HStack(spacing: 4) {
            if arrowLeading {
                arrow
            }
            Text(text)
                .font(NaradaType.meta)
                .foregroundStyle(tone.ink)
                .lineLimit(1)
            if !arrowLeading {
                arrow
            }
        }
        .fixedSize()
        .onAppear {
            if a11y.reduceMotion || Motion.reduce {
                drawn = true
            } else {
                withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.34)) {
                    drawn = true
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var arrow: some View {
        HandDrawnArrowShape(direction: direction)
            .trim(from: 0, to: drawn ? 1 : 0)
            .stroke(tone.ink.opacity(0.75), style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round))
            .frame(width: 22, height: 14)
    }
}
