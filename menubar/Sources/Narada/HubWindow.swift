import AppKit
import SwiftUI

/// Fixed dispatch executor choices (see brief — no free-form executor input).
enum DispatchExecutor: String, CaseIterable, Identifiable {
    case claude, codex, grok, agy
    var id: String { rawValue }
    var label: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .grok: return "Grok"
        case .agy: return "Antigravity"
        }
    }
}

struct DispatchOutcome: Equatable {
    let ok: Bool
    let summary: String
    let fixAction: String?
    let fixCommand: String?
    let needsApproval: Bool
    let durationSeconds: Double
    let timestamp: Date
}

struct DispatchHistoryItem: Identifiable, Codable, Equatable {
    let id: UUID
    let projectName: String
    let executor: String
    let startedAt: Date
    let durationSeconds: Double
    let status: String // "passed", "failed", "stopped"
    let summary: String
    let fixCommand: String?
}

enum HubTab: String, CaseIterable, Identifiable {
    case activity = "Activity"
    case attention = "Attention"
    case system = "System"
    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .activity: return "waveform.path.ecg"
        case .attention: return "exclamationmark.shield"
        case .system: return "gearshape.2"
        }
    }

    init?(rawValue: String) {
        switch rawValue.lowercased() {
        case "activity":
            self = .activity
        case "timeline", "claims", "goal":
            self = .activity
        case "attention":
            self = .attention
        case "approvals", "issues":
            self = .attention
        case "system":
            self = .system
        case "settings", "agents", "audit":
            self = .system
        default:
            return nil
        }
    }

    // Backward-compatibility aliases for legacy callers
    static let timeline: HubTab = .activity
    static let claims: HubTab = .activity
    static let goal: HubTab = .activity
    static let approvals: HubTab = .attention
    static let issues: HubTab = .attention
    static let agents: HubTab = .system
    static let audit: HubTab = .system
    static let settings: HubTab = .system
}

/// Per-project data + actions for the Hub window. Owns its own polling so the
/// detached window stays live even while the popover is closed.
@MainActor
final class HubStore: ObservableObject {
    @Published var selectedProject: String?
    @Published var selectedTab: HubTab = .activity
    @Published var tasks: [TaskDTO] = []
    @Published var issues: [IssueDTO] = []
    @Published var events: [StoreEvent] = []
    @Published var approvals: [ApprovalDTO] = []
    @Published var auditEntries: [AuditEntryDTO] = []
    @Published var agents: [AgentStatusDTO] = []
    @Published var supervisorConfig: SupervisorConfigDTO = SupervisorConfigDTO(autostart: false, max_cycles: 20, max_minutes: 240, claim_ttl_s: 900, executor: "codex")
    @Published var settingsSaveSuccess: Bool = false
    @Published var highlightedEventId: Int?
    @Published var isLoading = false
    @Published var isDispatching = false
    @Published var dispatchStartTime: Date?
    @Published var dispatchElapsedSeconds: Double = 0.0
    @Published var dispatchCurrentActivity: String?
    @Published var dispatchOutcome: DispatchOutcome?
    @Published var dispatchHistory: [DispatchHistoryItem] = []
    @Published var selectedExecutor: DispatchExecutor = .claude
    @Published var lastError: String?
    @Published var lastErrorIsAuth = false
    @Published var tick = Date() // drives the lease countdown

    let client: BridgeClient
    private var refreshTimer: Timer?
    private var tickTimer: Timer?
    private var dispatchTimer: Timer?
    private var dispatchEventPollTask: Task<Void, Never>?
    private var activeDispatchProcess: Process?
    var eventBatcher = EventAnimationBatcher(windowSeconds: 0.25)

    init(client: BridgeClient, polling: Bool = true) {
        self.client = client
        if let savedProject = UserDefaults.standard.string(forKey: "narada.hubSelectedProject") {
            self.selectedProject = savedProject
        }
        if let savedTabStr = UserDefaults.standard.string(forKey: "narada.hubSelectedTab"), let tab = HubTab(rawValue: savedTabStr) {
            self.selectedTab = tab
        }
        if let data = UserDefaults.standard.data(forKey: "narada.hubDispatchHistory"),
           let history = try? JSONDecoder().decode([DispatchHistoryItem].self, from: data) {
            self.dispatchHistory = history
        }
        if polling {
            let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.tick = Date() }
            }
            RunLoop.main.add(t, forMode: .common)
            tickTimer = t

            let r = Timer(timeInterval: 4.0, repeats: true) { [weak self] _ in
                Task { await self?.refreshAll() }
            }
            RunLoop.main.add(r, forMode: .common)
            refreshTimer = r

