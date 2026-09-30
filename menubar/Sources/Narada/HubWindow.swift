import AppKit
import SwiftUI

/// Fixed dispatch executor choices (see brief — no free-form executor input).
enum DispatchExecutor: String, CaseIterable, Identifiable {
    case grok, claude, agy
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum HubTab: String, CaseIterable, Identifiable {
    case timeline = "Timeline"
    case claims = "Claims"
    case issues = "Issues"
    case approvals = "Approvals"
    case goal = "Goal"
    case agents = "Agents"
    var id: String { rawValue }
}

/// Per-project data + actions for the Hub window. Owns its own polling so the
/// detached window stays live even while the popover is closed.
@MainActor
final class HubStore: ObservableObject {
    @Published var selectedProject: String?
    @Published var selectedTab: HubTab = .timeline
    @Published var tasks: [TaskDTO] = []
    @Published var issues: [IssueDTO] = []
    @Published var events: [StoreEvent] = []
    @Published var approvals: [ApprovalDTO] = []
    @Published var agents: [AgentStatusDTO] = []
    @Published var highlightedEventId: Int?
    @Published var isLoading = false
    @Published var isDispatching = false
    @Published var dispatchOutput: String?
    @Published var selectedExecutor: DispatchExecutor = .claude
    @Published var lastError: String?
    @Published var lastErrorIsAuth = false
    @Published var tick = Date() // drives the lease countdown

    let client: BridgeClient
    private var refreshTimer: Timer?
    private var tickTimer: Timer?
    var eventBatcher = EventAnimationBatcher(windowSeconds: 0.25)

    init(client: BridgeClient) {
        self.client = client
        if let savedProject = UserDefaults.standard.string(forKey: "narada.hubSelectedProject") {
            self.selectedProject = savedProject
        }
        if let savedTabStr = UserDefaults.standard.string(forKey: "narada.hubSelectedTab"), let tab = HubTab(rawValue: savedTabStr) {
            self.selectedTab = tab
        }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick = Date() }
        }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { await self?.refreshAll() }
        }
        Task { await refreshAgents() }
    }

    deinit {
        refreshTimer?.invalidate()
        tickTimer?.invalidate()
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
            let (loadedTasks, loadedIssues, loadedEvents, loadedApprovals) = try await (t, i, e, a)
            guard selectedProject == project else { return }
            withAnimation(Motion.animation(.state)) {
                tasks = loadedTasks
                issues = loadedIssues.sorted { $0.ts > $1.ts }
                events = loadedEvents.sorted { $0.id > $1.id } // newest first
                approvals = loadedApprovals ?? []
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
            dispatchOutput = nil
        }
        let executor = selectedExecutor.rawValue
        let binary = NaradaPaths.naradaCLIBinary
        Task.detached { [weak self] in
            let output = Self.runDispatch(binary: binary, project: project, executor: executor)
            guard let self else { return }
            await MainActor.run {
                withAnimation(Motion.animation(.state)) {
                    self.dispatchOutput = output
                    self.isDispatching = false
                }
            }
            await self.refreshAll()
        }
    }

    private nonisolated static func runDispatch(binary: String, project: String, executor: String) -> String {
        guard FileManager.default.isExecutableFile(atPath: binary) else {
            return "narada CLI not found at \(binary)"
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binary)
        proc.arguments = ["supervise", project, "--once", "--executor", executor]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        proc.standardInput = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8) ?? ""
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let lastLine = trimmed.split(separator: "\n").last.map(String.init) ?? trimmed
            return lastLine.isEmpty ? "(no output, exit \(proc.terminationStatus))" : lastLine
        } catch {
            return "Failed to launch narada: \(error.localizedDescription)"
        }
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
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let searchDirs = NaradaPaths.defaultSearchDirs
        let claudeConfig = (try? String(contentsOfFile: "\(home)/.claude.json", encoding: .utf8)) ?? ""
        let grokConfig = (try? String(contentsOfFile: "\(home)/.grok/config.toml", encoding: .utf8)) ?? ""
        let codexConfig = (try? String(contentsOfFile: "\(home)/.codex/config.toml", encoding: .utf8)) ?? ""

        func hasBinary(_ name: String) -> Bool {
            searchDirs.contains { FileManager.default.isExecutableFile(atPath: "\($0)/\(name)") }
        }

        return [
            AgentStatusDTO(
                id: "claude",
                name: "Claude Code",
                installed: hasBinary("claude"),
                authenticated: FileManager.default.fileExists(atPath: "\(home)/.claude"),
                registered: claudeConfig.contains("narada"),
                lastSeen: nil
            ),
            AgentStatusDTO(
                id: "codex",
                name: "Codex",
                installed: hasBinary("codex"),
                authenticated: FileManager.default.fileExists(atPath: "\(home)/.codex"),
                registered: codexConfig.contains("narada"),
                lastSeen: nil
            ),
            AgentStatusDTO(
                id: "grok",
                name: "Grok",
                installed: hasBinary("grok"),
                authenticated: !grokConfig.isEmpty,
                registered: grokConfig.contains("narada"),
                lastSeen: nil
            ),
            AgentStatusDTO(
                id: "agy",
                name: "Antigravity (agy)",
                installed: hasBinary("agy"),
                authenticated: hasBinary("agy"),
                registered: false,
                lastSeen: nil
            ),
        ]
    }
}

