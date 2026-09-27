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
    // Light mode inks (≥ 4.5:1 on #F7F1EA)
    static let planningInk = Color(hex: 0x7A4E20)     // 6.37:1
    static let reviewInk = Color(hex: 0x4A4E7A)       // 7.03:1
    static let accentInk = Color(hex: 0x9B3A2E)       // 6.16:1
    static let successInk = Color(hex: 0x2F5C4C)      // 6.79:1
    static let blockedInk = Color(hex: 0x8F2E2E)      // 7.21:1
    
    // Dark mode inks (≥ 4.5:1 on #1C1814)
    static let planningInkDark = Color(hex: 0xD4A056) // 7.53:1
    static let reviewInkDark = Color(hex: 0x9498CC)   // 6.40:1
    static let accentInkDark = Color(hex: 0xD95A4A)   // 4.63:1
    static let successInkDark = Color(hex: 0x5EAA8A)  // 6.38:1
    static let blockedInkDark = Color(hex: 0xD95D5D)  // 4.77:1
    static let parchmentDark = Color(hex: 0x1C1814)
    static let paper = Color(hex: 0xF7F1EA)
    static let darkInk = Color(hex: 0xF4EDE4)
    static let lightInk = Color(hex: 0x1C1814)
    static let obsidian = Color(hex: 0x7C5CDB)
    static let popoverWidth: CGFloat = 420
    static let popoverHeight: CGFloat = 600
    static let buttonHeight: CGFloat = 28
    static let iconSlot: CGFloat = 14
    static let markCorner: CGFloat = 8

    // Semantic Status Tokens
    static let statusActive = accent
    static let statusSuccess = success
    static let statusBlocked = blocked
    static let statusReview = review
    static let statusPlanning = planning
    static let statusIdle = Color.secondary

    // Spacing Tokens
    static let spaceXs: CGFloat = 4
    static let spaceSm: CGFloat = 8
    static let spaceMd: CGFloat = 16
    static let spaceLg: CGFloat = 24

    // Radii Tokens
    static let radiusSm: CGFloat = 4
    static let radiusMd: CGFloat = 8
    static let radiusPill: CGFloat = 999

    static func statusInk(for status: ProjectStatus, colorScheme: ColorScheme) -> Color {
        let isDark = colorScheme == .dark
        switch status {
        case .blocked: return isDark ? blockedInkDark : blockedInk
        case .needsReview: return isDark ? reviewInkDark : reviewInk
        case .inProgress: return isDark ? accentInkDark : accentInk
        case .completed: return isDark ? successInkDark : successInk
        case .planning: return isDark ? planningInkDark : planningInk
        case .unknown: return Color.secondary
        }
    }
}