            Task { await refreshAgents() }
        }
    }

    deinit {
        refreshTimer?.invalidate()
        tickTimer?.invalidate()
        dispatchTimer?.invalidate()
        dispatchEventPollTask?.cancel()
        activeDispatchProcess?.terminate()
    }

    func addHistoryItem(_ item: DispatchHistoryItem) {
        dispatchHistory.insert(item, at: 0)
        if dispatchHistory.count > 10 {
            dispatchHistory = Array(dispatchHistory.prefix(10))
        }
        if let data = try? JSONEncoder().encode(dispatchHistory) {
            UserDefaults.standard.set(data, forKey: "narada.hubDispatchHistory")
        }
    }

    func clearHistory() {
        dispatchHistory = []
        UserDefaults.standard.removeObject(forKey: "narada.hubDispatchHistory")
    }

    func selectNext(projects: [ProjectItem]) {
        let remaining = projects.filter { $0.name != selectedProject }
        if let next = remaining.first {
            select(project: next.name)
        } else {
            selectedProject = nil
            tasks = []
            issues = []
            events = []
            approvals = []
        }
    }

    func select(project: String, tab: HubTab? = nil) {
        let projectChanged = selectedProject != project
        UserDefaults.standard.set(project, forKey: "narada.hubSelectedProject")
        if let tab {
            UserDefaults.standard.set(tab.rawValue, forKey: "narada.hubSelectedTab")
        }
        withAnimation(Motion.animation(.state)) {
            if let tab {
                selectedTab = tab
            }
            if projectChanged {
                selectedProject = project
                tasks = []
                issues = []
                events = []
                approvals = []
                supervisorConfig = SupervisorConfigDTO(autostart: false, max_cycles: 20, max_minutes: 240, claim_ttl_s: 900, executor: "codex")
                settingsSaveSuccess = false
                isLoading = true
            }
        }
        if projectChanged {
            Task { await refreshAll() }
        }
    }

    func refreshAll() async {
        guard let project = selectedProject else { return }
        do {
            async let t = client.tasks(project: project)
            async let i = client.issues(project: project, status: nil)
            async let e = client.storeEvents(project: project, since: 0, limit: 500)
            async let a = try? client.approvals(project: project, status: "pending")
            async let au = try? client.audit(project: project)
            async let cfg = try? client.projectConfig(project: project)
            let (loadedTasks, loadedIssues, loadedEvents, loadedApprovals, loadedAudit, loadedCfg) = try await (t, i, e, a, au, cfg)
            guard selectedProject == project else { return }
            withAnimation(Motion.animation(.state)) {
                tasks = loadedTasks
                issues = loadedIssues.sorted { $0.ts > $1.ts }
                events = loadedEvents.sorted { $0.id > $1.id } // newest first
                approvals = loadedApprovals ?? []
                auditEntries = loadedAudit ?? []
                if let sup = loadedCfg?.supervisor {
                    if selectedTab != .system || supervisorConfig == sup {
                        supervisorConfig = sup
                    }
                }
                isLoading = false
                lastError = nil
                lastErrorIsAuth = false
            }
        } catch BridgeError.http(401), BridgeError.noToken {
            isLoading = false
            lastError = "Authentication failed."
            lastErrorIsAuth = true
        } catch {
            isLoading = false
            lastError = "Could not reach the bridge."
            lastErrorIsAuth = false
        }
    }

    func saveSupervisorConfig() async {
        guard let project = selectedProject else { return }
        do {
            try await client.updateSupervisorConfig(project: project, config: supervisorConfig)
            withAnimation(Motion.animation(.state)) {
                settingsSaveSuccess = true
            }
            Task {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                await MainActor.run {
                    withAnimation(Motion.animation(.state)) {
                        self.settingsSaveSuccess = false
                    }
                }
            }
        } catch {
            lastError = "Failed to save supervisor settings."
        }
    }

    func resolveApproval(id: String, approve: Bool) {
        Task {
            do {
                try await client.resolveApproval(id: id, approve: approve)
                await refreshAll()
            } catch {
                lastError = "Failed to resolve approval."
            }
        }
    }

    func refreshAgents() async {
        let binary = NaradaPaths.naradaCLIBinary
        let loaded = await Task.detached {
            Self.loadAgentStatuses(binary: binary)
        }.value
        withAnimation(Motion.animation(.state)) {
            agents = loaded
        }
    }

    func logTestEvent() {
        guard let project = selectedProject else { return }
        let binary = NaradaPaths.naradaCLIBinary
        Task.detached { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: binary)
            proc.arguments = ["progress", project, "PM", "Logged a test event from Narada Hub"]
            proc.standardInput = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()
            await self?.refreshAll()
        }
    }

    func createTask(title: String) {
        guard let project = selectedProject, !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Task {
            do {
                _ = try await client.createTask(project: project, title: title.trimmingCharacters(in: .whitespaces))
                await refreshAll()
            } catch {
                lastError = "Failed to create task: \(error.localizedDescription)"
            }
        }
    }

    func completeTask(taskId: String) {
        guard let project = selectedProject else { return }
        Task {
            do {
                try await client.completeTask(project: project, taskId: taskId)
                await refreshAll()
            } catch {
                lastError = "Failed to complete task: \(error.localizedDescription)"
            }
        }
    }

    func setGoalCheck(check: String, description: String? = nil, runNow: Bool = false) {
        guard let project = selectedProject else { return }
        Task {
            do {
                try await client.setGoalCheck(project: project, check: check, description: description, runNow: runNow)
                await refreshAll()
            } catch {
                lastError = "Failed to set goal check: \(error.localizedDescription)"
            }
        }
    }

    /// The most recent goal_check event, if any.
    var lastGoalCheck: StoreEvent? {
        events.first { $0.type == "goal_check" }
    }

    var hasLiveClaim: Bool {
        tasks.contains { task in
            task.status == "claimed" && task.claimUntil.map { !LeaseFormatter.isExpired(claimUntil: $0, now: tick) } ?? false
        }
    }

    func dispatch() {
        guard let project = selectedProject, !isDispatching else { return }
        withAnimation(Motion.animation(.state)) {
            isDispatching = true
            dispatchOutcome = nil
            dispatchElapsedSeconds = 0.0
            dispatchStartTime = Date()
            dispatchCurrentActivity = "Initializing supervisor cycle…"
        }
        let executor = selectedExecutor.rawValue
        let binary = NaradaPaths.naradaCLIBinary

        dispatchTimer?.invalidate()
        let dt = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, let start = self.dispatchStartTime else { return }
                self.dispatchElapsedSeconds = Date().timeIntervalSince(start)
            }
        }
        RunLoop.main.add(dt, forMode: .common)
        dispatchTimer = dt

        // Live stream/polling of store events during the run
        let projName = project
        var lastSeenId = events.first?.id ?? 0
        dispatchEventPollTask?.cancel()
        dispatchEventPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard let self, self.isDispatching else { break }
                if let newEvents = try? await self.client.storeEvents(project: projName, since: lastSeenId, limit: 20) {
                    if !newEvents.isEmpty {
                        for ev in newEvents.sorted(by: { $0.id < $1.id }) {
                            lastSeenId = max(lastSeenId, ev.id)
                            let t = ev.type
                            if t == "progress" || t == "artifact" || t == "needs_review" || t == "task" || t == "done" || t == "goal_check" || t == "handoff" {
                                self.dispatchCurrentActivity = ev.summary
                            }
                            if !self.events.contains(where: { $0.id == ev.id }) {
                                self.events.insert(ev, at: 0)
                            }
                        }
                    }
                }
            }
        }

        Task.detached { [weak self] in
            let (outcome, historyItem) = Self.executeDispatch(
                binary: binary,
                project: project,
                executor: executor,
                onActivity: { [weak self] line in
                    Task { @MainActor in
                        self?.dispatchCurrentActivity = line
                    }
                },
                registerProcess: { [weak self] proc in
                    Task { @MainActor in
                        self?.activeDispatchProcess = proc
                    }
                }
            )
            guard let self else { return }
            await MainActor.run {
                self.dispatchTimer?.invalidate()
                self.dispatchTimer = nil
                self.dispatchEventPollTask?.cancel()
                self.dispatchEventPollTask = nil
                self.activeDispatchProcess = nil
                withAnimation(Motion.animation(.state)) {
                    self.isDispatching = false
                    self.dispatchOutcome = outcome
                    self.dispatchCurrentActivity = nil
                    if let historyItem {
                        self.addHistoryItem(historyItem)
                    }
                }
            }
            await self.refreshAll()
        }
    }

    func stopDispatch() {
        guard isDispatching else { return }
        activeDispatchProcess?.terminate()
        activeDispatchProcess = nil
        dispatchTimer?.invalidate()
        dispatchTimer = nil
        dispatchEventPollTask?.cancel()
        dispatchEventPollTask = nil
        let duration = max(0.1, dispatchElapsedSeconds)
        let outcome = DispatchOutcome(
            ok: false,
            summary: "Dispatch stopped by user after \(String(format: "%.1f", duration))s.",
            fixAction: nil,
            fixCommand: nil,
            needsApproval: false,
            durationSeconds: duration,
            timestamp: Date()
        )
        if let project = selectedProject {
            let item = DispatchHistoryItem(
                id: UUID(),
                projectName: project,
                executor: selectedExecutor.label,
                startedAt: dispatchStartTime ?? Date(),
                durationSeconds: duration,
                status: "stopped",
                summary: "Stopped by user",
                fixCommand: nil
            )
            addHistoryItem(item)
        }
        withAnimation(Motion.animation(.state)) {
            self.isDispatching = false
            self.dispatchOutcome = outcome
            self.dispatchCurrentActivity = nil
        }
    }

    func ingest(storeEvent: StoreEvent) {
        guard let selected = selectedProject, selected.caseInsensitiveCompare(storeEvent.project) == .orderedSame else { return }
        if isDispatching {
            let t = storeEvent.type
            if t == "progress" || t == "artifact" || t == "needs_review" || t == "task" || t == "done" || t == "goal_check" || t == "handoff" {
                dispatchCurrentActivity = storeEvent.summary
            }
        }
        let animate = eventBatcher.shouldAnimate(at: Date())
        let insertBlock = {
            self.events.insert(storeEvent, at: 0)
            if self.events.count > 1000 {
                self.events.removeLast(self.events.count - 1000)
            }
            self.highlightedEventId = storeEvent.id
        }
        if animate {
            withAnimation(Motion.animation(.panel), insertBlock)
        } else {
            insertBlock()
        }
    }

    private nonisolated static func executeDispatch(
        binary: String,
        project: String,
        executor: String,
        onActivity: @escaping @Sendable (String) -> Void,
        registerProcess: @escaping @Sendable (Process) -> Void
    ) -> (DispatchOutcome, DispatchHistoryItem?) {
        guard FileManager.default.isExecutableFile(atPath: binary) else {
            let out = DispatchOutcome(
                ok: false,
                summary: "narada CLI binary not found at \(binary).",
                fixAction: "Install narada or set PATH",
                fixCommand: "export PATH=\"$HOME/.local/bin:$PATH\"",
                needsApproval: false,
                durationSeconds: 0,
                timestamp: Date()
            )
            return (out, nil)
        }

        final class OutputAccumulator: @unchecked Sendable {
            private let lock = NSLock()
            private var buffer = ""
            func append(_ str: String) {
                lock.lock()
                buffer += str
                lock.unlock()
            }
            func get() -> String {
                lock.lock()
                defer { lock.unlock() }
                return buffer
            }
        }

        let start = Date()
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binary)
        proc.arguments = ["supervise", project, "--once", "--executor", executor]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        proc.standardInput = FileHandle.nullDevice

        registerProcess(proc)

        let accumulator = OutputAccumulator()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            if let str = String(data: data, encoding: .utf8) {
                accumulator.append(str)
                let lines = str.split(separator: "\n").map(String.init)
                if let last = lines.last?.trimmingCharacters(in: .whitespacesAndNewlines), !last.isEmpty {
                    let clean = last.replacingOccurrences(of: "^\\[.*?\\]\\s*\(project):\\s*", with: "", options: .regularExpression)
                    onActivity(clean)
                }
            }
        }

        do {
            try proc.run()
            proc.waitUntilExit()
            pipe.fileHandleForReading.readabilityHandler = nil
            let duration = max(0.1, Date().timeIntervalSince(start))
            let accumulatedOutput = accumulator.get()

            let exitCode = proc.terminationStatus
            let trimmed = accumulatedOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            let lastLine = trimmed.split(separator: "\n").last.map(String.init) ?? trimmed

            let (isSuccess, humanSentence, fixAction, fixCmd, needsApproval) = parseDispatchResult(
                exitCode: exitCode,
                output: accumulatedOutput,
                lastLine: lastLine,
                executor: executor
            )

            let outcome = DispatchOutcome(
                ok: isSuccess,
                summary: humanSentence,
                fixAction: fixAction,
                fixCommand: fixCmd,
                needsApproval: needsApproval,
                durationSeconds: duration,
                timestamp: Date()
            )

            let historyItem = DispatchHistoryItem(
                id: UUID(),
                projectName: project,
                executor: executor.capitalized,
                startedAt: start,
                durationSeconds: duration,
                status: isSuccess ? "passed" : "failed",
                summary: humanSentence,
                fixCommand: fixCmd
            )

            return (outcome, historyItem)
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            let duration = max(0.1, Date().timeIntervalSince(start))
            let out = DispatchOutcome(
                ok: false,
                summary: "Failed to launch process: \(error.localizedDescription)",
                fixAction: nil,
                fixCommand: nil,
                needsApproval: false,
                durationSeconds: duration,
                timestamp: Date()
            )
            return (out, nil)
        }
    }

    private nonisolated static func parseDispatchResult(
        exitCode: Int32,
        output: String,
        lastLine: String,
        executor: String
    ) -> (isSuccess: Bool, sentence: String, fixAction: String?, fixCommand: String?, needsApproval: Bool) {
        let lower = output.lowercased()

        // 1. Auth failure
        if lower.contains("not logged in") || lower.contains("needs_login") || lower.contains("authentication required") || lower.contains("auth failed") {
            let cmd: String
            switch executor {
            case "claude": cmd = "claude /login"
            case "codex": cmd = "codex login"
            default: cmd = "\(executor) login"
            }
            return (
                false,
                "\(executor.capitalized) is not logged in. Complete authentication to dispatch tasks.",
                "Log in to \(executor.capitalized)",
                cmd,
                false
            )
        }

        // 2. Missing binary
        if lower.contains("not found") || lower.contains("binarynotfounderror") || lower.contains("unknown executor") {
            return (
                false,
                "The \(executor.capitalized) CLI binary was not found in your PATH.",
                "Run agent setup checklist",
                "narada connect --yes",
                false
            )
        }

        // 3. Approval needed
        if lower.contains("waiting_on_human") || lower.contains("approval.requested") || lower.contains("requires human approval") {
            return (
                false,
                "Supervisor paused: an action requires human approval before proceeding.",
                "Review pending approval in Approvals tab",
                nil,
                true
            )
        }

        // 4. Busy / Claimed
        if lower.contains("busy") || lower.contains("claimed by") {
            return (
                false,
                "Project currently has an active task claim held by an agent.",
                "Wait for claim lease to expire or inspect in Claims",
                nil,
                false
            )
        }

        // 5. Blocked
        if lower.contains("blocked") {
            return (
                false,
                "Project is currently blocked with open issues.",
                "Inspect issues in Issues tab",
                nil,
                false
            )
        }

        // 6. Halted
        if lower.contains("halted: max_cycles") || lower.contains("halted: max_minutes") {
            return (
                false,
                "Supervisor reached cycle cap without passing goal.",
                "Inspect test results in Timeline",
                nil,
                false
            )
        }

        // 7. Idle / nothing to do
        if lower.contains("nothing to do") || (exitCode == 0 && (lower.contains("waiting_on_human") || output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)) {
            return (
                true,
                "Nothing to do: no open tasks and no goal check pending.",
                nil,
                nil,
                false
            )
        }

        // 8. Success
        if exitCode == 0 {
            if lower.contains("goal_passed") {
                return (true, "Supervisor completed: goal check passed successfully.", nil, nil, false)
            } else if lower.contains("ok") || lower.contains("cycle") {
                return (true, "Supervisor cycle completed successfully.", nil, nil, false)
            } else {
                return (true, "Dispatch finished: \(lastLine)", nil, nil, false)
            }
        }

        // 9. Generic error
        let cleanLast = lastLine.replacingOccurrences(of: "^\\[.*?\\]\\s*", with: "", options: .regularExpression)
        return (
            false,
            cleanLast.isEmpty ? "Supervisor exited with code \(exitCode)." : "Supervisor failed: \(cleanLast)",
            "Run doctor to verify health",
            "narada doctor",
            false
        )
    }

    nonisolated static func fallbackAgentStatuses() -> [AgentStatusDTO] {
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        let searchDirs = NaradaPaths.defaultSearchDirs
        let claudeConfig = (try? String(contentsOfFile: "\(home)/.claude.json", encoding: .utf8)) ?? ""
        let grokConfig = (try? String(contentsOfFile: "\(home)/.grok/config.toml", encoding: .utf8)) ?? ""
        let codexConfig = (try? String(contentsOfFile: "\(home)/.codex/config.toml", encoding: .utf8)) ?? ""

        func hasBinary(_ name: String) -> Bool {
            searchDirs.contains { FileManager.default.isExecutableFile(atPath: "\($0)/\(name)") }
        }

        // The fallback must return .unknown, NEVER .yes or authenticated == true!
        return [
            AgentStatusDTO(
                id: "claude",
                name: "Claude Code",
                installed: hasBinary("claude"),
                authenticated: false,
                authStatus: .unknown,
                fixCommand: "claude /login",
                registered: claudeConfig.contains("narada"),
                lastSeen: nil
            ),
            AgentStatusDTO(
                id: "codex",
                name: "Codex",
                installed: hasBinary("codex"),
                authenticated: false,
                authStatus: .unknown,
                fixCommand: "codex login",
                registered: codexConfig.contains("narada"),
                lastSeen: nil
            ),
            AgentStatusDTO(
                id: "grok",
                name: "Grok",
                installed: hasBinary("grok"),
                authenticated: false,
                authStatus: .unknown,
                fixCommand: nil,
                registered: grokConfig.contains("narada"),
                lastSeen: nil
            ),
            AgentStatusDTO(
                id: "agy",
                name: "Antigravity (agy)",
                installed: hasBinary("agy"),
                authenticated: false,
                authStatus: .unknown,
                fixCommand: nil,
                registered: false,
                lastSeen: nil
            ),
        ]
    }

    private nonisolated static func loadAgentStatuses(binary: String) -> [AgentStatusDTO] {
        if FileManager.default.isExecutableFile(atPath: binary) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: binary)
            proc.arguments = ["connect", "--status", "--json"]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice
            proc.standardInput = FileHandle.nullDevice
            if (try? proc.run()) != nil {
                proc.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                if proc.terminationStatus == 0,
                   let decoded = try? JSONDecoder().decode([AgentStatusDTO].self, from: data),
                   !decoded.isEmpty {
                    return decoded
                }
                struct WrappedAgents: Codable { let agents: [AgentStatusDTO] }
                if proc.terminationStatus == 0,
                   let wrapped = try? JSONDecoder().decode(WrappedAgents.self, from: data),
                   !wrapped.agents.isEmpty {
                    return wrapped.agents
                }
            }
        }
        return fallbackAgentStatuses()
    }
}

