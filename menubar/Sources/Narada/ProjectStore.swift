import AppKit
import Foundation
import SwiftUI
import UserNotifications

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

    func needsAttention(project: ProjectItem) -> Bool {
        project.needsAttention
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
        NSPasteboard.copyText(prompt)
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
        NSPasteboard.copyText(active)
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
