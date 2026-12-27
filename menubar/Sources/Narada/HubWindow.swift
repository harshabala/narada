import AppKit
import SwiftUI

/// Fixed dispatch executor choices (see brief — no free-form executor input).
enum DispatchExecutor: String, CaseIterable, Identifiable {
    case claude, codex, grok, agy
    var id: String { rawValue }
    /// Active agents for new dispatches (Codex retained for historical logs/decoding).
    static let activeCases: [DispatchExecutor] = [.claude, .grok, .agy]
    var isHistorical: Bool { self == .codex }
    var label: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .grok: return "Grok"
        case .agy: return "Antigravity"
        }
    }
    var pickerLabel: String {
        isHistorical ? "\(label) (Historical)" : label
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

/// What Retry should repeat. A failed approval or settings save must not start the bridge.
enum HubErrorRetry: Equatable {
    case startBridge
    case reloadToken
    case saveSettings
    case resolveApproval(id: String, approve: Bool)
}

enum HubTab: String, CaseIterable, Identifiable {
    case activity = "Activity"
    case attention = "Attention"
    case overview = "Overview"
    case capacity = "Capacity"
    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .activity: return "waveform.path.ecg"
        case .attention: return "exclamationmark.shield"
        case .overview: return "text.alignleft"
        case .capacity: return "gauge.medium"
        }
    }

    var phosphorIcon: NaradaIconName {
        switch self {
        case .activity: return .pulse
        case .attention: return .shieldWarning
        case .overview: return .textAlignLeft
        case .capacity: return .gauge
        }
    }

    init?(rawValue: String) {
        switch rawValue.lowercased() {
        case "activity", "timeline", "claims", "goal":
            self = .activity
        case "attention", "approvals", "issues":
            self = .attention
        case "overview":
            self = .overview
        case "capacity":
            self = .capacity
        case "system", "settings", "agents", "audit":
            self = .activity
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
    static let system: HubTab = .activity
    static let agents: HubTab = .activity
    static let audit: HubTab = .activity
    static let settings: HubTab = .activity
}

/// Per-project data + actions for the Hub window. Owns its own polling so the
/// detached window stays live even while the popover is closed.
@MainActor
final class HubStore: ObservableObject {
    @Published var selectedProject: String?
    /// First open is the plain-language Overview. Tab order stays Activity, Attention, Overview, Capacity so ⌘1 remains Activity.
    @Published var selectedTab: HubTab = .overview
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
    var dispatchElapsedSeconds: Double {
        guard let start = dispatchStartTime else { return 0.0 }
        return Date().timeIntervalSince(start)
    }
    @Published var dispatchCurrentActivity: String?
    @Published var dispatchOutcome: DispatchOutcome?
    @Published var dispatchHistory: [DispatchHistoryItem] = []
    @Published var selectedExecutor: DispatchExecutor = .claude
    @Published var lastError: String?
    @Published var lastErrorIsAuth = false
    @Published var errorRetry: HubErrorRetry = .startBridge
    @Published var isShowingSettings: Bool = false
    @Published var selectedSettingsTab: AppSettingsTab = .general
    @Published var isCommandPaletteOpen: Bool = false
    @Published var activeToast: NaradaToast? = nil
    // Stitch Redesign navigation & new data stores
    @Published var navSection: HubNavSection = .projects
    @Published var selectedWorkspaceTab: HubWorkspaceTab = .live
    @Published var hideLiveText: Bool = false
    @Published var globalEvents: [StoreEvent] = []
    @Published var isLoadingLogs: Bool = false
    @Published var gitStatus: GitRepoStatus? = nil
    @Published var isSyncingGit: Bool = false
    @Published var liveSessions: [LiveSessionSnapshotDTO] = []
    @Published var assignments: [AssignmentDTO] = []
    let metaStore = ProjectMetaStore()
    let skillStore = SkillLibraryStore()
    private var toastDismissTask: Task<Void, Never>? = nil
    var tick: Date { Date() }

    func showToast(_ message: String, tone: NaradaToastTone = .neutral, actionTitle: String? = nil, duration: TimeInterval = 3.2) {
        toastDismissTask?.cancel()
        withAnimation(Motion.toast) {
            activeToast = NaradaToast(message: message, tone: tone, actionTitle: actionTitle)
        }
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.toast) {
                self?.activeToast = nil
            }
        }
    }

    func dismissToast() {
        toastDismissTask?.cancel()
        withAnimation(Motion.toast) {
            activeToast = nil
        }
    }

    let client: BridgeClient
    private var refreshTimer: Timer?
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

    func showSettings(tab: AppSettingsTab? = nil) {
        withAnimation(Motion.animation(.state)) {
            isShowingSettings = true
            if let tab {
                selectedSettingsTab = tab
            }
        }
    }

    func closeSettings() {
        withAnimation(Motion.animation(.state)) {
            isShowingSettings = false
        }
    }

    func select(project: String, tab: HubTab? = nil) {
        let projectChanged = selectedProject != project
        UserDefaults.standard.set(project, forKey: "narada.hubSelectedProject")
        if let tab {
            UserDefaults.standard.set(tab.rawValue, forKey: "narada.hubSelectedTab")
        }
        withAnimation(Motion.animation(.state)) {
            isShowingSettings = false
            navSection = .projects
            if let tab {
                selectedTab = tab
                switch tab {
                case .activity: selectedWorkspaceTab = .activity
                case .attention: selectedWorkspaceTab = .attention
                case .overview: selectedWorkspaceTab = .overview
                case .capacity: selectedWorkspaceTab = .capacity
                }
            }
            if projectChanged {
                selectedProject = project
                tasks = []
                issues = []
                events = []
                approvals = []
                gitStatus = nil
                supervisorConfig = SupervisorConfigDTO(autostart: false, max_cycles: 20, max_minutes: 240, claim_ttl_s: 900, executor: "codex")
                settingsSaveSuccess = false
                isLoading = true
                NaradaSound.shared.play(.select)
            }
        }
        if projectChanged {
            Task { await refreshGitStatus() }
        }
    }

    func selectWorkspaceTab(_ tab: HubWorkspaceTab) {
        withAnimation(Motion.animation(.state)) {
            isShowingSettings = false
            navSection = .projects
            selectedWorkspaceTab = tab
            switch tab {
            case .activity: selectedTab = .activity
            case .attention: selectedTab = .attention
            case .story, .memory: selectedTab = .overview
            case .capacity: selectedTab = .capacity
            case .live, .recipes, .usage, .settings: break
            }
        }
        NaradaSound.shared.play(.select)
        if tab == .settings || tab == .story {
            Task { await refreshGitStatus() }
        }
    }

    func refreshGlobalLogs() async {
        isLoadingLogs = true
        do {
            let loaded = try await client.storeEvents(project: nil, since: 0, limit: 250)
            globalEvents = loaded.sorted { $0.id > $1.id }
        } catch {
            // Leave existing cached events visible on transient bridge errors.
        }
        isLoadingLogs = false
    }

    func refreshGitStatus() async {
        guard let project = selectedProject else { gitStatus = nil; return }
        let meta = metaStore.load(project: project)
        let status = await GitRepoService.inspect(project: project, overridePath: meta.repoPath)
        guard selectedProject == project else { return }
        gitStatus = status
    }

    func syncGitNow() async {
        guard let path = gitStatus?.repoPath else { return }
        isSyncingGit = true
        let result = await GitRepoService.syncFetch(repoPath: path)
        await refreshGitStatus()
        isSyncingGit = false
        switch result {
        case .success:
            showToast("Synced with remote", tone: .success)
        case .failure(let err):
            showToast("Git fetch failed: \(err.localizedDescription)", tone: .danger)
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
            async let live = try? client.liveSessions(project: project)
            async let asg = try? client.assignments(project: project)
            let (loadedTasks, loadedIssues, loadedEvents, loadedApprovals, loadedAudit, loadedCfg, loadedLive, loadedAssignments) = try await (t, i, e, a, au, cfg, live, asg)
            try Task.checkCancellation()
            guard selectedProject == project else { return }
            tasks = loadedTasks
            issues = loadedIssues.sorted { $0.ts > $1.ts }
            events = loadedEvents.sorted { $0.id > $1.id } // newest first
            approvals = loadedApprovals ?? []
            auditEntries = loadedAudit ?? []
            liveSessions = loadedLive ?? []
            assignments = loadedAssignments ?? []
            if let sup = loadedCfg?.supervisor {
                if selectedTab != .system || supervisorConfig == sup {
                    supervisorConfig = sup
                }
            }
            isLoading = false
            lastError = nil
            lastErrorIsAuth = false
        } catch is CancellationError {
            return
        } catch BridgeError.http(401), BridgeError.noToken {
            guard !Task.isCancelled else { return }
            guard selectedProject == project else { return }
            isLoading = false
            lastError = "Authentication failed."
            lastErrorIsAuth = true
            errorRetry = .reloadToken
        } catch {
            guard !Task.isCancelled else { return }
            guard selectedProject == project else { return }
            isLoading = false
            lastError = "Could not reach the bridge."
            lastErrorIsAuth = false
            errorRetry = .startBridge
        }
    }

    func saveSupervisorConfig() async {
        guard let project = selectedProject else { return }
        do {
            try await client.updateSupervisorConfig(project: project, config: supervisorConfig)
            lastError = nil
            lastErrorIsAuth = false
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
            lastErrorIsAuth = false
            errorRetry = .saveSettings
        }
    }

    func resolveApproval(id: String, approve: Bool) {
        Task {
            do {
                try await client.resolveApproval(id: id, approve: approve)
                NaradaSound.shared.play(approve ? .approve : .deny)
                showToast(approve ? "Approval granted" : "Request denied", tone: approve ? .success : .neutral)
                await refreshAll()
            } catch {
                NaradaSound.shared.play(.error)
                lastError = "Failed to resolve approval."
                lastErrorIsAuth = false
                errorRetry = .resolveApproval(id: id, approve: approve)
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
                lastErrorIsAuth = false
                errorRetry = .startBridge
            }
        }
    }

    func completeTask(taskId: String) {
        guard let project = selectedProject else { return }
        Task {
            do {
                try await client.completeTask(project: project, taskId: taskId)
                NaradaSound.shared.play(.complete)
                showToast("Task marked done", tone: .success)
                await refreshAll()
            } catch {
                NaradaSound.shared.play(.error)
                lastError = "Failed to complete task: \(error.localizedDescription)"
                lastErrorIsAuth = false
                errorRetry = .startBridge
            }
        }
    }

    func unclaimTask(taskId: String, claimId: String? = nil) {
        guard let project = selectedProject else { return }
        Task {
            do {
                try await client.unclaimTask(project: project, taskId: taskId, claimId: claimId)
                NaradaSound.shared.play(.toggle)
                showToast("Task unlocked", tone: .success)
                await refreshAll()
            } catch {
                NaradaSound.shared.play(.error)
                showToast("Could not unlock task", tone: .danger)
            }
        }
    }

    func extendTaskClaim(taskId: String, claimId: String? = nil, ttlSeconds: Int = 900) {
        guard let project = selectedProject else { return }
        Task {
            do {
                _ = try await client.heartbeatTask(project: project, taskId: taskId, claimId: claimId, ttlSeconds: ttlSeconds)
                NaradaSound.shared.play(.select)
                showToast("Lease extended by \(ttlSeconds / 60)m", tone: .success)
                await refreshAll()
            } catch {
                NaradaSound.shared.play(.error)
                showToast("Could not extend lease", tone: .danger)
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
                lastErrorIsAuth = false
                errorRetry = .startBridge
            }
        }
    }

    /// The most recent goal_check event, if any.
    var lastGoalCheck: StoreEvent? {
        events.first { $0.type == "goal_check" }
    }

    var hasLiveClaim: Bool {
        tasks.contains { task in
            task.status == "claimed" && task.claimUntil.map { !LeaseFormatter.isExpired(claimUntil: $0, now: Date()) } ?? false
        }
    }

    func dispatch() {
        guard let project = selectedProject, !isDispatching else { return }
        withAnimation(Motion.animation(.state)) {
            isDispatching = true
            dispatchOutcome = nil
            dispatchStartTime = Date()
            dispatchCurrentActivity = "Initializing supervisor cycle…"
        }
        NaradaSound.shared.play(.dispatch)
        let executor = selectedExecutor.rawValue
        let binary = NaradaPaths.naradaCLIBinary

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
        NaradaSound.shared.play(.deny)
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

    nonisolated static func loadAgentStatuses(binary: String = NaradaPaths.naradaCLIBinary) -> [AgentStatusDTO] {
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

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                HubSidebar(projectStore: projectStore, hubStore: hubStore)
                    .frame(width: NaradaLayout.sidebarWidth)
                    .frame(maxHeight: .infinity)
                    .clipped()

                Rectangle()
                    .fill(NaradaTheme.adaptiveHairline)
                    .frame(width: 1)
                    .frame(maxHeight: .infinity)

                HubDetail(projectStore: projectStore, hubStore: hubStore, eventStream: eventStream)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }
            .ignoresSafeArea(.container, edges: .top)

            // Hidden keyboard trigger for ⌘K Command Palette
            Button("") {
                withAnimation(Motion.palette) {
                    hubStore.isCommandPaletteOpen.toggle()
                }
            }
            .keyboardShortcut("k", modifiers: .command)
            .opacity(0)
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            // Floating Liquid Glass toast
            if let toast = hubStore.activeToast {
                NaradaToastOverlay(toast: toast) {
                    hubStore.dismissToast()
                }
                .padding(.top, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .zIndex(50)
            }

            // Command Palette Overlay (⌘K)
            if hubStore.isCommandPaletteOpen {
                CommandPaletteOverlay(projectStore: projectStore, hubStore: hubStore)
                    .zIndex(100)
            }
        }
        .animation(Motion.palette, value: hubStore.isCommandPaletteOpen)
        .animation(Motion.toast, value: hubStore.activeToast)
        .frame(minWidth: NaradaLayout.hubMinWidth, minHeight: NaradaLayout.hubMinHeight)
        .frame(maxWidth: NaradaLayout.hubMaxWidth, maxHeight: NaradaLayout.hubMaxHeight)
        .background(NaradaTheme.canvas.ignoresSafeArea())
        .foregroundStyle(NaradaTheme.body)
        .tint(NaradaTheme.accent)
        .preferredColorScheme(projectStore.appearanceMode.colorScheme)
        .environment(\.naradaHubChrome, true)
        .sheet(item: $projectStore.activeSheet) { sheet in
            switch sheet {
            case .welcomeWizard:
                WelcomeWizardSheet(projectStore: projectStore, hubStore: hubStore)
                    .frame(width: NaradaLayout.welcomeCardWidth, height: 540)
                    .presentationBackground(NaradaTheme.canvasCard)
            case .newProject:
                NewProjectSheet(store: projectStore)
                    .frame(width: 440, height: 320)
                    .presentationBackground(NaradaTheme.canvasCard)
            case .settings:
                SettingsLayer(store: projectStore)
                    .frame(width: 580, height: 460)
                    .presentationBackground(NaradaTheme.canvasCard)
            case .archiveConfirm(let project):
                ArchiveConfirmLayer(project: project, store: projectStore)
                    .frame(width: 400, height: 260)
                    .presentationBackground(NaradaTheme.canvasCard)
            }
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
    var overrideStatus: HubConnectionStatus? = nil

    init(polling: Bool = true) {}

    func recordHeartbeat(_ date: Date) {
        lastHeartbeat = date
        isConnected = true
    }

    func status(at date: Date = Date()) -> HubConnectionStatus {
        if let overrideStatus {
            return overrideStatus
        }
        if !isConnected {
            return .reconnecting
        }
        guard let last = lastHeartbeat else {
            return .live(heartbeatAge: 0)
        }
        let age = max(0, Int(date.timeIntervalSince(last).rounded()))
        if age > 20 {
            return .down
        }
        return .live(heartbeatAge: age)
    }

    var status: HubConnectionStatus {
        status(at: Date())
    }
}


/// Transparent AppKit background view that enables native window dragging and
/// titlebar double-click action on empty header areas without blocking SwiftUI controls.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DraggableTitlebarNSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DraggableTitlebarNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
                if action == "Minimize" {
                    window.performMiniaturize(nil)
                } else if action != "None" {
                    window.performZoom(nil)
                }
            } else {
                window.performDrag(with: event)
            }
        }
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
            contentRect: NSRect(x: 0, y: 0, width: NaradaLayout.hubDefaultWidth, height: NaradaLayout.hubDefaultHeight),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Narada Hub"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        let toolbar = NSToolbar(identifier: "NaradaHubToolbar")
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unifiedCompact
        window.isMovableByWindowBackground = false
        window.minSize = NSSize(width: NaradaLayout.hubMinWidth, height: NaradaLayout.hubMinHeight)
        window.maxSize = NSSize(width: NaradaLayout.hubMaxWidth, height: NaradaLayout.hubMaxHeight)
        window.backgroundColor = NaradaTheme.nsCanvas
        window.setFrameAutosaveName("NaradaHubWindow")
        window.isReleasedWhenClosed = false
        window.center()
        window.appearance = projectStore.appearanceMode.nsAppearance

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

    func showSettings(tab: AppSettingsTab? = nil) {
        hubStore.showSettings(tab: tab)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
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
