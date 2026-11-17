import AppKit
import SwiftUI

struct LeaseCountdownText: View {
    let claimUntil: String
    var prefix: String = ""

    private func urgencyColor(_ tier: LeaseCountdownFormatter.UrgencyTier) -> Color {
        switch tier {
        case .normal: return NaradaTheme.muted
        case .warning: return NaradaTheme.accentSunset
        case .expired: return NaradaTheme.danger
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
            let formatted = LeaseCountdownFormatter.format(claimUntil: claimUntil, now: timeline.date)
            Text("\(prefix)\(formatted.text)")
                .font(NaradaType.monoSmall)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(urgencyColor(formatted.urgency))
        }
    }
}

struct DispatchElapsedText: View {
    let startTime: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
            let elapsed: Double = startTime.map { timeline.date.timeIntervalSince($0) } ?? 0.0
            Text(String(format: "%.0fs", max(0.0, elapsed)))
                .font(NaradaType.mono)
                .foregroundStyle(NaradaTheme.muted)
        }
    }
}

struct ActivityTab: View {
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
                LazyVStack(alignment: .leading, spacing: 14) {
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
                                    .font(NaradaType.iconChrome)
                                    .foregroundStyle(lastGoal == nil ? NaradaTheme.muted : (passed ? NaradaTheme.success : NaradaTheme.danger))

                                Text(lastGoal == nil ? "Goal Check: Not configured" : (passed ? "Goal Check: Passing" : "Goal Check: Failing"))
                                    .font(NaradaType.section)
                                    .foregroundStyle(NaradaTheme.ink)

                                if let exitCode = lastGoal?.payload?["exitCode"]?.intValue ?? lastGoal?.payload?["exit_code"]?.intValue {
                                    Text("(exit \(exitCode))")
                                        .font(NaradaType.monoSmall)
                                        .foregroundStyle(NaradaTheme.muted)
                                }

                                if let ts = lastGoal?.ts, let stamp = LeaseFormatter.parse(ts) {
                                    TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                                        Text("· \(Int(timeline.date.timeIntervalSince(stamp).rounded()))s ago")
                                            .font(NaradaType.meta)
                                            .foregroundStyle(NaradaTheme.muted)
                                            .monospacedDigit()
                                    }
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                    .fill(lastGoal == nil ? Color.white.opacity(0.04) : (passed ? NaradaTheme.success.opacity(0.12) : NaradaTheme.danger.opacity(0.12)))
                            )

                            Spacer()