struct HubRootView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @ObservedObject var eventStream: HubStreamBridge

    private var isParchment: Bool {
        projectStore.appearanceMode == .parchment
    }

    var body: some View {
        HSplitView {
            HubSidebar(projectStore: projectStore, hubStore: hubStore)
                .frame(minWidth: 220, idealWidth: 250, maxWidth: 320)
                .frame(maxHeight: .infinity)
            HubDetail(projectStore: projectStore, hubStore: hubStore, eventStream: eventStream)
                .frame(minWidth: 580, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 840, minHeight: 540)
        .background(
            ZStack {
                VisualEffect()
                if isParchment {
                    NaradaTheme.paper
                }
            }
            .ignoresSafeArea()
        )
        .foregroundStyle(isParchment ? NaradaTheme.lightInk : Color.primary)
        .preferredColorScheme(projectStore.appearanceMode.colorScheme)
        .sheet(isPresented: $projectStore.isShowingWelcomeWizard) {
            WelcomeWizardSheet(projectStore: projectStore, hubStore: hubStore)
        }
    }
}

enum HubConnectionStatus: Equatable {
    case live(heartbeatAge: Int)
    case reconnecting
    case down

    var label: String {
        switch self {
        case .live(let age):
            return age <= 1 ? "Live" : "Live · \(age)s ago"
        case .reconnecting:
            return "Reconnecting…"
        case .down:
            return "Bridge Down"
        }
    }

    var color: Color {
        switch self {
        case .live:
            return NaradaTheme.success
        case .reconnecting:
            return NaradaTheme.planning
        case .down:
            return NaradaTheme.blocked
        }
    }
}

/// Bridges the shared BridgeEventStream's live store_event feed into whatever
/// project the Hub window currently has selected, so Timeline updates without
/// a full poll.
@MainActor
final class HubStreamBridge: ObservableObject {
    @Published var isConnected = false
    @Published var lastHeartbeat: Date?
    @Published var now = Date()
    var overrideStatus: HubConnectionStatus? = nil
    private var ticker: Timer?

    init(polling: Bool = true) {
        if polling {
            let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.now = Date() }
            }
            RunLoop.main.add(t, forMode: .common)
            ticker = t
        }
    }

    deinit {
        ticker?.invalidate()
    }

    func recordHeartbeat(_ date: Date) {
        lastHeartbeat = date
        isConnected = true
    }

    var status: HubConnectionStatus {
        if let overrideStatus {
            return overrideStatus
        }
        if !isConnected {
            return .reconnecting
        }
        guard let last = lastHeartbeat else {
            return .live(heartbeatAge: 0)
        }
        let age = max(0, Int(now.timeIntervalSince(last).rounded()))
        if age > 20 {
            return .down
        }
        return .live(heartbeatAge: age)
    }
}