struct HubRootView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @ObservedObject var eventStream: HubStreamBridge
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            HubSidebar(projectStore: projectStore, hubStore: hubStore)
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        } detail: {
            HubDetail(projectStore: projectStore, hubStore: hubStore, streamConnected: eventStream.isConnected)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 840, minHeight: 540)
        .background(VisualEffect())
    }
}

/// Bridges the shared BridgeEventStream's live store_event feed into whatever
/// project the Hub window currently has selected, so Timeline updates without
/// a full poll.
@MainActor
final class HubStreamBridge: ObservableObject {
    @Published var isConnected = false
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
                            let isSelected = hubStore.selectedProject == project.name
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
                                        .fill(isSelected ? NaradaTheme.accent.opacity(0.12) : Color.clear)
                                )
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
            if hubStore.selectedProject == nil, let first = filteredProjects.first {
                hubStore.select(project: first.name)
            }
        }
    }
}


struct HubDetail: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    let streamConnected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(hubStore.selectedProject ?? "No project selected")
                    .font(.system(size: 15, weight: .semibold))
                    .tracking(-0.2)
                Spacer()
                Circle()
                    .fill(streamConnected ? NaradaTheme.success : NaradaTheme.planning)
                    .frame(width: 6, height: 6)
                Text(streamConnected ? "Live" : "Reconnecting")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .animation(Motion.animation(.state), value: streamConnected)

            Picker("", selection: $hubStore.selectedTab.animation(Motion.animation(.state))) {
                ForEach(HubTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            Divider()

            Group {
                if hubStore.isLoading {
                    StateView(state: .loadingSkeleton)
                } else if hubStore.lastError != nil, hubStore.selectedTab != .agents {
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
                    case .timeline:
                        TimelineTab(
                            events: hubStore.events,
                            highlightedEventId: hubStore.highlightedEventId,
                            onLogTestEvent: { hubStore.logTestEvent() }
                        )
                    case .claims:
                        ClaimsTab(hubStore: hubStore)
                    case .issues:
                        IssuesTab(issues: hubStore.issues)
                    case .approvals:
                        ApprovalsTab(hubStore: hubStore)
                    case .goal:
                        GoalTab(event: hubStore.lastGoalCheck, now: hubStore.tick)
                    case .agents:
                        AgentsTab(hubStore: hubStore, projectStore: projectStore)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(Motion.animation(.state), value: hubStore.selectedTab)

            Divider()
            DispatchBar(hubStore: hubStore)
        }
    }
}

struct TimelineTab: View {
    let events: [StoreEvent]
    var highlightedEventId: Int? = nil
    var onLogTestEvent: (() -> Void)? = nil
    private let cap = 1000

    var body: some View {
        if events.isEmpty {
            StateView(state: .projectNoEvents, onPrimaryAction: onLogTestEvent)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(events.prefix(cap)) { event in
                        HStack(alignment: .top, spacing: 10) {
                            Circle()
                                .fill(colorFor(type: event.type))
                                .frame(width: 6, height: 6)
                                .padding(.top, 5)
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

    var body: some View {
        if hubStore.tasks.isEmpty {
            StateView(state: .noTasks(hasGoal: hubStore.lastGoalCheck != nil))
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(hubStore.tasks) { task in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(task.title)
                                    .font(.system(size: 12, weight: .medium))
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

struct ApprovalsTab: View {
    @ObservedObject var hubStore: HubStore

    var body: some View {
        if hubStore.approvals.isEmpty {
            StateView(state: .allClear(lastActivity: nil))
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
                            MetricChip(label: "CLI", value: agent.installed ? "Installed" : "Missing")
                            MetricChip(label: "Auth", value: agent.authenticated ? "Ready" : "Login needed")
                            MetricChip(label: "MCP", value: agent.registered ? "Connected" : "Unregistered")
                            if let lastSeen = agent.lastSeen, !lastSeen.isEmpty {
                                Text("Last seen \(relativeStamp(lastSeen))")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 4)

                        if agent.installed && !agent.authenticated {
                            StateView(state: .executorNotReady(commandHint: "\(agent.id) /login")) {
                                NSPasteboard.copyText("\(agent.id) /login")
                            }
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
    let event: StoreEvent?
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let event {
                let passed = event.payload?["passed"]?.boolValue ?? (event.type == "goal_check" && !event.summary.lowercased().contains("fail"))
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
            } else {
                StateView(state: .noGoalCheckSet) {
                    NSPasteboard.copyText(NaradaEmptyState.goalConfigSnippet)
                }
            }
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct DispatchBar: View {
    @ObservedObject var hubStore: HubStore

    var body: some View {
        HStack(spacing: 10) {
            Picker("", selection: $hubStore.selectedExecutor) {
                ForEach(DispatchExecutor.allCases) { executor in
                    Text(executor.label).tag(executor)
                }
            }
            .labelsHidden()
            .frame(width: 120)

            Button {
                hubStore.dispatch()
            } label: {
                Text(hubStore.isDispatching ? "Dispatching…" : "Dispatch")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12)
                    .frame(height: NaradaTheme.buttonHeight)
            }
            .buttonStyle(NaradaActionStyle(kind: .primary))
            .disabled(hubStore.isDispatching || hubStore.hasLiveClaim || hubStore.selectedProject == nil)
            .help(hubStore.hasLiveClaim ? "A claim is already live for this project" : "Run narada supervise --once")

            if let output = hubStore.dispatchOutput {
                Text(output)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .transition(Motion.transition(.state))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

/// Hosts HubRootView in its own NSWindow so it can be detached from the
/// popover; owns one HubStore (and the SSE bridge) per app run.
@MainActor
final class HubWindowController: NSWindowController, NSWindowDelegate {
    private let hubStore: HubStore
    private let streamBridge = HubStreamBridge()

    init(projectStore: ProjectStore, client: BridgeClient) {
        let store = HubStore(client: client)
        self.hubStore = store

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Narada Hub"
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unifiedCompact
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

    func setStreamConnected(_ connected: Bool) {
        streamBridge.isConnected = connected
    }

    func ingest(storeEvent: StoreEvent) {
        guard hubStore.selectedProject == storeEvent.project else { return }
        let animate = hubStore.eventBatcher.shouldAnimate(at: Date())
        let insertBlock = {
            self.hubStore.events.insert(storeEvent, at: 0)
            if self.hubStore.events.count > 1000 {
                self.hubStore.events.removeLast(self.hubStore.events.count - 1000)
            }
            self.hubStore.highlightedEventId = storeEvent.id
        }
        if animate {
            withAnimation(Motion.animation(.panel), insertBlock)
        } else {
            insertBlock()
        }
    }
}