enum NaradaAppearance: String, CaseIterable, Identifiable {
    case system, light, dark, parchment
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        case .parchment: return "Parchment"
        }
    }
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
        case .inProgress: return NaradaTheme.statusActive
        case .completed: return NaradaTheme.statusSuccess
        case .blocked: return NaradaTheme.statusBlocked
        case .needsReview: return NaradaTheme.statusReview
        case .planning: return NaradaTheme.statusPlanning
        case .unknown: return NaradaTheme.statusIdle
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

    var attentionRank: Int {
        if status == .blocked { return 0 }
        if status == .needsReview { return 1 }
        if staleHandoff { return 2 }
        return status.rank + 3
    }

    // The canonical attention predicate used for rails, badges, and notifications
    var needsAttention: Bool {
        status == .blocked || status == .needsReview || staleHandoff
    }

    var railColor: Color {
        if status == .blocked { return NaradaTheme.blocked }
        if status == .needsReview { return NaradaTheme.review }
        if staleHandoff { return NaradaTheme.planning }
        return status.color
    }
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
    @Published var isShowingSettings = false
    @Published var pendingArchive: ProjectItem?
    @Published var appearanceMode: NaradaAppearance = {
        if let raw = UserDefaults.standard.string(forKey: "narada.appearance"),
           let mode = NaradaAppearance(rawValue: raw) {
            return mode
        }
        return .system
    }()

    private var bridgeProcess: Process?
    private var notifiedAttention: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "narada.notifiedAttention") ?? [])
    private var attentionSeeded = false
    private var adoptedBridgePid: Int32?
    private var timer: Timer?
    private var copyGeneration = 0
    private var filterTouched = false
    private let bridgePort = 4040

    init() {
        refresh()
        applyAppearance()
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
            lastError = "Bridge did not stay up. Another process may already own the local port."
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
            if a.attentionRank != b.attentionRank { return a.attentionRank < b.attentionRank }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        notifyAttentionTransitions(projects)
        if !filterTouched {
            filter = attentionCount > 0 ? .attention : .active
        }
    }

    func setNotifyOnAttention(_ on: Bool) {
        notifyOnAttention = on
        UserDefaults.standard.set(on, forKey: "narada.notifyOnAttention")
        if on {
            requestNotificationAuthorization()
        }
    }

    private func requestNotificationAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                NSLog("Narada: notification authorization request failed: \(error.localizedDescription)")
            } else {
                NSLog("Narada: notification authorization request completed, granted=\(granted)")
            }
        }
    }

    private func attentionKeys(in items: [ProjectItem]) -> Set<String> {
        var keys = Set<String>()
        for item in items where item.needsAttention {
            if item.status == .blocked {
                keys.insert("blocked:\(item.id)")
            } else if item.status == .needsReview {
                keys.insert("review:\(item.id)")
            } else if item.staleHandoff {
                keys.insert("stale:\(item.id)")
            }
        }
        return keys
    }

    private func notifyAttentionTransitions(_ items: [ProjectItem]) {
        let current = attentionKeys(in: items)
        if !attentionSeeded {
            notifiedAttention = current
            attentionSeeded = true
            UserDefaults.standard.set(Array(notifiedAttention), forKey: "narada.notifiedAttention")
            requestNotificationAuthorization()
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
            let title: String
            switch kind {
            case "stale": title = "\(name) handoff is stale"
            case "review": title = "\(name) needs review"
            default: title = "\(name) is blocked"
            }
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
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            NSLog("Narada: notification authorizationStatus=\(settings.authorizationStatus.rawValue) before firing \"\(title)\"")
        }
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                NSLog("Narada: failed to deliver notification \"\(title)\": \(error.localizedDescription)")
            } else {
                NSLog("Narada: notification \"\(title)\" accepted by UNUserNotificationCenter")
            }
        }
    }

    var visibleProjects: [ProjectItem] {
        switch filter {
        case .all:
            return projects
        case .attention:
            return projects.filter(\.needsAttention)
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
        if prd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           dash.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           handoff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lastError = "No notes yet for \(project.name)."
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt, forType: .string)
        lastError = nil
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
        let status = runCLI(["archive", project.name])
        if status != 0 {
            lastError = "Could not archive \(project.name)."
            return
        }
        pendingArchive = nil
        lastError = nil
        refresh()
    }

    @discardableResult
    func createProject(name: String, goal: String) -> Bool {
        let status = runCLI(["init", name, goal.isEmpty ? "Initialized by PM" : goal])
        if status != 0 {
            lastError = "Could not create \(name)."
            return false
        }
        lastError = nil
        refresh()
        return true
    }

    func selectFilter(_ next: ProjectFilter) {
        filter = next
        filterTouched = true
    }

    func dismissLayer() -> Bool {
        if pendingArchive != nil {
            pendingArchive = nil
            return true
        }
        if isShowingNewProject {
            isShowingNewProject = false
            return true
        }
        if isShowingSettings {
            isShowingSettings = false
            return true
        }
        return false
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
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+?#=")
        let vault = NaradaPaths.vaultName.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let encodedFile = file.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        if let url = URL(string: "obsidian://open?vault=\(vault)&file=\(encodedFile)") {
            NSWorkspace.shared.open(url)
            return
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: NaradaPaths.vault))
    }

    @discardableResult
    private func runCLI(_ args: [String]) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: NaradaPaths.bun)
        proc.arguments = ["run", NaradaPaths.cli] + args
        var env = ProcessInfo.processInfo.environment
        env["OBSIDIAN_VAULT_PATH"] = NaradaPaths.vault
        proc.environment = env
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            lastError = error.localizedDescription
            return 1
        }
    }

    private func triggerFeedback(id: String) {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        copyGeneration += 1
        let generation = copyGeneration
        copiedFeedbackId = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, self.copyGeneration == generation else { return }
            self.copiedFeedbackId = nil
        }
    }

    var attentionCount: Int {
        projects.filter(\.needsAttention).count
    }

    var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    func setAppearance(_ mode: NaradaAppearance) {
        appearanceMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "narada.appearance")
        applyAppearance()
    }

    func applyAppearance() {
        switch appearanceMode {
        case .system:
            NSApp.appearance = nil
        case .light, .parchment:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

private func readFile(_ path: String) -> String {
    (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
}

private let fieldRegexes: [String: NSRegularExpression] = {
    var dict = [String: NSRegularExpression]()
    let keys = ["status", "last_updated", "last_agent", "to_agent"]
    for key in keys {
        if let regex = try? NSRegularExpression(pattern: "\(key):\\s*\"?([^\\n\\r\"]+)\"?") {
            dict[key] = regex
        }
    }
    return dict
}()

private func field(_ content: String, _ key: String) -> String? {
    let regex: NSRegularExpression
    if let cached = fieldRegexes[key] {
        regex = cached
    } else if let dynamicRegex = try? NSRegularExpression(pattern: "\(key):\\s*\"?([^\\n\\r\"]+)\"?") {
        regex = dynamicRegex
    } else {
        return nil
    }
    let range = NSRange(content.startIndex..<content.endIndex, in: content)
    guard let match = regex.firstMatch(in: content, range: range),
          let swiftRange = Range(match.range(at: 1), in: content) else { return nil }
    return String(content[swiftRange]).trimmingCharacters(in: .whitespaces)
}

private let focusLineRegex = try? NSRegularExpression(pattern: "## 🎯 Active Focus\\n([^\\n\\r]+)")

private func focusLine(_ content: String) -> String {
    guard let regex = focusLineRegex else { return "" }
    let range = NSRange(content.startIndex..<content.endIndex, in: content)
    guard let match = regex.firstMatch(in: content, range: range),
          let swiftRange = Range(match.range(at: 1), in: content) else { return "" }
    return String(content[swiftRange]).trimmingCharacters(in: .whitespaces)
}

private func parseTimestamp(_ stamp: String) -> Date? {
    let parts = stamp.split(whereSeparator: { $0 == " " || $0 == "T" })
    guard parts.count >= 2 else { return nil }
    let dateParts = parts[0].split(separator: "-").compactMap { Int($0) }
    let timeParts = parts[1].split(separator: ":").compactMap { Int($0) }
    guard dateParts.count == 3, timeParts.count >= 2 else { return nil }
    var comps = DateComponents()
    comps.year = dateParts[0]
    comps.month = dateParts[1]
    comps.day = dateParts[2]
    comps.hour = timeParts[0]
    comps.minute = timeParts[1]
    return Calendar.current.date(from: comps)
}

private func isStale(_ stamp: String, status: ProjectStatus) -> Bool {
    if status == .completed { return false }
    guard let date = parseTimestamp(stamp) else { return false }
    return Date().timeIntervalSince(date) >= 48 * 3600
}

private let relativeDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.setLocalizedDateFormatFromTemplate("d MMM")
    return formatter
}()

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
            }
            Rectangle()
                .fill(Color.primary.opacity(0.10))
                .frame(height: 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }
}