struct HubSidebar: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @State private var searchText = ""

    private var filteredProjects: [ProjectItem] {
        let base = projectStore.projects.sorted { p1, p2 in
            let a1 = projectStore.needsAttentionEffective(p1)
            let a2 = projectStore.needsAttentionEffective(p2)
            if a1 != a2 { return a1 && !a2 }
            return p1.name.localizedCaseInsensitiveCompare(p2.name) == .orderedAscending
        }
        if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            return base
        }
        return base.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    private var attentionCount: Int {
        projectStore.projects.filter { projectStore.needsAttentionEffective($0) }.count
    }

    private func ensureSelection() {
        let hasValidSelection = hubStore.selectedProject.map { current in
            projectStore.projects.contains { $0.name.caseInsensitiveCompare(current) == .orderedSame }
        } ?? false

        if !hasValidSelection, let first = filteredProjects.first {
            hubStore.select(project: first.name)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header: Title + count + action
            HStack(spacing: 8) {
                Text("PROJECTS (\(projectStore.projects.count))")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                if attentionCount > 0 {
                    AttentionBadge(count: attentionCount)
                        .help("\(attentionCount) project(s) need attention")
                }
                Spacer()
                Button {
                    projectStore.isShowingNewProject = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NaradaTheme.accent)
                }
                .buttonStyle(.plain)
                .help("Create New Project (⌘N)")
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 8)

            // Search filter
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("Filter projects…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(Color.primary.opacity(0.04)))
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            // Projects List
            if filteredProjects.isEmpty {
                VStack(spacing: 8) {
                    Text(searchText.isEmpty ? "No projects tracked" : "No matching projects")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(filteredProjects) { project in
                            let isSelected = hubStore.selectedProject.map { $0.caseInsensitiveCompare(project.name) == .orderedSame } ?? false
                            let needsAttn = projectStore.needsAttentionEffective(project)
                            Button {
                                hubStore.select(project: project.name)
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(needsAttn ? project.railColor : Color.clear)
                                        .frame(width: 7, height: 7)
                                        .help(needsAttn ? "Needs attention: \(project.activeFocus)" : "")
                                        .accessibilityLabel(needsAttn ? "Needs attention: \(project.activeFocus)" : "All clear")
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(project.name)
                                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        if !project.activeFocus.isEmpty {
                                            Text(project.activeFocus)
                                                .font(.system(size: 10))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                        .fill(isSelected ? NaradaTheme.accent.opacity(0.14) : Color.clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                        .stroke(isSelected ? NaradaTheme.accent.opacity(0.3) : Color.clear, lineWidth: 1)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Copy Context") {
                                    projectStore.copyContext(for: project)
                                }
                                Button("Copy Handoff") {
                                    projectStore.copyHandoff(for: project)
                                }
                                Button("Reveal in Finder") {
                                    projectStore.openProjectFolder(project)
                                }
                                if projectStore.enableObsidianIntegration && NaradaPaths.isObsidianConfigured {
                                    Button("Open in Obsidian") {
                                        projectStore.openProjectInObsidian(project)
                                    }
                                }
                                Divider()
                                Button("Archive Project", role: .destructive) {
                                    projectStore.archive(project)
                                }
                            }
                            .animation(Motion.animation(.state), value: hubStore.selectedProject)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }

            Divider()

            // Footer
            HStack(spacing: 8) {
                Button {
                    projectStore.openSettings()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 11))
                        Text("Settings")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Settings (⌘,)")

                Spacer()

                Button {
                    projectStore.openExportFolder()
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Open Export Folder")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .onAppear {
            ensureSelection()
        }
        .onChange(of: projectStore.projects) { _ in
            ensureSelection()
        }
    }
}


struct HubTabBadge: View {
    let count: Int
    let color: Color

    var body: some View {
        if count > 0 {
            Text("\(count)")
                .font(.system(size: 9, weight: .bold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 4.5)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(color))
                .contentTransition(.numericText())
                .animation(Motion.animation(.state), value: count)
        }
    }
}

struct HubTabBarItem: View {
    let tab: HubTab
    let index: Int
    let isSelected: Bool
    let badgeCount: Int
    let badgeColor: Color
    let action: () -> Void

    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: tab.iconName)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? NaradaTheme.accent : (isHovered ? Color.primary : Color.secondary))

                Text(tab.rawValue)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.primary : (isHovered ? Color.primary : Color.secondary))
                    .lineLimit(1)

                if badgeCount > 0 {
                    HubTabBadge(count: badgeCount, color: badgeColor)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        isSelected
                            ? NaradaTheme.accent.opacity(0.12)
                            : (isHovered ? Color.primary.opacity(0.06) : Color.clear)
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(
                        isSelected
                            ? NaradaTheme.accent.opacity(0.35)
                            : (isHovered ? Color.primary.opacity(0.10) : Color.clear),
                        lineWidth: 1
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable()
        .focused($isFocused)
        .naradaFocusRing(isFocused: isFocused, cornerRadius: 14)
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
        .help("\(tab.rawValue) (⌘\(index + 1))")
        .onHover { hovering in
            isHovered = hovering
        }
        .animation(Motion.animation(.micro), value: isHovered)
        .animation(Motion.animation(.state), value: isSelected)
    }
}

struct HubTabBar: View {
    @Binding var selectedTab: HubTab
    @ObservedObject var hubStore: HubStore

    private func badgeCount(for tab: HubTab) -> Int {
        switch tab {
        case .activity:
            return hubStore.tasks.filter { $0.status == "claimed" || ($0.claimOwner != nil && $0.status != "done") }.count
        case .attention:
            let pendingApprovals = hubStore.approvals.filter { $0.status == "pending" || $0.status.isEmpty }.count
            let openIssues = hubStore.issues.filter { $0.status == "open" }.count
            return pendingApprovals + openIssues
        case .system:
            return 0
        }
    }

    private func badgeColor(for tab: HubTab) -> Color {
        switch tab {
        case .attention:
            let pendingApprovals = hubStore.approvals.filter { $0.status == "pending" || $0.status.isEmpty }.count
            if pendingApprovals > 0 {
                return NaradaTheme.accent
            }
            return NaradaTheme.planning
        case .activity:
            return NaradaTheme.review
        case .system:
            return Color.secondary
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(HubTab.allCases.enumerated()), id: \.element) { index, tab in
                HubTabBarItem(
                    tab: tab,
                    index: index,
                    isSelected: selectedTab == tab,
                    badgeCount: badgeCount(for: tab),
                    badgeColor: badgeColor(for: tab)
                ) {
                    withAnimation(Motion.animation(.state)) {
                        selectedTab = tab
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd + 1, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd + 1, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

struct HubDetail: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @ObservedObject var eventStream: HubStreamBridge
    @State private var isShowingArchiveAlert = false

    private var currentProject: ProjectItem? {
        guard let name = hubStore.selectedProject else { return nil }
        return projectStore.projects.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Text(hubStore.selectedProject ?? "No project selected")
                    .font(.system(size: 15, weight: .semibold))
                    .tracking(-0.2)

                if let project = currentProject {
                    Menu {
                        Button("Copy Context") {
                            projectStore.copyContext(for: project)
                        }
                        Button("Copy Handoff") {
                            projectStore.copyHandoff(for: project)
                        }
                        Button("Reveal in Finder") {
                            projectStore.openProjectFolder(project)
                        }
                        if projectStore.enableObsidianIntegration && NaradaPaths.isObsidianConfigured {
                            Button("Open in Obsidian") {
                                projectStore.openProjectInObsidian(project)
                            }
                        }
                        Divider()
                        Button("Archive Project…", role: .destructive) {
                            isShowingArchiveAlert = true
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Project options")
                }

                Spacer()

                ConnectionPill(status: eventStream.status) {
                    Task {
                        await projectStore.startBridge()
                        await hubStore.refreshAll()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .alert("Archive '\(hubStore.selectedProject ?? "")'?", isPresented: $isShowingArchiveAlert) {
                Button("Archive Project", role: .destructive) {
                    if let project = currentProject {
                        projectStore.archive(project)
                        hubStore.selectNext(projects: projectStore.projects)
                    }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Archiving will remove this project from your active sidebar. Its events and handoff history remain intact in the Narada store.")
            }

            if let projectionIssue = hubStore.issues.first(where: { $0.status == "open" && ($0.title.contains("Projection") || $0.title.contains("cannot write iCloud")) }) {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(NaradaTheme.planning)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(projectionIssue.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                        if let ev = projectionIssue.evidence, !ev.isEmpty {
                            Text(ev)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Button("View Issues") {
                        withAnimation(Motion.animation(.state)) {
                            hubStore.selectedTab = .attention
                        }
                    }
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd)
                        .fill(NaradaTheme.planning.opacity(0.12))
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }

            HubTabBar(selectedTab: $hubStore.selectedTab, hubStore: hubStore)

            Divider()

            Group {
                if hubStore.isLoading {
                    StateView(state: .loadingSkeleton)
                } else if hubStore.lastError != nil, hubStore.selectedTab != .system {
                    StateView(
                        state: hubStore.lastErrorIsAuth ? .bridgeAuthFailed : .bridgeDown
                    ) {
                        if hubStore.lastErrorIsAuth {
                            _ = hubStore.client.currentToken(forceReload: true)
                            Task { await hubStore.refreshAll() }
                        } else {
                            Task {
                                await projectStore.startBridge()
                                await hubStore.refreshAll()
                            }
                        }
                    }
                } else {
                    switch hubStore.selectedTab {
                    case .activity:
                        ActivityTab(hubStore: hubStore, projectStore: projectStore)
                    case .attention:
                        AttentionTab(hubStore: hubStore)
                    case .system:
                        SystemTab(hubStore: hubStore, projectStore: projectStore)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(Motion.animation(.state), value: hubStore.selectedTab)
        }
    }
}

struct DiffPreviewView: View {
    @Environment(\.colorScheme) private var colorScheme
    let diff: String
    @State private var isExpanded: Bool

    init(diff: String) {
        self.diff = diff
        let lineCount = diff.components(separatedBy: "\n").count
        self._isExpanded = State(initialValue: lineCount <= 100)
    }

    var body: some View {
        let lines = diff.components(separatedBy: "\n")
        let totalCount = lines.count

        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(Motion.animation(.micro)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                    Text(isExpanded ? "Hide Diff" : "Show Diff Preview (\(totalCount) lines)")
                        .font(.system(size: 10, weight: .semibold))
                    Spacer()
                }
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            if isExpanded {
                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(lines.prefix(100).enumerated()), id: \.offset) { _, line in
                            let (lineColor, bgColor): (Color, Color) = {
                                if line.hasPrefix("+") && !line.hasPrefix("+++") {
                                    let ink = colorScheme == .dark ? NaradaTheme.successInkDark : NaradaTheme.successInk
                                    return (ink, NaradaTheme.success.opacity(0.12))
                                } else if line.hasPrefix("-") && !line.hasPrefix("---") {
                                    let ink = colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk
                                    return (ink, NaradaTheme.blocked.opacity(0.12))
                                } else if line.hasPrefix("@@") {
                                    let ink = colorScheme == .dark ? NaradaTheme.reviewInkDark : NaradaTheme.reviewInk
                                    return (ink, NaradaTheme.review.opacity(0.10))
                                }
                                return (Color.secondary, Color.clear)
                            }()
                            Text(line.isEmpty ? " " : line)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(lineColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)
                                .background(bgColor)
                        }

                        if totalCount > 100 {
                            Text("… \(totalCount - 100) more lines collapsed")
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                                .padding(.top, 4)
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 180)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm)
                        .fill(Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
            }
        }
    }
}

struct ApprovalCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let approval: ApprovalDTO
    @ObservedObject var hubStore: HubStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(approval.summary)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.primary)
                    HStack(spacing: 6) {
                        Text(approval.agent)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(colorScheme == .dark ? NaradaTheme.accentInkDark : NaradaTheme.accentInk)
                        if let expires = approval.expiresAt {
                            let countdown = LeaseFormatter.countdown(claimUntil: expires, now: hubStore.tick)
                            Text("· expires in \(countdown)")
                                .font(.system(size: 10))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 8) {
                    ActionButton(
                        title: "Approve",
                        systemName: "checkmark.shield",
                        kind: .primary
                    ) {
                        hubStore.resolveApproval(id: approval.id, approve: true)
                    }

                    ActionButton(
                        title: "Deny",
                        systemName: "xmark.shield",
                        kind: .secondary
                    ) {
                        hubStore.resolveApproval(id: approval.id, approve: false)
                    }
                }
            }

            if let diff = approval.diff, !diff.isEmpty {
                DiffPreviewView(diff: diff)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd)
                .stroke(NaradaTheme.accent.opacity(0.25), lineWidth: 1)
        )
        .padding(.horizontal, 16)
    }
}

struct IssueRow: View {
    let issue: IssueDTO

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(color(for: issue.severity))
                .frame(width: 6, height: 6)
                .padding(.top, 5)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(issue.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(issue.severity.capitalized)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(color(for: issue.severity))
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(issue.status.capitalized)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    if let ev = issue.evidence, !ev.isEmpty {
                        Text("· \(ev)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func color(for severity: String) -> Color {
        switch severity {
        case "error": return NaradaTheme.blocked
        case "warn": return NaradaTheme.planning
        default: return NaradaTheme.statusIdle
        }
    }
}

struct AttentionTab: View {
    @ObservedObject var hubStore: HubStore

    private var pendingApprovals: [ApprovalDTO] {
        hubStore.approvals.filter { $0.status == "pending" || $0.status.isEmpty }
    }

    private var openIssues: [IssueDTO] {
        hubStore.issues.filter { $0.status == "open" }
    }

    private var lastActivityText: String? {
        if let ts = hubStore.events.first?.ts {
            return relativeStamp(ts)
        }
        if let resolvedAt = hubStore.approvals.first?.resolvedAt {
            return relativeStamp(resolvedAt)
        }
        return nil
    }

    var body: some View {
        if pendingApprovals.isEmpty && openIssues.isEmpty {
            StateView(state: .allClear(lastActivity: lastActivityText))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // 1. Pending Human Approvals
                    if !pendingApprovals.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(NaradaTheme.accent)
                                Text("Pending Approvals (\(pendingApprovals.count))")
                                    .font(.system(size: 13, weight: .semibold))
                                Spacer()
                            }
                            .padding(.horizontal, 16)

                            ForEach(pendingApprovals) { approval in
                                ApprovalCard(approval: approval, hubStore: hubStore)
                            }
                        }
                    }

                    if !pendingApprovals.isEmpty && !openIssues.isEmpty {
                        Divider()
                            .padding(.horizontal, 16)
                    }

                    // 2. Open Issues
                    if !openIssues.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(NaradaTheme.planning)
                                Text("Open Issues (\(openIssues.count))")
                                    .font(.system(size: 13, weight: .semibold))
                                Spacer()
                            }
                            .padding(.horizontal, 16)

                            ForEach(openIssues) { issue in
                                IssueRow(issue: issue)
                            }
                        }
                    }
                }
                .padding(.vertical, 12)
            }
        }
    }
}

struct ActivityTab: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore
    @State private var isEditingGoal: Bool = false
    @State private var goalCommand: String = ""
    @State private var isAddingTask = false
    @State private var newTaskTitle = ""

    private var activeClaims: [TaskDTO] {
        hubStore.tasks.filter { $0.status == "claimed" || ($0.claimOwner != nil && $0.status != "done") }
    }

    private var hasActiveExecutor: Bool {
        hubStore.isDispatching ||
        (hubStore.selectedProject != nil && projectStore.executorActivities[hubStore.selectedProject!] != nil) ||
        (hubStore.dispatchCurrentActivity != nil && !hubStore.dispatchCurrentActivity!.isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // 1. Live Streaming Activity Banner
                    if hasActiveExecutor {
                        let activityText = hubStore.dispatchCurrentActivity
                            ?? (hubStore.selectedProject.flatMap { projectStore.executorActivities[$0] })
                            ?? "Supervisor running…"
                        let startTime = hubStore.dispatchStartTime
                            ?? (hubStore.selectedProject.flatMap { projectStore.executorStartTimes[$0] })

                        StreamingActivityBanner(
                            projectName: hubStore.selectedProject ?? "Current Project",
                            activityText: activityText,
                            startTime: startTime
                        ) {
                            // Already in Activity view
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .transition(Motion.transition(.state))
                    }

                    // 2. Goal Check Status Pill & Inline Editor
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center, spacing: 8) {
                            let lastGoal = hubStore.lastGoalCheck
                            let passed = lastGoal?.payload?["passed"]?.boolValue
                                ?? (lastGoal != nil && lastGoal!.type == "goal_check" && !lastGoal!.summary.lowercased().contains("fail"))

                            HStack(spacing: 6) {
                                Image(systemName: lastGoal == nil ? "target" : (passed ? "checkmark.circle.fill" : "xmark.circle.fill"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(lastGoal == nil ? Color.secondary : (passed ? NaradaTheme.success : NaradaTheme.blocked))

                                Text(lastGoal == nil ? "Goal Check: Not configured" : (passed ? "Goal Check: Passing" : "Goal Check: Failing"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color.primary)

                                if let exitCode = lastGoal?.payload?["exitCode"]?.intValue ?? lastGoal?.payload?["exit_code"]?.intValue {
                                    Text("(exit \(exitCode))")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }

                                if let ts = lastGoal?.ts, let stamp = LeaseFormatter.parse(ts) {
                                    Text("· \(Int(hubStore.tick.timeIntervalSince(stamp).rounded()))s ago")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm)
                                    .fill(lastGoal == nil ? Color.primary.opacity(0.04) : (passed ? NaradaTheme.success.opacity(0.10) : NaradaTheme.blocked.opacity(0.10)))
                            )

                            Spacer()

                            Button {
                                withAnimation(Motion.animation(.state)) {
                                    isEditingGoal.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "pencil")
                                        .font(.system(size: 10))
                                    Text(isEditingGoal ? "Close" : "Edit Goal Check")
                                        .font(.system(size: 10, weight: .medium))
                                }
                            }
                            .buttonStyle(NaradaActionStyle(kind: .secondary))
                        }

                        if isEditingGoal {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Goal verification command (run by supervisor to verify project completeness):")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)

                                HStack(spacing: 8) {
                                    TextField("Command e.g. bun test or ./scripts/check.sh", text: $goalCommand)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11, design: .monospaced))
                                        .onSubmit { submitGoalCommand() }

                                    Button("Save & Run") {
                                        submitGoalCommand()
                                    }
                                    .buttonStyle(NaradaActionStyle(kind: .primary))
                                    .disabled(goalCommand.trimmingCharacters(in: .whitespaces).isEmpty)
                                }

                                if let tail = hubStore.lastGoalCheck?.payload?["tail"]?.stringValue {
                                    ScrollView {
                                        Text(tail)
                                            .font(.system(size: 10, design: .monospaced))
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .frame(maxHeight: 120)
                                    .padding(6)
                                    .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(Color.primary.opacity(0.04)))
                                }
                            }
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd)
                                    .fill(Color.primary.opacity(0.03))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd)
                                    .stroke(Color.primary.opacity(0.06), lineWidth: 1)
                            )
                            .transition(Motion.transition(.state))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, hasActiveExecutor ? 0 : 10)

                    // 3. Active Task Claims with Lease Countdowns
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Active Claims (\(activeClaims.count))")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(activeClaims.isEmpty ? Color.secondary : Color.primary)

                            Spacer()

                            Button {
                                withAnimation(Motion.animation(.state)) {
                                    isAddingTask.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: isAddingTask ? "xmark" : "plus")
                                    Text(isAddingTask ? "Cancel" : "Add Task")
                                }
                                .font(.system(size: 10, weight: .medium))
                            }
                            .buttonStyle(NaradaActionStyle(kind: .secondary))
                        }

                        if isAddingTask {
                            HStack(spacing: 8) {
                                TextField("New task title…", text: $newTaskTitle)
                                    .textFieldStyle(.roundedBorder)
                                    .onSubmit { submitNewTask() }
                                Button("Add") { submitNewTask() }
                                    .buttonStyle(NaradaActionStyle(kind: .primary))
                                    .disabled(newTaskTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                            .transition(Motion.transition(.state))
                        }

                        if activeClaims.isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Text("No active claims — coding agents will acquire leases on next dispatch.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        } else {
                            VStack(spacing: 6) {
                                ForEach(activeClaims) { task in
                                    HStack(alignment: .center, spacing: 10) {
                                        Button {
                                            hubStore.completeTask(taskId: task.id)
                                        } label: {
                                            Image(systemName: task.status == "done" ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 13))
                                                .foregroundStyle(task.status == "done" ? NaradaTheme.success : .secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .help("Mark task complete")

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(task.title)
                                                .font(.system(size: 12, weight: .medium))
                                                .lineLimit(1)

                                            HStack(spacing: 6) {
                                                if let owner = task.claimOwner {
                                                    Text(owner)
                                                        .font(.system(size: 10, weight: .semibold))
                                                        .foregroundStyle(colorScheme == .dark ? NaradaTheme.reviewInkDark : NaradaTheme.reviewInk)
                                                }
                                                if let until = task.claimUntil {
                                                    let formatted = LeaseCountdownFormatter.format(claimUntil: until, now: hubStore.tick)
                                                    Text("· Lease: \(formatted.text)")
                                                        .font(.system(size: 10))
                                                        .monospacedDigit()
                                                        .foregroundStyle(urgencyColor(formatted.urgency))
                                                }
                                            }
                                        }

                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusSm)
                                            .fill(NaradaTheme.review.opacity(0.06))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusSm)
                                            .stroke(NaradaTheme.review.opacity(0.15), lineWidth: 0.5)
                                    )
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)

                    Divider()
                        .padding(.horizontal, 16)

                    // 4. Chronological Event Timeline Stream
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Event Stream")
                                .font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Text("\(hubStore.events.count) events")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)

                        TimelineTab(
                            events: hubStore.events,
                            highlightedEventId: hubStore.highlightedEventId,
                            onLogTestEvent: { hubStore.logTestEvent() }
                        )
                    }
                }
                .padding(.vertical, 6)
            }

            // 5. Dispatch Bar
            Divider()
            DispatchSection(hubStore: hubStore, projectStore: projectStore)
        }
    }

    private func submitGoalCommand() {
        let cmd = goalCommand.trimmingCharacters(in: .whitespaces)
        guard !cmd.isEmpty else { return }
        hubStore.setGoalCheck(check: cmd, runNow: true)
        withAnimation(Motion.animation(.state)) {
            isEditingGoal = false
        }
    }

    private func submitNewTask() {
        let trimmed = newTaskTitle.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        hubStore.createTask(title: trimmed)
        newTaskTitle = ""
        withAnimation(Motion.animation(.state)) {
            isAddingTask = false
        }
    }

    private func urgencyColor(_ tier: LeaseCountdownFormatter.UrgencyTier) -> Color {
        switch tier {
        case .expired: return NaradaTheme.blocked
        case .warning: return NaradaTheme.planning
        case .normal: return .secondary
        }
    }
}

