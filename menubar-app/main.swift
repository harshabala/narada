import AppKit
import Foundation
import QuartzCore

// MARK: - Cursor Design System Tokens (from DESIGN.md)

extension NSColor {
    convenience init(hex: String, alpha: CGFloat = 1.0) {
        var cString: String = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if cString.hasPrefix("#") {
            cString.remove(at: cString.startIndex)
        }
        if cString.count != 6 {
            self.init(white: 0.5, alpha: alpha)
            return
        }
        var rgbValue: UInt64 = 0
        Scanner(string: cString).scanHexInt64(&rgbValue)
        self.init(
            red: CGFloat((rgbValue & 0xFF0000) >> 16) / 255.0,
            green: CGFloat((rgbValue & 0x00FF00) >> 8) / 255.0,
            blue: CGFloat(rgbValue & 0x0000FF) / 255.0,
            alpha: alpha
        )
    }

    var isDark: Bool {
        guard let rgb = usingColorSpace(.deviceRGB) else { return true }
        let lum = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
        return lum < 0.5
    }
}

struct CursorTheme {
    // Brand & CTAs (Strictly reserved for primary CTAs and brand wordmark)
    static let primary = NSColor(hex: "#f54e00")          // Cursor Orange
    static let primaryActive = NSColor(hex: "#d04200")    // Cursor Orange Pressed
    static let onPrimary = NSColor.white                  // White text on primary
    static let inkOnPastel = NSColor(hex: "#26251e")      // Dark ink for pastel pills

    // AI Timeline Pastels (Signature Cursor Agent stages per DESIGN.md)
    static let timelineThinking = NSColor(hex: "#dfa88f") // Peach
    static let timelineGrep = NSColor(hex: "#9fc9a2")     // Mint
    static let timelineRead = NSColor(hex: "#9fbbe0")     // Pastel Blue
    static let timelineEdit = NSColor(hex: "#c0a8dd")     // Lavender
    static let timelineDone = NSColor(hex: "#c08532")     // Warm Gold
    static let semanticSuccess = NSColor(hex: "#1f8a65")  // Emerald (System indicator)
    static let semanticError = NSColor(hex: "#cf2d56")    // Crimson

    // Dynamic Light / Dark Surfaces & Inks
    static var ink: NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(hex: "#f7f7f4")
                : NSColor(hex: "#26251e")
        }
    }

    static var body: NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(hex: "#a6a49c")
                : NSColor(hex: "#5a5852")
        }
    }

    static var muted: NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(hex: "#75736b")
                : NSColor(hex: "#807d72")
        }
    }

    static var canvas: NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(hex: "#161614")
                : NSColor(hex: "#f7f7f4")
        }
    }

    static var cardBg: NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(hex: "#1f1f1d")
                : NSColor(hex: "#ffffff")
        }
    }

    static var cardBgHover: NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(hex: "#272724")
                : NSColor(hex: "#fafaf7")
        }
    }

    static var hairline: NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(hex: "#2e2e2a")
                : NSColor(hex: "#e6e5e0")
        }
    }

    static var hairlineStrong: NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(hex: "#3d3c36")
                : NSColor(hex: "#cfcdc4")
        }
    }

    static var surfaceStrong: NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(hex: "#2b2a26")
                : NSColor(hex: "#ebe9e2")
        }
    }

    // Font Helpers
    static func sans(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: weight)
    }

    static func mono(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        if let jb = NSFont(name: "JetBrains Mono", size: size) ?? NSFont(name: "JetBrainsMono-Regular", size: size) {
            return jb
        }
        if let sfMono = NSFont(name: "SF Mono", size: size) {
            return sfMono
        }
        return NSFont.monospacedSystemFont(ofSize: size, weight: weight)
    }
}

// MARK: - Appearance Aware Base Layer View (Fixes CALayer CGColor Caching Trap)

class AppearanceAwareView: NSView {
    override var wantsUpdateLayer: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        layer?.setNeedsDisplay()
        updateLayer()
    }
}

// MARK: - Models

enum ProjectStatus: String, Equatable {
    case inProgress = "in_progress"
    case completed = "completed"
    case blocked = "blocked"
    case needsReview = "needs_review"
    case planning = "planning"
    case unknown = "unknown"

    var label: String {
        switch self {
        case .inProgress: return "EDITING"
        case .completed: return "DONE"
        case .blocked: return "BLOCKED"
        case .needsReview: return "READING"
        case .planning: return "THINKING"
        case .unknown: return "IDLE"
        }
    }

    var color: NSColor {
        switch self {
        case .inProgress: return CursorTheme.timelineEdit
        case .completed: return CursorTheme.semanticSuccess
        case .blocked: return CursorTheme.semanticError
        case .needsReview: return CursorTheme.timelineRead
        case .planning: return CursorTheme.timelineThinking
        case .unknown: return CursorTheme.muted
        }
    }

    var sfSymbol: String {
        switch self {
        case .inProgress: return "pencil.line"
        case .completed: return "checkmark.circle.fill"
        case .blocked: return "exclamationmark.triangle.fill"
        case .needsReview: return "eye.fill"
        case .planning: return "brain.head.profile"
        case .unknown: return "circle.dashed"
        }
    }
}

struct ProjectItem: Equatable {
    let name: String
    let status: ProjectStatus
    let lastAgent: String
    let lastUpdated: String
    let activeFocus: String
    let handoffTarget: String?

    static func == (lhs: ProjectItem, rhs: ProjectItem) -> Bool {
        lhs.name == rhs.name &&
        lhs.status == rhs.status &&
        lhs.lastAgent == rhs.lastAgent &&
        lhs.lastUpdated == rhs.lastUpdated &&
        lhs.activeFocus == rhs.activeFocus &&
        lhs.handoffTarget == rhs.handoffTarget
    }
}

// MARK: - Data & Process Store

final class ProjectStore {
    static let shared = ProjectStore()

    let vaultPath = "/Users/harshabalakrishnan/Library/Mobile Documents/iCloud~md~obsidian/Documents"
    let projectsPath = "/Users/harshabalakrishnan/Library/Mobile Documents/iCloud~md~obsidian/Documents/My Projects"
    let bunPath = "/Users/harshabalakrishnan/.bun/bin/bun"
    let serverScriptPath = "/Users/harshabalakrishnan/.config/obsidian-pm-mcp/http-server.ts"