func relativeStamp(_ stamp: String) -> String {
    guard let date = parseTimestamp(stamp) else { return stamp }
    if Calendar.current.isDateInToday(date) {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }
    return relativeDateFormatter.string(from: date)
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

struct HubView: View {
    @ObservedObject var store: ProjectStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let pending = store.pendingArchive {
                ArchiveConfirmLayer(project: pending, store: store)
            } else if store.isShowingSettings {
                SettingsLayer(store: store)
            } else if store.isShowingNewProject {
                NewProjectSheet(store: store)
            } else {
                HeaderBar(store: store)
                FilterBar(store: store)
                ScrollView(.vertical, showsIndicators: false) {
                    if store.projects.isEmpty {
                        EmptyVault(store: store)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 20)
                    } else if store.visibleProjects.isEmpty {
                        EmptyFilter(filter: store.filter)
                            .padding(.horizontal, 16)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(store.visibleProjects.enumerated()), id: \.element.id) { index, project in
                                ProjectCard(project: project, store: store)
                                if index < store.visibleProjects.count - 1 {
                                    Rectangle()
                                        .fill(Color.primary.opacity(0.08))
                                        .frame(height: 1)
                                        .padding(.leading, 20)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 10)
                    }
                }
                .frame(maxHeight: 460)
                Rectangle().fill(Color.primary.opacity(0.10)).frame(height: 1)
                FooterBar(store: store)
            }
        }
        .frame(width: NaradaTheme.popoverWidth, height: NaradaTheme.popoverHeight)
        .background(
            ZStack {
                VisualEffect()
                parchmentFill.opacity(reduceTransparency || store.appearanceMode == .parchment ? 1 : 0.88)
            }
        )
        .foregroundStyle(ink)
    }

    private var parchmentFill: Color {
        if store.appearanceMode == .parchment { return NaradaTheme.paper }
        return colorScheme == .dark ? NaradaTheme.parchmentDark : NaradaTheme.paper
    }

    private var ink: Color {
        if store.appearanceMode == .parchment { return NaradaTheme.lightInk }
        return colorScheme == .dark ? NaradaTheme.darkInk : NaradaTheme.lightInk
    }

    private var reduceTransparency: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }
}