struct SystemTab: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Section 1: Coding agent CLI status & connection
                AgentsTab(hubStore: hubStore, projectStore: projectStore)

                Divider()
                    .padding(.horizontal, 16)

                // Section 2: MCP Audit Log
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("MCP Audit Log")
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 16)

                    AuditTab(entries: hubStore.auditEntries)
                }

                Divider()
                    .padding(.horizontal, 16)

                // Section 3: Supervisor Configuration
                SettingsTab(hubStore: hubStore)
            }
            .padding(.vertical, 12)
        }
    }
}

struct TimelineTab: View {
    let events: [StoreEvent]
    var highlightedEventId: Int? = nil
    var onLogTestEvent: (() -> Void)? = nil
    var scrollable: Bool = false
    private let cap = 1000

    @ViewBuilder
    private var eventList: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(events.prefix(cap)) { event in
                HStack(alignment: .top, spacing: 10) {
                    Circle()
                        .fill(colorFor(type: event.type))
                        .frame(width: 6, height: 6)
                        .padding(.top, 5)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.summary)
                            .font(.system(size: 12))
                            .lineLimit(3)
                        HStack(spacing: 6) {
                            Text(event.actor)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text("·")
                                .foregroundStyle(.secondary)
                            Text(relativeStamp(event.ts))
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(
                    highlightedEventId == event.id
                        ? NaradaTheme.accent.opacity(0.10)
                        : Color.clear
                )
                .animation(Motion.animation(.ambient), value: highlightedEventId == event.id)
            }
        }
    }

    var body: some View {
        if events.isEmpty {
            StateView(state: .projectNoEvents, onPrimaryAction: onLogTestEvent)
        } else if scrollable {
            ScrollView {
                eventList
            }
        } else {
            eventList
        }
    }

    private func colorFor(type: String) -> Color {
        switch type {
        case "issue_opened": return NaradaTheme.blocked
        case "issue_closed": return NaradaTheme.success
        case "claim", "claimed": return NaradaTheme.accent
        case "goal_check": return NaradaTheme.review
        default: return NaradaTheme.statusIdle
        }
    }
}

