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
    @Published var activeSheet: HubSheet? = nil

    var isShowingNewProject: Bool {
        get { activeSheet == .newProject }
        set { activeSheet = newValue ? .newProject : (activeSheet == .newProject ? nil : activeSheet) }
    }
    var isShowingSettings: Bool {
        get { activeSheet == .settings }
        set { activeSheet = newValue ? .settings : (activeSheet == .settings ? nil : activeSheet) }
    }
    var isShowingWelcomeWizard: Bool {
        get { activeSheet == .welcomeWizard }
        set { activeSheet = newValue ? .welcomeWizard : (activeSheet == .welcomeWizard ? nil : activeSheet) }
    }
    var pendingArchive: ProjectItem? {
        get {
            if case .archiveConfirm(let item) = activeSheet { return item }
            return nil
        }
        set {
            activeSheet = newValue.map { .archiveConfirm($0) }
        }
    }
    @Published var newProjectName = ""
    @Published var newProjectGoal = ""
    @Published var hoveredProjectId: String?
    @Published var launchesAtLogin = LoginLaunch.isEnabled
    @Published var loginItemError: String?
    @Published var lastError: String?
    @Published var notifyOnAttention: Bool = UserDefaults.standard.object(forKey: "narada.notifyOnAttention") as? Bool ?? true
    @Published var appearanceMode: NaradaAppearance = {
        if let raw = UserDefaults.standard.string(forKey: "narada.appearance"),
           let mode = NaradaAppearance(rawValue: raw) {
            return mode
        }
        return .dark
    }()
    @Published var isPopoverPinned: Bool = UserDefaults.standard.bool(forKey: "narada.popoverPinned")
    @Published var isStreamConnected = false
    @Published private(set) var bridgeAttention: [AttentionEntry] = []
    @Published var pendingApprovals: [ApprovalDTO] = []
    @Published private(set) var runningExecutors: Set<String> = []
    @Published var executorActivities: [String: String] = [:]
    @Published var executorStartTimes: [String: Date] = [:]
    @Published private(set) var hasCompletedInitialLoad = false
    @Published private(set) var hasConnectedAgent = false
    @Published private(set) var hasAnyStoreEvent = false

    private var bridgeProcess: Process?
    private(set) var executorProcesses: [String: Process] = [:]
    private var notifiedAttention: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "narada.notifiedAttention") ?? [])
    private var attentionSeeded = false
    private var adoptedBridgePid: Int32?
    private var timer: Timer?
    private var attentionPollTimer: Timer?
    private var copyGeneration = 0
    private var filterTouched = false
    private let bridgePort = NaradaPaths.bridgePort

    let bridgeClient = BridgeClient()
    private lazy var eventStream: BridgeEventStream = {
        let stream = BridgeEventStream(client: bridgeClient)
        stream.onAttention = { [weak self] entries in
            Task { @MainActor in self?.applyBridgeAttention(entries) }
        }
        stream.onStoreEvent = { [weak self] event in
            Task { @MainActor in
                self?.hasAnyStoreEvent = true
                self?.hubWindowController?.ingest(storeEvent: event)
                let proj = event.project
                if self?.runningExecutors.contains(proj) == true {
                    let t = event.type
                    if t == "progress" || t == "artifact" || t == "needs_review" || t == "task" || t == "done" || t == "goal_check" || t == "handoff" {
                        self?.executorActivities[proj] = event.summary
                    }
                }
                if event.type.contains("approval") {
                    await self?.refreshApprovals()
                }
            }
        }
        stream.onConnectionChange = { [weak self] connected in
            Task { @MainActor in
                self?.isStreamConnected = connected
                self?.hubWindowController?.setStreamConnected(connected)
                if connected {
                    self?.stopAttentionPolling()
                    await self?.refreshBridgeAttention()
                } else {
                    self?.startAttentionPolling()
                }
            }
        }
        stream.onHeartbeat = { [weak self] date in
            Task { @MainActor in
                self?.hubWindowController?.recordHeartbeat(date)
            }
        }
        return stream
    }()
    var hubWindowController: HubWindowController?
    var settingsWindowController: SettingsWindowController?

    @Published var showInDock: Bool = UserDefaults.standard.bool(forKey: "narada.showInDock") {
        didSet {
            UserDefaults.standard.set(showInDock, forKey: "narada.showInDock")
            AppDelegate.shared?.updateActivationPolicy()
        }
    }

    @Published var enableObsidianIntegration: Bool = UserDefaults.standard.bool(forKey: "narada.enableObsidianIntegration") {
        didSet {
            UserDefaults.standard.set(enableObsidianIntegration, forKey: "narada.enableObsidianIntegration")
        }
    }

    /// The `narada` CLI that `dispatch` runs. Tests point it at a stub so they do not need an installed CLI.
    var cliBinaryPath: () -> String = { NaradaPaths.naradaCLIBinary }

    init() {
        refresh()
        hasCompletedInitialLoad = true
        applyAppearance()
        Task { await startBridge() }
        eventStream.start()
        startAttentionPolling()
        Task {
            await refreshBridgeAttention()
            await refreshApprovals()
            await refreshOnboardingStatus()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
                await self?.syncBridgeStatus()
                await self?.refreshApprovals()
                await self?.refreshBridgeAttention()
            }
        }
    }

    /// Fallback for when the SSE stream is down: poll /api/attention every 4s
    /// so the badge/filter never silently goes stale.
    private func startAttentionPolling() {
        guard attentionPollTimer == nil else { return }
        attentionPollTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { await self?.refreshBridgeAttention() }
        }
    }

    private func stopAttentionPolling() {
        attentionPollTimer?.invalidate()
        attentionPollTimer = nil
    }

    private func refreshBridgeAttention() async {
        guard let entries = try? await bridgeClient.attention() else { return }
        applyBridgeAttention(entries)
    }

    func refreshApprovals() async {
        if let list = try? await bridgeClient.approvals(status: "pending") {
            pendingApprovals = list
        }
    }

    func refreshOnboardingStatus() async {
        let auditPath = "\(NaradaPaths.naradaHome)/audit.jsonl"
        if let content = try? String(contentsOfFile: auditPath, encoding: .utf8), !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            hasConnectedAgent = true
        }
        if let events = try? await bridgeClient.storeEvents(limit: 1), !events.isEmpty {
            hasAnyStoreEvent = true
        }
    }

    func pendingApprovalId(for project: ProjectItem) -> String? {
        if let direct = project.pendingApprovalId { return direct }
        return pendingApprovals.first { $0.project == project.name && $0.status == "pending" }?.id
    }

    func isExecutorRunning(for project: ProjectItem) -> Bool {
        project.isExecutorRunning || runningExecutors.contains(project.name)
    }

    func resolveApprovalAsync(id: String, approve: Bool) async throws {
        try await bridgeClient.resolveApproval(id: id, approve: approve)
        await refreshApprovals()
        await refreshBridgeAttention()
    }

    func resolveApproval(id: String, approve: Bool) {
        Task {
            do {
                try await resolveApprovalAsync(id: id, approve: approve)
            } catch {
                lastError = "Could not resolve approval: \(error.localizedDescription)"
            }
        }
    }

    func recordHandoff(for project: ProjectItem, toAgent: String, summary: String? = nil) {
        let sum = summary ?? "Handoff to \(toAgent)"
        let projectName = project.name
        Task.detached { [weak self] in
            let result = Self.runCLIProcess(["handoff", projectName, "--to", toAgent, "--summary", sum])
            if result.status != 0 {
                await MainActor.run {
                    self?.lastError = result.error ?? "Could not record handoff for \(projectName) (exit code \(result.status))."
                }
            }
        }
    }

    func recordHandoff(project: ProjectItem, toAgent: String, summary: String? = nil) {
        recordHandoff(for: project, toAgent: toAgent, summary: summary)
    }

    func dispatch(project: ProjectItem, executor: String? = nil) {
        guard !isExecutorRunning(for: project) else { return }
        runningExecutors.insert(project.name)
        executorStartTimes[project.name] = Date()
        executorActivities[project.name] = "Initializing supervisor cycle…"

        let binary = cliBinaryPath()
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binary)
        let targetExecutor = executor ?? project.handoffTarget
        var args = ["supervise", project.name, "--once"]
        if let targetExecutor, !targetExecutor.isEmpty {
            args = ["supervise", project.name, "--executor", targetExecutor, "--once"]
        }
        proc.arguments = args
        proc.standardInput = FileHandle.nullDevice

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        let projectName = project.name
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            if let str = String(data: data, encoding: .utf8) {
                let lines = str.split(separator: "\n").map(String.init)
                if let last = lines.last?.trimmingCharacters(in: .whitespacesAndNewlines), !last.isEmpty {
                    let clean = last.replacingOccurrences(of: "^\\[.*?\\]\\s*\(projectName):\\s*", with: "", options: .regularExpression)
                    Task { @MainActor [weak self] in
                        guard let self = self, self.runningExecutors.contains(projectName) else { return }
                        self.executorActivities[projectName] = clean
                    }
                }
            }
        }

        executorProcesses[project.name] = proc
        proc.terminationHandler = { [weak self, weak pipe] finished in
            pipe?.fileHandleForReading.readabilityHandler = nil
            Task { @MainActor in
                guard let self = self, self.executorProcesses[projectName] === finished else { return }
                self.runningExecutors.remove(projectName)
                self.executorProcesses.removeValue(forKey: projectName)
                self.executorActivities.removeValue(forKey: projectName)
                self.executorStartTimes.removeValue(forKey: projectName)
                if finished.terminationStatus != 0 {
                    self.lastError = "Supervisor cycle failed for \(projectName) (exit code \(finished.terminationStatus))."
                }
                self.refresh()
            }
        }
        do {
            try proc.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            runningExecutors.remove(project.name)
            executorProcesses.removeValue(forKey: project.name)
            executorActivities.removeValue(forKey: project.name)
            executorStartTimes.removeValue(forKey: project.name)
            lastError = "Failed to dispatch \(project.name): \(error.localizedDescription)"
        }
    }

    func stopExecutor(for project: ProjectItem) {
        if let proc = executorProcesses[project.name] {
            if let pipe = proc.standardOutput as? Pipe {
                pipe.fileHandleForReading.readabilityHandler = nil
            }
            if proc.isRunning {
                proc.terminate()
            }
        }
        runningExecutors.remove(project.name)
        executorProcesses.removeValue(forKey: project.name)
        executorActivities.removeValue(forKey: project.name)
        executorStartTimes.removeValue(forKey: project.name)
    }

    func applyBridgeAttentionForTesting(_ entries: [AttentionEntry]) {
        bridgeAttention = entries
    }

    private func applyBridgeAttention(_ entries: [AttentionEntry]) {
        bridgeAttention = entries
        notifyAttentionTransitions()
    }

    /// The canonical attention set: local file-derived reasons unioned with
    /// whatever the bridge's /api/attention or SSE stream last reported.
    var combinedAttention: [AttentionEntry] {
        var reasonsByProject: [String: Set<String>] = [:]
        for item in projects {
            var reasons: Set<String> = []
            if pendingApprovalId(for: item) != nil { reasons.insert("approval_pending") }
            if item.status == .blocked { reasons.insert("blocked") }
            if item.status == .needsReview { reasons.insert("needs_review") }
            if !reasons.isEmpty { reasonsByProject[item.name, default: []].formUnion(reasons) }
        }
        for entry in bridgeAttention where !entry.reasons.isEmpty {
            guard let matched = projects.first(where: { $0.name.caseInsensitiveCompare(entry.project) == .orderedSame }) else { continue }
            reasonsByProject[matched.name, default: []].formUnion(entry.reasons)
        }
        return reasonsByProject.map { AttentionEntry(project: $0.key, reasons: Array($0.value).sorted()) }
    }

    func needsAttentionEffective(_ project: ProjectItem) -> Bool {
        if project.needsAttention || pendingApprovalId(for: project) != nil { return true }
        return bridgeAttention.contains { $0.project.caseInsensitiveCompare(project.name) == .orderedSame && !$0.reasons.isEmpty }
    }

    func togglePin() {
        withAnimation(Motion.animation(.state)) {
            isPopoverPinned.toggle()
        }
        UserDefaults.standard.set(isPopoverPinned, forKey: "narada.popoverPinned")
    }

    func openHub(focusOn project: ProjectItem? = nil, tab: HubTab? = nil) {
        if hubWindowController == nil {
            hubWindowController = HubWindowController(projectStore: self, client: bridgeClient)
            hubWindowController?.setStreamConnected(isStreamConnected)
        }
        if let name = project?.name {
            hubWindowController?.focus(project: name, tab: tab)
        } else if let tab {
            hubWindowController?.selectTab(tab)
        }
        NSApp.activate(ignoringOtherApps: true)
        hubWindowController?.showWindow(nil)
        hubWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    func startBridge() async {
        lastError = nil
        if await isHealthy() {
            adoptedBridgePid = await Self.listeningPid(port: bridgePort)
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
        env["NARADA_EXPORT_DIR"] = NaradaPaths.vault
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
                adoptedBridgePid = await Self.listeningPid(port: bridgePort)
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

    private static func listeningPid(port: Int) async -> Int32? {
        await Task.detached(priority: .utility) {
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
        }.value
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
        Task.detached(priority: .utility) { [weak self] in
            let fm = FileManager.default
            guard let items = try? fm.contentsOfDirectory(atPath: NaradaPaths.projects) else {
                await MainActor.run { [weak self] in
                    self?.projects = []
                }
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

            let sorted = loaded.sorted { a, b in
                if a.attentionRank != b.attentionRank { return a.attentionRank < b.attentionRank }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.projects = sorted
                self.notifyAttentionTransitions()
                if !self.filterTouched {
                    self.filter = self.attentionCount > 0 ? .attention : .active
                }
            }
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
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                NSLog("Narada: notification authorization request failed: \(error.localizedDescription)")
            } else {
                NSLog("Narada: notification authorization request completed, granted=\(granted)")
            }
        }
    }

    /// Derives notification transitions from the canonical attention entries
    /// (keyed "project:reason"), deduping so each key fires at most once.
    private func notifyAttentionTransitions() {
        let current = AttentionEngine.keys(from: combinedAttention)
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
        let fresh = AttentionEngine.newKeys(previous: notifiedAttention, current: current)
        for key in fresh {
            let name = AttentionEngine.project(fromKey: key)
            let reason = AttentionEngine.reason(fromKey: key)
            let title = AttentionEngine.notificationTitle(project: name, reason: reason)
            let project = projects.first(where: {
                $0.name == name || $0.name.caseInsensitiveCompare(name) == .orderedSame
            })
            let body = project?.activeFocus ?? "Open Narada for the next step."
            if reason == "approval_pending",
               let approvalId = project.flatMap({ pendingApprovalId(for: $0) }),
               !approvalId.isEmpty {
                fireAttentionNotification(
                    title: title,
                    body: body,
                    category: AppDelegate.approvalCategoryIdentifier,
                    userInfo: [
                        "approvalId": approvalId,
                        "project": name,
                        "reason": reason
                    ]
                )
            } else if reason == "approval_pending" {
                fireAttentionNotification(
                    title: title,
                    body: body,
                    userInfo: [
                        "project": name,
                        "reason": reason
                    ]
                )
            } else {
                fireAttentionNotification(title: title, body: body)
            }
        }
        notifiedAttention = current
        UserDefaults.standard.set(Array(notifiedAttention), forKey: "narada.notifiedAttention")
    }

    static func makeAttentionNotificationContent(
        title: String,
        body: String,
        category: String? = nil,
        userInfo: [String: Any]? = nil
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let category {
            content.categoryIdentifier = category
        }
        if let userInfo {
            content.userInfo = userInfo
        }
        return content
    }

    func fireAttentionNotification(
        title: String,
        body: String,
        category: String? = nil,
        userInfo: [String: Any]? = nil
    ) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let content = Self.makeAttentionNotificationContent(
            title: title,
            body: body,
            category: category,
            userInfo: userInfo
        )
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
            return projects.filter { needsAttentionEffective($0) }
        case .active:
            return projects.filter { $0.status != .completed }
        case .done:
            return projects.filter { $0.status == .completed }
        }
    }

    func needsAttention(project: ProjectItem) -> Bool {
        needsAttentionEffective(project)
    }

    func copyContext(for project: ProjectItem) {
        let dir = "\(NaradaPaths.projects)/\(project.name)"
        let prd = readFile("\(dir)/00-PRD.md")
        let dash = readFile("\(dir)/01-Dashboard.md")
        let handoff = readFile("\(dir)/02-Handoff.md")
        let prompt = """
        [PROJECT CONTEXT: \(project.name)]
        Tracked in Narada.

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

    func openProjectFolder(_ project: ProjectItem) {
        let dir = "\(NaradaPaths.projects)/\(project.name)"
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: dir)
    }

    func openExportFolder() {
        let dir = FileManager.default.fileExists(atPath: NaradaPaths.projects) ? NaradaPaths.projects : NaradaPaths.vault
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: dir)
    }

    func openProjectInObsidian(_ project: ProjectItem) {
        openObsidian(file: "My Projects/\(project.name)/01-Dashboard.md")
    }

    func openVaultInObsidian() {
        openObsidian(file: "My Projects")
    }

    func connectAgents() {
        _ = runCLI(["connect", "--yes"])
        Task { await refreshOnboardingStatus() }
    }

    func sendTestEvent(project: String? = nil) {
        let target = project ?? projects.first?.name ?? "Demo"
        _ = runCLI(["progress", target, "PM", "Test event from Narada onboarding"])
        hasAnyStoreEvent = true
        refresh()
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

    @discardableResult
    func initRepoProject(path: String, projectName: String? = nil) -> String? {
        let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty else { return nil }
        let targetName: String
        if let explicit = projectName?.trimmingCharacters(in: .whitespacesAndNewlines), !explicit.isEmpty {
            targetName = explicit
        } else {
            targetName = URL(fileURLWithPath: trimmedPath).lastPathComponent
        }
        guard !targetName.isEmpty else { return nil }
        let status = runCLI(["adopt", trimmedPath, targetName])
        if status != 0 {
            lastError = "Could not adopt \(targetName)."
            return nil
        }
        lastError = nil
        refresh()
        return targetName
    }

    func selectFilter(_ next: ProjectFilter) {
        filter = next
        filterTouched = true
    }

    func dismissLayer() -> Bool {
        if activeSheet != nil {
            activeSheet = nil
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

    func toggleShowInDock() {
        showInDock.toggle()
    }

    func openSettings(tab: AppSettingsTab? = nil) {
        // Close detached floating settings window if it exists
        if let detached = settingsWindowController?.window, detached.isVisible {
            detached.close()
        }

        // If Hub is already visible, focus it and reveal the integrated Settings pane
        if let hub = hubWindowController, hub.window?.isVisible == true {
            hub.showSettings(tab: tab)
            AppDelegate.shared?.updateActivationPolicy(hubWindowOpen: true)
            hub.showWindow(nil)
            hub.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        // Otherwise open Hub directly on the integrated Settings view
        openHub()
        hubWindowController?.showSettings(tab: tab)
    }

    func updateExportFolder(_ newPath: String) {
        let status = runCLI(["export", "link", newPath, "--yes"])
        if status == 0 {
            refresh()
        } else {
            lastError = "Failed to update export folder to \(newPath)"
        }
    }

    func updateProjectionMode(_ mode: String) {
        _ = runCLI(["export", "mode", mode])
        refresh()
    }

    func clearObsidianVaultConfig() {
        let status = runCLI(["export", "unlink-obsidian", "--yes"])
        if status == 0 {
            enableObsidianIntegration = false
            refresh()
        } else {
            lastError = "Failed to unlink Obsidian vault from configuration."
        }
    }

    @discardableResult
    nonisolated static func runCLIProcess(_ args: [String]) -> (status: Int32, error: String?) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: NaradaPaths.bun)
        proc.arguments = ["run", NaradaPaths.cli] + args
        var env = ProcessInfo.processInfo.environment
        env["NARADA_EXPORT_DIR"] = NaradaPaths.vault
        proc.environment = env
        do {
            try proc.run()
            proc.waitUntilExit()
            return (proc.terminationStatus, nil)
        } catch {
            return (1, error.localizedDescription)
        }
    }

    @discardableResult
    func runCLI(_ args: [String]) -> Int32 {
        let result = Self.runCLIProcess(args)
        if let err = result.error {
            lastError = err
        }
        return result.status
    }

    func runCLIOutput(_ args: [String]) -> (status: Int32, output: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: NaradaPaths.bun)
        proc.arguments = ["run", NaradaPaths.cli] + args
        var env = ProcessInfo.processInfo.environment
        env["NARADA_EXPORT_DIR"] = NaradaPaths.vault
        proc.environment = env
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let out = String(data: data, encoding: .utf8) ?? ""
            return (proc.terminationStatus, out)
        } catch {
            return (1, error.localizedDescription)
        }
    }


    private func triggerFeedback(id: String) {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        copyGeneration += 1
        let generation = copyGeneration
        withAnimation(Motion.animation(.state)) {
            copiedFeedbackId = id
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, self.copyGeneration == generation else { return }
            withAnimation(Motion.animation(.state)) {
                self.copiedFeedbackId = nil
            }
        }
    }

    var attentionCount: Int {
        projects.filter { needsAttentionEffective($0) }.count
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
        guard let app = NSApp else { return }
        let target = appearanceMode.nsAppearance
        app.appearance = target
        AppDelegate.shared?.popover?.appearance = target
        for window in app.windows {
            window.appearance = target
        }
    }
}