struct HeaderBar: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VeenaMark()

                VStack(alignment: .leading, spacing: 1) {
                    Text("Narada")
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(-0.2)
                    Text("Relay for your agents")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Button(action: store.toggleBridge) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.isBridgeRunning ? NaradaTheme.success : NaradaTheme.planning)
                            .frame(width: 7, height: 7)
                        Text(store.isBridgeRunning ? "Live" : "Bridge off")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: NaradaTheme.buttonHeight)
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
                .accessibilityLabel(store.isBridgeRunning ? "Pause bridge" : "Start bridge")
                .accessibilityAddTraits(store.isBridgeRunning ? [.isSelected] : [])

                IconButton(systemName: "plus", help: "New project") {
                    store.isShowingNewProject = true
                }
                IconButton(systemName: "gearshape", help: "Settings") {
                    store.isShowingSettings = true
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, store.lastError == nil ? 10 : 6)

            if let error = store.lastError {
                Text(error)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(NaradaTheme.blocked)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
    }
}

struct FilterBar: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: ProjectStore
    @FocusState private var focusedFilter: ProjectFilter?

    var body: some View {
        HStack(spacing: 16) {
            ForEach(ProjectFilter.allCases) { filter in
                let selected = store.filter == filter
                Button {
                    store.selectFilter(filter)
                } label: {
                    VStack(spacing: 7) {
                        HStack(spacing: 5) {
                            Text(filter.rawValue)
                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                .tracking(0.2)
                            if filter == .attention, store.attentionCount > 0 {
                                Text("\(store.attentionCount)")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(NaradaTheme.accent))
                            }
                        }
                        .foregroundStyle(selected ? (colorScheme == .dark ? NaradaTheme.accentInkDark : NaradaTheme.accentInk) : Color.secondary)
                        Rectangle()
                            .fill(selected ? NaradaTheme.accent : Color.clear)
                            .frame(height: 2)
                    }
                    .padding(.horizontal, 4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(focusedFilter == filter ? NaradaTheme.accent : Color.clear, lineWidth: 2)
                            .padding(-4)
                    )
                }
                .buttonStyle(.plain)
                .focusable()
                .focused($focusedFilter, equals: filter)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
        }
        .animation(.easeInOut(duration: 0.1), value: focusedFilter)
    }
}