struct ClaimsTab: View {
    @ObservedObject var hubStore: HubStore
    @State private var isAddingTask = false
    @State private var newTaskTitle = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tasks (\(hubStore.tasks.count))")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    withAnimation(Motion.animation(.state)) {
                        isAddingTask.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isAddingTask ? "xmark" : "plus")
                        Text(isAddingTask ? "Cancel" : "Add Task")
                    }
                    .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if isAddingTask {
                HStack(spacing: 8) {
                    TextField("New task title…", text: $newTaskTitle)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            submitNewTask()
                        }
                    Button("Add") {
                        submitNewTask()
                    }
                    .buttonStyle(NaradaActionStyle(kind: .primary))
                    .disabled(newTaskTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.horizontal, 16)
                .transition(Motion.transition(.state))
            }

            if hubStore.tasks.isEmpty {
                StateView(state: .noTasks(hasGoal: hubStore.lastGoalCheck != nil)) {
                    withAnimation(Motion.animation(.state)) {
                        isAddingTask = true
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(hubStore.tasks) { task in
                            HStack(alignment: .center, spacing: 10) {
                                Button {
                                    if task.status != "done" {
                                        hubStore.completeTask(taskId: task.id)
                                    }
                                } label: {
                                    Image(systemName: task.status == "done" ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 14))
                                        .foregroundStyle(task.status == "done" ? NaradaTheme.success : .secondary)
                                }
                                .buttonStyle(.plain)
                                .help(task.status == "done" ? "Task completed" : "Click to mark done")

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(task.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .strikethrough(task.status == "done", color: .secondary)
                                        .foregroundStyle(task.status == "done" ? .secondary : Color.primary)
                                        .lineLimit(2)
                                    HStack(spacing: 6) {
                                        Text(task.status.capitalized)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                        if let owner = task.claimOwner {
                                            Text("· \(owner)")
                                                .font(.system(size: 10))
                                                .foregroundStyle(.secondary)
                                        }
                                        if let until = task.claimUntil {
                                            let formatted = LeaseCountdownFormatter.format(claimUntil: until, now: hubStore.tick)
                                            Text("· \(formatted.text)")
                                                .font(.system(size: 10))
                                                .monospacedDigit()
                                                .contentTransition(.numericText())
                                                .foregroundStyle(urgencyColor(formatted.urgency))
                                        }
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                        }
                    }
                }
            }
        }
    }

    private func submitNewTask() {
        let trimmed = newTaskTitle.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        hubStore.createTask(title: trimmed)
        newTaskTitle = ""
        withAnimation(Motion.animation(.state)) {
            isAddingTask = false
        }
    }

    private func urgencyColor(_ tier: LeaseCountdownFormatter.UrgencyTier) -> Color {
        switch tier {
        case .expired: return NaradaTheme.blocked
        case .warning: return NaradaTheme.planning
        case .normal: return .secondary
        }
    }
}

struct IssuesTab: View {
    let issues: [IssueDTO]

    var body: some View {
        if issues.isEmpty {
            StateView(state: .noIssues)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(issues) { issue in
                        HStack(alignment: .top, spacing: 10) {
                            Circle()
                                .fill(color(for: issue.severity))
                                .frame(width: 6, height: 6)
                                .padding(.top, 5)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(issue.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(2)
                                Text("\(issue.severity.capitalized) · \(issue.status.capitalized)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                    }
                }
            }
        }
    }

    private func color(for severity: String) -> Color {
        switch severity {
        case "error": return NaradaTheme.blocked
        case "warn": return NaradaTheme.planning
        default: return NaradaTheme.statusIdle
        }
    }
}

/// Every MCP tool call and REST write for the project, newest first. Failures are the signal:
/// a refused claim, an auth error, a tool an agent called wrong.
struct AuditTab: View {
    let entries: [AuditEntryDTO]
    /// Offscreen screenshots (StateRenderer) cannot draw lazy stacks or AppKit checkboxes.
    var renderable = false
    var scrollable: Bool = false
    @State private var failuresOnly = false

    private var shown: [AuditEntryDTO] { failuresOnly ? entries.filter { !$0.ok } : entries }
    private var failureCount: Int { entries.filter { !$0.ok }.count }

    var body: some View {
        if entries.isEmpty {
            StateView(state: .noAuditEntries)
        } else {
            VStack(spacing: 0) {
                HStack {
                    Text("\(entries.count) calls · \(failureCount) failed")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if renderable {
                        Label("Failures only", systemImage: "square")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else {
                        Toggle("Failures only", isOn: $failuresOnly)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11))
                            .disabled(failureCount == 0)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                Divider()
                if renderable {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(shown) { entry in
                            AuditRow(entry: entry)
                        }
                    }
                } else if scrollable {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(shown) { entry in
                                AuditRow(entry: entry)
                            }
                        }
                    }
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(shown) { entry in
                            AuditRow(entry: entry)
                        }
                    }
                }
            }
        }
    }
}

struct AuditRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: AuditEntryDTO

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: entry.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .font(.system(size: 11))
                .foregroundStyle(entry.ok ? NaradaTheme.statusIdle : NaradaTheme.blocked)
                .accessibilityLabel(entry.ok ? "Succeeded" : "Failed")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.tool)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                    if let code = entry.errorCode {
                        Text(code)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk)
                    }
                }
                Text([entry.actor, entry.transport, "\(entry.durationMs) ms"].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text(relativeStamp(entry.ts))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
    }
}