    private(set) var isBridgeRunning = false
    private var bridgeProcess: Process?
    private let ioQueue = DispatchQueue(label: "com.obsidianpm.io", qos: .userInitiated)

    func startBridge() {
        guard !isBridgeRunning else { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bunPath)
        proc.arguments = ["run", serverScriptPath]

        var env = ProcessInfo.processInfo.environment
        env["OBSIDIAN_VAULT_PATH"] = vaultPath
        proc.environment = env

        proc.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.isBridgeRunning = false
                NotificationCenter.default.post(name: .projectsDidUpdate, object: nil)
            }
        }

        do {
            try proc.run()
            bridgeProcess = proc
            isBridgeRunning = true
        } catch {
            print("Failed to start bridge: \(error)")
            isBridgeRunning = false
        }
    }

    func stopBridge() {
        if let proc = bridgeProcess, proc.isRunning {
            proc.terminate()
        }
        bridgeProcess = nil
        isBridgeRunning = false
    }

    func toggleBridge() {
        if isBridgeRunning {
            stopBridge()
        } else {
            startBridge()
        }
    }

    /// Asynchronous, non-blocking background file I/O for iCloud Drive
    func loadProjectsAsync(completion: @escaping ([ProjectItem]) -> Void) {
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let fm = FileManager.default
            guard let items = try? fm.contentsOfDirectory(atPath: self.projectsPath) else {
                DispatchQueue.main.async { completion([]) }
                return
            }

            var result: [ProjectItem] = []
            for item in items where !item.hasPrefix(".") {
                let itemPath = "\(self.projectsPath)/\(item)"
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: itemPath, isDirectory: &isDir), isDir.boolValue {
                    let dashPath = "\(itemPath)/01-Dashboard.md"
                    let handoffPath = "\(itemPath)/02-Handoff.md"

                    var rawStatus = "planning"
                    var lastUpdated = "Just now"
                    var lastAgent = "PM"
                    var activeFocus = "No active focus"
                    var handoffTarget: String? = nil

                    if let content = try? String(contentsOfFile: dashPath, encoding: .utf8) {
                        if let m = content.range(of: "status:\\s*\"?([^\n\r\"]+)\"?", options: .regularExpression) {
                            let match = String(content[m])
                            rawStatus = match.replacingOccurrences(of: "status:", with: "")
                                .replacingOccurrences(of: "\"", with: "")
                                .trimmingCharacters(in: .whitespaces)
                        }
                        if let m = content.range(of: "last_updated:\\s*\"?([^\n\r\"]+)\"?", options: .regularExpression) {
                            let match = String(content[m])
                            lastUpdated = match.replacingOccurrences(of: "last_updated:", with: "")
                                .replacingOccurrences(of: "\"", with: "")
                                .trimmingCharacters(in: .whitespaces)
                        }
                        if let m = content.range(of: "last_agent:\\s*\"?([^\n\r\"]+)\"?", options: .regularExpression) {
                            let match = String(content[m])
                            lastAgent = match.replacingOccurrences(of: "last_agent:", with: "")
                                .replacingOccurrences(of: "\"", with: "")
                                .trimmingCharacters(in: .whitespaces)
                        }
                        if let focusRange = content.range(of: "## 🎯 Active Focus\n([^\n\r]+)", options: .regularExpression) {
                            let match = String(content[focusRange])
                            activeFocus = match.replacingOccurrences(of: "## 🎯 Active Focus\n", with: "")
                                .trimmingCharacters(in: .whitespaces)
                        }
                    }

                    if let handoffContent = try? String(contentsOfFile: handoffPath, encoding: .utf8) {
                        if let m = handoffContent.range(of: "to_agent:\\s*\"?([^\n\r\"]+)\"?", options: .regularExpression) {
                            let match = String(handoffContent[m])
                            handoffTarget = match.replacingOccurrences(of: "to_agent:", with: "")
                                .replacingOccurrences(of: "\"", with: "")
                                .trimmingCharacters(in: .whitespaces)
                        }
                    }

                    let status = ProjectStatus(rawValue: rawStatus.lowercased()) ?? .unknown
                    result.append(
                        ProjectItem(
                            name: item,
                            status: status,
                            lastAgent: lastAgent,
                            lastUpdated: lastUpdated,
                            activeFocus: activeFocus,
                            handoffTarget: handoffTarget
                        )
                    )
                }
            }

            let sorted = result.sorted { a, b in
                if a.status == .inProgress && b.status != .inProgress { return true }
                if b.status == .inProgress && a.status != .inProgress { return false }
                return a.name.lowercased() < b.name.lowercased()
            }

            DispatchQueue.main.async {
                completion(sorted)
            }
        }
    }

    func copyContext(for projectName: String) {
        let dir = "\(projectsPath)/\(projectName)"
        let prd = (try? String(contentsOfFile: "\(dir)/00-PRD.md", encoding: .utf8)) ?? ""
        let dash = (try? String(contentsOfFile: "\(dir)/01-Dashboard.md", encoding: .utf8)) ?? ""
        let handoff = (try? String(contentsOfFile: "\(dir)/02-Handoff.md", encoding: .utf8)) ?? ""

        let prompt = """
        [PROJECT CONTEXT: \(projectName)]
        Tracked in PM Obsidian Vault via Cursor Agent Hub.

        === 📋 PRD & SPECIFICATIONS ===
        \(prd)

        === 🚦 LIVE STATUS DASHBOARD ===
        \(dash)

        === 🤝 ACTIVE AGENT HANDOFF ===
        \(handoff)

        INSTRUCTIONS:
        1. Review the requirements and latest handoff steps above.
        2. Execute the necessary technical implementation.
        3. When finished, summarize your outcomes for the PM in plain English (features delivered, decisions, blockers).
        """

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt, forType: .string)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
    }

    func copyHandoff(for projectName: String) {
        let handoffPath = "\(projectsPath)/\(projectName)/02-Handoff.md"
        guard let content = try? String(contentsOfFile: handoffPath, encoding: .utf8) else { return }

        let activeContent: String
        if let archiveRange = content.range(of: "## 📜 Handoff Archive") {
            activeContent = String(content[..<archiveRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            activeContent = content
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(activeContent, forType: .string)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
    }

    func openInObsidian(projectName: String) {
        let encodedFile = "My Projects/\(projectName)/01-Dashboard.md".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "obsidian://open?file=\(encodedFile)") {
            NSWorkspace.shared.open(url)
        }
    }

    func openVault() {
        if let url = URL(string: "obsidian://open") {
            NSWorkspace.shared.open(url)
        }
    }

    func createProject(name: String, goal: String, completion: @escaping (Bool) -> Void) {
        let sanitized = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sanitized.isEmpty else {
            completion(false)
            return
        }

        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: self.bunPath)
            proc.arguments = [
                "run",
                "/Users/harshabalakrishnan/.config/obsidian-pm-mcp/cli.ts",
                "init",
                sanitized,
                goal.isEmpty ? "Initialized by PM" : goal
            ]

            do {
                try proc.run()
                proc.waitUntilExit()
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .projectsDidUpdate, object: nil)
                    completion(proc.terminationStatus == 0)
                }
            } catch {
                print("Failed to run createProject: \(error)")
                DispatchQueue.main.async { completion(false) }
            }
        }
    }
}

