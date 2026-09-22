import AppKit
import Combine
import ServiceManagement
import SwiftUI
import UserNotifications

// Narada menubar hub: relay between coding agents and an Obsidian vault.
// Visual world: warm ink on parchment-dark surfaces, cinnabar for live/action.
// Operate mode — scan, copy, open in Obsidian. System type. No Cursor branding.

enum NaradaTheme {
    static let accent = Color(hex: 0xC24A3A)
    static let accentPressed = Color(hex: 0xA63D31)
    static let success = Color(hex: 0x3F7A64)
    static let blocked = Color(hex: 0xC23B3B)
    static let review = Color(hex: 0x6B6FA8)
    static let planning = Color(hex: 0xC08A4A)
    static let popoverWidth: CGFloat = 420
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

enum NaradaPaths {
    static var home: String { FileManager.default.homeDirectoryForCurrentUser.path }

    static var vault: String {
        ProcessInfo.processInfo.environment["OBSIDIAN_VAULT_PATH"]
            ?? "\(home)/Library/Mobile Documents/iCloud~md~obsidian/Documents"
    }

    static var projects: String { "\(vault)/My Projects" }
    static var bun: String { "\(home)/.bun/bin/bun" }

    static var repoRoot: String {
        if let env = ProcessInfo.processInfo.environment["NARADA_ROOT"], !env.isEmpty {
            return env
        }
        let candidates = [
            "\(home)/.config/narada",
            "\(home)/.config/obsidian-pm-mcp",
        ]
        for candidate in candidates {
            if FileManager.default.fileExists(atPath: "\(candidate)/http-server.ts") {
                return candidate
            }
        }
        return "\(home)/.config/narada"
    }

    static var httpServer: String { "\(repoRoot)/http-server.ts" }
    static var cli: String { "\(repoRoot)/cli.ts" }
    static var vaultName: String { URL(fileURLWithPath: vault).lastPathComponent }
}

enum ProjectStatus: String {
    case inProgress = "in_progress"
    case completed
    case blocked
    case needsReview = "needs_review"
    case planning
    case unknown

    var label: String {
        switch self {
        case .inProgress: return "In progress"
        case .completed: return "Done"
        case .blocked: return "Blocked"
        case .needsReview: return "Needs review"
        case .planning: return "Planning"
        case .unknown: return "Idle"
        }
    }

    var color: Color {
        switch self {
        case .inProgress: return NaradaTheme.accent
        case .completed: return NaradaTheme.success
        case .blocked: return NaradaTheme.blocked
        case .needsReview: return NaradaTheme.review
        case .planning: return NaradaTheme.planning
        case .unknown: return Color.secondary
        }
    }

    var rank: Int {
        switch self {
        case .blocked: return 0
        case .needsReview: return 1
        case .inProgress: return 2
        case .planning: return 3
        case .unknown: return 4
        case .completed: return 5
        }
    }

    var needsAttention: Bool {
        self == .blocked || self == .needsReview
    }
}

struct ProjectItem: Identifiable, Equatable {
    let id: String
    let name: String
    let status: ProjectStatus
    let lastAgent: String
    let lastUpdated: String
    let activeFocus: String
    let handoffTarget: String?
    let staleHandoff: Bool
}

enum ProjectFilter: String, CaseIterable, Identifiable {
    case attention = "Attention"
    case active = "Active"
    case all = "All"
    case done = "Done"
    var id: String { rawValue }
}

enum LoginLaunch {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ on: Bool) throws {
        if on {
            try SMAppService.mainApp.register()
        } else if SMAppService.mainApp.status == .enabled {
            try SMAppService.mainApp.unregister()
        }
    }
}

@MainActor
final class ProjectStore: ObservableObject {
    @Published var projects: [ProjectItem] = []
    @Published var isBridgeRunning = false
    @Published var copiedFeedbackId: String?
    @Published var filter: ProjectFilter = .active
    @Published var isShowingNewProject = false
    @Published var newProjectName = ""
    @Published var newProjectGoal = ""
    @Published var hoveredProjectId: String?
    @Published var launchesAtLogin = LoginLaunch.isEnabled
    @Published var loginItemError: String?
    @Published var lastError: String?
    @Published var notifyOnAttention: Bool = UserDefaults.standard.object(forKey: "narada.notifyOnAttention") as? Bool ?? true