struct ApprovalsTab: View {
    @ObservedObject var hubStore: HubStore

    private var lastActivityText: String? {
        if let ts = hubStore.events.first?.ts {
            return relativeStamp(ts)
        }
        if let resolvedAt = hubStore.approvals.first?.resolvedAt {
            return relativeStamp(resolvedAt)
        }
        return nil
    }

    var body: some View {
        if hubStore.approvals.isEmpty {
            StateView(state: .allClear(lastActivity: lastActivityText))
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(hubStore.approvals) { approval in
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(approval.summary)
                                    .font(.system(size: 12, weight: .semibold))
                                HStack(spacing: 6) {
                                    Text(approval.agent)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    if let expires = approval.expiresAt {
                                        Text("· expires \(LeaseFormatter.countdown(claimUntil: expires, now: hubStore.tick))")
                                            .font(.system(size: 10))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Spacer(minLength: 8)
                            ActionButton(
                                title: "Approve",
                                systemName: "checkmark.shield",
                                kind: .primary
                            ) {
                                hubStore.resolveApproval(id: approval.id, approve: true)
                            }
                            ActionButton(
                                title: "Deny",
                                systemName: "xmark.shield",
                                kind: .secondary
                            ) {
                                hubStore.resolveApproval(id: approval.id, approve: false)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }
}

struct AgentsTab: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Coding agent integrations")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                ActionButton(
                    title: "Connect agents",
                    systemName: "link.badge.plus",
                    kind: .secondary
                ) {
                    projectStore.connectAgents()
                    Task { await hubStore.refreshAgents() }
                }
            }

            if hubStore.agents.isEmpty {
                StateView(state: .loadingSkeleton)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(hubStore.agents) { agent in
                        HStack(spacing: 12) {
                            Text(agent.name)
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: 130, alignment: .leading)
                            MetricChip(
                                label: "CLI",
                                value: agent.installed ? "Installed" : "Missing",
                                tint: agent.installed ? NaradaTheme.success : Color.secondary
                            )

                            let (authLabel, authTint): (String, Color) = {
                                switch agent.authStatus {
                                case .yes: return ("Ready", NaradaTheme.success)
                                case .no: return ("Not logged in", NaradaTheme.warning)
                                case .unknown: return ("Can't verify", NaradaTheme.info)
                                }
                            }()
                            MetricChip(label: "Auth", value: authLabel, tint: authTint)

                            MetricChip(
                                label: "MCP",
                                value: agent.registered ? "Connected" : "Unregistered",
                                tint: agent.registered ? NaradaTheme.success : Color.secondary
                            )
                            if let lastSeen = agent.lastSeen, !lastSeen.isEmpty {
                                Text("Last seen \(relativeStamp(lastSeen))")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 4)

                        if agent.installed && agent.authStatus == .no {
                            let fix = agent.fixCommand ?? "\(agent.id) /login"
                            StateView(state: .executorNotReady(commandHint: fix)) {
                                NSPasteboard.copyText(fix)
                            }
                        } else if agent.installed && agent.authStatus == .unknown {
                            HStack(spacing: 6) {
                                Image(systemName: "questionmark.circle")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Text("No auth check exists for this CLI; dispatch to find out.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.leading, 130 + 12)
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .onAppear {
            Task { await hubStore.refreshAgents() }
        }
    }
}

struct GoalTab: View {
    @ObservedObject var hubStore: HubStore
    let event: StoreEvent?
    let now: Date
    @State private var goalCommand: String = ""
    @State private var isEditingGoal: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Project Goal")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    withAnimation(Motion.animation(.state)) {
                        isEditingGoal.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "pencil")
                        Text(isEditingGoal ? "Close Editor" : "Edit Goal Check")
                    }
                    .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if isEditingGoal {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Goal verification command (run by supervisor to verify project completeness):")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        TextField("Command e.g. bun test or ./scripts/check.sh", text: $goalCommand)
                            .textFieldStyle(.roundedBorder)
                        Button("Save & Run") {
                            let cmd = goalCommand.trimmingCharacters(in: .whitespaces)
                            guard !cmd.isEmpty else { return }
                            hubStore.setGoalCheck(check: cmd, runNow: true)
                            withAnimation(Motion.animation(.state)) {
                                isEditingGoal = false
                            }
                        }
                        .buttonStyle(NaradaActionStyle(kind: .primary))
                        .disabled(goalCommand.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .padding(.horizontal, 16)
                .transition(Motion.transition(.state))
            }

            if let event {
                let passed = event.payload?["passed"]?.boolValue ?? (event.type == "goal_check" && !event.summary.lowercased().contains("fail"))
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(passed ? NaradaTheme.success : NaradaTheme.blocked)
                        Text(passed ? "Passed" : "Failed")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    if let exitCode = event.payload?["exitCode"]?.intValue ?? event.payload?["exit_code"]?.intValue {
                        Text("Exit code \(exitCode)")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    if let until = LeaseFormatter.parse(event.ts) {
                        Text("\(Int(now.timeIntervalSince(until).rounded()))s ago")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    if let tail = event.payload?["tail"]?.stringValue {
                        ScrollView {
                            Text(tail)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 200)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusMd).fill(Color.primary.opacity(0.04)))
                    } else {
                        Text(event.summary)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
            } else {
                StateView(state: .noGoalCheckSet) {
                    withAnimation(Motion.animation(.state)) {
                        isEditingGoal = true
                    }
                }
            }
            Spacer()
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct SettingsTab: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var hubStore: HubStore
    var scrollable: Bool = false

    private let executorOptions = ["codex", "claude", "grok", "agy"]

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Section Header
            VStack(alignment: .leading, spacing: 4) {
                Text("Supervisor Configuration")
                    .font(.system(size: 14, weight: .semibold))
                Text("Settings saved directly to .narada/project.toml for autonomous supervision.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 4)

            Divider()

            // Autostart Toggle
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Autostart supervisor when Narada launches", isOn: Binding(
                    get: { hubStore.supervisorConfig.autostart ?? false },
                    set: { hubStore.supervisorConfig.autostart = $0 }
                ))
                .toggleStyle(.checkbox)
                Text("Automatically initiates supervisor cycles when Narada bridge is running.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            // Executor Picker
            VStack(alignment: .leading, spacing: 6) {
                Text("EXECUTION AGENT")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)

                Picker("Executor", selection: Binding(
                    get: { hubStore.supervisorConfig.executor ?? "codex" },
                    set: { hubStore.supervisorConfig.executor = $0 }
                )) {
                    ForEach(executorOptions, id: \.self) { opt in
                        Text(opt).tag(opt)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            // Limits & Timeouts
            VStack(alignment: .leading, spacing: 12) {
                Text("LIMITS & TIMEOUTS")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)

                // Max Cycles
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Max Cycles")
                            .font(.system(size: 12, weight: .medium))
                        Text("Max supervisor turns before pausing")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    TextField("Cycles", value: Binding(
                        get: { hubStore.supervisorConfig.max_cycles ?? 20 },
                        set: { hubStore.supervisorConfig.max_cycles = $0 }
                    ), format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                    Stepper("", value: Binding(
                        get: { hubStore.supervisorConfig.max_cycles ?? 20 },
                        set: { hubStore.supervisorConfig.max_cycles = $0 }
                    ), in: 1...100000)
                    .labelsHidden()
                }

                // Max Minutes
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Max Minutes")
                            .font(.system(size: 12, weight: .medium))
                        Text("Time budget across supervisor session")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    TextField("Minutes", value: Binding(
                        get: { hubStore.supervisorConfig.max_minutes ?? 240 },
                        set: { hubStore.supervisorConfig.max_minutes = $0 }
                    ), format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                    Stepper("", value: Binding(
                        get: { hubStore.supervisorConfig.max_minutes ?? 240 },
                        set: { hubStore.supervisorConfig.max_minutes = $0 }
                    ), in: 1...525600)
                    .labelsHidden()
                }

                // Claim TTL
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Claim TTL (seconds)")
                            .font(.system(size: 12, weight: .medium))
                        Text("Task lease duration before timeout")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    TextField("Seconds", value: Binding(
                        get: { hubStore.supervisorConfig.claim_ttl_s ?? 900 },
                        set: { hubStore.supervisorConfig.claim_ttl_s = $0 }
                    ), format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                    Stepper("", value: Binding(
                        get: { hubStore.supervisorConfig.claim_ttl_s ?? 900 },
                        set: { hubStore.supervisorConfig.claim_ttl_s = $0 }
                    ), in: 1...86400, step: 60)
                    .labelsHidden()
                }
            }

            Divider()

            // Save Button and Feedback
            HStack(spacing: 12) {
                Button("Save Settings") {
                    Task {
                        await hubStore.saveSupervisorConfig()
                    }
                }
                .buttonStyle(NaradaActionStyle(kind: .primary))

                if hubStore.settingsSaveSuccess {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(NaradaTheme.success)
                        Text("Saved to project.toml")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(colorScheme == .dark ? NaradaTheme.successInkDark : NaradaTheme.successInk)
                    }
                    .transition(Motion.transition(.state))
                }
            }
        }
        .padding(16)
    }

    var body: some View {
        if scrollable {
            ScrollView {
                content
            }
        } else {
            content
        }
    }
}

struct ConnectionPill: View {
    @Environment(\.colorScheme) private var colorScheme
    let status: HubConnectionStatus
    var onStartBridge: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(status.color)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(status.label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)

            if case .down = status, let onStart = onStartBridge {
                Button("Start Bridge") {
                    onStart()
                }
                .font(.system(size: 10, weight: .semibold))
                .buttonStyle(.plain)
                .foregroundStyle(colorScheme == .dark ? NaradaTheme.accentInkDark : NaradaTheme.accentInk)
                .padding(.leading, 2)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                .fill(status.color.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                .stroke(status.color.opacity(0.20), lineWidth: 1)
        )
        .animation(Motion.animation(.state), value: status)
    }
}

enum DispatchReadiness: Equatable {
    case ready
    case unknown(note: String)
    case notReady(reason: String, fixCommand: String?)

    var isAllowed: Bool {
        switch self {
        case .ready, .unknown: return true
        case .notReady: return false
        }
    }
}

struct DispatchSection: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore
    @State private var isShowingHistory: Bool = false

    var currentProjectItem: ProjectItem? {
        guard let name = hubStore.selectedProject else { return nil }
        return projectStore.projects.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    var nextTaskTitle: String {
        if let openTask = hubStore.tasks.first(where: { $0.status == "open" || $0.status == "claimed" }) {
            return openTask.title
        }
        return "No open task (supervisor will plan next task)"
    }

    var executorStatus: AgentStatusDTO? {
        hubStore.agents.first { $0.id == hubStore.selectedExecutor.rawValue }
    }

    static func evaluateReadiness(
        selectedProject: String?,
        hasLiveClaim: Bool,
        executorStatus: AgentStatusDTO?
    ) -> DispatchReadiness {
        guard selectedProject != nil else {
            return .notReady(reason: "Select a project to dispatch", fixCommand: nil)
        }
        if hasLiveClaim {
            return .notReady(reason: "A claim is already live for this project", fixCommand: nil)
        }
        if let status = executorStatus {
            if !status.installed {
                return .notReady(reason: "\(status.name) is not installed", fixCommand: "narada connect --yes")
            }
            if status.authStatus == .no {
                let cmd = status.fixCommand ?? "\(status.id) /login"
                return .notReady(reason: "\(status.name) is not logged in", fixCommand: cmd)
            }
            if status.authStatus == .unknown {
                return .unknown(note: "Auth status unknown for \(status.name); dispatch to test")
            }
        }
        return .ready
    }

    var readiness: DispatchReadiness {
        Self.evaluateReadiness(
            selectedProject: hubStore.selectedProject,
            hasLiveClaim: hubStore.hasLiveClaim,
            executorStatus: executorStatus
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Main Dispatch Bar
            HStack(spacing: 10) {
                Picker("", selection: $hubStore.selectedExecutor) {
                    ForEach(DispatchExecutor.allCases) { executor in
                        Text(executor.label).tag(executor)
                    }
                }
                .labelsHidden()
                .frame(width: 125)

                if let status = executorStatus {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(status.authStatus == .yes ? NaradaTheme.success : (status.authStatus == .no ? NaradaTheme.blocked : NaradaTheme.planning))
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                        Text(status.authStatus == .yes ? "Auth Ready" : (status.authStatus == .no ? "Not logged in" : "Auth Unknown"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(status.authStatus == .no ? (colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk) : Color.secondary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(Color.primary.opacity(0.04)))
                }

                Text(nextTaskTitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if hubStore.isDispatching {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text(String(format: "%.1fs", hubStore.dispatchElapsedSeconds))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)

                        Button("Stop") {
                            hubStore.stopDispatch()
                        }
                        .buttonStyle(NaradaActionStyle(kind: .destructive))
                        .help("Stop running dispatch")
                    }
                } else {
                    Button {
                        hubStore.dispatch()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 8))
                            Text("Dispatch")
                        }
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12)
                        .frame(height: NaradaTheme.buttonHeight)
                    }
                    .buttonStyle(NaradaActionStyle(kind: .primary))
                    .disabled(!readiness.isAllowed || hubStore.isDispatching)
                    .help(readiness.isAllowed ? "Run narada supervise --once" : (readiness.isAllowed ? "" : "Cannot dispatch"))
                }

                if !hubStore.dispatchHistory.isEmpty {
                    Button {
                        withAnimation(Motion.animation(.state)) {
                            isShowingHistory.toggle()
                        }
                    } label: {
                        Image(systemName: isShowingHistory ? "chevron.down" : "clock.arrow.circlepath")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Dispatch history (\(hubStore.dispatchHistory.count))")
                }
            }

            // Pre-dispatch Readiness Note or Warning
            if !hubStore.isDispatching {
                switch readiness {
                case .notReady(let reason, let fixCmd):
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(NaradaTheme.blocked)
                        Text(reason)
                            .font(.system(size: 11))
                            .foregroundStyle(colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk)
                        if let cmd = fixCmd {
                            Button {
                                NSPasteboard.copyText(cmd)
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 8))
                                    Text(cmd)
                                        .font(.system(size: 9, design: .monospaced))
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(Color.primary.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                            .help("Click to copy: \(cmd)")
                        }
                    }
                case .unknown(let note):
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text(note)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                case .ready:
                    EmptyView()
                }
            }

            // Live Activity Stream
            if hubStore.isDispatching, let act = hubStore.dispatchCurrentActivity, !act.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "waveform")
                        .font(.system(size: 10))
                        .foregroundStyle(NaradaTheme.accent)
                    Text(act)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .transition(Motion.transition(.state))
            }

            // Outcome Result Banner
            if let outcome = hubStore.dispatchOutcome, !hubStore.isDispatching {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: outcome.ok ? "checkmark.circle.fill" : (outcome.needsApproval ? "shield.fill" : "exclamationmark.triangle.fill"))
                        .font(.system(size: 13))
                        .foregroundStyle(outcome.ok ? NaradaTheme.success : (outcome.needsApproval ? NaradaTheme.planning : NaradaTheme.blocked))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(outcome.summary)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.primary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        if let fix = outcome.fixAction {
                            Text(fix)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer(minLength: 8)

                    if let cmd = outcome.fixCommand {
                        Button {
                            NSPasteboard.copyText(cmd)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 8))
                                Text(cmd)
                                    .font(.system(size: 9, design: .monospaced))
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .help("Click to copy: \(cmd)")
                    }

                    if outcome.needsApproval {
                        Button("Review Approvals") {
                            withAnimation(Motion.animation(.state)) {
                                hubStore.selectedTab = .attention
                            }
                        }
                        .buttonStyle(NaradaActionStyle(kind: .primary))
                    } else if outcome.ok {
                        Button("View in Activity") {
                            withAnimation(Motion.animation(.state)) {
                                hubStore.selectedTab = .activity
                            }
                        }
                        .buttonStyle(NaradaActionStyle(kind: .secondary))
                    } else {
                        Button("Retry") {
                            hubStore.dispatch()
                        }
                        .buttonStyle(NaradaActionStyle(kind: .secondary))
                    }

                    Button {
                        withAnimation(Motion.animation(.state)) {
                            hubStore.dispatchOutcome = nil
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd)
                        .fill(outcome.ok ? NaradaTheme.success.opacity(0.08) : (outcome.needsApproval ? NaradaTheme.planning.opacity(0.08) : NaradaTheme.blocked.opacity(0.08)))
                )
                .transition(Motion.transition(.panel))
            }

            // Collapsible History
            if isShowingHistory && !hubStore.dispatchHistory.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("RECENT DISPATCHES (LAST \(hubStore.dispatchHistory.count))")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.5)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Clear") {
                            withAnimation(Motion.animation(.state)) {
                                hubStore.clearHistory()
                            }
                        }
                        .font(.system(size: 10))
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }

                    ForEach(hubStore.dispatchHistory) { item in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(item.status == "passed" ? NaradaTheme.success : (item.status == "stopped" ? Color.secondary : NaradaTheme.blocked))
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                            Text(item.executor)
                                .font(.system(size: 10, weight: .medium))
                            Text(String(format: "%.1fs", item.durationSeconds))
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Text(item.summary)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer()
                            Text(relativeStamp(item.startedAt))
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 1)
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusMd).fill(Color.primary.opacity(0.03)))
                .transition(Motion.transition(.panel))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