extension Notification.Name {
    static let projectsDidUpdate = Notification.Name("projectsDidUpdate")
}

// MARK: - Custom Views & Tactile Cursor Buttons

class FlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}

class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

enum CursorButtonStyle {
    case primary
    case secondary
    case ghost
}

/// A tactile button conforming to Cursor's design tokens and macOS HIG focus rings
final class CursorButton: NSButton {
    let style: CursorButtonStyle
    private var trackingAreaRef: NSTrackingArea?
    private var isHovered = false
    private var isPressed = false

    init(title: String, symbol: String? = nil, style: CursorButtonStyle = .primary, target: AnyObject?, action: Selector?) {
        self.style = style
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action

        if let sym = symbol {
            let cfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
            self.image = NSImage(systemSymbolName: sym, accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
            self.imagePosition = .imageLeading
        }
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        wantsLayer = true
        isBordered = false
        bezelStyle = .regularSquare
        focusRingType = .exterior

        layer?.cornerRadius = 8 // Cursor rounded.md
        layer?.masksToBounds = false

        font = CursorTheme.sans(size: 11, weight: style == .primary ? .semibold : .medium)
        updateAppearance(animated: false)
    }

    override var canBecomeKeyView: Bool { true }

    override func drawFocusRingMask() {
        let path = NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8)
        path.fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = trackingAreaRef { removeTrackingArea(old) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        animateStateChange()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        isPressed = false
        animateStateChange()
    }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        animateStateChange(scale: 0.97)
        super.mouseDown(with: event)
        isPressed = false
        animateStateChange(scale: 1.0)
    }

    func animateStateChange(scale: CGFloat = 1.0) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12 // 120ms snappiness
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            ctx.allowsImplicitAnimation = true

            self.layer?.transform = CATransform3DMakeScale(scale, scale, 1.0)
            self.updateAppearance(animated: true)
        }
    }

    func updateAppearance(animated: Bool) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            switch style {
            case .primary:
                contentTintColor = .white
                layer?.borderWidth = 0
                if isPressed {
                    layer?.backgroundColor = CursorTheme.primaryActive.cgColor
                } else if isHovered {
                    layer?.backgroundColor = CursorTheme.primary.withAlphaComponent(0.92).cgColor
                } else {
                    layer?.backgroundColor = CursorTheme.primary.cgColor
                }

            case .secondary:
                contentTintColor = CursorTheme.ink
                layer?.borderWidth = 1
                if isPressed {
                    layer?.borderColor = CursorTheme.primary.cgColor
                    layer?.backgroundColor = CursorTheme.surfaceStrong.cgColor
                } else if isHovered {
                    layer?.borderColor = CursorTheme.primary.withAlphaComponent(0.5).cgColor
                    layer?.backgroundColor = CursorTheme.surfaceStrong.withAlphaComponent(0.8).cgColor
                } else {
                    layer?.borderColor = CursorTheme.hairlineStrong.cgColor
                    layer?.backgroundColor = CursorTheme.surfaceStrong.withAlphaComponent(0.35).cgColor
                }

            case .ghost:
                contentTintColor = isHovered ? CursorTheme.ink : CursorTheme.muted
                layer?.borderWidth = 1
                layer?.borderColor = isHovered ? CursorTheme.hairlineStrong.cgColor : CursorTheme.hairline.cgColor
                layer?.backgroundColor = isHovered ? CursorTheme.cardBgHover.cgColor : NSColor.clear.cgColor
            }
        }
    }
}

// MARK: - Crafted Dashed Empty State Card

final class DashedBorderView: AppearanceAwareView {
    private let borderLayer = CAShapeLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        borderLayer.lineWidth = 1.0
        borderLayer.lineDashPattern = [5, 4]
        layer?.addSublayer(borderLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        borderLayer.frame = bounds
        let path = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 12, cornerHeight: 12, transform: nil)
        borderLayer.path = path
    }

    override func updateLayer() {
        super.updateLayer()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            borderLayer.strokeColor = CursorTheme.hairlineStrong.cgColor
            borderLayer.fillColor = CursorTheme.cardBg.cgColor
        }
    }
}

// MARK: - Project Card View (AppearanceAware, 4px Grid Aligned, Full a11y)

final class ProjectCardView: AppearanceAwareView {
    let project: ProjectItem
    private var isHovered = false
    private var trackingAreaRef: NSTrackingArea?

    private let containerView = NSView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let focusLabel = NSTextField(labelWithString: "")
    private let statusBadge = NSTextField(labelWithString: "")
    private let agentChip = NSTextField(labelWithString: "")
    private let timeChip = NSTextField(labelWithString: "")
    private let targetChip = NSTextField(labelWithString: "")

    private var copyContextButton: CursorButton!
    private var copyHandoffButton: CursorButton!
    private let openObsidianButton = NSButton()

