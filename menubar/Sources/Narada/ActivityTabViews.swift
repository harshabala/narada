import AppKit
import SwiftUI

struct LeaseCountdownText: View {
    let claimUntil: String
    var prefix: String = ""

    private func urgencyColor(_ tier: LeaseCountdownFormatter.UrgencyTier) -> Color {
        switch tier {
        case .normal: return .secondary
        case .warning: return NaradaTheme.planning
        case .expired: return NaradaTheme.blocked
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
            let formatted = LeaseCountdownFormatter.format(claimUntil: claimUntil, now: timeline.date)
            Text("\(prefix)\(formatted.text)")
                .font(.system(size: 10))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(urgencyColor(formatted.urgency))
        }
    }
}

struct DispatchElapsedText: View {
    let startTime: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
            let elapsed: Double = startTime.map { timeline.date.timeIntervalSince($0) } ?? 0.0
            Text(String(format: "%.1fs", max(0.0, elapsed)))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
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
                                    TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                                        Text("· \(Int(timeline.date.timeIntervalSince(stamp).rounded()))s ago")
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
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
                                .monospacedDigit()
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
                                                    LeaseCountdownText(claimUntil: until, prefix: "· Lease: ")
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
                                .monospacedDigit()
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

struct GoalTab: View {
    @ObservedObject var hubStore: HubStore
    let event: StoreEvent?
    var now: Date = Date()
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
                        TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                            Text("\(Int(timeline.date.timeIntervalSince(until).rounded()))s ago")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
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

struct ClaimsTab: View {
    @ObservedObject var hubStore: HubStore
    @State private var isAddingTask = false
    @State private var newTaskTitle = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tasks (\(hubStore.tasks.count))")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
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
                                            LeaseCountdownText(claimUntil: until, prefix: "· ")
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

struct DispatchHistorySection: View {
    @ObservedObject var hubStore: HubStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("RECENT DISPATCHES (LAST \(hubStore.dispatchHistory.count))")
                    .font(.system(size: 9, weight: .bold))
                    .monospacedDigit()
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
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Text(item.summary)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                    Text(relativeStamp(item.startedAt))
                        .font(.system(size: 9))
                        .monospacedDigit()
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
                        DispatchElapsedText(startTime: hubStore.dispatchStartTime)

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
                DispatchHistorySection(hubStore: hubStore)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}