/// Hosts HubRootView in its own NSWindow so it can be detached from the
/// popover; owns one HubStore (and the SSE bridge) per app run.
@MainActor
final class HubWindowController: NSWindowController, NSWindowDelegate {
    let hubStore: HubStore
    private let streamBridge = HubStreamBridge()

    init(projectStore: ProjectStore, client: BridgeClient) {
        let store = HubStore(client: client)
        self.hubStore = store

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Narada Hub"
        window.minSize = NSSize(width: 840, height: 540)
        window.setFrameAutosaveName("NaradaHubWindow")
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        window.delegate = self
        window.contentViewController = NSHostingController(
            rootView: HubRootView(projectStore: projectStore, hubStore: store, eventStream: streamBridge)
        )
    }

    func windowDidBecomeKey(_ notification: Notification) {
        AppDelegate.shared?.updateActivationPolicy(hubWindowOpen: true)
    }

    func windowWillClose(_ notification: Notification) {
        AppDelegate.shared?.updateActivationPolicy(hubWindowOpen: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("unavailable") }

    func focus(project: String, tab: HubTab? = nil) {
        hubStore.select(project: project, tab: tab)
    }

    func selectTab(_ tab: HubTab) {
        withAnimation(Motion.animation(.state)) {
            hubStore.selectedTab = tab
        }
    }

    func recordHeartbeat(_ date: Date) {
        streamBridge.recordHeartbeat(date)
    }

    func setStreamConnected(_ connected: Bool) {
        streamBridge.isConnected = connected
        if !connected {
            streamBridge.lastHeartbeat = nil
        }
    }

    func ingest(storeEvent: StoreEvent) {
        hubStore.ingest(storeEvent: storeEvent)
    }
}