struct ProjectCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let project: ProjectItem
    @ObservedObject var store: ProjectStore
    @FocusState private var isFocused: Bool
    @FocusState private var isHandoffFocused: Bool
    @FocusState private var isOpenFocused: Bool

    private var hovered: Bool { store.hoveredProjectId == project.id }
    private var copiedContext: Bool { store.copiedFeedbackId == "context-\(project.id)" }
    private var copiedHandoff: Bool { store.copiedFeedbackId == "handoff-\(project.id)" }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Rectangle()
                .fill(project.needsAttention ? project.railColor : Color.clear)
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.name)
                            .font(.system(size: 14, weight: .semibold))
                            .tracking(-0.2)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(project.activeFocus)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    StatusBadge(status: project.status, attention: project.needsAttention)
                }

                HStack(spacing: 0) {
                    Text(project.lastAgent)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text("  ·  ")
                    Text(relativeStamp(project.lastUpdated))
                        .monospacedDigit()
                    if let target = project.handoffTarget, !target.isEmpty {
                        Text("  ·  ")
                        Text("→ \(target)")
                            .foregroundStyle(colorScheme == .dark ? NaradaTheme.accentInkDark : NaradaTheme.accentInk)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if project.staleHandoff {
                        Text("  ·  ")
                        Text("Stale")
                            .foregroundStyle(colorScheme == .dark ? NaradaTheme.planningInkDark : NaradaTheme.planningInk)
                            .fontWeight(.semibold)
                    }
                    Spacer(minLength: 0)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    ActionButton(
                        title: copiedContext ? "Copied" : "Copy context",
                        systemName: copiedContext ? "checkmark" : "doc.on.doc",
                        kind: .primary
                    ) {
                        store.copyContext(for: project)
                    }

                    Button(action: { store.copyHandoff(for: project) }) {
                        Text(copiedHandoff ? "Copied" : "Handoff")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 8)
                            .frame(height: NaradaTheme.buttonHeight)
                            .contentShape(Rectangle())
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(isHandoffFocused ? NaradaTheme.accent : Color.clear, lineWidth: 2)
                            )
                    }
                    .buttonStyle(.plain)
                    .focusable()
                    .focused($isHandoffFocused)
                    .help("Copy the live handoff")

                    Button(action: { store.openProjectInObsidian(project) }) {
                        HStack(spacing: 6) {
                            ObsidianShard()
                            Text("Open")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 8)
                        .frame(height: NaradaTheme.buttonHeight)
                        .contentShape(Rectangle())
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(isOpenFocused ? NaradaTheme.accent : Color.clear, lineWidth: 2)
                        )
                    }
                    .buttonStyle(.plain)
                    .focusable()
                    .focused($isOpenFocused)
                    .help("Opens this project’s dashboard in Obsidian")

                    Spacer(minLength: 0)

                    IconButton(systemName: "ellipsis", help: "Archive \(project.name)") {
                        store.pendingArchive = project
                    }
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 16)
            .padding(.vertical, 16)
        }
        .background(hovered || isFocused ? NaradaTheme.accent.opacity(0.06) : Color.clear)
        .overlay(
            Rectangle()
                .stroke(isFocused ? NaradaTheme.accent : Color.clear, lineWidth: 2)
        )
        .focusable()
        .focused($isFocused)
        .onKeyPress(.return) {
            guard isFocused else { return .ignored }
            store.copyContext(for: project)
            return .handled
        }
        .onHover { hovering in
            if hovering {
                store.hoveredProjectId = project.id
            } else if store.hoveredProjectId == project.id {
                store.hoveredProjectId = nil
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(project.staleHandoff ? "\(project.name), \(project.status.label), stale handoff" : "\(project.name), \(project.status.label)")
        .animation(.easeInOut(duration: 0.1), value: isFocused)
    }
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
            Text(status.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ink)
        }
        .padding(.horizontal, attention ? 11 : 9)
        .padding(.vertical, attention ? 6 : 4)
        .background(Capsule(style: .continuous).fill(status.color.opacity(attention ? 0.18 : 0.12)))
        .fixedSize()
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
                    .frame(width: NaradaTheme.iconSlot, height: NaradaTheme.iconSlot)
                    .padding(2)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 10)
            .frame(height: NaradaTheme.buttonHeight)
        }
        .buttonStyle(NaradaActionStyle(kind: kind))
        .focusable()
    }
}

