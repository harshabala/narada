import SwiftUI
import AppKit
import Combine

// MARK: - Models

enum ProjectStatus: String, CaseIterable, Identifiable {
    case inProgress = "in_progress"
    case completed = "completed"
    case blocked = "blocked"
    case needsReview = "needs_review"
    case planning = "planning"
    case unknown = "unknown"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .inProgress: return "In Progress"
        case .completed: return "Completed"
        case .blocked: return "Blocked"
        case .needsReview: return "Needs Review"
        case .planning: return "Planning"
        case .unknown: return "Unknown"
        }
    }

    var color: Color {
        switch self {
        case .inProgress: return Color.blue
        case .completed: return Color.green
        case .blocked: return Color.red
        case .needsReview: return Color.purple
        case .planning: return Color.orange
        case .unknown: return Color.secondary
        }
    }

    var iconName: String {
        switch self {
        case .inProgress: return "arrow.triangle.2.circlepath.circle.fill"
        case .completed: return "checkmark.circle.fill"
        case .blocked: return "exclamationmark.triangle.fill"
        case .needsReview: return "eye.circle.fill"
        case .planning: return "clock.circle.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }
}

struct ProjectItem: Identifiable, Hashable {
    let id: String
    let name: String
    let status: ProjectStatus
    let lastAgent: String
    let lastUpdated: String
    let activeFocus: String
    let activeHandoffTarget: String?
}

// MARK: - Store / State Management

@MainActor
final class ProjectStore: ObservableObject {
    @Published var projects: [ProjectItem] = []
    @Published var isBridgeRunning: Bool = false
    @Published var copiedFeedbackId: String? = nil
    @Published var searchQuery: String = ""
    @Published var isShowingNewProjectSheet: Bool = false

    private var bridgeProcess: Process?
    private var timer: Timer?

    let vaultPath = "/Users/harshabalakrishnan/Library/Mobile Documents/iCloud~md~obsidian/Documents"
    let projectsPath = "/Users/harshabalakrishnan/Library/Mobile Documents/iCloud~md~obsidian/Documents/My Projects"
    let bunPath = "/Users/harshabalakrishnan/.bun/bin/bun"
    let serverScriptPath = "/Users/harshabalakrishnan/.config/obsidian-pm-mcp/http-server.ts"

    init() {
        startBridge()
        refresh()
        
        // Auto-refresh every 5 seconds to stay synced with agents and Obsidian edits
        timer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    deinit {
        timer?.invalidate()
        stopBridge()
    }

    func startBridge() {
        guard !isBridgeRunning else { return }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bunPath)
        proc.arguments = ["run", serverScriptPath]

        var env = ProcessInfo.processInfo.environment
        env["OBSIDIAN_VAULT_PATH"] = vaultPath
        proc.environment = env

        proc.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                self?.isBridgeRunning = false
            }
        }

        do {
            try proc.run()
            bridgeProcess = proc
            isBridgeRunning = true
        } catch {
            print("Failed to run bridge: \(error)")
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
        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
            if isBridgeRunning {
                stopBridge()
            } else {
                startBridge()
            }
        }
    }

    func refresh() {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: projectsPath) else {
            projects = []
            return
        }

        var loaded: [ProjectItem] = []

        for item in items where !item.hasPrefix(".") {
            let itemPath = "\(projectsPath)/\(item)"
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: itemPath, isDirectory: &isDir), isDir.boolValue {
                let dashPath = "\(itemPath)/01-Dashboard.md"
                let handoffPath = "\(itemPath)/02-Handoff.md"

                var rawStatus = "planning"
                var lastUpdated = "Just now"
                var lastAgent = "PM"
                var activeFocus = ""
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

                loaded.append(
                    ProjectItem(
                        id: item,
                        name: item,
                        status: status,
                        lastAgent: lastAgent,
                        lastUpdated: lastUpdated,
                        activeFocus: activeFocus.isEmpty ? "No active focus specified" : activeFocus,
                        activeHandoffTarget: handoffTarget
                    )
                )
            }
        }

        // Sort by active / in-progress first, then alphabetically
        projects = loaded.sorted { a, b in
            if a.status == .inProgress && b.status != .inProgress { return true }
            if b.status == .inProgress && a.status != .inProgress { return false }
            return a.name.lowercased() < b.name.lowercased()
        }
    }

    func copyContext(for project: ProjectItem) {
        let dir = "\(projectsPath)/\(project.name)"
        let prdPath = "\(dir)/00-PRD.md"
        let dashPath = "\(dir)/01-Dashboard.md"
        let handoffPath = "\(dir)/02-Handoff.md"

        let prd = (try? String(contentsOfFile: prdPath, encoding: .utf8)) ?? ""
        let dash = (try? String(contentsOfFile: dashPath, encoding: .utf8)) ?? ""
        let handoff = (try? String(contentsOfFile: handoffPath, encoding: .utf8)) ?? ""

        let prompt = """
        [PROJECT CONTEXT: \(project.name)]
        The following requirements, current status, and handoff notes are tracked in Obsidian.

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

        triggerFeedback(id: "context-\(project.id)")
    }

    func copyHandoff(for project: ProjectItem) {
        let handoffPath = "\(projectsPath)/\(project.name)/02-Handoff.md"
        guard let content = try? String(contentsOfFile: handoffPath, encoding: .utf8) else { return }

        let activeContent: String
        if let archiveRange = content.range(of: "## 📜 Handoff Archive") {
            activeContent = String(content[..<archiveRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            activeContent = content
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(activeContent, forType: .string)

        triggerFeedback(id: "handoff-\(project.id)")
    }

    func openInObsidian(for project: ProjectItem) {
        let encodedFile = "My Projects/\(project.name)/01-Dashboard.md".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "obsidian://open?file=\(encodedFile)") {
            NSWorkspace.shared.open(url)
        }
    }

    func openVault() {
        if let url = URL(string: "obsidian://open") {
            NSWorkspace.shared.open(url)
        }
    }

    func createProject(name: String, goal: String) {
        let sanitized = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sanitized.isEmpty else { return }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bunPath)
        proc.arguments = [
            "run",
            "/Users/harshabalakrishnan/.config/obsidian-pm-mcp/cli.ts",
            "init",
            sanitized,
            goal.isEmpty ? "Initialized by PM" : goal
        ]
        try? proc.run()
        proc.waitUntilExit()

        refresh()
    }

    private func triggerFeedback(id: String) {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
            copiedFeedbackId = id
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            withAnimation(.easeOut(duration: 0.2)) {
                if self?.copiedFeedbackId == id {
                    self?.copiedFeedbackId = nil
                }
            }
        }
    }
}

// MARK: - Modern SwiftUI Views

struct VisualEffectBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let visualEffectView = NSVisualEffectView()
        visualEffectView.material = material
        visualEffectView.blendingMode = blendingMode
        visualEffectView.state = .active
        return visualEffectView
    }

    func updateNSView(_ visualEffectView: NSVisualEffectView, context: Context) {
        visualEffectView.material = material
        visualEffectView.blendingMode = blendingMode
    }
}

struct HeaderView: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        HStack(spacing: 12) {
            // App Identity
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.purple.opacity(0.8), Color.blue.opacity(0.8)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 28, height: 28)
                        .shadow(color: Color.purple.opacity(0.3), radius: 4, x: 0, y: 2)

                    Image(systemName: "diamond.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Obsidian PM")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Mission Control")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            // Bridge Status Button Pill
            Button(action: { store.toggleBridge() }) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(store.isBridgeRunning ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                        .shadow(color: store.isBridgeRunning ? Color.green.opacity(0.8) : Color.clear, radius: 3)

                    Text(store.isBridgeRunning ? ":4040 Active" : "Paused")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(.primary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(store.isBridgeRunning ? Color.green.opacity(0.12) : Color.secondary.opacity(0.12))
                )
                .overlay(
                    Capsule()
                        .stroke(store.isBridgeRunning ? Color.green.opacity(0.3) : Color.secondary.opacity(0.2), lineWidth: 0.5)
                )
            }
            .buttonStyle(.plain)
            .help(store.isBridgeRunning ? "Click to pause HTTP Bridge" : "Click to start HTTP Bridge")

            // New Project Button
            Button(action: { store.isShowingNewProjectSheet = true }) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.primary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("Create New Project in Obsidian")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.4))
    }
}

struct ProjectCardView: View {
    let project: ProjectItem
    @ObservedObject var store: ProjectStore
    @State private var isHovered: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Title & Status Badge
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(project.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.primary)

                    Text(project.activeFocus)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }

                Spacer()

                // Status Chip
                HStack(spacing: 4) {
                    Circle()
                        .fill(project.status.color)
                        .frame(width: 6, height: 6)

                    Text(project.status.label.uppercased())
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundColor(project.status.color)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(project.status.color.opacity(0.14))
                )
            }

            // Agent Meta & Handoff Note
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Image(systemName: "cpu")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                    Text(project.lastAgent)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.secondary)
                }

                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                    Text(project.lastUpdated)
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }

                Spacer()

                if let target = project.activeHandoffTarget, !target.isEmpty {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.system(size: 9.5))
                            .foregroundColor(.purple)
                        Text("For \(target)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.purple)
                    }
                }
            }

            Divider()
                .opacity(0.4)

            // Action Buttons Row
            HStack(spacing: 8) {
                // Copy Context (Hero action)
                Button(action: { store.copyContext(for: project) }) {
                    HStack(spacing: 5) {
                        Image(systemName: store.copiedFeedbackId == "context-\(project.id)" ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10, weight: .bold))

                        Text(store.copiedFeedbackId == "context-\(project.id)" ? "Copied Context!" : "Copy Context")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(store.copiedFeedbackId == "context-\(project.id)" ? .green : .primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(store.copiedFeedbackId == "context-\(project.id)" ? Color.green.opacity(0.15) : Color.primary.opacity(0.08))
                    )
                }
                .buttonStyle(.plain)

                // Copy Handoff
                Button(action: { store.copyHandoff(for: project) }) {
                    HStack(spacing: 4) {
                        Image(systemName: store.copiedFeedbackId == "handoff-\(project.id)" ? "checkmark" : "arrowshape.turn.up.right")
                            .font(.system(size: 10))

                        Text(store.copiedFeedbackId == "handoff-\(project.id)" ? "Copied!" : "Handoff")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(store.copiedFeedbackId == "handoff-\(project.id)" ? .purple : .secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.secondary.opacity(0.08))
                    )
                }
                .buttonStyle(.plain)

                Spacer()

                // Open in Obsidian
                Button(action: { store.openInObsidian(for: project) }) {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .padding(6)
                        .background(Circle().fill(Color.primary.opacity(0.05)))
                }
                .buttonStyle(.plain)
                .help("Open Project Dashboard in Obsidian")
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color(NSColor.controlBackgroundColor).opacity(isHovered ? 0.75 : 0.5))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(isHovered ? Color.purple.opacity(0.3) : Color.primary.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(isHovered ? 0.08 : 0.02), radius: 6, x: 0, y: 3)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }
}

struct NewProjectSheetView: View {
    @ObservedObject var store: ProjectStore
    @State private var projectName: String = ""
    @State private var projectGoal: String = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("New Project")
                    .font(.system(size: 14, weight: .bold))
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Project Name")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)

                TextField("e.g. StripeCheckoutV2", text: $projectName)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Primary Goal / Problem Statement")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)

                TextField("What should the agents build?", text: $projectGoal)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Initialize in Obsidian") {
                    store.createProject(name: projectName, goal: projectGoal)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(projectName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 8)
        }
        .padding(20)
        .frame(width: 320)
    }
}

struct FooterView: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        HStack(spacing: 12) {
            Button(action: { store.openVault() }) {
                HStack(spacing: 5) {
                    Image(systemName: "folder")
                        .font(.system(size: 11))
                    Text("Obsidian Vault")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)

            Spacer()

            Button(action: { store.refresh() }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .help("Refresh projects")

            Button(action: { NSApplication.shared.terminate(nil) }) {
                Image(systemName: "power")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .help("Quit Obsidian PM")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(NSColor.windowBackgroundColor).opacity(0.3))
    }
}

struct MenuBarRootView: View {
    @ObservedObject var store: ProjectStore

    var filteredProjects: [ProjectItem] {
        if store.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty {
            return store.projects
        }
        return store.projects.filter {
            $0.name.localizedCaseInsensitiveContains(store.searchQuery) ||
            $0.activeFocus.localizedCaseInsensitiveContains(store.searchQuery)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HeaderView(store: store)

            Divider()
                .opacity(0.3)

            // Search Filter
            if store.projects.count > 3 {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                        .font(.system(size: 11))

                    TextField("Filter projects...", text: $store.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.04))
                .cornerRadius(7)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }

            // Project List Scroll
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 10) {
                    if filteredProjects.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "tray")
                                .font(.system(size: 26))
                                .foregroundColor(.secondary.opacity(0.6))
                                .padding(.top, 24)

                            Text("No Projects Found")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.secondary)

                            Button("+ Create First Project") {
                                store.isShowingNewProjectSheet = true
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .buttonStyle(.link)
                            .padding(.bottom, 24)
                        }
                    } else {
                        ForEach(filteredProjects) { project in
                            ProjectCardView(project: project, store: store)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .frame(maxHeight: 380)

            Divider()
                .opacity(0.3)

            FooterView(store: store)
        }
        .frame(width: 370)
        .background(VisualEffectBlur(material: .popover, blendingMode: .behindWindow))
        .sheet(isPresented: $store.isShowingNewProjectSheet) {
            NewProjectSheetView(store: store)
        }
    }
}

// MARK: - App Delegate & StatusItem Coordinator

final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var store: ProjectStore!

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = ProjectStore()

        // Create Popover
        let popover = NSPopover()
        popover.contentSize = NSSize(width: 370, height: 480)
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(rootView: MenuBarRootView(store: store))
        self.popover = popover

        // Create Menu Bar Status Item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            // Modern vector template image
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            if let img = NSImage(systemSymbolName: "diamond.circle.fill", accessibilityDescription: "Obsidian PM")?.withSymbolConfiguration(config) {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "🚦 PM"
            }
            button.action = #selector(togglePopover(_:))
            button.target = self
        }
    }

    @objc func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem.button else { return }

        if popover.isShown {
            popover.performClose(sender)
        } else {
            store.refresh()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stopBridge()
    }
}

// MARK: - App Entry Point

@main
struct ObsidianPMApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