    init(project: ProjectItem) {
        self.project = project
        super.init(frame: NSRect(x: 0, y: 0, width: 348, height: 124))
        setupUI()
        setupAccessibility()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = trackingAreaRef { removeTrackingArea(old) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func updateLayer() {
        super.updateLayer()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if isHovered {
                containerView.layer?.borderColor = CursorTheme.primary.withAlphaComponent(0.6).cgColor
                containerView.layer?.backgroundColor = CursorTheme.cardBgHover.cgColor
            } else {
                containerView.layer?.borderColor = CursorTheme.hairline.cgColor
                containerView.layer?.backgroundColor = CursorTheme.cardBg.cgColor
            }
            agentChip.layer?.backgroundColor = CursorTheme.surfaceStrong.cgColor
            statusBadge.layer?.backgroundColor = project.status.color.withAlphaComponent(0.18).cgColor
            openObsidianButton.layer?.borderColor = CursorTheme.hairline.cgColor
            openObsidianButton.layer?.backgroundColor = CursorTheme.cardBg.cgColor
            copyContextButton.updateAppearance(animated: false)
            copyHandoffButton.updateAppearance(animated: false)
        }
    }

    private func setupUI() {
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 348).isActive = true

        wantsLayer = true
        containerView.wantsLayer = true
        containerView.layer?.cornerRadius = 12 // Cursor rounded.lg
        containerView.layer?.borderWidth = 1
        addSubview(containerView)

        // Project Title
        nameLabel.stringValue = project.name
        nameLabel.font = CursorTheme.sans(size: 13.5, weight: .semibold)
        nameLabel.textColor = CursorTheme.ink
        nameLabel.maximumNumberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail
        containerView.addSubview(nameLabel)

        // Status Badge Pill (Cursor AI Timeline Pastels)
        statusBadge.stringValue = " \(project.status.label) "
        statusBadge.font = CursorTheme.mono(size: 9.5, weight: .bold)
        statusBadge.textColor = project.status.color
        statusBadge.wantsLayer = true
        statusBadge.layer?.cornerRadius = 9
        statusBadge.alignment = .center
        containerView.addSubview(statusBadge)

        // Active Focus Subtitle
        focusLabel.stringValue = project.activeFocus
        focusLabel.font = CursorTheme.sans(size: 11.5, weight: .regular)
        focusLabel.textColor = CursorTheme.body
        focusLabel.maximumNumberOfLines = 1
        focusLabel.lineBreakMode = .byTruncatingTail
        containerView.addSubview(focusLabel)

        // Chips Row: Pack inside an NSStackView bounded on the right to prevent clipping
        agentChip.stringValue = " >_ \(project.lastAgent) "
        agentChip.font = CursorTheme.mono(size: 10, weight: .medium)
        agentChip.textColor = CursorTheme.ink
        agentChip.wantsLayer = true
        agentChip.layer?.cornerRadius = 4

        timeChip.stringValue = "🕒 \(project.lastUpdated)"
        timeChip.font = CursorTheme.sans(size: 10, weight: .regular)
        timeChip.textColor = CursorTheme.muted

        let chipsStack = NSStackView(views: [agentChip, timeChip])
        if let target = project.handoffTarget, !target.isEmpty {
            targetChip.stringValue = "➔ \(target)"
            targetChip.font = CursorTheme.mono(size: 9.5, weight: .semibold)
            targetChip.textColor = CursorTheme.primary
            chipsStack.addArrangedSubview(targetChip)
        }
        chipsStack.orientation = .horizontal
        chipsStack.spacing = 8
        chipsStack.alignment = .centerY
        chipsStack.distribution = .fillProportionally
        containerView.addSubview(chipsStack)

        // Hairline Divider
        let divider = NSBox()
        divider.boxType = .separator
        divider.alphaValue = 0.5
        containerView.addSubview(divider)

        // Buttons
        copyContextButton = CursorButton(
            title: "Copy Context",
            symbol: "doc.on.doc.fill",
            style: .primary,
            target: self,
            action: #selector(onCopyContext)
        )
        containerView.addSubview(copyContextButton)

        copyHandoffButton = CursorButton(
            title: "Copy Handoff",
            symbol: "arrow.triangle.swap",
            style: .secondary,
            target: self,
            action: #selector(onCopyHandoff)
        )
        containerView.addSubview(copyHandoffButton)

        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        let obsImg = NSImage(systemSymbolName: "arrow.up.right", accessibilityDescription: "Obsidian")?.withSymbolConfiguration(config)
        openObsidianButton.image = obsImg
        openObsidianButton.isBordered = false
        openObsidianButton.bezelStyle = .regularSquare
        openObsidianButton.contentTintColor = CursorTheme.muted
        openObsidianButton.toolTip = "Open in Obsidian"
        openObsidianButton.target = self
        openObsidianButton.action = #selector(onOpenObsidian)
        openObsidianButton.wantsLayer = true
        openObsidianButton.layer?.cornerRadius = 6
        openObsidianButton.layer?.borderWidth = 1
        containerView.addSubview(openObsidianButton)

        // Auto Layout (Strict 4px Grid: 12px padding, 8px/12px spacing, 28px buttons)
        containerView.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        statusBadge.translatesAutoresizingMaskIntoConstraints = false
        focusLabel.translatesAutoresizingMaskIntoConstraints = false
        chipsStack.translatesAutoresizingMaskIntoConstraints = false
        divider.translatesAutoresizingMaskIntoConstraints = false
        copyContextButton.translatesAutoresizingMaskIntoConstraints = false
        copyHandoffButton.translatesAutoresizingMaskIntoConstraints = false
        openObsidianButton.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            containerView.topAnchor.constraint(equalTo: topAnchor),
            containerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            containerView.trailingAnchor.constraint(equalTo: trailingAnchor),
            containerView.bottomAnchor.constraint(equalTo: bottomAnchor),

            nameLabel.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 12),
            nameLabel.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 12),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: statusBadge.leadingAnchor, constant: -8),

            statusBadge.centerYAnchor.constraint(equalTo: nameLabel.centerYAnchor),
            statusBadge.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -12),
            statusBadge.heightAnchor.constraint(equalToConstant: 18),

            focusLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 4),
            focusLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            focusLabel.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -12),

            chipsStack.topAnchor.constraint(equalTo: focusLabel.bottomAnchor, constant: 8),
            chipsStack.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            chipsStack.trailingAnchor.constraint(lessThanOrEqualTo: containerView.trailingAnchor, constant: -12),
            chipsStack.heightAnchor.constraint(equalToConstant: 18),

            divider.topAnchor.constraint(equalTo: chipsStack.bottomAnchor, constant: 12),
            divider.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -12),
            divider.heightAnchor.constraint(equalToConstant: 1),

            copyContextButton.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 12),
            copyContextButton.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            copyContextButton.heightAnchor.constraint(equalToConstant: 28),
            copyContextButton.widthAnchor.constraint(equalToConstant: 124),

            copyHandoffButton.centerYAnchor.constraint(equalTo: copyContextButton.centerYAnchor),
            copyHandoffButton.leadingAnchor.constraint(equalTo: copyContextButton.trailingAnchor, constant: 8),
            copyHandoffButton.heightAnchor.constraint(equalToConstant: 28),
            copyHandoffButton.widthAnchor.constraint(equalToConstant: 114),

            openObsidianButton.centerYAnchor.constraint(equalTo: copyContextButton.centerYAnchor),
            openObsidianButton.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -12),
            openObsidianButton.widthAnchor.constraint(equalToConstant: 28),
            openObsidianButton.heightAnchor.constraint(equalToConstant: 28),

            containerView.bottomAnchor.constraint(equalTo: copyContextButton.bottomAnchor, constant: 12)
        ])

        updateLayer()
    }

    private func setupAccessibility() {
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("\(project.name), \(project.status.label)")
        setAccessibilityHelp("Focus: \(project.activeFocus). Last agent: \(project.lastAgent), \(project.lastUpdated).")

        nameLabel.setAccessibilityRole(.staticText)
        statusBadge.setAccessibilityRole(.staticText)
        statusBadge.setAccessibilityLabel("Status: \(project.status.label)")

        agentChip.setAccessibilityRole(.staticText)
        agentChip.setAccessibilityLabel("Managed by \(project.lastAgent)")

        timeChip.setAccessibilityRole(.staticText)
        timeChip.setAccessibilityLabel("Updated \(project.lastUpdated)")

        copyContextButton.toolTip = "Copy project context and PRD to clipboard"
        copyContextButton.setAccessibilityLabel("Copy context for \(project.name)")

        copyHandoffButton.toolTip = "Copy latest agent handoff notes to clipboard"
        copyHandoffButton.setAccessibilityLabel("Copy handoff for \(project.name)")

        openObsidianButton.toolTip = "Open in Obsidian"
        openObsidianButton.setAccessibilityLabel("Open \(project.name) in Obsidian")
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            updateLayer()
        }
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            updateLayer()
        }
    }

    @objc private func onCopyContext() {
        ProjectStore.shared.copyContext(for: project.name)
        triggerCopiedState(button: copyContextButton, originalTitle: "Copy Context", originalSymbol: "doc.on.doc.fill")
    }

    @objc private func onCopyHandoff() {
        ProjectStore.shared.copyHandoff(for: project.name)
        triggerCopiedState(button: copyHandoffButton, originalTitle: "Copy Handoff", originalSymbol: "arrow.triangle.swap")
    }

    private func triggerCopiedState(button: CursorButton, originalTitle: String, originalSymbol: String) {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [
            .announcement: "Copied \(project.name) to clipboard"
        ])

        let checkCfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .bold)
        let checkImg = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?.withSymbolConfiguration(checkCfg)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            ctx.allowsImplicitAnimation = true

            button.title = "Copied"
            button.image = checkImg
            button.layer?.backgroundColor = CursorTheme.semanticSuccess.cgColor
            button.contentTintColor = .white
            button.layer?.transform = CATransform3DMakeScale(1.04, 1.04, 1.0)
        } completionHandler: {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.10
                button.layer?.transform = CATransform3DIdentity
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak button] in
            guard let button = button else { return }
            let origCfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
            let origImg = NSImage(systemSymbolName: originalSymbol, accessibilityDescription: nil)?.withSymbolConfiguration(origCfg)

            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                ctx.allowsImplicitAnimation = true

                button.title = originalTitle
                button.image = origImg
                button.updateAppearance(animated: true)
            }
        }
    }

    @objc private func onOpenObsidian() {
        ProjectStore.shared.openInObsidian(projectName: project.name)
    }
}