                            Button {
                                withAnimation(Motion.animation(.state)) {
                                    isEditingGoal.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "pencil")
                                        .font(NaradaType.iconChrome)
                                    Text(isEditingGoal ? "Close" : "Edit Goal Check")
                                        .font(NaradaType.meta)
                                }
                            }
                            .buttonStyle(NaradaActionStyle(kind: .secondary))
                        }

                        if isEditingGoal {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Goal verification command (run by supervisor to verify project completeness):")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)

                                HStack(spacing: 8) {
                                    TextField("Command e.g. bun test or ./scripts/check.sh", text: $goalCommand)
                                        .textFieldStyle(.plain)
                                        .font(NaradaType.mono)
                                        .padding(.horizontal, 8)
                                        .frame(height: 28)
                                        .background(
                                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                                .fill(NaradaTheme.canvasSoft)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                                .stroke(NaradaTheme.hairline, lineWidth: 1)
                                        )
                                        .accessibilityLabel("Goal verification command")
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
                                            .font(NaradaType.mono)
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .frame(maxHeight: 120)
                                    .padding(8)
                                    .background(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                            .fill(Color.white.opacity(0.04))
                                    )
                                }
                            }
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                                    .fill(NaradaTheme.canvasCard)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                                    .stroke(NaradaTheme.hairline, lineWidth: 1)
                            )
                            .transition(Motion.transition(.state))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, hasActiveExecutor ? 0 : 10)

                    // 3. Active Claims Section with Lease Countdown Timer
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Active Claims (\(activeClaims.count))")
                                .font(NaradaType.section)
                                .monospacedDigit()
                                .foregroundStyle(activeClaims.isEmpty ? NaradaTheme.muted : NaradaTheme.ink)
                                .accessibilityAddTraits(.isHeader)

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
                                .font(NaradaType.meta)
                            }
                            .buttonStyle(NaradaActionStyle(kind: .secondary))
                        }

                        if isAddingTask {
                            HStack(spacing: 8) {
                                TextField("New task title…", text: $newTaskTitle)
                                    .textFieldStyle(.plain)
                                    .font(NaradaType.chrome)
                                    .padding(.horizontal, 8)
                                    .frame(height: 28)
                                    .background(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                            .fill(NaradaTheme.canvasSoft)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                            .stroke(NaradaTheme.hairline, lineWidth: 1)
                                    )
                                    .accessibilityLabel("New task title")
                                    .onSubmit { submitNewTask() }

                                Button("Add") { submitNewTask() }
                                    .buttonStyle(NaradaActionStyle(kind: .primary))
                                    .disabled(newTaskTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                            .transition(Motion.transition(.state))
                        }

                        if activeClaims.isEmpty {
                            // Tasteful empty state for Active Claims
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle")
                                    .font(NaradaType.iconChrome)
                                    .foregroundStyle(NaradaTheme.muted)
                                Text("No active claims. Agents will acquire leases on the next dispatch cycle.")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                                    .fill(NaradaTheme.canvasCard)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                                    .stroke(NaradaTheme.hairline, lineWidth: 1)
                            )
                        } else {
                            VStack(spacing: 6) {
                                ForEach(activeClaims) { task in
                                    HStack(alignment: .center, spacing: 10) {
                                        Button {
                                            hubStore.completeTask(taskId: task.id)
                                        } label: {
                                            Image(systemName: task.status == "done" ? "checkmark.circle.fill" : "circle")
                                                .font(NaradaType.iconChrome)
                                                .foregroundStyle(task.status == "done" ? NaradaTheme.success : NaradaTheme.muted)
                                                .frame(width: 28, height: 28)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .help(task.status == "done" ? "Task complete" : "Mark task complete")
                                        .accessibilityLabel(task.status == "done" ? "Task complete" : "Mark task complete")

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(task.title)
                                                .font(NaradaType.chrome)
                                                .foregroundStyle(NaradaTheme.ink)
                                                .lineLimit(1)

                                            HStack(spacing: 6) {
                                                if let owner = task.claimOwner {
                                                    Text(owner)
                                                        .font(NaradaType.monoSmall)
                                                        .foregroundStyle(NaradaTheme.body)
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1)
                                                        .background(
                                                            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                                                .fill(Color.white.opacity(0.06))
                                                        )
                                                }
                                                if let until = task.claimUntil {
                                                    LeaseCountdownText(claimUntil: until, prefix: "· Lease: ")
                                                }
                                            }
                                        }

                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                                            .fill(NaradaTheme.canvasCard)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                                            .stroke(NaradaTheme.hairline, lineWidth: 1)
                                    )
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)

                    Divider()
                        .padding(.horizontal, 16)

                    // 4. Chronological Event Timeline Stream with timeline connectors
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Event Stream")
                                .font(NaradaType.section)
                                .foregroundStyle(NaradaTheme.ink)
                                .accessibilityAddTraits(.isHeader)
                            Spacer()
                            Text("\(hubStore.events.count) events")
                                .font(NaradaType.meta)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.muted)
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

            // 5. Fixed Bottom Dispatch Dock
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
                    .font(NaradaType.section)
                    .foregroundStyle(NaradaTheme.ink)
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
                    .font(NaradaType.meta)
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if isEditingGoal {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Goal verification command (run by supervisor to verify project completeness):")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                    HStack(spacing: 8) {
                        TextField("Command e.g. bun test or ./scripts/check.sh", text: $goalCommand)
                            .textFieldStyle(.plain)
                            .font(NaradaType.mono)
                            .padding(.horizontal, 8)
                            .frame(height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(NaradaTheme.canvasSoft)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .stroke(NaradaTheme.hairline, lineWidth: 1)
                            )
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
                            .foregroundStyle(passed ? NaradaTheme.success : NaradaTheme.danger)
                        Text(passed ? "Passed" : "Failed")
                            .font(NaradaType.body)
                            .foregroundStyle(NaradaTheme.ink)
                    }
                    if let exitCode = event.payload?["exitCode"]?.intValue ?? event.payload?["exit_code"]?.intValue {
                        Text("Exit code \(exitCode)")
                            .font(NaradaType.chrome)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    if let until = LeaseFormatter.parse(event.ts) {
                        TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                            Text("\(Int(timeline.date.timeIntervalSince(until).rounded()))s ago")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                                .monospacedDigit()
                        }
                    }
                    if let tail = event.payload?["tail"]?.stringValue {
                        ScrollView {
                            Text(tail)
                                .font(NaradaType.mono)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 200)
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                                .fill(Color.white.opacity(0.04))
                        )
                    } else {
                        Text(event.summary)
                            .font(NaradaType.chrome)
                            .foregroundStyle(NaradaTheme.body)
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
                    .font(NaradaType.section)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.ink)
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
                    .font(NaradaType.meta)
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if isAddingTask {
                HStack(spacing: 8) {
                    TextField("New task title…", text: $newTaskTitle)
                        .textFieldStyle(.plain)
                        .font(NaradaType.chrome)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .stroke(NaradaTheme.hairline, lineWidth: 1)
                        )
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
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(hubStore.tasks) { task in
                            HStack(alignment: .center, spacing: 10) {
                                Button {
                                    if task.status != "done" {
                                        hubStore.completeTask(taskId: task.id)
                                    }
                                } label: {
                                    Image(systemName: task.status == "done" ? "checkmark.circle.fill" : "circle")
                                        .font(NaradaType.iconChrome)
                                        .foregroundStyle(task.status == "done" ? NaradaTheme.success : NaradaTheme.muted)
                                }
                                .buttonStyle(.plain)
                                .help(task.status == "done" ? "Task completed" : "Click to mark done")

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(task.title)
                                        .font(NaradaType.chrome)
                                        .strikethrough(task.status == "done", color: NaradaTheme.muted)
                                        .foregroundStyle(task.status == "done" ? NaradaTheme.muted : NaradaTheme.ink)
                                        .lineLimit(2)
                                    HStack(spacing: 6) {
                                        Text(task.status.capitalized)
                                            .font(NaradaType.meta)
                                            .foregroundStyle(NaradaTheme.muted)
                                        if let owner = task.claimOwner {
                                            Text("· \(owner)")
                                                .font(NaradaType.meta)
                                                .foregroundStyle(NaradaTheme.muted)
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
}

struct TimelineTab: View {
    let events: [StoreEvent]
    var highlightedEventId: Int? = nil
    var onLogTestEvent: (() -> Void)? = nil
    var scrollable: Bool = false
    private let cap = 1000

    private func cleanActor(_ actor: String) -> String {
        actor.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "_", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func displaySummary(for event: StoreEvent) -> String {
        let trimmed = event.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        switch event.type {
        case "progress": return "Progress update"
        case "artifact": return "Artifact created"
        case "handoff": return "Handoff recorded"
        case "claim", "claimed": return "Task claimed"
        case "goal_check": return "Goal check evaluated"
        case "issue_opened": return "Issue opened"
        case "issue_closed": return "Issue closed"
        default: return event.type.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    @ViewBuilder
    private var eventList: some View {
        let displayed = Array(events.prefix(cap))
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(displayed.enumerated()), id: \.element.id) { index, event in
                let isLast = index == displayed.count - 1
                HStack(alignment: .top, spacing: 12) {
                    // Timeline connector
                    ZStack(alignment: .top) {
                        if !isLast {
                            Rectangle()
                                .fill(NaradaTheme.hairline)
                                .frame(width: 1)
                                .padding(.top, 10)
                        }

                        Circle()
                            .fill(colorFor(type: event.type))
                            .frame(width: 7, height: 7)
                            .padding(.top, 4)
                            .background(
                                Circle()
                                    .stroke(NaradaTheme.canvas, lineWidth: 2)
                                    .padding(.top, 4)
                            )
                            .accessibilityHidden(true)
                    }
                    .frame(width: 10)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(displaySummary(for: event))
                            .font(NaradaType.chrome)
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(3)

                        HStack(spacing: 6) {
                            Text(cleanActor(event.actor))
                                .font(NaradaType.monoSmall)
                                .foregroundStyle(NaradaTheme.body)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                        .fill(Color.white.opacity(0.06))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                        .stroke(NaradaTheme.hairline, lineWidth: 0.5)
                                )

                            Text("·")
                                .foregroundStyle(NaradaTheme.muted)

                            Text(relativeStamp(event.ts))
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                                .monospacedDigit()
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(
                    highlightedEventId == event.id
                        ? NaradaTheme.accentSunset.opacity(0.10)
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
        case "issue_opened": return NaradaTheme.danger
        case "issue_closed": return NaradaTheme.success
        case "claim", "claimed": return NaradaTheme.accentSunset
        case "goal_check": return NaradaTheme.accentDusk
        default: return NaradaTheme.muted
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
    @State private var isConfirmingClear = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("RECENT DISPATCHES (LAST \(hubStore.dispatchHistory.count))")
                    .font(NaradaType.monoSmall)
                    .monospacedDigit()
                    .tracking(0.5)
                    .foregroundStyle(NaradaTheme.muted)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if isConfirmingClear {
                    HStack(spacing: 6) {
                        Button("Confirm Clear") {
                            withAnimation(Motion.animation(.state)) {
                                hubStore.clearHistory()
                                isConfirmingClear = false
                            }
                        }
                        .font(NaradaType.meta)
                        .buttonStyle(.plain)
                        .foregroundStyle(NaradaTheme.danger)

                        Button("Cancel") {
                            withAnimation(Motion.animation(.state)) {
                                isConfirmingClear = false
                            }
                        }
                        .font(NaradaType.meta)
                        .buttonStyle(.plain)
                        .foregroundStyle(NaradaTheme.muted)
                    }
                } else {
                    Button("Clear") {
                        withAnimation(Motion.animation(.state)) {
                            isConfirmingClear = true
                        }
                    }
                    .font(NaradaType.meta)
                    .buttonStyle(.plain)
                    .foregroundStyle(NaradaTheme.muted)
                    .help("Clear recent dispatch history")
                }
            }

            ForEach(hubStore.dispatchHistory) { item in
                HStack(spacing: 8) {
                    if item.status == "passed" {
                        Image(systemName: "checkmark.circle.fill")
                            .font(NaradaType.iconChrome)
                            .foregroundStyle(NaradaTheme.success)
                            .accessibilityLabel("Status: Passed")
                    } else if item.status == "stopped" {
                        Image(systemName: "minus.circle.fill")
                            .font(NaradaType.iconChrome)
                            .foregroundStyle(NaradaTheme.muted)
                            .accessibilityLabel("Status: Stopped")
                    } else {
                        Image(systemName: "xmark.circle.fill")
                            .font(NaradaType.iconChrome)
                            .foregroundStyle(NaradaTheme.danger)
                            .accessibilityLabel("Status: Failed")
                    }
                    Text(item.executor)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.body)
                    Text(String(format: "%.1fs", item.durationSeconds))
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                    Text(item.summary)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                    Text(relativeStamp(item.startedAt))
                        .font(NaradaType.meta)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                }
                .padding(.vertical, 1)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                .fill(Color.white.opacity(0.03))
        )
        .transition(Motion.transition(.panel))
    }
}

struct DispatchSection: View {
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
        return "No open task"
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

    private struct AgentStatusBadge {
        let label: String
        let tint: Color

        var background: Color {
            tint == NaradaTheme.muted ? Color.white.opacity(0.04) : tint.opacity(0.12)
        }

        var border: Color {
            tint == NaradaTheme.muted ? NaradaTheme.hairline : tint.opacity(0.25)
        }

        var textColor: Color {
            tint == NaradaTheme.success ? NaradaTheme.body : tint
        }
    }

    private var agentStatusBadge: AgentStatusBadge {
        guard let status = executorStatus else {
            return AgentStatusBadge(label: "Checking…", tint: NaradaTheme.muted)
        }
        if !status.installed || status.authStatus == .no {
            return AgentStatusBadge(label: "Not logged in", tint: NaradaTheme.danger)
        }
        if status.authStatus == .unknown {
            return AgentStatusBadge(label: "Auth Unknown", tint: NaradaTheme.accentSunset)
        }
        return AgentStatusBadge(label: "Ready", tint: NaradaTheme.success)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Main Dispatch Bar (fits on one line with fixed minimum width for task titles)
            HStack(spacing: 8) {
                Picker("", selection: $hubStore.selectedExecutor) {
                    ForEach(DispatchExecutor.allCases) { executor in
                        Text(executor.label).tag(executor)
                    }
                }
                .labelsHidden()
                .frame(width: 120)

                // Canonical Agent Status Pill
                if !hubStore.isDispatching {
                    let badge = agentStatusBadge
                    HStack(spacing: 5) {
                        Circle()
                            .fill(badge.tint)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                        Text(badge.label)
                            .font(NaradaType.meta)
                            .foregroundStyle(badge.textColor)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(badge.background)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .stroke(badge.border, lineWidth: 0.5)
                    )

                    if case .notReady(_, let fixCmd) = readiness, let cmd = fixCmd {
                        Button {
                            NSPasteboard.copyText(cmd)
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "doc.on.doc")
                                    .font(NaradaType.iconChrome)
                                Text(cmd)
                                    .font(NaradaType.monoSmall)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .font(NaradaType.meta)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Click to copy: \(cmd)")
                    }
                }

                // Flexible width for task titles so they never push dispatch off screen
                Text(nextTaskTitle)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(minWidth: 60, maxWidth: .infinity, alignment: .leading)

                if hubStore.isDispatching {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        DispatchElapsedText(startTime: hubStore.dispatchStartTime)

                        Button("Stop") {
                            hubStore.stopDispatch()
                        }
                        .buttonStyle(NaradaActionStyle(kind: .destructive))
                        .help("Stop the running agent")
                    }
                } else {
                    Button {
                        hubStore.dispatch()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "play.fill")
                                .font(NaradaType.iconChrome)
                            Text("Dispatch")
                        }
                        .font(NaradaType.chrome)
                        .padding(.horizontal, 14)
                        .frame(height: NaradaTheme.buttonHeight)
                    }
                    .buttonStyle(NaradaActionStyle(kind: .primary))
                    .disabled(!readiness.isAllowed || hubStore.isDispatching)
                    .help(readiness.isAllowed ? "Run narada supervise --once" : "Cannot dispatch")
                }

                if !hubStore.dispatchHistory.isEmpty {
                    Button {
                        withAnimation(Motion.animation(.state)) {
                            isShowingHistory.toggle()
                        }
                    } label: {
                        Image(systemName: isShowingHistory ? "chevron.down" : "clock.arrow.circlepath")
                            .font(NaradaType.iconChrome)
                            .foregroundStyle(NaradaTheme.muted)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("Dispatch history (\(hubStore.dispatchHistory.count))")
                }
            }

            // Live Activity Stream
            if hubStore.isDispatching, let act = hubStore.dispatchCurrentActivity, !act.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "waveform")
                        .font(NaradaType.iconChrome)
                        .foregroundStyle(NaradaTheme.accentSunset)
                    Text(act)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .transition(Motion.transition(.state))
            }

            // Outcome Result Banner
            if let outcome = hubStore.dispatchOutcome, !hubStore.isDispatching {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: outcome.ok ? "checkmark.circle.fill" : (outcome.needsApproval ? "shield.fill" : "exclamationmark.triangle.fill"))
                        .font(NaradaType.iconChrome)
                        .foregroundStyle(outcome.ok ? NaradaTheme.success : (outcome.needsApproval ? NaradaTheme.accentSunset : NaradaTheme.danger))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(outcome.summary)
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        if let fix = outcome.fixAction {
                            Text(fix)
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                    }

                    Spacer(minLength: 8)

                    if let cmd = outcome.fixCommand {
                        Button {
                            NSPasteboard.copyText(cmd)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "doc.on.doc")
                                    .font(NaradaType.iconChrome)
                                Text(cmd)
                                    .font(NaradaType.monoSmall)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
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
                            .font(NaradaType.iconChrome)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .fill(outcome.ok ? NaradaTheme.success.opacity(0.08) : (outcome.needsApproval ? NaradaTheme.accentSunset.opacity(0.08) : NaradaTheme.danger.opacity(0.08)))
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