struct NaradaActionStyle: ButtonStyle {
    let kind: ActionKind
    @Environment(\.isFocused) private var isFocused: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        configuration.label
            .foregroundStyle(kind == .primary ? Color.white : Color.primary.opacity(0.9))
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(fill(pressed: pressed))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isFocused ? (kind == .primary ? Color.white : NaradaTheme.accent) : (kind == .primary ? Color.clear : Color.primary.opacity(0.12)), lineWidth: isFocused ? 2 : 1)
            )
            .scaleEffect((pressed && !reduce) ? 0.97 : 1)
            .animation(reduce ? nil : .easeOut(duration: 0.12), value: pressed)
            .animation(.easeInOut(duration: 0.1), value: isFocused)
    }

    private func fill(pressed: Bool) -> Color {
        switch kind {
        case .primary:
            return pressed ? NaradaTheme.accentPressed : NaradaTheme.accent
        case .secondary:
            return Color.primary.opacity(0.07)
        case .ghost:
            return Color.primary.opacity(0.04)
        }
    }
}

struct IconButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: NaradaTheme.iconSlot, height: NaradaTheme.iconSlot)
                .padding(7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(isFocused ? NaradaTheme.accent : Color.primary.opacity(0.10), lineWidth: isFocused ? 2 : 1)
                )
        }
        .buttonStyle(.plain)
        .focusable()
        .focused($isFocused)
        .help(help)
        .accessibilityLabel(help)
        .animation(.easeInOut(duration: 0.1), value: isFocused)
    }
}

struct EmptyVault: View {
    @ObservedObject var store: ProjectStore
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VeenaMark(size: 36)
            Text("No projects yet")
                .font(.system(size: 15, weight: .semibold))
                .tracking(-0.2)
            Text("Your vault is empty. Create a project so the next agent can pick up where you stop.")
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

    private var copy: String {
        switch filter {
        case .attention: return "Nothing needs attention right now."
        case .active: return "No active projects."
        case .all: return "The vault is empty."
        case .done: return "No completed projects."
        }
    }

    var body: some View {
        Text(copy)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FooterBar: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        HStack(spacing: 10) {
            Button(action: store.openVaultInObsidian) {
                HStack(spacing: 7) {
                    ObsidianShard()
                    Text("Open vault in Obsidian")
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 4)
                .frame(height: NaradaTheme.buttonHeight)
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
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

struct NewProjectSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: ProjectStore
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LayerHeader(title: "New project") {
                store.isShowingNewProject = false
            }
            KolamRule()

            VStack(alignment: .leading, spacing: 16) {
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
                        .focused($isNameFocused)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Goal")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("What should the next agent ship?", text: $store.newProjectGoal)
                        .textFieldStyle(.roundedBorder)
                }

                if let error = store.lastError {
                    Text(error)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk)
                }

                Spacer()

                HStack {
                    Button("Cancel") { store.isShowingNewProject = false }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    ActionButton(
                        title: "Create in Obsidian",
                        systemName: "plus",
                        kind: .primary
                    ) {
                        if store.createProject(name: store.newProjectName, goal: store.newProjectGoal) {
                            store.newProjectName = ""
                            store.newProjectGoal = ""
                            store.isShowingNewProject = false
                        }
                    }
                    .disabled(store.newProjectName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
        }
        .onAppear {
            isNameFocused = true
        }
    }
}

struct LayerHeader: View {
    let title: String
    let back: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            IconButton(systemName: "chevron.left", help: "Back", action: back)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .tracking(-0.2)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }
}

struct ArchiveConfirmLayer: View {
    @Environment(\.colorScheme) private var colorScheme
    let project: ProjectItem
    @ObservedObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LayerHeader(title: "Archive") {
                store.pendingArchive = nil
            }
            KolamRule()
            VStack(alignment: .leading, spacing: 14) {
                Text(project.name)
                    .font(.system(size: 14, weight: .semibold))
                    .tracking(-0.2)
                Text("Moves this project to My Projects/.archive. It leaves the hub. Restore it from that folder if you need it back.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let error = store.lastError {
                    Text(error)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk)
                }
                Spacer()
                HStack {
                    Button("Cancel") { store.pendingArchive = nil }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Archive") { store.archive(project) }
                        .keyboardShortcut(.defaultAction)
                }
                .font(.system(size: 12, weight: .medium))
            }
            .padding(20)
        }
    }
}