// MARK: - Popover Content View Controller

final class PopoverContentViewController: NSViewController {
    private let visualEffectView = NSVisualEffectView()
    private let scrollView = NSScrollView()
    private let contentStack = NSStackView()

    private let statusDot = NSBox()
    private let bridgeStatusLabel = NSTextField(labelWithString: "")
    private let bridgeToggleBtn = NSButton()
    private var cachedProjects: [ProjectItem] = []

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 376, height: 492))
        root.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: 376),
            root.heightAnchor.constraint(equalToConstant: 492)
        ])
        self.view = root

        setupUI()
        NotificationCenter.default.addObserver(self, selector: #selector(reloadData), name: .projectsDidUpdate, object: nil)
        reloadData()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupUI() {
        visualEffectView.material = .popover
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.state = .active
        view.addSubview(visualEffectView)
        visualEffectView.translatesAutoresizingMaskIntoConstraints = false

        // 1. Header (56px height, 4px grid aligned)
        let headerView = NSView()
        headerView.wantsLayer = true
        view.addSubview(headerView)
        headerView.translatesAutoresizingMaskIntoConstraints = false

        // Brand Icon (Cursor Orange Box with 15pt Rays)
        let logoBox = NSView()
        logoBox.wantsLayer = true
        logoBox.layer?.cornerRadius = 8 // Cursor rounded.md
        logoBox.layer?.backgroundColor = CursorTheme.primary.cgColor
        headerView.addSubview(logoBox)
        logoBox.translatesAutoresizingMaskIntoConstraints = false

        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .bold)
        let cursorImg = NSImageView()
        cursorImg.image = NSImage(systemSymbolName: "cursorarrow.rays", accessibilityDescription: "Cursor PM")?.withSymbolConfiguration(config)
        cursorImg.contentTintColor = .white
        logoBox.addSubview(cursorImg)
        cursorImg.translatesAutoresizingMaskIntoConstraints = false

        // Titles
        let titleLabel = NSTextField(labelWithString: "Obsidian PM")
        titleLabel.font = CursorTheme.sans(size: 13.5, weight: .semibold)
        titleLabel.textColor = CursorTheme.ink
        headerView.addSubview(titleLabel)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let subtitleLabel = NSTextField(labelWithString: "Cursor Agent Hub")
        subtitleLabel.font = CursorTheme.mono(size: 9.5, weight: .medium)
        subtitleLabel.textColor = CursorTheme.muted
        headerView.addSubview(subtitleLabel)
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        // Live Port Status Pill
        let pillView = NSView()
        pillView.wantsLayer = true
        pillView.layer?.cornerRadius = 12 // rounded.pill
        pillView.layer?.borderWidth = 1
        pillView.layer?.borderColor = CursorTheme.hairline.cgColor
        pillView.layer?.backgroundColor = CursorTheme.cardBg.cgColor
        headerView.addSubview(pillView)
        pillView.translatesAutoresizingMaskIntoConstraints = false

        statusDot.boxType = .custom
        statusDot.borderWidth = 0
        statusDot.cornerRadius = 3.5
        pillView.addSubview(statusDot)
        statusDot.translatesAutoresizingMaskIntoConstraints = false

        bridgeStatusLabel.font = CursorTheme.mono(size: 10, weight: .semibold)
        bridgeStatusLabel.textColor = CursorTheme.ink
        pillView.addSubview(bridgeStatusLabel)
        bridgeStatusLabel.translatesAutoresizingMaskIntoConstraints = false

        bridgeToggleBtn.isBordered = false
        bridgeToggleBtn.title = ""
        bridgeToggleBtn.target = self
        bridgeToggleBtn.action = #selector(toggleBridgeClicked)
        pillView.addSubview(bridgeToggleBtn)
        bridgeToggleBtn.translatesAutoresizingMaskIntoConstraints = false

        // New Project Button (+ Icon with 8px radius)
        let newBtn = CursorButton(title: "", symbol: "plus", style: .ghost, target: self, action: #selector(newProjectClicked))
        newBtn.toolTip = "New project (⌘N)"
        newBtn.setAccessibilityLabel("Create new project")
        headerView.addSubview(newBtn)
        newBtn.translatesAutoresizingMaskIntoConstraints = false

        // Header Divider
        let headerDivider = NSBox()
        headerDivider.boxType = .separator
        headerDivider.alphaValue = 0.5
        headerView.addSubview(headerDivider)
        headerDivider.translatesAutoresizingMaskIntoConstraints = false

        // Header Constraints
        NSLayoutConstraint.activate([
            visualEffectView.topAnchor.constraint(equalTo: view.topAnchor),
            visualEffectView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            visualEffectView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            visualEffectView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            headerView.topAnchor.constraint(equalTo: view.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            headerView.heightAnchor.constraint(equalToConstant: 56),

            logoBox.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 14),
            logoBox.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            logoBox.widthAnchor.constraint(equalToConstant: 28),
            logoBox.heightAnchor.constraint(equalToConstant: 28),

            cursorImg.centerXAnchor.constraint(equalTo: logoBox.centerXAnchor),
            cursorImg.centerYAnchor.constraint(equalTo: logoBox.centerYAnchor),

            titleLabel.topAnchor.constraint(equalTo: logoBox.topAnchor, constant: -2),
            titleLabel.leadingAnchor.constraint(equalTo: logoBox.trailingAnchor, constant: 10),

            subtitleLabel.bottomAnchor.constraint(equalTo: logoBox.bottomAnchor, constant: 1),
            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),

            newBtn.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -14),
            newBtn.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            newBtn.widthAnchor.constraint(equalToConstant: 28),
            newBtn.heightAnchor.constraint(equalToConstant: 28),

            pillView.trailingAnchor.constraint(equalTo: newBtn.leadingAnchor, constant: -8),
            pillView.centerYAnchor.constraint(equalTo: headerView.centerYAnchor),
            pillView.heightAnchor.constraint(equalToConstant: 24),

            statusDot.leadingAnchor.constraint(equalTo: pillView.leadingAnchor, constant: 8),
            statusDot.centerYAnchor.constraint(equalTo: pillView.centerYAnchor),
            statusDot.widthAnchor.constraint(equalToConstant: 7),
            statusDot.heightAnchor.constraint(equalToConstant: 7),

            bridgeStatusLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 5),
            bridgeStatusLabel.trailingAnchor.constraint(equalTo: pillView.trailingAnchor, constant: -9),
            bridgeStatusLabel.centerYAnchor.constraint(equalTo: pillView.centerYAnchor),

            bridgeToggleBtn.topAnchor.constraint(equalTo: pillView.topAnchor),
            bridgeToggleBtn.leadingAnchor.constraint(equalTo: pillView.leadingAnchor),
            bridgeToggleBtn.trailingAnchor.constraint(equalTo: pillView.trailingAnchor),
            bridgeToggleBtn.bottomAnchor.constraint(equalTo: pillView.bottomAnchor),

            headerDivider.leadingAnchor.constraint(equalTo: headerView.leadingAnchor),
            headerDivider.trailingAnchor.constraint(equalTo: headerView.trailingAnchor),
            headerDivider.bottomAnchor.constraint(equalTo: headerView.bottomAnchor),
            headerDivider.heightAnchor.constraint(equalToConstant: 1)
        ])

        // 2. ScrollView for Projects
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        view.addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        let flippedClip = FlippedClipView()
        flippedClip.drawsBackground = false
        scrollView.contentView = flippedClip

        let docView = FlippedView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = docView

        contentStack.orientation = .vertical
        contentStack.spacing = 10
        contentStack.alignment = .centerX
        docView.addSubview(contentStack)
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            docView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            docView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            docView.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),

            contentStack.topAnchor.constraint(equalTo: docView.topAnchor, constant: 12),
            contentStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor, constant: 14),
            contentStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor, constant: -14),
            contentStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor, constant: -12),
            contentStack.widthAnchor.constraint(equalToConstant: 348)
        ])

        // 3. Footer (44px height)
        let footerView = NSView()
        footerView.wantsLayer = true
        view.addSubview(footerView)
        footerView.translatesAutoresizingMaskIntoConstraints = false

        let footerDivider = NSBox()
        footerDivider.boxType = .separator
        footerDivider.alphaValue = 0.5
        footerView.addSubview(footerDivider)
        footerDivider.translatesAutoresizingMaskIntoConstraints = false

        let vaultBtn = NSButton()
        let vaultConfig = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
        vaultBtn.image = NSImage(systemSymbolName: "folder", accessibilityDescription: "Obsidian Vault")?.withSymbolConfiguration(vaultConfig)
        vaultBtn.imagePosition = .imageLeading
        vaultBtn.title = " Open Vault"
        vaultBtn.font = CursorTheme.sans(size: 11, weight: .medium)
        vaultBtn.contentTintColor = CursorTheme.body
        vaultBtn.isBordered = false
        vaultBtn.target = self
        vaultBtn.action = #selector(openVaultClicked)
        vaultBtn.toolTip = "Open vault (⌘O)"
        footerView.addSubview(vaultBtn)
        vaultBtn.translatesAutoresizingMaskIntoConstraints = false

        let refreshBtn = CursorButton(title: "", symbol: "arrow.clockwise", style: .ghost, target: self, action: #selector(refreshClicked))
        refreshBtn.toolTip = "Refresh projects (⌘R)"
        refreshBtn.setAccessibilityLabel("Refresh projects")
        footerView.addSubview(refreshBtn)
        refreshBtn.translatesAutoresizingMaskIntoConstraints = false

        let quitBtn = CursorButton(title: "", symbol: "power", style: .ghost, target: self, action: #selector(quitClicked))
        quitBtn.toolTip = "Quit (⌘Q)"
        quitBtn.setAccessibilityLabel("Quit application")
        footerView.addSubview(quitBtn)
        quitBtn.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            footerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            footerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            footerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            footerView.heightAnchor.constraint(equalToConstant: 44),

            footerDivider.topAnchor.constraint(equalTo: footerView.topAnchor),
            footerDivider.leadingAnchor.constraint(equalTo: footerView.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: footerView.trailingAnchor),
            footerDivider.heightAnchor.constraint(equalToConstant: 1),

            vaultBtn.leadingAnchor.constraint(equalTo: footerView.leadingAnchor, constant: 14),
            vaultBtn.centerYAnchor.constraint(equalTo: footerView.centerYAnchor),

            quitBtn.trailingAnchor.constraint(equalTo: footerView.trailingAnchor, constant: -14),
            quitBtn.centerYAnchor.constraint(equalTo: footerView.centerYAnchor),
            quitBtn.widthAnchor.constraint(equalToConstant: 28),
            quitBtn.heightAnchor.constraint(equalToConstant: 28),

            refreshBtn.trailingAnchor.constraint(equalTo: quitBtn.leadingAnchor, constant: -8),
            refreshBtn.centerYAnchor.constraint(equalTo: footerView.centerYAnchor),
            refreshBtn.widthAnchor.constraint(equalToConstant: 28),
            refreshBtn.heightAnchor.constraint(equalToConstant: 28),

            scrollView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: footerView.topAnchor)
        ])
    }

    @objc func reloadData() {
        let store = ProjectStore.shared
        let isLive = store.isBridgeRunning

        updateBridgeStatus(isLive: isLive)

        store.loadProjectsAsync { [weak self] projects in
            guard let self = self else { return }
            // Diffing optimization: skip destroying and recreating views if models haven't changed!
            if projects == self.cachedProjects && !self.contentStack.arrangedSubviews.isEmpty {
                return
            }
            self.cachedProjects = projects

            self.contentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

            if projects.isEmpty {
                let emptyCard = DashedBorderView(frame: NSRect(x: 0, y: 0, width: 348, height: 168))
                emptyCard.translatesAutoresizingMaskIntoConstraints = false
                emptyCard.heightAnchor.constraint(equalToConstant: 168).isActive = true

                let iconBox = NSImageView()
                let iconCfg = NSImage.SymbolConfiguration(pointSize: 22, weight: .light)
                iconBox.image = NSImage(systemSymbolName: "folder.badge.gearshape", accessibilityDescription: nil)?.withSymbolConfiguration(iconCfg)
                iconBox.contentTintColor = CursorTheme.muted
                iconBox.translatesAutoresizingMaskIntoConstraints = false
                emptyCard.addSubview(iconBox)

                let titleLabel = NSTextField(labelWithString: "No Projects Found")
                titleLabel.font = CursorTheme.sans(size: 13, weight: .semibold)
                titleLabel.textColor = CursorTheme.ink
                titleLabel.alignment = .center
                titleLabel.translatesAutoresizingMaskIntoConstraints = false
                emptyCard.addSubview(titleLabel)

                let descLabel = NSTextField(labelWithString: "Your vault is quiet. Create a project to share context across Claude Code, Cursor, and Codex.")
                descLabel.font = CursorTheme.sans(size: 11, weight: .regular)
                descLabel.textColor = CursorTheme.muted
                descLabel.alignment = .center
                descLabel.translatesAutoresizingMaskIntoConstraints = false
                emptyCard.addSubview(descLabel)

                let initBtn = CursorButton(
                    title: "Create Project",
                    symbol: "plus",
                    style: .primary,
                    target: self,
                    action: #selector(self.newProjectClicked)
                )
                initBtn.translatesAutoresizingMaskIntoConstraints = false
                emptyCard.addSubview(initBtn)

                NSLayoutConstraint.activate([
                    iconBox.topAnchor.constraint(equalTo: emptyCard.topAnchor, constant: 20),
                    iconBox.centerXAnchor.constraint(equalTo: emptyCard.centerXAnchor),

                    titleLabel.topAnchor.constraint(equalTo: iconBox.bottomAnchor, constant: 8),
                    titleLabel.centerXAnchor.constraint(equalTo: emptyCard.centerXAnchor),

                    descLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
                    descLabel.centerXAnchor.constraint(equalTo: emptyCard.centerXAnchor),
                    descLabel.leadingAnchor.constraint(equalTo: emptyCard.leadingAnchor, constant: 16),
                    descLabel.trailingAnchor.constraint(equalTo: emptyCard.trailingAnchor, constant: -16),

                    initBtn.topAnchor.constraint(equalTo: descLabel.bottomAnchor, constant: 16),
                    initBtn.centerXAnchor.constraint(equalTo: emptyCard.centerXAnchor),
                    initBtn.heightAnchor.constraint(equalToConstant: 28),
                    initBtn.widthAnchor.constraint(equalToConstant: 140)
                ])

                self.contentStack.addArrangedSubview(emptyCard)
            } else {
                for proj in projects {
                    let card = ProjectCardView(project: proj)
                    self.contentStack.addArrangedSubview(card)
                }
            }
        }
    }

    private func updateBridgeStatus(isLive: Bool) {
        bridgeStatusLabel.stringValue = isLive ? ":4040 LIVE" : "PAUSED"
        statusDot.layer?.removeAllAnimations()

        if isLive {
            statusDot.fillColor = CursorTheme.timelineGrep
            statusDot.layer?.cornerRadius = 3.5

            // Radar breathing pulse animation
            let pulse = CAKeyframeAnimation(keyPath: "opacity")
            pulse.values = [1.0, 0.35, 1.0]
            pulse.keyTimes = [0.0, 0.5, 1.0]
            pulse.duration = 2.0
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            statusDot.layer?.add(pulse, forKey: "livePulse")
        } else {
            statusDot.fillColor = CursorTheme.timelineThinking
            statusDot.alphaValue = 0.8
        }

        bridgeToggleBtn.setAccessibilityElement(true)
        bridgeToggleBtn.setAccessibilityRole(.button)
        bridgeToggleBtn.setAccessibilityLabel("Obsidian Bridge Server")
        bridgeToggleBtn.setAccessibilityValue(isLive ? "Online on port 4040" : "Paused")
        bridgeToggleBtn.toolTip = isLive ? "Pause bridge server" : "Start bridge server"
    }

    // Keyboard and Escape Dismissal Handling
    override func cancelOperation(_ sender: Any?) {
        if let appDelegate = NSApp.delegate as? AppDelegate {
            appDelegate.togglePopover()
        } else {
            view.window?.performClose(sender)
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers {
            case "r":
                refreshClicked()
                return
            case "n":
                newProjectClicked()
                return
            case "q":
                quitClicked()
                return
            case "o":
                openVaultClicked()
                return
            default:
                break
            }
        }
        super.keyDown(with: event)
    }

    @objc private func toggleBridgeClicked() {
        ProjectStore.shared.toggleBridge()
        reloadData()
    }

    @objc func openVaultClicked() {
        ProjectStore.shared.openVault()
    }

    @objc func refreshClicked() {
        cachedProjects.removeAll() // Force full reload
        reloadData()
    }

    @objc func quitClicked() {
        ProjectStore.shared.stopBridge()
        NSApplication.shared.terminate(nil)
    }

    @objc func newProjectClicked() {
        let alert = NSAlert()
        alert.messageText = "Create Project"
        alert.informativeText = "Create a project note in your Obsidian vault with a dashboard, PRD, and agent handoff note."
        alert.addButton(withTitle: "Create Project")
        alert.addButton(withTitle: "Cancel")

        let stack = NSStackView(frame: NSRect(x: 0, y: 0, width: 300, height: 60))
        stack.orientation = .vertical
        stack.spacing = 8

        let nameField = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        nameField.placeholderString = "Project name (e.g., checkout-v2)"

        let goalField = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        goalField.placeholderString = "Primary goal"

        stack.addArrangedSubview(nameField)
        stack.addArrangedSubview(goalField)
        alert.accessoryView = stack

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let goal = goalField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                ProjectStore.shared.createProject(name: name, goal: goal) { [weak self] _ in
                    self?.refreshClicked()
                }
            }
        }
    }
}