    private var bridgeProcess: Process?
    private var notifiedAttention: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "narada.notifiedAttention") ?? [])
    private var attentionSeeded = false
    private var adoptedBridgePid: Int32?
    private var timer: Timer?
    private let bridgePort = 4040

    init() {
        refresh()
        Task { await startBridge() }
        timer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
                await self?.syncBridgeStatus()
            }
        }
    }

    func startBridge() async {
        lastError = nil
        if await isHealthy() {
            adoptedBridgePid = Self.listeningPid(port: bridgePort)
            isBridgeRunning = true
            return
        }

        guard FileManager.default.fileExists(atPath: NaradaPaths.httpServer) else {
            lastError = "http-server.ts is missing"
            isBridgeRunning = false
            return
        }
        guard FileManager.default.isExecutableFile(atPath: NaradaPaths.bun) else {
            lastError = "bun not found at \(NaradaPaths.bun)"
            isBridgeRunning = false
            return
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: NaradaPaths.bun)
        proc.arguments = ["run", NaradaPaths.httpServer]
        var env = ProcessInfo.processInfo.environment
        env["OBSIDIAN_VAULT_PATH"] = NaradaPaths.vault
        env["NARADA_ROOT"] = NaradaPaths.repoRoot
        proc.environment = env
        proc.standardInput = FileHandle.nullDevice
        if let log = Self.bridgeLogHandle() {
            proc.standardOutput = log
            proc.standardError = log
        }
        proc.terminationHandler = { [weak self] finished in
            Task { @MainActor in
                guard let self else { return }
                if self.bridgeProcess === finished {
                    self.bridgeProcess = nil
                }
                self.isBridgeRunning = await self.isHealthy()
                if !self.isBridgeRunning {
                    self.lastError = "Bridge exited. Check ~/Library/Logs/Narada-bridge.log"
                }
            }
        }
        do {
            try proc.run()
            bridgeProcess = proc
            adoptedBridgePid = nil
            for _ in 0..<15 {
                try await Task.sleep(nanoseconds: 100_000_000)
                if await isHealthy() {
                    isBridgeRunning = true
                    lastError = nil
                    return
                }
                if !proc.isRunning { break }
            }
            isBridgeRunning = false
            lastError = "Bridge did not stay up on :\(bridgePort). Another process may already own the port."
        } catch {
            isBridgeRunning = false
            lastError = error.localizedDescription
        }
    }

    func stopBridge() {
        if let proc = bridgeProcess, proc.isRunning {
            proc.terminate()
        }
        bridgeProcess = nil
        if let pid = adoptedBridgePid {
            kill(pid, SIGTERM)
        }
        adoptedBridgePid = nil
        if let leftover = Self.listeningPid(port: bridgePort) {
            kill(leftover, SIGTERM)
        }
        isBridgeRunning = false
        lastError = nil
    }

    func toggleBridge() {
        if isBridgeRunning {
            stopBridge()
        } else {
            Task { await startBridge() }
        }
    }

    func syncBridgeStatus() async {
        let healthy = await isHealthy()
        if healthy {
            isBridgeRunning = true
            if adoptedBridgePid == nil, bridgeProcess == nil {
                adoptedBridgePid = Self.listeningPid(port: bridgePort)
            }
        } else if bridgeProcess?.isRunning != true {
            isBridgeRunning = false
        }
    }

    private func isHealthy() async -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(bridgePort)/health") else { return false }
        var request = URLRequest(url: url)
        request.timeoutInterval = 0.4
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return false }
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
            return obj["name"] as? String == "narada-bridge" && obj["status"] as? String == "active"
        } catch {
            return false
        }
    }

    private static func listeningPid(port: Int) -> Int32? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        proc.arguments = ["-nP", "-t", "-iTCP:\(port)", "-sTCP:LISTEN"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return nil
        }
        let text = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return text.split(whereSeparator: \.isNewline)
            .compactMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .first
    }

    private static func bridgeLogHandle() -> FileHandle? {
        let path = NSHomeDirectory() + "/Library/Logs/Narada-bridge.log"
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        guard let handle = FileHandle(forWritingAtPath: path) else { return nil }
        _ = try? handle.seekToEnd()
        return handle
    }

    func refresh() {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: NaradaPaths.projects) else {
            projects = []
            return
        }

        var loaded: [ProjectItem] = []
        for item in items where !item.hasPrefix(".") {
            let itemPath = "\(NaradaPaths.projects)/\(item)"
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: itemPath, isDirectory: &isDir), isDir.boolValue else { continue }

            let dash = readFile("\(itemPath)/01-Dashboard.md")
            let handoff = readFile("\(itemPath)/02-Handoff.md")
            let rawStatus = field(dash, "status") ?? "planning"
            let lastUpdated = field(dash, "last_updated") ?? "Unknown"
            let lastAgent = field(dash, "last_agent") ?? "PM"
            let focus = focusLine(dash)
            let handoffTarget = field(handoff, "to_agent")
            let handoffUpdated = field(handoff, "last_updated") ?? lastUpdated
            let status = ProjectStatus(rawValue: rawStatus.lowercased()) ?? .unknown

            loaded.append(
                ProjectItem(
                    id: item,
                    name: item,
                    status: status,
                    lastAgent: lastAgent,
                    lastUpdated: lastUpdated,
                    activeFocus: focus.isEmpty ? "No active focus yet" : focus,
                    handoffTarget: handoffTarget,
                    staleHandoff: isStale(handoffUpdated, status: status)
                )
            )
        }

        projects = loaded.sorted { a, b in
            if a.staleHandoff != b.staleHandoff { return a.staleHandoff && !b.staleHandoff }
            if a.status.rank != b.status.rank { return a.status.rank < b.status.rank }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        notifyAttentionTransitions(projects)
    }

    func setNotifyOnAttention(_ on: Bool) {
        notifyOnAttention = on
        UserDefaults.standard.set(on, forKey: "narada.notifyOnAttention")
        if on {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    private func attentionKeys(in items: [ProjectItem]) -> Set<String> {
        var keys = Set<String>()
        for item in items {
            if item.status == .blocked { keys.insert("blocked:\(item.id)") }
            if item.staleHandoff { keys.insert("stale:\(item.id)") }
        }
        return keys
    }

    private func notifyAttentionTransitions(_ items: [ProjectItem]) {
        let current = attentionKeys(in: items)
        if !attentionSeeded {
            notifiedAttention = current
            attentionSeeded = true
            UserDefaults.standard.set(Array(notifiedAttention), forKey: "narada.notifiedAttention")
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            return
        }
        guard notifyOnAttention else {
            notifiedAttention = current
            UserDefaults.standard.set(Array(notifiedAttention), forKey: "narada.notifiedAttention")
            return
        }
        let fresh = current.subtracting(notifiedAttention)
        for key in fresh {
            let parts = key.split(separator: ":", maxSplits: 1)
            let kind = parts.first.map(String.init) ?? "blocked"
            let name = parts.count > 1 ? String(parts[1]) : "A project"
            let title = kind == "stale" ? "\(name) handoff is stale" : "\(name) is blocked"
            let body = items.first(where: { $0.id == name })?.activeFocus ?? "Open Narada for the next step."
            fireAttentionNotification(title: title, body: body)
        }
        notifiedAttention = current
        UserDefaults.standard.set(Array(notifiedAttention), forKey: "narada.notifiedAttention")
    }

    private func fireAttentionNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "narada-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    var visibleProjects: [ProjectItem] {
        switch filter {
        case .all:
            return projects
        case .attention:
            return projects.filter { $0.status.needsAttention || $0.staleHandoff }
        case .active:
            return projects.filter { $0.status != .completed }
        case .done:
            return projects.filter { $0.status == .completed }
        }
    }

    func copyContext(for project: ProjectItem) {
        let dir = "\(NaradaPaths.projects)/\(project.name)"
        let prd = readFile("\(dir)/00-PRD.md")
        let dash = readFile("\(dir)/01-Dashboard.md")
        let handoff = readFile("\(dir)/02-Handoff.md")
        let prompt = """
        [PROJECT CONTEXT: \(project.name)]
        Tracked in the Obsidian vault via Narada.

        === PRD & SPECIFICATIONS ===
        \(prd)

        === LIVE STATUS DASHBOARD ===
        \(dash)

        === ACTIVE AGENT HANDOFF ===
        \(handoff)

        INSTRUCTIONS:
        1. Review the requirements and latest handoff steps above.
        2. Execute the necessary technical implementation.
        3. When finished, summarize outcomes for the PM in plain English.
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt, forType: .string)
        triggerFeedback(id: "context-\(project.id)")
    }

    func copyHandoff(for project: ProjectItem) {
        let content = readFile("\(NaradaPaths.projects)/\(project.name)/02-Handoff.md")
        let active: String
        if let range = content.range(of: "## 📜 Handoff Archive") {
            active = String(content[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            active = content
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(active, forType: .string)
        triggerFeedback(id: "handoff-\(project.id)")
    }

    func openProjectInObsidian(_ project: ProjectItem) {
        openObsidian(file: "My Projects/\(project.name)/01-Dashboard.md")
    }

    func openVaultInObsidian() {
        openObsidian(file: "My Projects")
    }

    func archive(_ project: ProjectItem) {
        runCLI(["archive", project.name])
        refresh()
    }

    func createProject(name: String, goal: String) {
        runCLI(["init", name, goal.isEmpty ? "Initialized by PM" : goal])
        refresh()
    }

    func toggleLoginItem() {
        do {
            try LoginLaunch.setEnabled(!launchesAtLogin)
            launchesAtLogin = LoginLaunch.isEnabled
            loginItemError = nil
        } catch {
            loginItemError = error.localizedDescription
        }
    }

    private func openObsidian(file: String) {
        let vault = NaradaPaths.vaultName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let encodedFile = file.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "obsidian://open?vault=\(vault)&file=\(encodedFile)") {
            NSWorkspace.shared.open(url)
            return
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: NaradaPaths.vault))
    }

    private func runCLI(_ args: [String]) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: NaradaPaths.bun)
        proc.arguments = ["run", NaradaPaths.cli] + args
        var env = ProcessInfo.processInfo.environment
        env["OBSIDIAN_VAULT_PATH"] = NaradaPaths.vault
        proc.environment = env
        try? proc.run()
        proc.waitUntilExit()
    }

    private func triggerFeedback(id: String) {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        copiedFeedbackId = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            if self?.copiedFeedbackId == id { self?.copiedFeedbackId = nil }
        }
    }
}

private func readFile(_ path: String) -> String {
    (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
}

private func field(_ content: String, _ key: String) -> String? {
    guard let regex = try? NSRegularExpression(pattern: "\(key):\\s*\"?([^\\n\\r\"]+)\"?") else { return nil }
    let range = NSRange(content.startIndex..<content.endIndex, in: content)
    guard let match = regex.firstMatch(in: content, range: range),
          let swiftRange = Range(match.range(at: 1), in: content) else { return nil }
    return String(content[swiftRange]).trimmingCharacters(in: .whitespaces)
}

private func focusLine(_ content: String) -> String {
    guard let regex = try? NSRegularExpression(pattern: "## 🎯 Active Focus\\n([^\\n\\r]+)") else { return "" }
    let range = NSRange(content.startIndex..<content.endIndex, in: content)
    guard let match = regex.firstMatch(in: content, range: range),
          let swiftRange = Range(match.range(at: 1), in: content) else { return "" }
    return String(content[swiftRange]).trimmingCharacters(in: .whitespaces)
}

private func isStale(_ stamp: String, status: ProjectStatus) -> Bool {
    if status == .completed { return false }
    let parts = stamp.split(separator: " ")
    guard parts.count >= 2 else { return false }
    let dateParts = parts[0].split(separator: "-").compactMap { Int($0) }
    let timeParts = parts[1].split(separator: ":").compactMap { Int($0) }
    guard dateParts.count == 3, timeParts.count >= 2 else { return false }
    var comps = DateComponents()
    comps.year = dateParts[0]
    comps.month = dateParts[1]
    comps.day = dateParts[2]
    comps.hour = timeParts[0]
    comps.minute = timeParts[1]
    guard let date = Calendar.current.date(from: comps) else { return false }
    return Date().timeIntervalSince(date) >= 48 * 3600
}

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

struct HubView: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeaderBar(store: store)
            Divider().opacity(0.35)
            FilterBar(store: store)
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if store.projects.isEmpty {
                        EmptyVault(store: store)
                    } else if store.visibleProjects.isEmpty {
                        EmptyFilter(filter: store.filter)
                    } else {
                        ForEach(store.visibleProjects) { project in
                            ProjectCard(project: project, store: store)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .frame(maxHeight: 460)
            Divider().opacity(0.35)
            FooterBar(store: store)
        }
        .frame(width: NaradaTheme.popoverWidth)
        .background(VisualEffect())
        .sheet(isPresented: $store.isShowingNewProject) {
            NewProjectSheet(store: store)
        }
    }
}

struct HeaderBar: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(NaradaTheme.accent)
                    .frame(width: 28, height: 28)
                Image(systemName: "arrow.triangle.swap")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 16, height: 16)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text("Narada")
                    .font(.system(size: 14, weight: .semibold))
                Text("Relay for your agents")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Button(action: store.toggleBridge) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(store.isBridgeRunning ? NaradaTheme.success : NaradaTheme.planning)
                        .frame(width: 7, height: 7)
                    Text(store.isBridgeRunning ? "Live :4040" : "Bridge off")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.vertical, 1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
            .help(
                store.lastError
                    ?? (store.isBridgeRunning ? "Pause the local HTTP bridge" : "Start the local HTTP bridge")
            )

            IconButton(systemName: "plus", help: "New project") {
                store.isShowingNewProject = true
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, store.lastError == nil ? 14 : 6)

        if let error = store.lastError {
            Text(error)
                .font(.system(size: 11))
                .foregroundStyle(NaradaTheme.blocked)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
        }
        }
    }
}

struct FilterBar: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        HStack(spacing: 6) {
            ForEach(ProjectFilter.allCases) { filter in
                let selected = store.filter == filter
                Button {
                    store.filter = filter
                } label: {
                    Text(filter.rawValue)
                        .font(.system(size: 11, weight: selected ? .semibold : .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule(style: .continuous)
                                .fill(selected ? NaradaTheme.accent.opacity(0.16) : Color.primary.opacity(0.05))
                        )
                        .foregroundStyle(selected ? NaradaTheme.accent : Color.secondary)
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

struct ProjectCard: View {
    let project: ProjectItem
    @ObservedObject var store: ProjectStore

    private var hovered: Bool { store.hoveredProjectId == project.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(project.name)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(project.activeFocus)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                StatusBadge(status: project.status)
            }

            HStack(spacing: 10) {
                MetaChip(systemName: "person.crop.rectangle", text: project.lastAgent)
                MetaChip(systemName: "clock", text: project.lastUpdated)
                if let target = project.handoffTarget, !target.isEmpty {
                    MetaChip(systemName: "arrow.right", text: target, tint: NaradaTheme.accent)
                }
                if project.staleHandoff {
                    MetaChip(systemName: "exclamationmark.circle", text: "Stale", tint: NaradaTheme.planning)
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ActionButton(
                        title: store.copiedFeedbackId == "context-\(project.id)" ? "Copied" : "Copy context",
                        systemName: store.copiedFeedbackId == "context-\(project.id)" ? "checkmark" : "doc.on.doc",
                        kind: .primary
                    ) {
                        store.copyContext(for: project)
                    }

                    ActionButton(
                        title: store.copiedFeedbackId == "handoff-\(project.id)" ? "Copied" : "Copy handoff",
                        systemName: store.copiedFeedbackId == "handoff-\(project.id)" ? "checkmark" : "arrow.triangle.swap",
                        kind: .secondary
                    ) {
                        store.copyHandoff(for: project)
                    }
                }

                HStack(spacing: 8) {
                    ActionButton(title: "Open in Obsidian", systemName: "book.closed", kind: .ghost) {
                        store.openProjectInObsidian(project)
                    }
                    .help("Opens this project’s dashboard in Obsidian")

                    ActionButton(title: "Archive", systemName: "archivebox", kind: .ghost) {
                        store.archive(project)
                    }
                    .help("Move this project to My Projects/.archive")
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(hovered ? 0.92 : 0.72))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(hovered ? NaradaTheme.accent.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 1)
        )
        .onHover { hovering in
            store.hoveredProjectId = hovering ? project.id : nil
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(project.name), \(project.status.label)")
    }
}

struct StatusBadge: View {
    let status: ProjectStatus
    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(status.color)
                .frame(width: 6, height: 6)
            Text(status.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(status.color)
                .padding(.vertical, 1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule(style: .continuous).fill(status.color.opacity(0.14)))
        .fixedSize()
    }
}

struct MetaChip: View {
    let systemName: String
    let text: String
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 12, height: 12)
            Text(text)
                .font(.system(size: 11))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.vertical, 2)
    }
}

enum ActionKind { case primary, secondary, ghost }

struct ActionButton: View {
    let title: String
    let systemName: String
    let kind: ActionKind
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: systemName)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 14, height: 14)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.vertical, 1)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(background)
            .foregroundStyle(foreground)
            .overlay(overlay)
        }
        .buttonStyle(.plain)
    }

    private var foreground: Color {
        switch kind {
        case .primary: return .white
        case .secondary, .ghost: return Color.primary.opacity(0.9)
        }
    }

    @ViewBuilder
    private var background: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(kind == .primary ? NaradaTheme.accent : Color.primary.opacity(kind == .ghost ? 0.04 : 0.07))
    }

    @ViewBuilder
    private var overlay: some View {
        if kind != .primary {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        }
    }
}

struct IconButton: View {
    let systemName: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 14, height: 14)
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(Color.primary.opacity(0.10), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct EmptyVault: View {
    @ObservedObject var store: ProjectStore
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "arrow.triangle.swap")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(NaradaTheme.accent)
                .frame(width: 28, height: 28)
            Text("Nothing in the vault yet")
                .font(.system(size: 14, weight: .semibold))
            Text("Narada keeps a shared board in Obsidian so agents can pick up where the last one stopped. Create a project, then copy context into the next session.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ActionButton(title: "New project", systemName: "plus", kind: .primary) {
                    store.isShowingNewProject = true
                }
                ActionButton(title: "Open vault in Obsidian", systemName: "book.closed", kind: .secondary) {
                    store.openVaultInObsidian()
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct EmptyFilter: View {
    let filter: ProjectFilter
    var body: some View {
        Text(filter == .done ? "No completed projects." : "Nothing needs attention right now.")
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FooterBar: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button(action: store.openVaultInObsidian) {
                    HStack(spacing: 7) {
                        Image(systemName: "book.closed")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 14, height: 14)
                        Text("Open vault in Obsidian")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.vertical, 1)
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                .help("Opens My Projects in your Obsidian vault")

                Spacer()

                IconButton(systemName: "arrow.clockwise", help: "Refresh") {
                    store.refresh()
                }
                IconButton(systemName: "power", help: "Quit Narada") {
                    NSApplication.shared.terminate(nil)
                }
            }

            Toggle(isOn: Binding(
                get: { store.launchesAtLogin },
                set: { _ in store.toggleLoginItem() }
            )) {
                Text("Open Narada at login")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .toggleStyle(.checkbox)
            .help("Off by default. Turn on if you want the bridge waiting before any agent starts.")

            Toggle(isOn: Binding(
                get: { store.notifyOnAttention },
                set: { store.setNotifyOnAttention($0) }
            )) {
                Text("Notify when blocked or stale")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .toggleStyle(.checkbox)
            .help("One notification per state change. Default on.")

            if let error = store.loginItemError {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(NaradaTheme.blocked)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

struct NewProjectSheet: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New project")
                .font(.system(size: 15, weight: .semibold))
            Text("Creates PRD, dashboard, and handoff notes in your Obsidian vault.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                Text("Name")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField("Subsume", text: $store.newProjectName)
                    .textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Goal")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField("What should the next agent ship?", text: $store.newProjectGoal)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Button("Cancel") { store.isShowingNewProject = false }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Create in Obsidian") {
                    store.createProject(name: store.newProjectName, goal: store.newProjectGoal)
                    store.newProjectName = ""
                    store.newProjectGoal = ""
                    store.isShowingNewProject = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(store.newProjectName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var store: ProjectStore!
    private var eventMonitor: Any?
    private var termSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        store = ProjectStore()
        installTerminationTrap()

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: NaradaTheme.popoverWidth, height: 560)
        popover.contentViewController = NSHostingController(rootView: HubView(store: store))
        self.popover = popover

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            if let img = NSImage(systemSymbolName: "arrow.triangle.swap", accessibilityDescription: "Narada")?
                .withSymbolConfiguration(config)
            {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "Narada"
            }
            button.action = #selector(togglePopover(_:))
            button.target = self
        }

        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            if self?.popover.isShown == true {
                self?.popover.performClose(nil)
            }
        }
    }

    @objc func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            store.refresh()
            store.launchesAtLogin = LoginLaunch.isEnabled
            Task { await store.syncBridgeStatus() }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stopBridge()
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
    }

    private func installTerminationTrap() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            self?.store.stopBridge()
            NSApp.terminate(nil)
        }
        source.resume()
        termSource = source
    }
}

@main
enum NaradaMain {
    nonisolated(unsafe) static var delegate: AppDelegate?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        NaradaMain.delegate = delegate
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
