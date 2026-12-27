import AppKit
import SwiftUI

// MARK: - super-hover (super-hover.danielpetho.com) inspired scroll-accurate hover tracking
// Native SwiftUI `.onHover` drops or freezes highlights when scrolling under a stationary cursor.
// This coordinator tracks window-space pointer position across BOTH mouse moves and scroll wheel
// events, hit-testing registered item rects inside a named coordinate space every interaction tick.

struct SuperHoverFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

@MainActor
final class SuperHoverCoordinator: ObservableObject {
    @Published var hoveredId: String? = nil

    private var frames: [String: CGRect] = [:]
    private var containerFrameInWindow: CGRect = .zero
    private var lastPointerInWindow: CGPoint? = nil
    private var localMonitor: Any?
    private weak var hostWindow: NSWindow?
    private var pendingHitTest = false

    func updateFrames(_ newFrames: [String: CGRect]) {
        frames = newFrames
        scheduleHitTest()
    }

    func updateContainerFrame(_ frame: CGRect) {
        containerFrameInWindow = frame
        scheduleHitTest()
    }

    func attach(window: NSWindow?) {
        guard hostWindow !== window || localMonitor == nil else { return }
        detach()
        hostWindow = window
        guard window != nil else { return }
        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .scrollWheel, .leftMouseDragged, .mouseExited]
        ) { [weak self] event in
            guard let self else { return event }
            if event.type == .mouseExited {
                if self.hoveredId != nil {
                    self.hoveredId = nil
                }
                self.lastPointerInWindow = nil
                return event
            }
            if let win = self.hostWindow, event.window === win || event.type == .scrollWheel {
                // Convert current mouse location to SwiftUI window coordinates (top-left origin)
                let screenPoint = NSEvent.mouseLocation
                let winRect = win.convertFromScreen(NSRect(origin: screenPoint, size: .zero))
                let contentHeight = win.contentView?.bounds.height ?? win.frame.height
                let swiftPoint = CGPoint(x: winRect.origin.x, y: contentHeight - winRect.origin.y)
                self.lastPointerInWindow = swiftPoint
                self.scheduleHitTest()
            }
            return event
        }
    }

    func detach() {
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        hostWindow = nil
    }

    private func scheduleHitTest() {
        guard !pendingHitTest else { return }
        pendingHitTest = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pendingHitTest = false
            self.performHitTest()
        }
    }

    private func performHitTest() {
        guard let point = lastPointerInWindow else { return }
        // First ensure pointer is inside the visible container viewport (clipped scroll area)
        guard containerFrameInWindow.contains(point) else {
            if hoveredId != nil { hoveredId = nil }
            return
        }
        // Check innermost matching frame (smallest area wins on nesting)
        let localPoint = CGPoint(x: point.x - containerFrameInWindow.minX, y: point.y - containerFrameInWindow.minY)
        var bestId: String? = nil
        var bestArea = CGFloat.greatestFiniteMagnitude
        for (id, rect) in frames {
            if rect.contains(localPoint) || rect.contains(point) {
                let area = rect.width * rect.height
                if area < bestArea {
                    bestArea = area
                    bestId = id
                }
            }
        }
        if hoveredId != bestId {
            withAnimation(Motion.glide) {
                hoveredId = bestId
            }
        }
    }

    deinit {
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
        }
    }
}

private struct SuperHoverCoordinatorKey: EnvironmentKey {
    static let defaultValue: SuperHoverCoordinator? = nil
}

extension EnvironmentValues {
    var superHoverCoordinator: SuperHoverCoordinator? {
        get { self[SuperHoverCoordinatorKey.self] }
        set { self[SuperHoverCoordinatorKey.self] = newValue }
    }
}

/// Captures the hosting NSWindow so the coordinator monitors pointer & scroll events accurately.
private struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            onWindow(view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            onWindow(nsView.window)
        }
    }
}

/// Container enabling scroll-accurate continuous hover tracking for all nested `.superHoverItem(id:)` rows.
struct SuperHoverRegion<Content: View>: View {
    @StateObject private var coordinator = SuperHoverCoordinator()
    let coordinateSpaceName: String
    @ViewBuilder let content: (String?) -> Content

    init(name: String = "superHover", @ViewBuilder content: @escaping (String?) -> Content) {
        self.coordinateSpaceName = name
        self.content = content
    }

    var body: some View {
        content(coordinator.hoveredId)
            .coordinateSpace(name: coordinateSpaceName)
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { coordinator.updateContainerFrame(geo.frame(in: .global)) }
                        .onChange(of: geo.frame(in: .global)) { _, frame in
                            coordinator.updateContainerFrame(frame)
                        }
                }
            )
            .background(WindowAccessor { window in
                coordinator.attach(window: window)
            })
            .onPreferenceChange(SuperHoverFramesKey.self) { frames in
                coordinator.updateFrames(frames)
            }
            .environment(\.superHoverCoordinator, coordinator)
            .onDisappear {
                coordinator.detach()
            }
    }
}

/// Registers a row's live geometry in the enclosing `SuperHoverRegion` coordinate space.
struct SuperHoverItemModifier: ViewModifier {
    let id: String
    let spaceName: String

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: SuperHoverFramesKey.self,
                        value: [id: geo.frame(in: .named(spaceName))]
                    )
                }
            )
    }
}

extension View {
    func superHoverItem(id: String, in spaceName: String = "superHover") -> some View {
        modifier(SuperHoverItemModifier(id: id, spaceName: spaceName))
    }
}
