import AppKit
import SwiftUI

struct LeaseCountdownText: View {
    let claimUntil: String
    var prefix: String = ""

    private func urgencyColor(_ tier: LeaseCountdownFormatter.UrgencyTier) -> Color {
        switch tier {
        case .normal: return NaradaTheme.muted
        case .warning: return NaradaTheme.warning
        case .expired: return NaradaTheme.danger
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
            let formatted = LeaseCountdownFormatter.format(claimUntil: claimUntil, now: timeline.date)
            let label: String = {
                if formatted.urgency == .expired {
                    let cleaned = formatted.text
                        .replacingOccurrences(of: "Expired ", with: "")
                        .replacingOccurrences(of: "expired", with: "just now")
                    return prefix.isEmpty ? "Timed out \(cleaned)" : "\(prefix)timed out \(cleaned)"
                }
                return "\(prefix)\(formatted.text)"
            }()
            Text(label)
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
                .monospacedDigit()
                .foregroundStyle(NaradaTheme.muted)
        }
    }
}

struct ActivityTab: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore
    var eventStream: HubStreamBridge? = nil
    var scrollable: Bool = true
    @State private var isEditingGoal: Bool = false
    @State private var goalCommand: String = ""
    @State private var isGoalOutputExpanded: Bool = false
    @State private var isAddingTask = false
    @State private var newTaskTitle = ""
    @State private var expandedApprovalId: String? = nil
    @State private var expandedClaimId: String? = nil
    @State private var isRosterExpanded: Bool = false
    @AppStorage("narada.requireAssignmentSignoff") private var requireAssignmentSignoff: Bool = true
    @State private var approvalConfirmation: ApprovalActionConfirmation? = nil
    @State private var approvalConfirmationId: String? = nil
    @FocusState private var goalFieldFocused: Bool
    @FocusState private var taskFieldFocused: Bool

    private var activeClaims: [TaskDTO] {
        hubStore.tasks.filter { $0.status == "claimed" || ($0.claimOwner != nil && $0.status != "done") }
    }

    private var pendingApprovals: [ApprovalDTO] {
        hubStore.approvals.filter { $0.status == "pending" || $0.status.isEmpty }
    }

    private var hasActiveExecutor: Bool {
        hubStore.isDispatching ||
        (hubStore.selectedProject != nil && projectStore.executorActivities[hubStore.selectedProject!] != nil) ||
        (hubStore.dispatchCurrentActivity != nil && !hubStore.dispatchCurrentActivity!.isEmpty)
    }

    private var claimTTLSeconds: Double {
        Double(max(60, hubStore.supervisorConfig.claim_ttl_s ?? 900))
    }

    private var activeRosterAgents: [(id: String, name: String, role: String, status: AgentStatusDTO?)] {
        let seeded: [(id: String, name: String, role: String)] = [
            ("claude", "Claude Code", "Deep & refactor"),
            ("agy", "Antigravity", "Browser & UI"),
            ("grok", "Grok", "Fast & specs"),
        ]
        return seeded.map { item in
            let match = hubStore.agents.first {
                $0.id.caseInsensitiveCompare(item.id) == .orderedSame
                    || $0.name.caseInsensitiveCompare(item.name) == .orderedSame
            }
            return (item.id, item.name, item.role, match)
        }
    }

    private var coordinatorBinding: Binding<DispatchExecutor> {
        Binding(
            get: {
                switch hubStore.selectedExecutor {
                case .claude, .grok, .agy: return hubStore.selectedExecutor
                case .codex: return .claude
                }
            },
            set: { newValue in
                hubStore.selectedExecutor = newValue
            }
        )
    }

    @ViewBuilder
    private func activityStack(hoveredId: String?) -> some View {
        LazyVStack(alignment: .leading, spacing: 20) {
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
                ) { }
                .transition(Motion.transition(.state))
            }

            // 2. Primary Action Card: Needs review (real pending approvals)
            if let approval = pendingApprovals.first {
                needsReviewCard(approval: approval, totalCount: pendingApprovals.count)
                    .transition(Motion.transition(.state))
            }

            // 3. Collapsible Coordinator, Agent Roster & Structured Assignments
            coordinatorAndAssignmentsSection

            // 4. Auto-checks Status Strip (Progressive Disclosure)
            autoChecksSection

            // 5. Active tasks & locks
            activeClaimsSection(hoveredId: hoveredId)

            // 6. Recent activity (strict columnar table + expandable drawers)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    HStack(spacing: 6) {
                        Text("Recent activity")
                            .font(NaradaType.section)
                            .foregroundStyle(NaradaTheme.body)
                            .accessibilityAddTraits(.isHeader)

                        Text("\(hubStore.events.count)")
                            .font(NaradaType.mono)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.faint)

                        NaradaInfoTip(text: "Click any row to inspect the full trace payload, raw IDs, and recorded metadata.")
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 8) {
                        if hasActiveExecutor {
                            HarmonicWaveStrip(height: 12, tint: NaradaTheme.accent)
                                .frame(width: 36)
                        }
                        if let latestTs = hubStore.events.first?.ts {
                            Text("Updated \(NaradaTimeFormat.human(latestTs))")
                                .font(NaradaType.meta)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.muted)
                        }
                    }
                }
                .padding(.horizontal, 2)

                TimelineTab(
                    events: hubStore.events,
                    highlightedEventId: hubStore.highlightedEventId,
                    hoveredEventKey: hoveredId,
                    onLogTestEvent: { hubStore.logTestEvent() }
                )
            }
        }
        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        .padding(.top, 20)
        .padding(.bottom, 108)
        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var coordinatorAndAssignmentsSection: some View {
        let roster = activeRosterAgents
        let openTasks = hubStore.tasks.filter { $0.status != "done" }
        let coordinatorName = coordinatorBinding.wrappedValue.label

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                NaradaSound.shared.play(.toggle)
                withAnimation(Motion.animation(.state)) {
                    isRosterExpanded.toggle()
                }
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                            .fill(NaradaTheme.canvasSoft)
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        NaradaIcon(.cpu, size: NaradaIconSize.small)
                            .foregroundStyle(NaradaTheme.accent)
                    }
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)

                    HStack(spacing: 6) {
                        Text("Coordinator & assignments")
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.ink)
                        Text("·")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                        Text("\(coordinatorName) leading")
                            .font(NaradaType.chrome)
                            .foregroundStyle(NaradaTheme.body)
                            .lineLimit(1)
                        Text("·")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                        Text("\(roster.count) agents")
                            .font(NaradaType.mono)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if !openTasks.isEmpty {
                        Text("\(openTasks.count) open")
                            .font(NaradaType.monoSmall)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.body)
                    }

                    NaradaIcon(isRosterExpanded ? .caretDown : .caretRight, size: NaradaIconSize.small)
                        .foregroundStyle(NaradaTheme.muted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isRosterExpanded {
                NaradaHairline(subtle: false)
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 10) {
                        Text("Coordinator")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.muted)

                        NaradaSelectMenu(
                            options: [
                                (DispatchExecutor.claude, "Claude Code"),
                                (DispatchExecutor.agy, "Antigravity"),
                                (DispatchExecutor.grok, "Grok"),
                            ],
                            selection: coordinatorBinding,
                            width: 152,
                            accessibilityLabel: "Coordinator"
                        )

                        Spacer(minLength: 8)

                        Toggle("Require sign-off before pick-up", isOn: $requireAssignmentSignoff)
                            .toggleStyle(NaradaSwitchToggleStyle())
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.body)
                    }

                    HStack(spacing: 10) {
                        ForEach(roster, id: \.id) { entry in
                            let isLead = coordinatorBinding.wrappedValue.rawValue == entry.id
                            let dotColor: Color = {
                                guard let status = entry.status else { return NaradaTheme.muted }
                                if !status.installed { return NaradaTheme.danger }
                                if status.authStatus == .yes { return NaradaTheme.success }
                                if status.authStatus == .no { return NaradaTheme.warning }
                                return NaradaTheme.muted
                            }()
                            let statusLabel: String = {
                                guard let status = entry.status else { return "Checking…" }
                                if !status.installed { return "Not installed" }
                                if status.authStatus == .yes { return "Ready" }
                                if status.authStatus == .no { return "Sign in required" }
                                return "Auth unknown"
                            }()

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(dotColor)
                                        .frame(width: 6, height: 6)
                                        .accessibilityHidden(true)
                                    Text(entry.name)
                                        .font(NaradaType.chrome)
                                        .foregroundStyle(NaradaTheme.ink)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(isLead ? "Lead" : "Worker")
                                        .font(NaradaType.mono)
                                        .foregroundStyle(isLead ? NaradaTheme.accent : NaradaTheme.muted)
                                }
                                Text("\(entry.role) · \(statusLabel)")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .naradaSquircle(
                                cornerRadius: NaradaTheme.radiusMd,
                                fill: NaradaTheme.canvasSoft.opacity(0.6),
                                strokeColor: isLead ? NaradaTheme.accentBorder : NaradaTheme.adaptiveHairline,
                                litTop: false
                            )
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text("Structured assignments")
                                .font(NaradaType.legend)
                                .foregroundStyle(NaradaTheme.body)
                            Text(hubStore.assignments.isEmpty ? "· open tasks" : "· \(hubStore.assignments.count) live")
                                .font(NaradaType.mono)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.muted)
                            Spacer(minLength: 0)
                        }

                        if !hubStore.assignments.isEmpty {
                            VStack(spacing: 6) {
                                ForEach(hubStore.assignments.prefix(5)) { item in
                                    HStack(spacing: 10) {
                                        Text(item.id)
                                            .font(NaradaType.mono)
                                            .foregroundStyle(NaradaTheme.muted)
                                            .frame(width: 72, alignment: .leading)
                                        Text(item.spec.goal)
                                            .font(NaradaType.chrome)
                                            .foregroundStyle(NaradaTheme.ink)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text("\(item.to) · \(item.state)")
                                            .font(NaradaType.mono)
                                            .foregroundStyle(item.state == "done" ? NaradaTheme.success : NaradaTheme.accent)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .naradaSquircle(
                                        cornerRadius: NaradaTheme.radiusChrome,
                                        fill: NaradaTheme.canvasSoft.opacity(0.4),
                                        strokeColor: NaradaTheme.adaptiveHairlineSubtle,
                                        litTop: false
                                    )
                                }
                            }
                        } else if openTasks.isEmpty {
                            Text("No structured assignments yet. Add a task below or assign work via the MCP bridge.")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                                .padding(.vertical, 4)
                        } else {
                            VStack(spacing: 6) {
                                ForEach(openTasks.prefix(5)) { task in
                                    HStack(spacing: 10) {
                                        Text(task.id)
                                            .font(NaradaType.mono)
                                            .foregroundStyle(NaradaTheme.muted)
                                            .frame(width: 72, alignment: .leading)
                                        Text(task.title)
                                            .font(NaradaType.chrome)
                                            .foregroundStyle(NaradaTheme.ink)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text(task.claimOwner ?? (requireAssignmentSignoff ? "Awaiting sign-off" : "Unassigned"))
                                            .font(NaradaType.meta)
                                            .foregroundStyle(task.claimOwner != nil ? NaradaTheme.success : NaradaTheme.muted)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .naradaSquircle(
                                        cornerRadius: NaradaTheme.radiusChrome,
                                        fill: NaradaTheme.canvasSoft.opacity(0.4),
                                        strokeColor: NaradaTheme.adaptiveHairlineSubtle,
                                        litTop: false
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(NaradaTheme.canvasSoft.opacity(0.22))
                .transition(Motion.transition(.state))
            }
        }
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusCard,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            SuperHoverRegion(name: "activityHover") { hoveredId in
                if scrollable {
                    ScrollView(.vertical, showsIndicators: true) {
                        activityStack(hoveredId: hoveredId)
                    }
                } else {
                    activityStack(hoveredId: hoveredId)
                }
            }

            // Soft scroll-edge dissolve mask behind the floating glass dispatch dock
            LinearGradient(
                stops: [
                    .init(color: NaradaTheme.canvas.opacity(0.0), location: 0.0),
                    .init(color: NaradaTheme.canvas.opacity(0.85), location: 0.65),
                    .init(color: NaradaTheme.canvas, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 92)
            .allowsHitTesting(false)

            // 6. Bottom Dispatch Command Composer
            DispatchSection(hubStore: hubStore, projectStore: projectStore)
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                .padding(.bottom, 16)
                .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func needsReviewCard(approval: ApprovalDTO, totalCount: Int) -> some View {
        let isExpanded = expandedApprovalId == approval.id
        let hasDiff = !(approval.diff?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let activeConfirmation = approvalConfirmationId == approval.id ? approvalConfirmation : nil

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                            .fill(NaradaTheme.accentSubtle)
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                            .strokeBorder(NaradaTheme.accentBorder, lineWidth: 1)
                        NaradaIcon(.shieldWarning, size: NaradaIconSize.compact)
                            .foregroundStyle(NaradaTheme.warning)
                    }
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("Needs review")
                                .font(NaradaType.legend)
                                .foregroundStyle(NaradaTheme.warning)

                            Text("·")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)

                            Text(approval.agent)
                                .font(NaradaType.monoSmall)
                                .foregroundStyle(NaradaTheme.muted)

                            if let ts = approval.ts {
                                Text("·")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)
                                Text(NaradaTimeFormat.human(ts))
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                        }

                        Text(approval.summary)
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(2)

                        HStack(spacing: 10) {
                            if hasDiff {
                                Button {
                                    NaradaSound.shared.play(.toggle)
                                    withAnimation(Motion.animation(.state)) {
                                        expandedApprovalId = isExpanded ? nil : approval.id
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        NaradaIcon(isExpanded ? .caretDown : .caretRight, size: NaradaIconSize.small)
                                        Text(isExpanded ? "Hide details" : "Inspect details")
                                            .font(NaradaType.meta)
                                    }
                                    .foregroundStyle(NaradaTheme.accent)
                                }
                                .buttonStyle(.plain)
                            }

                            if totalCount > 1 {
                                Button {
                                    NaradaSound.shared.play(.select)
                                    hubStore.selectWorkspaceTab(.attention)
                                } label: {
                                    Text("View all \(totalCount) in Attention →")
                                        .font(NaradaType.meta)
                                        .foregroundStyle(NaradaTheme.muted)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let confirm = activeConfirmation {
                    HStack(spacing: 6) {
                        Button("Cancel") {
                            NaradaSound.shared.play(.toggle)
                            withAnimation(Motion.animation(.state)) {
                                approvalConfirmation = nil
                                approvalConfirmationId = nil
                            }
                        }
                        .buttonStyle(NaradaActionStyle(kind: .ghost))
                        .fixedSize()

                        if confirm == .approve {
                            Button("Confirm approve") {
                                NaradaSound.shared.play(.approve)
                                withAnimation(Motion.animation(.state)) {
                                    approvalConfirmation = nil
                                    approvalConfirmationId = nil
                                }
                                hubStore.resolveApproval(id: approval.id, approve: true)
                            }
                            .buttonStyle(NaradaActionStyle(kind: .primary))
                            .fixedSize()
                        } else {
                            Button("Confirm reject") {
                                NaradaSound.shared.play(.deny)
                                withAnimation(Motion.animation(.state)) {
                                    approvalConfirmation = nil
                                    approvalConfirmationId = nil
                                }
                                hubStore.resolveApproval(id: approval.id, approve: false)
                            }
                            .buttonStyle(NaradaActionStyle(kind: .destructive))
                            .fixedSize()
                        }
                    }
                    .transition(Motion.transition(.state))
                } else {
                    HStack(spacing: 8) {
                        Button {
                            NaradaSound.shared.play(.toggle)
                            withAnimation(Motion.animation(.state)) {
                                approvalConfirmationId = approval.id
                                approvalConfirmation = .deny
                            }
                        } label: {
                            HStack(spacing: 5) {
                                NaradaIcon(.x, size: NaradaIconSize.small)
                                Text("Reject")
                                    .font(NaradaType.chrome)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                        }
                        .buttonStyle(NaradaActionStyle(kind: .secondary))
                        .fixedSize()
                        .help("Reject request (asks confirmation)")

                        Button {
                            NaradaSound.shared.play(.toggle)
                            withAnimation(Motion.animation(.state)) {
                                approvalConfirmationId = approval.id
                                approvalConfirmation = .approve
                            }
                        } label: {
                            HStack(spacing: 5) {
                                NaradaIcon(.checkCircle, size: NaradaIconSize.small)
                                Text("Approve")
                                    .font(NaradaType.chrome)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                        }
                        .buttonStyle(NaradaActionStyle(kind: .primary))
                        .fixedSize()
                        .help("Approve request (asks confirmation)")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            if isExpanded, let diff = approval.diff {
                NaradaHairline(subtle: false)
                ScrollView(.vertical, showsIndicators: true) {
                    Text(diff)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 140)
                .padding(12)
                .background(NaradaTheme.chrome)
            }
        }
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusCard,
            fill: NaradaTheme.canvasCard,
            strokeColor: activeConfirmation == .deny
                ? NaradaTheme.danger.opacity(0.35)
                : (activeConfirmation == .approve ? NaradaTheme.accent.opacity(0.45) : NaradaTheme.accentBorder),
            litTop: true
        )
    }

    private var autoChecksSection: some View {
        let lastGoal = hubStore.lastGoalCheck
        let passed = lastGoal?.payload?["passed"]?.boolValue
            ?? (lastGoal != nil && lastGoal!.type == "goal_check" && !lastGoal!.summary.lowercased().contains("fail"))
        let statusText: String = {
            if lastGoal == nil { return "Off · Click Configure to set up" }
            return passed ? "Active · Passing" : "Failing"
        }()
        let statusColor: Color = {
            if lastGoal == nil { return NaradaTheme.muted }
            return passed ? NaradaTheme.success : NaradaTheme.danger
        }()
        let tailText = lastGoal?.payload?["tail"]?.stringValue

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .fill(NaradaTheme.canvasSoft)
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    NaradaIcon(
                        lastGoal == nil ? .target : (passed ? .checkCircle : .xCircle),
                        size: NaradaIconSize.small
                    )
                    .foregroundStyle(lastGoal == nil ? NaradaTheme.body : statusColor)
                }
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)

                HStack(spacing: 6) {
                    Text("Auto-checks")
                        .font(NaradaType.bodyEmphasis)
                        .foregroundStyle(NaradaTheme.ink)

                    NaradaInfoTip(text: "Runs your tests and quality checks automatically after each AI task finishes.")

                    Text("·")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)

                    Text(statusText)
                        .font(NaradaType.chrome)
                        .foregroundStyle(statusColor)
                        .lineLimit(1)

                    if let exitCode = lastGoal?.payload?["exitCode"]?.intValue ?? lastGoal?.payload?["exit_code"]?.intValue {
                        Text("exit \(exitCode)")
                            .font(NaradaType.mono)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let ts = lastGoal?.ts {
                    Text(NaradaTimeFormat.human(ts))
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                }

                Button {
                    NaradaSound.shared.play(.toggle)
                    withAnimation(Motion.animation(.state)) {
                        isEditingGoal.toggle()
                        if isEditingGoal { goalFieldFocused = true }
                    }
                } label: {
                    HStack(spacing: 5) {
                        NaradaIcon(isEditingGoal ? .x : .slidersHorizontal, size: NaradaIconSize.small)
                            .foregroundStyle(NaradaTheme.body)
                        Text(isEditingGoal ? "Close" : "Configure")
                            .font(NaradaType.chrome)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))
                .fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if isEditingGoal {
                NaradaHairline(subtle: false)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Command run automatically after an AI task finishes")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)

                    HStack(spacing: 10) {
                        TextField("e.g. swift test && python3 check_design.py", text: $goalCommand)
                            .textFieldStyle(.plain)
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.ink)
                            .focused($goalFieldFocused)
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(NaradaTheme.canvasSoft, in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .strokeBorder(goalFieldFocused ? NaradaTheme.accent.opacity(0.65) : NaradaTheme.adaptiveHairline, lineWidth: goalFieldFocused ? 1.5 : 1)
                            )
                            .accessibilityLabel("Auto-check command")
                            .onSubmit { submitGoalCommand() }

                        Button("Save check") {
                            submitGoalCommand()
                        }
                        .buttonStyle(NaradaActionStyle(kind: .primary))
                        .disabled(goalCommand.trimmingCharacters(in: .whitespaces).isEmpty)
                        .fixedSize()
                    }

                    if let tail = tailText, !tail.isEmpty {
                        DisclosureGroup("Last check output", isExpanded: $isGoalOutputExpanded) {
                            ScrollView(.vertical, showsIndicators: true) {
                                Text(tail)
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.body)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxHeight: 120)
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(NaradaTheme.chrome)
                            )
                            .padding(.top, 4)
                        }
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(NaradaTheme.canvasSoft.opacity(0.3))
                .transition(Motion.transition(.state))
            }
        }
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusCard,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }

    private func activeClaimsSection(hoveredId: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 6) {
                Text("Active tasks & locks")
                    .font(NaradaType.section)
                    .foregroundStyle(NaradaTheme.body)
                    .accessibilityAddTraits(.isHeader)

                Text("\(activeClaims.count)")
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.faint)

                NaradaInfoTip(text: "Locks prevent two AI tools from editing the same files at once.")

                Spacer(minLength: 0)

                Button {
                    NaradaSound.shared.play(.toggle)
                    withAnimation(Motion.animation(.state)) {
                        isAddingTask.toggle()
                        if isAddingTask { taskFieldFocused = true }
                    }
                } label: {
                    HStack(spacing: 4) {
                        NaradaIcon(isAddingTask ? .x : .plus, size: NaradaIconSize.small)
                        Text(isAddingTask ? "Cancel" : "Add task")
                            .font(NaradaType.chrome)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))
                .fixedSize()
            }
            .padding(.horizontal, 2)

            if isAddingTask {
                HStack(spacing: 8) {
                    TextField("New task title", text: $newTaskTitle)
                        .textFieldStyle(.plain)
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.ink)
                        .focused($taskFieldFocused)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(NaradaTheme.canvasSoft, in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(taskFieldFocused ? NaradaTheme.accent.opacity(0.65) : NaradaTheme.adaptiveHairline, lineWidth: taskFieldFocused ? 1.5 : 1)
                        )
                        .accessibilityLabel("New task title")
                        .onSubmit { submitNewTask() }

                    Button("Add") { submitNewTask() }
                        .buttonStyle(NaradaActionStyle(kind: .primary))
                        .disabled(newTaskTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                        .fixedSize()
                }
                .transition(Motion.transition(.state))
            }

            if activeClaims.isEmpty {
                HStack(spacing: 10) {
                    NaradaIcon(.checkCircle, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.muted)
                    Text("No active locks. AI tools acquire a lock automatically when work starts.")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusCard,
                    fill: NaradaTheme.canvasCard,
                    strokeColor: NaradaTheme.adaptiveHairlineSubtle,
                    litTop: false
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(activeClaims.enumerated()), id: \.element.id) { index, task in
                        let rowId = "claim-\(task.id)"
                        let isHovered = hoveredId == rowId
                        let isExpanded = expandedClaimId == task.id
                        let isExpiredOrWarn: Bool = {
                            guard let until = task.claimUntil else { return false }
                            return LeaseCountdownFormatter.urgency(claimUntil: until) != .normal
                        }()

                        VStack(alignment: .leading, spacing: 0) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .center, spacing: 14) {
                                    HStack(alignment: .top, spacing: 12) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                                                .fill(NaradaTheme.canvasSoft)
                                            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                                                .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                                            NaradaIcon(.clock, size: NaradaIconSize.compact)
                                                .foregroundStyle(isExpiredOrWarn ? NaradaTheme.warning : NaradaTheme.accent)
                                        }
                                        .frame(width: 32, height: 32)
                                        .accessibilityHidden(true)

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(task.title)
                                                .font(NaradaType.bodyEmphasis)
                                                .foregroundStyle(NaradaTheme.ink)
                                                .lineLimit(1)

                                            HStack(spacing: 6) {
                                                Text(task.id)
                                                    .font(NaradaType.monoSmall)
                                                    .foregroundStyle(NaradaTheme.body)

                                                if let owner = task.claimOwner {
                                                    Text("·")
                                                        .font(NaradaType.meta)
                                                        .foregroundStyle(NaradaTheme.muted)
                                                    Text(owner)
                                                        .font(NaradaType.chrome)
                                                        .foregroundStyle(NaradaTheme.body)
                                                }

                                                if let until = task.claimUntil {
                                                    Text("·")
                                                        .font(NaradaType.meta)
                                                        .foregroundStyle(NaradaTheme.muted)
                                                    LeaseCountdownText(claimUntil: until)
                                                }

                                                Button {
                                                    NaradaSound.shared.play(.toggle)
                                                    withAnimation(Motion.animation(.state)) {
                                                        expandedClaimId = isExpanded ? nil : task.id
                                                    }
                                                } label: {
                                                    NaradaIcon(isExpanded ? .caretDown : .caretRight, size: NaradaIconSize.small)
                                                        .foregroundStyle(NaradaTheme.muted)
                                                        .frame(width: 18, height: 18)
                                                        .contentShape(Rectangle())
                                                }
                                                .buttonStyle(.plain)
                                                .help("Show lock lease details")
                                                .accessibilityLabel("Show lock lease details")
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                    HStack(spacing: 8) {
                                        Button {
                                            NaradaSound.shared.play(.toggle)
                                            hubStore.unclaimTask(taskId: task.id, claimId: task.claimId)
                                        } label: {
                                            HStack(spacing: 5) {
                                                NaradaIcon(.arrowLeft, size: NaradaIconSize.small)
                                                Text("Unlock")
                                                    .font(NaradaType.chrome)
                                            }
                                            .padding(.horizontal, 10)
                                            .frame(height: 28)
                                        }
                                        .buttonStyle(NaradaActionStyle(kind: .secondary))
                                        .disabled(task.status != "claimed")
                                        .help(task.status == "claimed" ? "Release this claim so another agent can pick it up" : "Task is not currently claimed")
                                        .accessibilityLabel("Unlock task")

                                        Button {
                                            NaradaSound.shared.play(.complete)
                                            hubStore.completeTask(taskId: task.id)
                                        } label: {
                                            HStack(spacing: 5) {
                                                NaradaIcon(.check, size: NaradaIconSize.small)
                                                    .foregroundStyle(task.status == "done" ? NaradaTheme.muted : NaradaTheme.success)
                                                Text("Mark done")
                                                    .font(NaradaType.chrome)
                                            }
                                            .padding(.horizontal, 10)
                                            .frame(height: 28)
                                        }
                                        .buttonStyle(NaradaActionStyle(kind: .secondary))
                                        .disabled(task.status == "done")
                                        .help(task.status == "done" ? "Task complete" : "Mark task complete")
                                        .accessibilityLabel(task.status == "done" ? "Task complete" : "Mark task complete")
                                    }
                                    .fixedSize()
                                }

                                if let until = task.claimUntil {
                                    TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                                        let formatted = LeaseCountdownFormatter.format(claimUntil: until, now: timeline.date)
                                        let remaining: Double = {
                                            guard let end = LeaseFormatter.parse(until) else { return 0 }
                                            return max(0, end.timeIntervalSince(timeline.date))
                                        }()
                                        let fraction = min(1.0, max(0.0, remaining / claimTTLSeconds))
                                        let color: Color = {
                                            switch formatted.urgency {
                                            case .normal: return NaradaTheme.accent
                                            case .warning: return NaradaTheme.warning
                                            case .expired: return NaradaTheme.danger
                                            }
                                        }()
                                        NaradaAnimatedBar(fraction: fraction, color: color, height: 4)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(isHovered ? NaradaTheme.hoverWash : Color.clear)
                            .superHoverItem(id: rowId, in: "activityHover")
                            .animation(Motion.hover, value: isHovered)

                            if isExpanded {
                                NaradaHairline(subtle: true)
                                HStack(spacing: 16) {
                                    Text("Lock ID: \(task.id)")
                                        .font(NaradaType.mono)
                                        .foregroundStyle(NaradaTheme.body)
                                    if let owner = task.claimOwner {
                                        Text("Owner: \(owner)")
                                            .font(NaradaType.mono)
                                            .foregroundStyle(NaradaTheme.body)
                                    }
                                    if let until = task.claimUntil {
                                        Text("Expires: \(until)")
                                            .font(NaradaType.mono)
                                            .monospacedDigit()
                                            .foregroundStyle(NaradaTheme.muted)
                                    }
                                    Spacer(minLength: 0)
                                    Button {
                                        hubStore.extendTaskClaim(taskId: task.id, claimId: task.claimId, ttlSeconds: 900)
                                    } label: {
                                        Text("Extend +15m")
                                            .font(NaradaType.chrome)
                                            .padding(.horizontal, 8)
                                            .frame(height: 24)
                                    }
                                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                                    .disabled(task.status != "claimed")
                                    .help("Extend claim lease by 15 minutes")
                                    Text("Default TTL \(Int(claimTTLSeconds / 60))m")
                                        .font(NaradaType.mono)
                                        .monospacedDigit()
                                        .foregroundStyle(NaradaTheme.muted)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(NaradaTheme.canvasSoft.opacity(0.35))
                                .transition(Motion.transition(.state))
                            }
                        }

                        if index < activeClaims.count - 1 {
                            NaradaHairline(subtle: false)
                        }
                    }
                }
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusCard,
                    fill: NaradaTheme.canvasCard,
                    strokeColor: NaradaTheme.adaptiveHairline,
                    litTop: true
                )
            }
        }
    }

    private func submitGoalCommand() {
        let cmd = goalCommand.trimmingCharacters(in: .whitespaces)
        guard !cmd.isEmpty else { return }
        NaradaSound.shared.play(.dispatch)
        hubStore.setGoalCheck(check: cmd, runNow: true)
        withAnimation(Motion.animation(.state)) {
            isEditingGoal = false
        }
    }

    private func submitNewTask() {
        let trimmed = newTaskTitle.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        NaradaSound.shared.play(.complete)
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
                Text("Auto-checks")
                    .font(NaradaType.section)
                    .foregroundStyle(NaradaTheme.ink)
                Spacer()
                Button {
                    withAnimation(Motion.animation(.state)) {
                        isEditingGoal.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        NaradaIcon(.pencilSimple, size: NaradaIconSize.small)
                        Text(isEditingGoal ? "Close Editor" : "Configure")
                    }
                    .font(NaradaType.meta)
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if isEditingGoal {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Command run by the supervisor to verify project completion:")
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
                                    .stroke(NaradaTheme.adaptiveHairline, lineWidth: 1)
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
                        NaradaIcon(passed ? .checkCircle : .xCircle, size: NaradaIconSize.compact)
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
                    Text(NaradaTimeFormat.human(event.ts, now: now))
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                        .monospacedDigit()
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
                                .fill(NaradaTheme.canvasSoft)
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
                        NaradaIcon(isAddingTask ? .x : .plus, size: NaradaIconSize.small)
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
                                .stroke(NaradaTheme.adaptiveHairline, lineWidth: 1)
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
                                    NaradaIcon(task.status == "done" ? .checkCircle : .circle, size: NaradaIconSize.regular)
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

/// Strict columnar Recent activity table using `NaradaMetricColumnHeader` with 1-click expandable trace drawers.
struct TimelineTab: View {
    let events: [StoreEvent]
    var highlightedEventId: Int? = nil
    var hoveredEventKey: String? = nil
    var onLogTestEvent: (() -> Void)? = nil
    var scrollable: Bool = false
    @State private var expandedEventId: Int? = nil
    private let cap = 1000

    private func cleanActor(_ actor: String) -> String {
        actor.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func displaySummary(for event: StoreEvent) -> String {
        let trimmed = event.summary
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        switch event.type {
        case "progress": return "Progress update"
        case "artifact": return "Artifact created"
        case "handoff": return "Handoff recorded"
        case "claim", "claimed": return "Task lock claimed"
        case "goal_check": return "Auto-check evaluated"
        case "issue_opened": return "Issue opened"
        case "issue_closed": return "Issue resolved"
        default: return event.type.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    private func surfaceLabel(for event: StoreEvent) -> String {
        if let explicit = event.payload?["surface"]?.stringValue, !explicit.isEmpty {
            return explicit
        }
        switch event.type {
        case "goal_check": return "Tests & QA"
        case "handoff": return "Shared ctx"
        case "issue_opened", "issue_closed": return "Checks"
        case "needs_review", "approval.requested", "approval.resolved": return "Approval"
        case "claim", "claimed", "unclaimed": return "File lock"
        default: return "Workspace"
        }
    }

    private func tokensLabel(for event: StoreEvent) -> String? {
        let tin = event.payload?["tokens_in"]?.intValue ?? event.payload?["tokensIn"]?.intValue
        let tout = event.payload?["tokens_out"]?.intValue ?? event.payload?["tokensOut"]?.intValue
        if let tin, let tout {
            return "\(shortCount(tin)) / \(shortCount(tout))"
        }
        if let tin {
            return "\(shortCount(tin)) in"
        }
        return nil
    }

    private func shortCount(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return "\(n / 1_000)K" }
        return "\(n)"
    }

    private func statusInfo(for event: StoreEvent) -> (label: String, color: Color, icon: NaradaIconName) {
        switch event.type {
        case "goal_check":
            let passed = event.payload?["passed"]?.boolValue ?? !event.summary.lowercased().contains("fail")
            return passed
                ? ("Passed", NaradaTheme.success, .checkCircle)
                : ("Failed", NaradaTheme.danger, .xCircle)
        case "issue_opened":
            return ("Blocked", NaradaTheme.danger, .warningCircle)
        case "issue_closed":
            return ("Resolved", NaradaTheme.success, .checkCircle)
        case "claim", "claimed":
            return ("Active lock", NaradaTheme.warning, .clock)
        case "unclaimed":
            return ("Unlocked", NaradaTheme.muted, .checkCircle)
        case "handoff":
            return ("Synced", NaradaTheme.accent, .shareNetwork)
        case "done":
            return ("Done", NaradaTheme.success, .checkCircle)
        case "needs_review", "approval.requested":
            return ("Needs review", NaradaTheme.warning, .shieldWarning)
        case "artifact":
            return ("Artifact", NaradaTheme.accent, .code)
        default:
            return ("Logged", NaradaTheme.muted, .circle)
        }
    }

    private func detailLine(for event: StoreEvent) -> String {
        var parts: [String] = ["Event #\(event.id)", "type: \(event.type)"]
        if let gate = event.payload?["gate"]?.stringValue {
            parts.append("gate: \(gate)")
        }
        if let artifact = event.payload?["artifact"]?.stringValue {
            parts.append("artifact: \(artifact)")
        }
        if let cmd = event.payload?["command"]?.stringValue {
            parts.append("cmd: \(cmd)")
        }
        if let exitCode = event.payload?["exitCode"]?.intValue ?? event.payload?["exit_code"]?.intValue {
            parts.append("exit \(exitCode)")
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var eventList: some View {
        let displayed = Array(events.prefix(cap))
        VStack(alignment: .leading, spacing: 0) {
            NaradaMetricColumnHeader(columns: [
                ("Work & context", nil, .leading),
                ("Agent", 92, .leading),
                ("Area", 86, .leading),
                ("Status", 110, .leading),
                ("Time", 78, .trailing),
            ])

            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(displayed.enumerated()), id: \.element.id) { index, event in
                    let rowId = "ev-\(event.id)"
                    let isHovered = hoveredEventKey == rowId
                    let isExpanded = expandedEventId == event.id
                    let status = statusInfo(for: event)
                    let tokens = tokensLabel(for: event)

                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            NaradaSound.shared.play(.toggle)
                            withAnimation(Motion.animation(.state)) {
                                expandedEventId = isExpanded ? nil : event.id
                            }
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                HStack(spacing: 10) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                            .fill(status.color == NaradaTheme.warning ? NaradaTheme.accentSubtle : NaradaTheme.canvasSoft)
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                            .strokeBorder(status.color == NaradaTheme.warning ? NaradaTheme.accentBorder : NaradaTheme.adaptiveHairline, lineWidth: 1)
                                        NaradaIcon(status.icon, size: NaradaIconSize.small)
                                            .foregroundStyle(status.color)
                                    }
                                    .frame(width: 26, height: 26)
                                    .accessibilityHidden(true)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(displaySummary(for: event))
                                            .font(NaradaType.body)
                                            .foregroundStyle(isHovered || isExpanded ? NaradaTheme.ink : NaradaTheme.body)
                                            .lineLimit(1)
                                            .truncationMode(.tail)

                                        Text(event.type.replacingOccurrences(of: "_", with: " ").capitalized)
                                            .font(NaradaType.meta)
                                            .foregroundStyle(NaradaTheme.muted)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Text(cleanActor(event.actor))
                                    .font(NaradaType.monoSmall)
                                    .foregroundStyle(NaradaTheme.body)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(width: 92, alignment: .leading)

                                Text(surfaceLabel(for: event))
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.body)
                                    .lineLimit(1)
                                    .frame(width: 86, alignment: .leading)

                                HStack(spacing: 5) {
                                    NaradaIcon(status.icon, size: NaradaIconSize.small)
                                        .foregroundStyle(status.color)
                                    Text(status.label)
                                        .font(NaradaType.legend)
                                        .foregroundStyle(status.color)
                                        .lineLimit(1)
                                }
                                .frame(width: 110, alignment: .leading)

                                Text(NaradaTimeFormat.human(event.ts))
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                                    .lineLimit(1)
                                    .frame(width: 78, alignment: .trailing)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .background(
                            highlightedEventId == event.id
                                ? NaradaTheme.selectionWash
                                : ((isHovered || isExpanded) ? NaradaTheme.hoverWash : Color.clear)
                        )
                        .superHoverItem(id: rowId, in: "activityHover")
                        .animation(Motion.hover, value: isHovered)
                        .animation(Motion.animation(.ambient), value: highlightedEventId == event.id)
                        .accessibilityHint("Click to toggle trace details")

                        if isExpanded {
                            NaradaHairline(subtle: true)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 12) {
                                    Text(detailLine(for: event))
                                        .font(NaradaType.mono)
                                        .foregroundStyle(NaradaTheme.body)
                                        .textSelection(.enabled)
                                        .lineLimit(2)

                                    Spacer(minLength: 8)

                                    if let tokens {
                                        Text("Tokens \(tokens)")
                                            .font(NaradaType.mono)
                                            .monospacedDigit()
                                            .foregroundStyle(NaradaTheme.muted)
                                    }

                                    Text(event.ts)
                                        .font(NaradaType.mono)
                                        .monospacedDigit()
                                        .foregroundStyle(NaradaTheme.muted)
                                }

                                if let tail = event.payload?["tail"]?.stringValue, !tail.isEmpty {
                                    Text(tail)
                                        .font(NaradaType.mono)
                                        .foregroundStyle(NaradaTheme.muted)
                                        .textSelection(.enabled)
                                        .lineLimit(6)
                                        .padding(8)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(
                                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                                .fill(NaradaTheme.chrome)
                                        )
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(NaradaTheme.canvasSoft.opacity(0.4))
                            .transition(Motion.transition(.state))
                        }
                    }

                    if index < displayed.count - 1 {
                        NaradaHairline(subtle: false)
                    }
                }
            }
        }
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusCard,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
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
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Recent dispatches (\(hubStore.dispatchHistory.count))")
                    .font(NaradaType.legend)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if isConfirmingClear {
                    HStack(spacing: 8) {
                        Button("Confirm clear") {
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
                    .foregroundStyle(NaradaTheme.faint)
                    .help("Clear recent dispatch history")
                }
            }

            ForEach(hubStore.dispatchHistory) { item in
                HStack(spacing: 8) {
                    NaradaIcon(
                        item.status == "passed" ? .checkCircle : (item.status == "stopped" ? .minus : .xCircle),
                        size: NaradaIconSize.small
                    )
                    .foregroundStyle(
                        item.status == "passed" ? NaradaTheme.success : (item.status == "stopped" ? NaradaTheme.muted : NaradaTheme.danger)
                    )
                    Text(item.executor)
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.body)
                    Text(String(format: "%.1fs", item.durationSeconds))
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.faint)
                    Text(item.summary)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                    Text(NaradaTimeFormat.human(item.startedAt))
                        .font(NaradaType.meta)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.faint)
                }
                .padding(.vertical, 2)
            }
        }
        .padding(12)
        .naradaGlass(cornerRadius: NaradaTheme.radiusCard, style: .bar, elevated: true)
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                .allowsHitTesting(false)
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
        return "Next step: run \(hubStore.selectedExecutor.label) on \(hubStore.selectedProject ?? "this project")"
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
            return .notReady(reason: "A lock is already active for this project", fixCommand: nil)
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
    }

    private var agentStatusBadge: AgentStatusBadge {
        guard let status = executorStatus else {
            return AgentStatusBadge(label: "Checking…", tint: NaradaTheme.muted)
        }
        if !status.installed {
            return AgentStatusBadge(label: "Not installed", tint: NaradaTheme.danger)
        }
        if status.authStatus == .no {
            return AgentStatusBadge(label: "Log in required", tint: NaradaTheme.danger)
        }
        if status.authStatus == .unknown {
            return AgentStatusBadge(label: "Auth unknown", tint: NaradaTheme.warning)
        }
        return AgentStatusBadge(label: "Ready", tint: NaradaTheme.success)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isShowingHistory && !hubStore.dispatchHistory.isEmpty {
                DispatchHistorySection(hubStore: hubStore)
            }

            if let outcome = hubStore.dispatchOutcome, !hubStore.isDispatching {
                HStack(alignment: .center, spacing: 10) {
                    NaradaIcon(
                        outcome.ok ? .checkCircle : (outcome.needsApproval ? .shieldWarning : .warningCircle),
                        size: NaradaIconSize.compact
                    )
                    .foregroundStyle(outcome.ok ? NaradaTheme.success : (outcome.needsApproval ? NaradaTheme.warning : NaradaTheme.danger))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(outcome.summary)
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(2)
                        if let fix = outcome.fixAction {
                            Text(fix)
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                    }

                    Spacer(minLength: 8)

                    if let cmd = outcome.fixCommand {
                        NaradaCommandChip(command: cmd)
                    }

                    if outcome.needsApproval {
                        Button("Review") {
                            hubStore.selectWorkspaceTab(.attention)
                        }
                        .buttonStyle(NaradaActionStyle(kind: .primary))
                        .fixedSize()
                    } else if !outcome.ok {
                        Button("Retry") {
                            hubStore.dispatch()
                        }
                        .buttonStyle(NaradaActionStyle(kind: .secondary))
                        .fixedSize()
                    }

                    Button {
                        withAnimation(Motion.animation(.state)) {
                            hubStore.dispatchOutcome = nil
                        }
                    } label: {
                        NaradaIcon(.x, size: NaradaIconSize.small)
                            .foregroundStyle(NaradaTheme.muted)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .naradaGlass(
                    cornerRadius: NaradaTheme.radiusCard,
                    style: .tinted(outcome.ok ? NaradaTheme.success : (outcome.needsApproval ? NaradaTheme.warning : NaradaTheme.danger)),
                    elevated: true
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                        .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        .allowsHitTesting(false)
                )
                .transition(Motion.transition(.panel))
            }

            // Main Floating Dispatch Bar (6px squircle inner controls, Stitch composer)
            HStack(spacing: 10) {
                Menu {
                    ForEach(DispatchExecutor.allCases.filter { $0 != .codex || hubStore.selectedExecutor == .codex }) { executor in
                        Button {
                            NaradaSound.shared.play(.select)
                            hubStore.selectedExecutor = executor
                        } label: {
                            HStack {
                                Text(executor == .codex ? "\(executor.label) (historical)" : executor.label)
                                if hubStore.selectedExecutor == executor {
                                    Text("✓")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(nsImage: PhosphorCache.nsImage(.cpu, size: NaradaIconSize.small))
                            .renderingMode(.template)
                            .foregroundStyle(NaradaTheme.accent)
                        Text(hubStore.selectedExecutor.label)
                            .font(NaradaType.chrome)
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(1)
                        Image(nsImage: PhosphorCache.nsImage(.caretUpDown, size: 11))
                            .renderingMode(.template)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.canvasSoft)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .layoutPriority(2)

                if !hubStore.isDispatching {
                    let badge = agentStatusBadge
                    HStack(spacing: 5) {
                        Circle()
                            .fill(badge.tint)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                        Text(badge.label)
                            .font(NaradaType.legend)
                            .foregroundStyle(badge.tint == NaradaTheme.success ? NaradaTheme.body : badge.tint)
                            .lineLimit(1)
                    }
                    .fixedSize()
                    .layoutPriority(2)

                    if case .notReady(_, let fixCmd) = readiness, let cmd = fixCmd {
                        NaradaCommandChip(command: cmd)
                            .fixedSize()
                            .layoutPriority(2)
                    }
                } else if let act = hubStore.dispatchCurrentActivity, !act.isEmpty {
                    HStack(spacing: 6) {
                        NaradaIcon(.waveform, size: NaradaIconSize.small)
                            .foregroundStyle(NaradaTheme.accent)
                        Text(act)
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.body)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                let hasFixChip: Bool = {
                    if case .notReady(_, let cmd) = readiness, cmd != nil { return true }
                    return false
                }()
                if !hubStore.isDispatching && !hasFixChip {
                    Text(nextTaskTitle)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(minWidth: 24, maxWidth: .infinity, alignment: .leading)
                } else if !hubStore.isDispatching {
                    Spacer(minLength: 4)
                }

                if !hubStore.dispatchHistory.isEmpty {
                    Button {
                        NaradaSound.shared.play(.toggle)
                        withAnimation(Motion.animation(.state)) {
                            isShowingHistory.toggle()
                        }
                    } label: {
                        NaradaIcon(isShowingHistory ? .caretDown : .clockCounterClockwise, size: NaradaIconSize.compact)
                            .foregroundStyle(NaradaTheme.muted)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TactileButtonStyle(scale: 0.94))
                    .help("Dispatch history (\(hubStore.dispatchHistory.count))")
                    .accessibilityLabel("Dispatch history")
                }

                if hubStore.isDispatching {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        DispatchElapsedText(startTime: hubStore.dispatchStartTime)

                        Button("Stop") {
                            hubStore.stopDispatch()
                        }
                        .buttonStyle(NaradaActionStyle(kind: .destructive))
                        .fixedSize()
                        .help("Stop the running agent")
                    }
                    .layoutPriority(3)
                } else {
                    Button {
                        hubStore.dispatch()
                    } label: {
                        HStack(spacing: 6) {
                            NaradaIcon(.play, size: NaradaIconSize.small)
                            Text("Dispatch")
                                .font(NaradaType.chrome)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: NaradaTheme.buttonHeight)
                    }
                    .buttonStyle(NaradaActionStyle(kind: .primary))
                    .disabled(!readiness.isAllowed || hubStore.isDispatching)
                    .fixedSize()
                    .layoutPriority(3)
                    .help(readiness.isAllowed ? "Run narada supervise --once" : "Resolve agent status to dispatch")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .naradaGlass(cornerRadius: NaradaTheme.radiusCard, style: .bar, elevated: true)
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                    .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                    .allowsHitTesting(false)
            )
        }
    }
}
