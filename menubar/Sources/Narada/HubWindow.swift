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
    case goal = "Goal"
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
    @Published var isDispatching = false
    @Published var dispatchOutput: String?
    @Published var selectedExecutor: DispatchExecutor = .claude
    @Published var lastError: String?
    @Published var tick = Date() // drives the lease countdown

    let client: BridgeClient
    private var refreshTimer: Timer?
    private var tickTimer: Timer?

    init(client: BridgeClient) {
        self.client = client
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick = Date() }
        }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { await self?.refreshAll() }
        }
    }

    deinit {
        refreshTimer?.invalidate()
        tickTimer?.invalidate()
    }

    func select(project: String) {
        guard selectedProject != project else { return }
        selectedProject = project
        tasks = []
        issues = []
        events = []
        Task { await refreshAll() }
    }

    func refreshAll() async {
        guard let project = selectedProject else { return }
        do {
            async let t = client.tasks(project: project)
            async let i = client.issues(project: project, status: nil)
            async let e = client.storeEvents(project: project, since: 0, limit: 500)
            let (loadedTasks, loadedIssues, loadedEvents) = try await (t, i, e)
            guard selectedProject == project else { return }
            tasks = loadedTasks
            issues = loadedIssues.sorted { $0.ts > $1.ts }
            events = loadedEvents.sorted { $0.id > $1.id } // newest first
            lastError = nil
        } catch {
            lastError = "Could not reach the bridge."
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
        isDispatching = true
        dispatchOutput = nil
        let executor = selectedExecutor.rawValue
        let binary = NaradaPaths.naradaCLIBinary
        Task.detached { [weak self] in
            let output = Self.runDispatch(binary: binary, project: project, executor: executor)
            guard let self else { return }
            await MainActor.run {
                self.dispatchOutput = output
                self.isDispatching = false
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
}

struct HubRootView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @ObservedObject var eventStream: HubStreamBridge

    var body: some View {
        HStack(spacing: 0) {
            HubProjectList(projectStore: projectStore, hubStore: hubStore)
                .frame(width: 220)
            Rectangle().fill(Color.primary.opacity(0.10)).frame(width: 1)
            HubDetail(hubStore: hubStore, streamConnected: eventStream.isConnected)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 720, minHeight: 440)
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

struct HubProjectList: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Projects")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(projectStore.projects) { project in
                        Button {
                            hubStore.select(project: project.name)
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(projectStore.needsAttentionEffective(project) ? project.railColor : Color.clear)
                                    .frame(width: 6, height: 6)
                                Text(project.name)
                                    .font(.system(size: 12, weight: hubStore.selectedProject == project.name ? .semibold : .regular))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                    .fill(hubStore.selectedProject == project.name ? NaradaTheme.accent.opacity(0.12) : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 6)
            }
        }
        .onAppear {
            if hubStore.selectedProject == nil, let first = projectStore.projects.first {
                hubStore.select(project: first.name)
            }
        }
    }
}

struct HubDetail: View {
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
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 6)

            Picker("", selection: $hubStore.selectedTab) {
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
                switch hubStore.selectedTab {
                case .timeline: TimelineTab(events: hubStore.events)
                case .claims: ClaimsTab(hubStore: hubStore)
                case .issues: IssuesTab(issues: hubStore.issues)
                case .goal: GoalTab(event: hubStore.lastGoalCheck, now: hubStore.tick)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()
            DispatchBar(hubStore: hubStore)
        }
    }
}

struct TimelineTab: View {
    let events: [StoreEvent]
    private let cap = 1000

    var body: some View {
        if events.isEmpty {
            Text("No events yet for this project.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(16)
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
            Text("No tasks yet for this project.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(16)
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
                                        Text("· \(LeaseFormatter.countdown(claimUntil: until, now: hubStore.tick))")
                                            .font(.system(size: 10))
                                            .monospacedDigit()
                                            .foregroundStyle(LeaseFormatter.isExpired(claimUntil: until, now: hubStore.tick) ? NaradaTheme.blocked : .secondary)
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

struct IssuesTab: View {
    let issues: [IssueDTO]

    var body: some View {
        if issues.isEmpty {
            Text("No issues for this project.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(16)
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
                Text("No goal check has run yet for this project.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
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
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 500),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Narada Hub"
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        window.delegate = self
        window.contentViewController = NSHostingController(
            rootView: HubRootView(projectStore: projectStore, hubStore: store, eventStream: streamBridge)
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("unavailable") }

    func focus(project: String) {
        hubStore.select(project: project)
    }

    func setStreamConnected(_ connected: Bool) {
        streamBridge.isConnected = connected
    }

    func ingest(storeEvent: StoreEvent) {
        guard hubStore.selectedProject == storeEvent.project else { return }
        hubStore.events.insert(storeEvent, at: 0)
        if hubStore.events.count > 1000 {
            hubStore.events.removeLast(hubStore.events.count - 1000)
        }
    }
}