struct SettingsLayer: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LayerHeader(title: "Settings") {
                store.isShowingSettings = false
            }
            KolamRule()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    settingsSection("General") {
                        Toggle("Open Narada at login", isOn: Binding(
                            get: { store.launchesAtLogin },
                            set: { _ in store.toggleLoginItem() }
                        ))
                        .toggleStyle(.checkbox)
                        Toggle("Notify when a project needs attention", isOn: Binding(
                            get: { store.notifyOnAttention },
                            set: { store.setNotifyOnAttention($0) }
                        ))
                        .toggleStyle(.checkbox)
                        if let error = store.loginItemError {
                            Text(error)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(NaradaTheme.blocked)
                        }
                    }

                    settingsSection("Appearance") {
                        HStack(spacing: 16) {
                            ForEach(NaradaAppearance.allCases) { mode in
                                let selected = store.appearanceMode == mode
                                Button {
                                    store.setAppearance(mode)
                                } label: {
                                    VStack(spacing: 6) {
                                        Text(mode.label)
                                            .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                            .tracking(0.2)
                                        Rectangle()
                                            .fill(selected ? NaradaTheme.accent : Color.clear)
                                            .frame(height: 2)
                                    }
                                    .foregroundStyle(selected ? NaradaTheme.accentInk : Color.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selected ? [.isSelected] : [])
                            }
                        }
                        Text("Accent stays cinnabar.")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    settingsSection("Vault") {
                        Text(NaradaPaths.projects)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(action: store.openVaultInObsidian) {
                            HStack(spacing: 7) {
                                ObsidianShard()
                                Text("Open vault in Obsidian")
                                    .font(.system(size: 12, weight: .medium))
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    settingsSection("About") {
                        Text("Narada \(store.appVersion)")
                            .font(.system(size: 12, weight: .medium))
                        Text("Personal local relay. No telemetry.")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    Button("Quit Narada") {
                        NSApplication.shared.terminate(nil)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                }
                .font(.system(size: 12))
                .padding(16)
            }
        }
    }

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(.secondary)
            content()
        }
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
        popover.animates = false
        popover.contentSize = NSSize(width: NaradaTheme.popoverWidth, height: NaradaTheme.popoverHeight)
        popover.contentViewController = NSHostingController(rootView: HubView(store: store))
        self.popover = popover

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let img = menubarMarkImage()
            img.accessibilityDescription = "Narada"
            button.image = img
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.target = self
        }

        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            if self?.popover.isShown == true {
                self?.popover.performClose(nil)
            }
        }

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popover.isShown, event.keyCode == 53 else { return event }
            if self.store.dismissLayer() {
                return nil
            }
            self.popover.performClose(nil)
            return nil
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            handleIncomingURL(url)
        }
    }

    func showPopover() {
        guard let button = statusItem.button else { return }
        if !popover.isShown {
            store.refresh()
            store.launchesAtLogin = LoginLaunch.isEnabled
            Task { await store.syncBridgeStatus() }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            if let window = popover.contentViewController?.view.window {
                window.makeKey()
            }
        }
    }

    @objc func togglePopover(_ sender: AnyObject?) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            showPopover()
        }
    }

    @objc func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu()
        } else {
            togglePopover(sender)
        }
    }

    func showContextMenu() {
        if popover.isShown {
            popover.performClose(nil)
        }
        
        store.refresh()
        
        let menu = NSMenu()
        
        let activeProject = store.projects.first { $0.status != .completed } ?? store.projects.first
        
        if let project = activeProject {
            let contextItem = NSMenuItem(title: "Copy Context — \(project.name)", action: #selector(copyContextAction(_:)), keyEquivalent: "")
            contextItem.target = self
            contextItem.representedObject = project
            menu.addItem(contextItem)
            
            let handoffItem = NSMenuItem(title: "Copy Handoff — \(project.name)", action: #selector(copyHandoffAction(_:)), keyEquivalent: "")
            handoffItem.target = self
            handoffItem.representedObject = project
            menu.addItem(handoffItem)
            
            let obsidianItem = NSMenuItem(
                title: "Open in Obsidian — \(project.name)",
                action: #selector(openProjectInObsidianAction(_:)),
                keyEquivalent: ""
            )
            obsidianItem.target = self
            obsidianItem.representedObject = project
            menu.addItem(obsidianItem)
            
            menu.addItem(NSMenuItem.separator())
        }
        
        let otherProjects = store.projects.filter { $0.id != activeProject?.id && $0.status != .completed }.prefix(3)
        if !otherProjects.isEmpty {
            for project in otherProjects {
                let projectItem = NSMenuItem(title: project.name, action: nil, keyEquivalent: "")
                let submenu = NSMenu()
                
                let pContext = NSMenuItem(title: "Copy Context", action: #selector(copyContextAction(_:)), keyEquivalent: "")
                pContext.target = self
                pContext.representedObject = project
                submenu.addItem(pContext)
                
                let pHandoff = NSMenuItem(title: "Copy Handoff", action: #selector(copyHandoffAction(_:)), keyEquivalent: "")
                pHandoff.target = self
                pHandoff.representedObject = project
                submenu.addItem(pHandoff)
                
                let pObsidian = NSMenuItem(title: "Open in Obsidian", action: #selector(openProjectInObsidianAction(_:)), keyEquivalent: "")
                pObsidian.target = self
                pObsidian.representedObject = project
                submenu.addItem(pObsidian)
                
                projectItem.submenu = submenu
                menu.addItem(projectItem)
            }
            menu.addItem(NSMenuItem.separator())
        }
        
        let openVault = NSMenuItem(title: "Open Vault in Obsidian", action: #selector(openVaultAction), keyEquivalent: "")
        openVault.target = self
        menu.addItem(openVault)
        
        let openNarada = NSMenuItem(title: "Open Narada", action: #selector(openNaradaAction), keyEquivalent: "")
        openNarada.target = self
        menu.addItem(openNarada)
        
        menu.addItem(NSMenuItem.separator())
        
        let quitItem = NSMenuItem(title: "Quit Narada", action: #selector(quitNaradaAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        
        if let button = statusItem.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
        }
    }

    @objc func copyContextAction(_ sender: NSMenuItem) {
        if let project = sender.representedObject as? ProjectItem {
            store.copyContext(for: project)
        }
    }

    @objc func copyHandoffAction(_ sender: NSMenuItem) {
        if let project = sender.representedObject as? ProjectItem {
            store.copyHandoff(for: project)
        }
    }

    @objc func openProjectInObsidianAction(_ sender: NSMenuItem) {
        if let project = sender.representedObject as? ProjectItem {
            store.openProjectInObsidian(project)
        }
    }

    @objc func openVaultAction() {
        store.openVaultInObsidian()
    }

    @objc func openNaradaAction() {
        showPopover()
    }

    @objc func quitNaradaAction() {
        NSApplication.shared.terminate(nil)
    }

    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "narada" else { return }
        
        let wasShown = popover.isShown
        showPopover()
        if wasShown {
            store.refresh()
        }
        
        let host = url.host?.lowercased()
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let name = path.removingPercentEncoding ?? path
        guard !name.isEmpty else { return }
        
        guard let project = store.projects.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            store.lastError = "Project '\(name)' not found."
            return
        }

        switch host {
        case "project":
            store.copyContext(for: project)
        case "handoff":
            store.copyHandoff(for: project)
        default:
            break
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