// MARK: - App Delegate & Coordinator (HIG Bounce Protection, Highlights & Menu)

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var timer: Timer?
    private var lastCloseTime: TimeInterval = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        ProjectStore.shared.startBridge()

        popover.contentSize = NSSize(width: 376, height: 492)
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = PopoverContentViewController()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            let img = NSImage(systemSymbolName: "cursorarrow.rays", accessibilityDescription: "Obsidian PM")?.withSymbolConfiguration(config)
            img?.isTemplate = true
            button.image = img
            button.imagePosition = .imageOnly
            button.action = #selector(statusItemClicked(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        // Only poll while app is running, scheduling on common runloop modes
        timer = Timer(timeInterval: 4.0, repeats: true) { [weak self] _ in
            guard let self = self, self.popover.isShown else { return }
            NotificationCenter.default.post(name: .projectsDidUpdate, object: nil)
        }
        if let t = timer {
            RunLoop.main.add(t, forMode: .common)
        }
    }

    @objc func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp {
            showContextMenu()
            return
        }

        // Prevent immediate re-open when clicking status item during transient dismiss
        let now = Date().timeIntervalSinceReferenceDate
        if now - lastCloseTime < 0.20 { return }

        togglePopover()
    }

    func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NotificationCenter.default.post(name: .projectsDidUpdate, object: nil)
            statusItem.button?.isHighlighted = true
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        statusItem.button?.isHighlighted = false
        lastCloseTime = Date().timeIntervalSinceReferenceDate
    }

    private func showContextMenu() {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "New Project...", action: #selector(menuNewProject), keyEquivalent: "n"))
        menu.addItem(NSMenuItem(title: "Open Vault", action: #selector(menuOpenVault), keyEquivalent: "o"))
        menu.addItem(NSMenuItem.separator())
        let bridgeStatus = ProjectStore.shared.isBridgeRunning ? "Pause Bridge Server" : "Start Bridge Server"
        menu.addItem(NSMenuItem(title: bridgeStatus, action: #selector(menuToggleBridge), keyEquivalent: "b"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit Obsidian PM", action: #selector(menuQuit), keyEquivalent: "q"))
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuNewProject() {
        togglePopover()
        (popover.contentViewController as? PopoverContentViewController)?.newProjectClicked()
    }
    @objc private func menuOpenVault() { ProjectStore.shared.openVault() }
    @objc private func menuToggleBridge() { ProjectStore.shared.toggleBridge() }
    @objc private func menuQuit() {
        ProjectStore.shared.stopBridge()
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        ProjectStore.shared.stopBridge()
        timer?.invalidate()
    }
}

// MARK: - Main Entry Point

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
