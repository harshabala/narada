import AppKit
import SwiftUI

// MARK: - 5-Stage Pipeline Model (Stitch: AgentPipeline.html)

private enum PipelineStageKind: Int, CaseIterable, Identifiable {
    case readContext = 1
    case build = 2
    case test = 3
    case review = 4
    case finish = 5

    var id: Int { rawValue }

    var indexLabel: String {
        String(format: "%02d", rawValue)
    }

    var title: String {
        switch self {
        case .readContext: return "Read context"
        case .build: return "Build"
        case .test: return "Test"
        case .review: return "Review"
        case .finish: return "Finish"
        }
    }

    var inspectorBadgeSuffix: String {
        switch self {
        case .readContext: return "CONTEXT & CLAIM"
        case .build: return "IMPLEMENTATION"
        case .test: return "VERIFICATION"
        case .review: return "APPROVAL GATE"
        case .finish: return "RELEASE & CLOSE"
        }
    }

    var icon: NaradaIconName {
        switch self {
        case .readContext: return .folder
        case .build: return .code
        case .test: return .checkCircle
        case .review: return .shieldWarning
        case .finish: return .flagCheckered
        }
    }

    var emptyHint: String {
        switch self {
        case .readContext: return "No context or task-claim events recorded yet for this project."
        case .build: return "No implementation, progress, or artifact events recorded yet."
        case .test: return "No goal check or verification events have been recorded yet."
        case .review: return "No approval gates or review requests have been recorded yet."
        case .finish: return "No handoff or completion events have been recorded yet."
        }
    }
}

private enum PipelineStageState: Equatable {
    case done
    case active
    case reviewNeeded
    case failed
    case waiting

    var badgeText: String {
        switch self {
        case .done: return "Done"
        case .active: return "Active"
        case .reviewNeeded: return "Review"
        case .failed: return "Failed"
        case .waiting: return "Queued"
        }
    }

    var color: Color {
        switch self {
        case .done: return NaradaTheme.success
        case .active: return NaradaTheme.accent
        case .reviewNeeded: return NaradaTheme.warning
        case .failed: return NaradaTheme.danger
        case .waiting: return NaradaTheme.muted
        }
    }

    var statusIcon: NaradaIconName {
        switch self {
        case .done: return .checkCircle
        case .active: return .pulse
        case .reviewNeeded: return .warningCircle
        case .failed: return .xCircle
        case .waiting: return .clock
        }
    }
}

private struct PipelineStageInfo: Identifiable {
    let kind: PipelineStageKind
    let state: PipelineStageState
    let subtitle: String
    let inspectorTitle: String
    let inspectorDescription: String
    let actor: String
    let footerMeta: String
    let timestamp: String?
    let matchingEvents: [StoreEvent]

    var id: PipelineStageKind { kind }
}

private struct HandoffRecord: Identifiable {
    let event: StoreEvent
    let fromAgent: String
    let toAgent: String
    let contextRef: String?
    let isStale: Bool

    var id: Int { event.id }
}

// MARK: - Execution Trace Waterfall Model (Honest Real-Data Derivation)

private enum TraceDataSource: Equatable {
    case auditAndEvents
    case eventsOnly
    case approvalOnly
    case empty

    var label: String {
        switch self {
        case .auditAndEvents: return "Audit trace"
        case .eventsOnly: return "Event timeline"
        case .approvalOnly: return "Approval gate"
        case .empty: return "No trace"
        }
    }

    var backendGapNote: String? {
        switch self {
        case .auditAndEvents:
            return "Bridge audit logs record metadata only (no parent span IDs or raw tool-call JSON arguments)."
        case .eventsOnly:
            return "No bridge audit rows or span IDs recorded yet — plotting event timestamps and payloads."
        case .approvalOnly:
            return "Showing pending approval gate only. Tool spans appear when bridge calls are audited."
        case .empty:
            return nil
        }
    }
}

private enum TraceSpanTone: Equatable {
    case ok
    case sync
    case paused
    case error
    case recorded

    var label: String {
        switch self {
        case .ok: return "OK"
        case .sync: return "Synced"
        case .paused: return "Paused"
        case .error: return "Error"
        case .recorded: return "Recorded"
        }
    }

    var color: Color {
        switch self {
        case .ok: return NaradaTheme.success
        case .sync: return NaradaTheme.accent
        case .paused: return NaradaTheme.warning
        case .error: return NaradaTheme.danger
        case .recorded: return NaradaTheme.muted
        }
    }
}

private struct TraceSpan: Identifiable, Equatable {
    let id: String
    let name: String
    let actor: String
    let tone: TraceSpanTone
    let isRoot: Bool
    let startFraction: Double
    let widthFraction: Double
    let durationLabel: String
    let secondaryMetric: String
    let idMetadata: String
    let inputLabel: String
    let inputText: String
    let outputLabel: String
    let outputText: String
    let metricsFooter: String
}

private struct TraceWaterfallModel {
    let source: TraceDataSource
    let runLabel: String?
    let spans: [TraceSpan]
    let totalDurationLabel: String
    let totalSecondaryLabel: String
    let rulerLabels: [String]
    let syncLatencyLabel: String?
}

// MARK: - PipelineTabView

struct PipelineTabView: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore

    @State private var selectedStage: PipelineStageKind = .review
    @State private var hoveredStage: PipelineStageKind?
    @State private var selectedSpanId: String?
    @State private var isTraceDisclosureExpanded: Bool = true
    @State private var isRefreshing: Bool = false
    @State private var copiedPayload: Bool = false
    @State private var confirmingGateAction: GateAction? = nil
    @State private var hasAutoSelectedStage: Bool = false

    private enum GateAction { case approve, reject }

    private var stages: [PipelineStageInfo] {
        buildStages()
    }

    private var waterfall: TraceWaterfallModel {
        buildWaterfall()
    }

    private var activeSpan: TraceSpan? {
        if let selectedSpanId, let found = waterfall.spans.first(where: { $0.id == selectedSpanId }) {
            return found
        }
        return waterfall.spans.last(where: { $0.tone == .paused }) ?? waterfall.spans.last
    }

    private var handoffs: [HandoffRecord] {
        let now = Date()
        return hubStore.events
            .filter { $0.type == "handoff" }
            .map { event in
                let target = resolveHandoffTarget(from: event)
                let date = LeaseFormatter.parse(event.ts)
                let stale: Bool
                if let date {
                    let olderThan48h = now.timeIntervalSince(date) >= 48 * 3600
                    let targetActedLater = hubStore.events.contains { other in
                        other.id > event.id && other.actor.caseInsensitiveCompare(target) == .orderedSame
                    }
                    stale = olderThan48h && !targetActedLater
                } else {
                    stale = false
                }
                let ctxRef = event.payload?["bundle"]?.stringValue
                    ?? event.payload?["context_id"]?.stringValue
                    ?? event.payload?["task_id"]?.stringValue
                    ?? "event #\(event.id)"
                return HandoffRecord(
                    event: event,
                    fromAgent: cleanAgentLabel(event.actor.isEmpty ? "unknown" : event.actor),
                    toAgent: cleanAgentLabel(target),
                    contextRef: ctxRef,
                    isStale: stale
                )
            }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerRow
                runSummaryStrip
                fiveStagePipelineSection
                executionTraceSection
                inspectorAndHandoffsGrid
            }
            .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
            .padding(.vertical, 20)
            .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(NaradaTheme.canvas)
        .onAppear {
            autoSelectRelevantStage()
        }
        .onChange(of: hubStore.selectedProject) { _, _ in
            hasAutoSelectedStage = false
            selectedSpanId = nil
            confirmingGateAction = nil
            autoSelectRelevantStage()
        }
        .onChange(of: hubStore.approvals.count) { _, newCount in
            if newCount > 0 {
                selectedStage = .review
                selectedSpanId = waterfall.spans.last(where: { $0.tone == .paused })?.id
            } else {
                confirmingGateAction = nil
            }
        }
    }

    private func autoSelectRelevantStage() {
        guard !hasAutoSelectedStage else { return }
        hasAutoSelectedStage = true
        if !hubStore.approvals.isEmpty {
            selectedStage = .review
        } else if hubStore.isDispatching {
            selectedStage = .build
        } else if let latestFailed = stages.first(where: { $0.state == .failed }) {
            selectedStage = latestFailed.kind
        } else if let latestActive = stages.last(where: { $0.state == .done || $0.state == .active }) {
            selectedStage = latestActive.kind
        } else {
            selectedStage = .readContext
        }
    }

    // MARK: - Header Row

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Execution pipeline")
                        .font(NaradaType.windowTitle)
                        .tracking(NaradaType.windowTitleTracking)
                        .foregroundStyle(NaradaTheme.ink)
                        .accessibilityAddTraits(.isHeader)

                    NaradaInfoTip(text: "Five-stage view of your project's AI workflow paired with a real-data execution trace from bridge audit logs and recorded events.")
                }

                Text(pipelineSubtitle)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                if hubStore.isDispatching {
                    squircleBadge(text: "Running", color: NaradaTheme.accent, live: true)
                } else if !hubStore.approvals.isEmpty {
                    squircleBadge(text: "\(hubStore.approvals.count) approval pending", color: NaradaTheme.warning, live: false)
                }

                Button {
                    guard !isRefreshing else { return }
                    isRefreshing = true
                    NaradaSound.shared.play(.select)
                    Task {
                        await hubStore.refreshAll()
                        isRefreshing = false
                    }
                } label: {
                    HStack(spacing: 5) {
                        NaradaIcon(.arrowsClockwise, size: NaradaIconSize.small)
                            .rotationEffect(.degrees(isRefreshing && !Motion.reduce ? 360 : 0))
                            .animation(isRefreshing && !Motion.reduce ? .linear(duration: 0.7).repeatForever(autoreverses: false) : .default, value: isRefreshing)
                        Text("Refresh")
                            .font(NaradaType.chrome)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))
                .disabled(isRefreshing)
            }
        }
    }

    private var pipelineSubtitle: String {
        if let project = hubStore.selectedProject {
            return "\(project) · \(hubStore.events.count) events · \(hubStore.auditEntries.count) audit calls · \(hubStore.tasks.count) tasks"
        }
        return "Select a project to inspect its execution pipeline."
    }

    // MARK: - 1. Pipeline Run Summary Strip

    private var runSummaryStrip: some View {
        let completedCount = stages.filter { $0.state == .done }.count
        let progressFraction = Double(completedCount) / Double(PipelineStageKind.allCases.count)
        let progressPercent = Int((progressFraction * 100).rounded())
        let progressState: (label: String, color: Color) = {
            if !hubStore.approvals.isEmpty {
                return ("Waiting for approval", NaradaTheme.warning)
            }
            if hubStore.isDispatching {
                return ("Running", NaradaTheme.accent)
            }
            if stages.contains(where: { $0.state == .failed }) {
                return ("Needs attention", NaradaTheme.danger)
            }
            if completedCount == PipelineStageKind.allCases.count {
                return ("Complete", NaradaTheme.success)
            }
            if completedCount > 0 {
                return ("In progress", NaradaTheme.accent)
            }
            return ("Idle", NaradaTheme.muted)
        }()

        let currentTaskLabel: String = {
            if let claimed = hubStore.tasks.first(where: { $0.status == "claimed" }) {
                return claimed.id
            }
            if let latest = hubStore.tasks.first {
                return latest.id
            }
            if let latestEvent = hubStore.events.first {
                return "evt_\(latestEvent.id)"
            }
            return "No active task"
        }()

        let branchLabel: String? = {
            if let branch = hubStore.gitStatus?.branch, !branch.isEmpty {
                return branch
            }
            return nil
        }()

        let agentsChain = uniqueActorsInChronologicalOrder()

        let syncInfo: (text: String, color: Color, icon: NaradaIconName) = {
            if hubStore.lastError != nil {
                return ("Offline", NaradaTheme.danger, .wifiSlash)
            }
            if let latestAudit = hubStore.auditEntries.max(by: { $0.id < $1.id }) {
                return ("Synced · \(formatDurationMs(latestAudit.durationMs))", NaradaTheme.success, .checkCircle)
            }
            if let latestEvent = hubStore.events.first {
                return ("Synced · \(NaradaTimeFormat.human(latestEvent.ts))", NaradaTheme.success, .checkCircle)
            }
            return ("Waiting for events", NaradaTheme.muted, .clock)
        }()

        return NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard) {
            HStack(alignment: .top, spacing: 0) {
                // Col 1: Current task
                VStack(alignment: .leading, spacing: 4) {
                    Text("Current task")
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.muted)
                    HStack(spacing: 5) {
                        Text(currentTaskLabel)
                            .font(NaradaType.monoSmall)
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(1)
                        if let branchLabel {
                            Text("·")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                            Text(branchLabel)
                                .font(NaradaType.mono)
                                .foregroundStyle(NaradaTheme.body)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)

                summaryDivider

                // Col 2: AI tools used
                VStack(alignment: .leading, spacing: 4) {
                    Text("AI tools used")
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.muted)
                    if agentsChain.isEmpty {
                        Text("None yet")
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.muted)
                    } else {
                        HStack(spacing: 5) {
                            ForEach(Array(agentsChain.prefix(3).enumerated()), id: \.offset) { idx, tool in
                                if idx > 0 {
                                    Text("→")
                                        .font(NaradaType.meta)
                                        .foregroundStyle(NaradaTheme.muted)
                                }
                                Text(tool)
                                    .font(NaradaType.bodyEmphasis)
                                    .foregroundStyle(NaradaTheme.ink)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)

                summaryDivider

                // Col 3: Step progress
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Step progress")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.muted)
                        Spacer()
                        Text("\(progressPercent)%")
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.body)
                    }
                    HStack(spacing: 4) {
                        Text("\(completedCount)/5")
                            .font(NaradaType.monoSmall)
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Text("·")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                        Text(progressState.label)
                            .font(NaradaType.legend)
                            .foregroundStyle(progressState.color)
                            .lineLimit(1)
                    }
                    NaradaAnimatedBar(
                        fraction: progressFraction,
                        color: completedCount == 5 ? NaradaTheme.success : (!hubStore.approvals.isEmpty ? NaradaTheme.warning : NaradaTheme.accent),
                        height: 4
                    )
                    .padding(.top, 2)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)

                summaryDivider

                // Col 4: Shared memory
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text("Shared memory")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.muted)
                        NaradaInfoTip(text: "Local bridge sync state across connected AI tools. Latency reflects the latest recorded audit entry when available.")
                    }
                    HStack(spacing: 5) {
                        NaradaIcon(syncInfo.icon, size: 12)
                            .foregroundStyle(syncInfo.color)
                        Text(syncInfo.text)
                            .font(NaradaType.bodyEmphasis)
                            .monospacedDigit()
                            .foregroundStyle(syncInfo.color)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var summaryDivider: some View {
        Rectangle()
            .fill(NaradaTheme.adaptiveHairline)
            .frame(width: 1)
            .padding(.vertical, 10)
    }

    // MARK: - 2. 5-Stage Horizontal Pipeline

    private var fiveStagePipelineSection: some View {
        let updatedLabel: String = {
            if let ts = hubStore.events.first?.ts ?? hubStore.auditEntries.max(by: { $0.id < $1.id })?.ts {
                return "Updated \(NaradaTimeFormat.human(ts))"
            }
            return "No updates yet"
        }()

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Task steps")
                    .font(NaradaType.section)
                    .foregroundStyle(NaradaTheme.body)

                NaradaInfoTip(text: "Click any step to inspect what happened and see technical details.")

                Spacer()

                Text(updatedLabel)
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.muted)
            }
            .padding(.horizontal, 2)

            HStack(spacing: 0) {
                ForEach(Array(stages.enumerated()), id: \.element.id) { index, stage in
                    stageCard(stage)
                        .frame(maxWidth: .infinity)

                    if index < stages.count - 1 {
                        stageConnector(from: stage.state, to: stages[index + 1].state)
                    }
                }
            }
        }
    }

    private func stageCard(_ stage: PipelineStageInfo) -> some View {
        let isSelected = selectedStage == stage.kind
        let isHovered = hoveredStage == stage.kind
        let isDashed = stage.state == .waiting && !isSelected
        let shape = RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)

        let borderColor: Color = {
            if isSelected {
                return stage.state == .reviewNeeded ? NaradaTheme.accentBorder : NaradaTheme.adaptiveHairlineStrong
            }
            if stage.state == .reviewNeeded {
                return NaradaTheme.warning.opacity(0.35)
            }
            return isHovered ? NaradaTheme.adaptiveHairlineStrong : NaradaTheme.adaptiveHairline
        }()

        let fillColor: Color = {
            if isSelected { return NaradaTheme.canvasSoft }
            if isHovered { return NaradaTheme.canvasHover }
            return NaradaTheme.canvasCard
        }()

        return Button {
            NaradaSound.shared.play(.select)
            withAnimation(Motion.animation(.state)) {
                selectedStage = stage.kind
            }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Text(stage.state == .reviewNeeded ? "\(stage.kind.indexLabel) · REVIEW" : stage.kind.indexLabel)
                            .font(NaradaType.monoSmall)
                            .foregroundStyle(stage.state == .reviewNeeded ? NaradaTheme.warning : NaradaTheme.muted)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        if stage.state == .active {
                            BreathingStatusDot(color: stage.state.color, isLive: true)
                        } else {
                            NaradaIcon(stage.state.statusIcon, size: 14)
                                .foregroundStyle(stage.state.color)
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(stage.kind.title)
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(stage.state == .waiting ? NaradaTheme.body : NaradaTheme.ink)
                            .lineLimit(1)

                        Text(stage.subtitle)
                            .font(NaradaType.meta)
                            .foregroundStyle(stage.state == .reviewNeeded ? NaradaTheme.warning : NaradaTheme.muted)
                            .lineLimit(1)
                    }
                }

                VStack(spacing: 8) {
                    NaradaHairline(subtle: false)
                    HStack(spacing: 6) {
                        Text(stage.actor)
                            .font(NaradaType.meta)
                            .foregroundStyle(stage.state == .reviewNeeded ? NaradaTheme.body : NaradaTheme.muted)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(stage.footerMeta)
                            .font(NaradaType.mono)
                            .foregroundStyle(stage.state == .reviewNeeded ? NaradaTheme.body : NaradaTheme.muted)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(shape.fill(fillColor))
            .overlay {
                if isDashed {
                    shape.stroke(
                        NaradaTheme.adaptiveHairlineStrong,
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                    )
                } else {
                    shape.strokeBorder(borderColor, lineWidth: isSelected ? 1.5 : 1)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(TactileButtonStyle(scale: 0.985))
        .onHover { hovering in
            withAnimation(Motion.hover) {
                hoveredStage = hovering ? stage.kind : (hoveredStage == stage.kind ? nil : hoveredStage)
            }
        }
        .accessibilityLabel("\(stage.kind.title), step \(stage.kind.indexLabel), \(stage.state.badgeText). \(stage.subtitle)")
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    private func stageConnector(from: PipelineStageState, to: PipelineStageState) -> some View {
        let color: Color = {
            if from == .failed { return NaradaTheme.danger.opacity(0.55) }
            if from == .reviewNeeded { return NaradaTheme.warning.opacity(0.55) }
            if from == .done || from == .active { return NaradaTheme.accent.opacity(0.55) }
            return NaradaTheme.adaptiveHairlineStrong
        }()
        return HStack(spacing: 0) {
            Rectangle()
                .fill(color)
                .frame(width: 7, height: 1.5)
            NaradaIcon(.caretRight, size: 11)
                .foregroundStyle(color)
                .padding(.leading, -4)
        }
        .frame(width: 12)
        .accessibilityHidden(true)
    }

    // MARK: - 3. Interactive Execution Trace Waterfall & Payload Inspector

    private var executionTraceSection: some View {
        let model = waterfall
        let selected = activeSpan

        return NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard) {
            VStack(alignment: .leading, spacing: 0) {
                // Header Bar
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        BreathingStatusDot(
                            color: !hubStore.approvals.isEmpty ? NaradaTheme.warning : (hubStore.isDispatching ? NaradaTheme.accent : (model.spans.isEmpty ? NaradaTheme.muted : NaradaTheme.success)),
                            isLive: hubStore.isDispatching || !hubStore.approvals.isEmpty
                        )

                        Text("Execution trace")
                            .font(NaradaType.section)
                            .foregroundStyle(NaradaTheme.ink)

                        if let runLabel = model.runLabel {
                            Text(runLabel)
                                .font(NaradaType.mono)
                                .foregroundStyle(NaradaTheme.body)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .fill(NaradaTheme.canvasSoft)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                                )
                        }

                        if !model.spans.isEmpty {
                            Text("\(model.spans.count) span\(model.spans.count == 1 ? "" : "s") · \(model.totalDurationLabel)\(model.totalSecondaryLabel.isEmpty ? "" : " · \(model.totalSecondaryLabel)")")
                                .font(NaradaType.mono)
                                .foregroundStyle(NaradaTheme.muted)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 8) {
                        if let syncLatency = model.syncLatencyLabel {
                            HStack(spacing: 6) {
                                HarmonicWaveStrip(height: 12, tint: NaradaTheme.accent)
                                    .frame(width: 28)
                                Text(syncLatency)
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.body)
                            }
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(NaradaTheme.canvasSoft)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                            )
                        }

                        squircleBadge(text: model.source.label, color: model.source == .empty ? NaradaTheme.muted : NaradaTheme.accent, live: false)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(NaradaTheme.canvasSoft.opacity(0.6))

                NaradaHairline(subtle: false)

                if model.spans.isEmpty {
                    HStack(spacing: 14) {
                        KartalHarmonicEmblem(size: 36, tint: NaradaTheme.accent)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("No execution trace yet")
                                .font(NaradaType.bodyEmphasis)
                                .foregroundStyle(NaradaTheme.ink)
                            Text("Spans appear here automatically from bridge audit calls, project events, and pending approvals. No synthetic trace data is shown.")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                    }
                    .padding(20)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        // Top: Waterfall Timeline (full width)
                        VStack(alignment: .leading, spacing: 0) {
                            // Time Ruler Header
                            HStack(spacing: 10) {
                                Text("Span")
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.muted)
                                    .frame(width: 158, alignment: .leading)

                                HStack(spacing: 0) {
                                    ForEach(Array(model.rulerLabels.enumerated()), id: \.offset) { idx, tick in
                                        Text(tick)
                                            .font(NaradaType.mono)
                                            .foregroundStyle(NaradaTheme.muted)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.85)
                                            .frame(maxWidth: .infinity, alignment: idx == 0 ? .leading : (idx == model.rulerLabels.count - 1 ? .trailing : .center))
                                    }
                                }
                                .frame(maxWidth: .infinity)

                                Text(model.source == .auditAndEvents ? "Time / Size" : "Time / Type")
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.muted)
                                    .frame(width: 96, alignment: .trailing)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(NaradaTheme.chrome)

                            NaradaHairline(subtle: false)

                            // Span Rows
                            ForEach(Array(model.spans.enumerated()), id: \.element.id) { idx, span in
                                let isLast = idx == model.spans.count - 1
                                let isSelected = selected?.id == span.id
                                traceSpanRow(span: span, isLast: isLast, isSelected: isSelected)

                                if !isLast {
                                    NaradaHairline(subtle: true)
                                }
                            }

                            if let gapNote = model.source.backendGapNote {
                                NaradaHairline(subtle: true)
                                HStack(spacing: 6) {
                                    NaradaIcon(.info, size: 11)
                                        .foregroundStyle(NaradaTheme.muted)
                                    Text(gapNote)
                                        .font(NaradaType.meta)
                                        .foregroundStyle(NaradaTheme.muted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(NaradaTheme.chrome.opacity(0.6))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)

                        // Bottom: Span & Tool-Call Payload Inspector (full width)
                        if let span = selected {
                            NaradaHairline(subtle: false)
                            spanInspectorPane(span)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                }
            }
        }
    }

    private func traceSpanRow(span: TraceSpan, isLast: Bool, isSelected: Bool) -> some View {
        let treeGlyph = span.isRoot ? "" : (isLast ? "└─" : "├─")
        return Button {
            NaradaSound.shared.play(.select)
            withAnimation(Motion.animation(.micro)) {
                selectedSpanId = span.id
            }
        } label: {
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    if !treeGlyph.isEmpty {
                        Text(treeGlyph)
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    if span.tone == .paused {
                        BreathingStatusDot(color: span.tone.color, isLive: true)
                    } else {
                        Circle()
                            .fill(span.tone.color)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                    }
                    Text(span.name)
                        .font(span.isRoot || isSelected ? NaradaType.monoSmall : NaradaType.mono)
                        .foregroundStyle(span.tone == .paused ? NaradaTheme.warning : (span.tone == .sync ? NaradaTheme.accent : (span.tone == .error ? NaradaTheme.danger : NaradaTheme.ink)))
                        .lineLimit(1)
                }
                .padding(.leading, span.isRoot ? 0 : 8)
                .frame(width: 158, alignment: .leading)

                // Proportional span bar with 1px hairline gridlines
                GeometryReader { geo in
                    let w = geo.size.width
                    let startX = max(0, min(w - 4, w * span.startFraction))
                    let barW = max(4, min(w - startX, w * span.widthFraction))

                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                            .fill(NaradaTheme.canvasSoft.opacity(0.65))

                        // 25% / 50% / 75% hairline gridlines
                        ForEach([0.25, 0.5, 0.75], id: \.self) { frac in
                            Rectangle()
                                .fill(NaradaTheme.adaptiveHairlineSubtle)
                                .frame(width: 1)
                                .offset(x: w * frac)
                        }

                        RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                            .fill(span.tone.color)
                            .frame(width: barW, height: 8)
                            .offset(x: startX)
                    }
                }
                .frame(height: 16)
                .frame(maxWidth: .infinity)

                Text("\(span.durationLabel) · \(span.secondaryMetric)")
                    .font(NaradaType.mono)
                    .foregroundStyle(span.tone == .paused ? NaradaTheme.warning : (span.tone == .sync ? NaradaTheme.accent : (span.tone == .error ? NaradaTheme.danger : NaradaTheme.muted)))
                    .lineLimit(1)
                    .frame(width: 96, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isSelected ? NaradaTheme.canvasSoft : Color.clear)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(isSelected ? NaradaTheme.accent : Color.clear)
                    .frame(width: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Span \(span.name), \(span.tone.label), \(span.durationLabel)")
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    private func spanInspectorPane(_ span: TraceSpan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(span.name) · \(span.actor)")
                        .font(NaradaType.monoSmall)
                        .foregroundStyle(NaradaTheme.ink)
                        .lineLimit(1)
                    Text(span.idMetadata)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                squircleBadge(text: span.tone.label, color: span.tone.color, live: false)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(span.inputLabel)
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.muted)
                    Spacer()
                    Button {
                        NSPasteboard.copyText(span.inputText)
                        NaradaSound.shared.play(.copy)
                        withAnimation(Motion.micro) { copiedPayload = true }
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 1_400_000_000)
                            withAnimation(Motion.micro) { copiedPayload = false }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            NaradaIcon(copiedPayload ? .check : .copy, size: 11)
                            Text(copiedPayload ? "Copied" : "Copy")
                                .font(NaradaType.meta)
                        }
                        .foregroundStyle(copiedPayload ? NaradaTheme.success : NaradaTheme.muted)
                    }
                    .buttonStyle(.plain)
                }

                ScrollView([.horizontal, .vertical], showsIndicators: false) {
                    Text(span.inputText)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(maxHeight: 112)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusMd,
                    fill: NaradaTheme.chrome,
                    strokeColor: NaradaTheme.adaptiveHairline,
                    litTop: false
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(span.outputLabel)
                    .font(NaradaType.legend)
                    .foregroundStyle(NaradaTheme.muted)

                ScrollView(.vertical, showsIndicators: false) {
                    Text(span.outputText)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(maxHeight: 100)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusMd,
                    fill: NaradaTheme.chrome,
                    strokeColor: NaradaTheme.adaptiveHairline,
                    litTop: false
                )
            }

            NaradaHairline(subtle: false)

            HStack {
                Text(span.metricsFooter)
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("Click any span")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(NaradaTheme.chrome.opacity(0.45))
    }

    // MARK: - 4. Stage Inspector + Pipeline Handoff Ledger

    private var inspectorAndHandoffsGrid: some View {
        let info = stages.first(where: { $0.kind == selectedStage }) ?? stages[0]
        let pendingApproval = info.kind == .review ? hubStore.approvals.first : nil

        return VStack(alignment: .leading, spacing: 16) {
            stageInspectorCard(info: info, pendingApproval: pendingApproval)
                .frame(maxWidth: .infinity, alignment: .topLeading)

            handoffsLedgerCard
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func stageInspectorCard(info: PipelineStageInfo, pendingApproval: ApprovalDTO?) -> some View {
        NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard) {
            VStack(alignment: .leading, spacing: 0) {
                // Header
                HStack(spacing: 8) {
                    Text("STAGE \(info.kind.indexLabel) · \(info.kind.inspectorBadgeSuffix)")
                        .font(NaradaType.monoSmall)
                        .foregroundStyle(info.state.color)
                    Text("·")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                    Text(info.actor)
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.body)
                    Spacer()
                    Text(info.timestamp.map { NaradaTimeFormat.human($0) } ?? info.footerMeta)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(NaradaTheme.canvasSoft.opacity(0.6))

                NaradaHairline(subtle: false)

                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(info.inspectorTitle)
                            .font(NaradaType.sectionLarge)
                            .foregroundStyle(NaradaTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(info.inspectorDescription)
                            .font(NaradaType.body)
                            .foregroundStyle(NaradaTheme.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // Shared Context Passed In (Real Data Only)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Shared context passed in")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.muted)

                        HStack(spacing: 8) {
                            contextTile(
                                title: hubStore.tasks.first(where: { $0.status == "claimed" })?.id ?? "No active lease",
                                subtitle: hubStore.hasLiveClaim ? "Active lease" : "\(hubStore.tasks.count) task\(hubStore.tasks.count == 1 ? "" : "s")",
                                accent: hubStore.hasLiveClaim ? NaradaTheme.accent : NaradaTheme.muted
                            )
                            contextTile(
                                title: "goal_check",
                                subtitle: goalCheckTileSubtitle,
                                accent: goalCheckTileColor
                            )
                            contextTile(
                                title: "audit_log",
                                subtitle: "\(hubStore.auditEntries.count) bridge call\(hubStore.auditEntries.count == 1 ? "" : "s")",
                                accent: hubStore.auditEntries.isEmpty ? NaradaTheme.muted : NaradaTheme.success
                            )
                        }
                    }

                    // Pending Approval Diff (Stage 04)
                    if let diff = pendingApproval?.diff, !diff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        DiffPreviewView(diff: diff)
                    }

                    // Collapsible Pipeline Stage Events with aligned NaradaMetricColumnHeader
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            NaradaSound.shared.play(.toggle)
                            withAnimation(Motion.animation(.micro)) {
                                isTraceDisclosureExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 5) {
                                NaradaIcon(isTraceDisclosureExpanded ? .caretDown : .caretRight, size: 11)
                                Text("Pipeline Stage Events")
                                    .font(NaradaType.legend)
                                Text("(\(info.matchingEvents.count))")
                                    .font(NaradaType.mono)
                            }
                            .foregroundStyle(NaradaTheme.body)
                        }
                        .buttonStyle(.plain)

                        if isTraceDisclosureExpanded {
                            if info.matchingEvents.isEmpty {
                                HStack(spacing: 8) {
                                    NaradaIcon(.info, size: 12)
                                        .foregroundStyle(NaradaTheme.muted)
                                    Text(info.kind.emptyHint)
                                        .font(NaradaType.meta)
                                        .foregroundStyle(NaradaTheme.muted)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .naradaSquircle(
                                    cornerRadius: NaradaTheme.radiusMd,
                                    fill: NaradaTheme.chrome,
                                    strokeColor: NaradaTheme.adaptiveHairline,
                                    litTop: false
                                )
                            } else {
                                VStack(spacing: 0) {
                                    NaradaMetricColumnHeader(columns: [
                                        ("Summary", nil, .leading),
                                        ("Agent", 110, .leading),
                                        ("Type", 96, .leading),
                                        ("Time", 104, .trailing),
                                    ])

                                    ForEach(Array(info.matchingEvents.prefix(10).enumerated()), id: \.element.id) { idx, event in
                                        HStack(alignment: .top, spacing: 12) {
                                            Text(event.summary)
                                                .font(NaradaType.meta)
                                                .foregroundStyle(NaradaTheme.ink)
                                                .lineLimit(2)
                                                .truncationMode(.tail)
                                                .frame(maxWidth: .infinity, alignment: .leading)

                                            Text(cleanAgentLabel(event.actor.isEmpty ? "—" : event.actor))
                                                .font(NaradaType.listMeta)
                                                .foregroundStyle(NaradaTheme.body)
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                                .frame(width: 110, alignment: .leading)

                                            Text(event.type)
                                                .font(NaradaType.monoSmall)
                                                .foregroundStyle(NaradaTheme.accent)
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                                .frame(width: 96, alignment: .leading)

                                            Text(NaradaTimeFormat.human(event.ts))
                                                .font(NaradaType.mono)
                                                .foregroundStyle(NaradaTheme.muted)
                                                .lineLimit(1)
                                                .frame(width: 104, alignment: .trailing)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)

                                        if idx < min(info.matchingEvents.count, 10) - 1 {
                                            NaradaHairline(subtle: true)
                                        }
                                    }
                                }
                                .naradaSquircle(
                                    cornerRadius: NaradaTheme.radiusMd,
                                    fill: NaradaTheme.chrome,
                                    strokeColor: NaradaTheme.adaptiveHairline,
                                    litTop: false
                                )
                            }
                        }
                    }
                }
                .padding(16)

                // Stage 04 Approval Gate Actions Footer
                if let approval = pendingApproval {
                    NaradaHairline(subtle: false)
                    HStack(spacing: 10) {
                        Text(hubStore.approvals.count > 1 ? "+\(hubStore.approvals.count - 1) more approval waiting." : "Approving resumes Stage 05 automatically.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                            .lineLimit(1)

                        Spacer(minLength: 8)

                        if let confirm = confirmingGateAction {
                            Button("Cancel") {
                                NaradaSound.shared.play(.toggle)
                                withAnimation(Motion.animation(.state)) { confirmingGateAction = nil }
                            }
                            .buttonStyle(NaradaActionStyle(kind: .ghost))
                            .frame(height: 28)

                            if confirm == .approve {
                                ActionButton(title: "Confirm approve", icon: .checkCircle, kind: .primary) {
                                    hubStore.resolveApproval(id: approval.id, approve: true)
                                    confirmingGateAction = nil
                                }
                            } else {
                                ActionButton(title: "Confirm reject", icon: .xCircle, kind: .destructive) {
                                    hubStore.resolveApproval(id: approval.id, approve: false)
                                    confirmingGateAction = nil
                                }
                            }
                        } else {
                            ActionButton(title: "Reject", icon: .x, kind: .secondary) {
                                NaradaSound.shared.play(.toggle)
                                withAnimation(Motion.animation(.state)) { confirmingGateAction = .reject }
                            }
                            ActionButton(title: "Approve & resume", icon: .checkCircle, kind: .primary) {
                                NaradaSound.shared.play(.toggle)
                                withAnimation(Motion.animation(.state)) { confirmingGateAction = .approve }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(NaradaTheme.canvasSoft.opacity(0.45))
                }
            }
        }
    }

    private func contextTile(title: String, subtitle: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(NaradaType.monoSmall)
                .foregroundStyle(NaradaTheme.ink)
                .lineLimit(1)
            Text(subtitle)
                .font(NaradaType.meta)
                .foregroundStyle(accent)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.canvasSoft,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: false
        )
    }

    private var handoffsLedgerCard: some View {
        NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Pipeline Handoff Ledger")
                        .font(NaradaType.section)
                        .foregroundStyle(NaradaTheme.ink)
                    Spacer()
                    Text("\(handoffs.count)")
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(NaradaTheme.canvasSoft.opacity(0.6))

                NaradaHairline(subtle: false)

                if handoffs.isEmpty {
                    HStack(spacing: 8) {
                        NaradaIcon(.gitBranch, size: NaradaIconSize.compact)
                            .foregroundStyle(NaradaTheme.muted)
                        Text("No agent handoffs recorded yet for this project.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                } else {
                    NaradaMetricColumnHeader(columns: [
                        ("From → To", nil, .leading),
                        ("Time", 72, .trailing),
                    ])

                    ForEach(Array(handoffs.prefix(8).enumerated()), id: \.element.id) { idx, record in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                HStack(spacing: 4) {
                                    Text(record.fromAgent)
                                        .font(NaradaType.bodyEmphasis)
                                        .foregroundStyle(NaradaTheme.ink)
                                        .lineLimit(1)
                                    NaradaIcon(.arrowRight, size: 11)
                                        .foregroundStyle(NaradaTheme.accent)
                                    Text(record.toAgent)
                                        .font(NaradaType.bodyEmphasis)
                                        .foregroundStyle(NaradaTheme.ink)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Text(NaradaTimeFormat.human(record.event.ts))
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.muted)
                                    .lineLimit(1)
                            }

                            Text(record.event.summary)
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.body)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)

                            HStack(spacing: 6) {
                                if let ctx = record.contextRef {
                                    Text(ctx)
                                        .font(NaradaType.mono)
                                        .foregroundStyle(NaradaTheme.muted)
                                }
                                if record.isStale {
                                    NeatMarker(text: "Stale >48h", tone: .sunset)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        if idx < min(handoffs.count, 8) - 1 {
                            NaradaHairline(subtle: true)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Helper Badges

    private func squircleBadge(text: String, color: Color, live: Bool) -> some View {
        HStack(spacing: 5) {
            if live {
                BreathingStatusDot(color: color, isLive: true)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(NaradaType.legend)
                .foregroundStyle(color)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .fill(color.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .strokeBorder(color.opacity(0.24), lineWidth: 1)
        )
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    // MARK: - Real Stage Derivation

    private var goalCheckTileSubtitle: String {
        guard let lastGoal = hubStore.lastGoalCheck else { return "Not run" }
        let passed = lastGoal.payload?["passed"]?.boolValue ?? !lastGoal.summary.lowercased().contains("fail")
        return passed ? "Passed" : "Failed"
    }

    private var goalCheckTileColor: Color {
        guard let lastGoal = hubStore.lastGoalCheck else { return NaradaTheme.muted }
        let passed = lastGoal.payload?["passed"]?.boolValue ?? !lastGoal.summary.lowercased().contains("fail")
        return passed ? NaradaTheme.success : NaradaTheme.danger
    }

    private func uniqueActorsInChronologicalOrder() -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for event in hubStore.events.reversed() {
            if let raw = event.actor.nilIfEmpty {
                let name = cleanAgentLabel(raw)
                if seen.insert(name).inserted {
                    result.append(name)
                }
            }
        }
        if result.isEmpty {
            for entry in hubStore.auditEntries {
                if let raw = entry.actor?.nilIfEmpty {
                    let name = cleanAgentLabel(raw)
                    if seen.insert(name).inserted {
                        result.append(name)
                    }
                }
            }
        }
        return result
    }

    private func buildStages() -> [PipelineStageInfo] {
        let events = hubStore.events
        let claimedTasks = hubStore.tasks.filter { $0.claimOwner != nil }

        // 01. Read context
        let contextEvents = events.filter {
            $0.type == "context" || $0.type == "session_start" || $0.type == "init" || $0.type == "claim" || $0.type == "task"
        }
        let hasContext = !events.isEmpty || !claimedTasks.isEmpty
        let contextState: PipelineStageState = hubStore.hasLiveClaim && contextEvents.isEmpty ? .active : (hasContext ? .done : .waiting)
        let contextSubtitle: String = {
            if let liveTask = hubStore.tasks.first(where: { $0.status == "claimed" }) {
                return "Lock \(liveTask.id)"
            }
            if !events.isEmpty {
                return "\(events.count) event\(events.count == 1 ? "" : "s") loaded"
            }
            return "No context yet"
        }()
        let contextActor = (contextEvents.first?.actor.nilIfEmpty
            ?? claimedTasks.first?.claimOwner?.nilIfEmpty
            ?? events.last?.actor.nilIfEmpty)
            .map(cleanAgentLabel)
            ?? "Not assigned"
        let stage1 = PipelineStageInfo(
            kind: .readContext,
            state: contextState,
            subtitle: contextSubtitle,
            inspectorTitle: contextEvents.first?.summary ?? (claimedTasks.first.map { "Claimed task \($0.id)" } ?? "Waiting for context or task claim"),
            inspectorDescription: hasContext
                ? "Loaded \(events.count) project event\(events.count == 1 ? "" : "s") and \(claimedTasks.count) claimed task\(claimedTasks.count == 1 ? "" : "s") from local Narada state."
                : "No session start, context snapshot, or task claim has been recorded yet.",
            actor: contextActor,
            footerMeta: contextEvents.first.map { NaradaTimeFormat.human($0.ts) } ?? (hasContext ? "Loaded" : "Queued"),
            timestamp: (contextEvents.first ?? events.last)?.ts,
            matchingEvents: contextEvents.isEmpty ? Array(events.suffix(6).reversed()) : contextEvents
        )

        // 02. Build
        let buildEvents = events.filter {
            $0.type == "progress" || $0.type == "artifact" || $0.type == "edit" || $0.type == "build"
        }
        let buildState: PipelineStageState = hubStore.isDispatching ? .active : (!buildEvents.isEmpty ? .done : .waiting)
        let buildSubtitle: String = {
            if hubStore.isDispatching {
                return hubStore.dispatchCurrentActivity ?? "Working…"
            }
            if let latest = buildEvents.first {
                return latest.summary
            }
            return "Waiting for work"
        }()
        let buildActor = (buildEvents.first?.actor.nilIfEmpty
            ?? (hubStore.isDispatching ? hubStore.selectedExecutor.rawValue : nil))
            .map(cleanAgentLabel)
            ?? "Not assigned"
        let stage2 = PipelineStageInfo(
            kind: .build,
            state: buildState,
            subtitle: buildSubtitle,
            inspectorTitle: hubStore.isDispatching ? (hubStore.dispatchCurrentActivity ?? "Agent execution in progress") : (buildEvents.first?.summary ?? "No build activity recorded"),
            inspectorDescription: buildEvents.isEmpty
                ? "Progress updates and artifacts logged during agent runs will appear here."
                : "\(buildEvents.count) build/progress event\(buildEvents.count == 1 ? "" : "s") recorded in this project.",
            actor: buildActor,
            footerMeta: hubStore.isDispatching ? "Live" : (buildEvents.first.map { NaradaTimeFormat.human($0.ts) } ?? "Queued"),
            timestamp: buildEvents.first?.ts,
            matchingEvents: buildEvents
        )

        // 03. Test
        let testEvents = events.filter {
            $0.type == "goal_check" || $0.type == "test" || $0.type == "verify" || $0.type == "check"
        }
        let testState: PipelineStageState
        let testSubtitle: String
        let testTitle: String
        let testDesc: String
        if let lastGoal = hubStore.lastGoalCheck {
            let passed = lastGoal.payload?["passed"]?.boolValue ?? !lastGoal.summary.lowercased().contains("fail")
            testState = passed ? .done : .failed
            testSubtitle = passed ? "Check passed" : "Check failed"
            testTitle = lastGoal.summary.isEmpty ? (passed ? "Goal check passed" : "Goal check failed") : lastGoal.summary
            testDesc = lastGoal.payload?["tail"]?.stringValue?.nilIfEmpty ?? "Latest recorded goal_check event for this project."
        } else if let latestTest = testEvents.first {
            let failed = latestTest.summary.lowercased().contains("fail") || latestTest.summary.lowercased().contains("error")
            testState = failed ? .failed : .done
            testSubtitle = latestTest.summary
            testTitle = latestTest.summary
            testDesc = "Derived from recorded \(latestTest.type) event."
        } else {
            testState = .waiting
            testSubtitle = "Not run"
            testTitle = "Verification check not run yet"
            testDesc = "Run a goal check or log a verification event to populate this stage."
        }
        let stage3 = PipelineStageInfo(
            kind: .test,
            state: testState,
            subtitle: testSubtitle,
            inspectorTitle: testTitle,
            inspectorDescription: testDesc,
            actor: (hubStore.lastGoalCheck ?? testEvents.first)?.actor.nilIfEmpty.map(cleanAgentLabel) ?? "Not assigned",
            footerMeta: (hubStore.lastGoalCheck ?? testEvents.first).map { NaradaTimeFormat.human($0.ts) } ?? "Queued",
            timestamp: (hubStore.lastGoalCheck ?? testEvents.first)?.ts,
            matchingEvents: testEvents
        )

        // 04. Review (Approval gate wired to real pending approvals)
        let reviewEvents = events.filter {
            $0.type.contains("approval") || $0.type == "needs_review"
        }
        let pending = hubStore.approvals.first
        let reviewState: PipelineStageState
        let reviewSubtitle: String
        let reviewTitle: String
        let reviewDesc: String
        if let pending {
            reviewState = .reviewNeeded
            reviewSubtitle = "Needs your approval"
            reviewTitle = pending.summary
            reviewDesc = "\(cleanAgentLabel(pending.agent)) is paused waiting for operator approval before continuing."
        } else if !reviewEvents.isEmpty {
            reviewState = .done
            reviewSubtitle = "\(reviewEvents.count) reviewed"
            reviewTitle = reviewEvents.first?.summary ?? "Review completed"
            reviewDesc = "No pending approvals remain for this project."
        } else {
            reviewState = .waiting
            reviewSubtitle = "No review needed"
            reviewTitle = "Approval gate clear"
            reviewDesc = "When an agent requests approval for a guarded action, the gate pauses here."
        }
        let stage4 = PipelineStageInfo(
            kind: .review,
            state: reviewState,
            subtitle: reviewSubtitle,
            inspectorTitle: reviewTitle,
            inspectorDescription: reviewDesc,
            actor: (pending?.agent.nilIfEmpty ?? reviewEvents.first?.actor.nilIfEmpty).map(cleanAgentLabel) ?? "Unassigned",
            footerMeta: (pending?.ts ?? reviewEvents.first?.ts).map { NaradaTimeFormat.human($0) } ?? "Clear",
            timestamp: pending?.ts ?? reviewEvents.first?.ts,
            matchingEvents: reviewEvents
        )

        // 05. Finish
        let finishEvents = events.filter {
            $0.type == "handoff" || $0.type == "done" || $0.type == "complete" || $0.type == "completed" || $0.type == "release"
        }
        let finishState: PipelineStageState = (!hubStore.approvals.isEmpty) ? .waiting : (!finishEvents.isEmpty ? .done : .waiting)
        let finishSubtitle: String = {
            if !hubStore.approvals.isEmpty { return "Waiting on step 04" }
            if let latestHandoff = handoffs.first { return "To \(latestHandoff.toAgent)" }
            if let latest = finishEvents.first { return latest.summary }
            return "Queued"
        }()
        let stage5 = PipelineStageInfo(
            kind: .finish,
            state: finishState,
            subtitle: finishSubtitle,
            inspectorTitle: !hubStore.approvals.isEmpty
                ? "Waiting for Stage 04 approval before closing"
                : (finishEvents.first?.summary ?? "No handoff or completion recorded"),
            inspectorDescription: !hubStore.approvals.isEmpty
                ? "Approve or reject the pending gate in Stage 04 to proceed."
                : (finishEvents.isEmpty ? "Handoffs and completion events close out the pipeline cycle." : "\(finishEvents.count) completion/handoff event\(finishEvents.count == 1 ? "" : "s") logged."),
            actor: finishEvents.first?.actor.nilIfEmpty.map(cleanAgentLabel) ?? "Not assigned",
            footerMeta: finishEvents.first.map { NaradaTimeFormat.human($0.ts) } ?? "Queued",
            timestamp: finishEvents.first?.ts,
            matchingEvents: finishEvents
        )

        return [stage1, stage2, stage3, stage4, stage5]
    }

    // MARK: - Honest Real-Data Waterfall Builder

    private func buildWaterfall() -> TraceWaterfallModel {
        let auditChrono = hubStore.auditEntries.sorted { $0.id < $1.id }.suffix(10)
        let eventsChrono = hubStore.events.sorted { $0.id < $1.id }.suffix(10)
        let pending = hubStore.approvals.first

        // Primary: real AuditEntryDTO rows (real durationMs, bytesIn/Out, tool, actor, ok)
        if !auditChrono.isEmpty {
            let totalDurationMs = max(1, auditChrono.reduce(0) { $0 + max(1, $1.durationMs) })
            let totalBytes = auditChrono.reduce(0) { $0 + $1.bytesIn + $1.bytesOut }
            let extraGateShare: Double = pending != nil ? 0.08 : 0.0
            let usableFraction = 1.0 - extraGateShare

            var cursor = 0.0
            var spans: [TraceSpan] = []

            for (idx, entry) in auditChrono.enumerated() {
                let dur = max(1, entry.durationMs)
                let frac = max(0.02, (Double(dur) / Double(totalDurationMs)) * usableFraction)
                let clampedWidth = min(usableFraction - cursor, frac)
                let isSync = entry.tool.contains("handoff") || entry.tool.contains("sync") || entry.tool.contains("context")
                let tone: TraceSpanTone = !entry.ok ? .error : (isSync ? .sync : .ok)
                let totalEntryBytes = entry.bytesIn + entry.bytesOut

                let metadataDict: [String: Any] = [
                    "tool": entry.tool,
                    "transport": entry.transport,
                    "actor": entry.actor?.nilIfEmpty.map(cleanAgentLabel) ?? "unknown",
                    "ok": entry.ok,
                    "bytes_in": entry.bytesIn,
                    "bytes_out": entry.bytesOut,
                ]
                let inputJson = prettyJSON(metadataDict)

                let matchedEvent = hubStore.events.first { event in
                    if let actor = entry.actor, !actor.isEmpty, event.actor.caseInsensitiveCompare(actor) == .orderedSame {
                        return abs((LeaseFormatter.parse(event.ts)?.timeIntervalSince(LeaseFormatter.parse(entry.ts) ?? .distantPast)) ?? .infinity) < 30
                    }
                    return false
                }
                let outputText: String = {
                    if let err = entry.errorCode, !err.isEmpty { return "Error: \(err)" }
                    if let matchedEvent { return matchedEvent.summary }
                    return "ok=\(entry.ok) · recorded at \(NaradaTimeFormat.human(entry.ts))"
                }()

                spans.append(TraceSpan(
                    id: "audit_\(entry.id)",
                    name: entry.tool,
                    actor: cleanAgentLabel(entry.actor?.nilIfEmpty ?? entry.transport),
                    tone: tone,
                    isRoot: idx == 0,
                    startFraction: cursor,
                    widthFraction: max(0.02, clampedWidth),
                    durationLabel: formatDurationMs(entry.durationMs),
                    secondaryMetric: formatBytes(totalEntryBytes),
                    idMetadata: "audit_id: #\(entry.id) · parent: none (not emitted)",
                    inputLabel: "Audit metadata (args omitted by bridge)",
                    inputText: inputJson,
                    outputLabel: "Outcome & correlated event",
                    outputText: outputText,
                    metricsFooter: "Duration: \(formatDurationMs(entry.durationMs)) · \(formatBytes(totalEntryBytes))"
                ))
                cursor = min(usableFraction, cursor + frac)
            }

            if let pending {
                spans.append(TraceSpan(
                    id: "gate_\(pending.id)",
                    name: "approval_gate",
                    actor: cleanAgentLabel(pending.agent),
                    tone: .paused,
                    isRoot: false,
                    startFraction: max(0, 1.0 - 0.06),
                    widthFraction: 0.06,
                    durationLabel: "Waiting",
                    secondaryMetric: "gate",
                    idMetadata: "approval_id: \(pending.id) · status: \(pending.status)",
                    inputLabel: "Approval request",
                    inputText: pending.diff?.nilIfEmpty ?? pending.summary,
                    outputLabel: "Gate status",
                    outputText: "Paused awaiting operator approval · \(pending.summary)",
                    metricsFooter: "Status: pending · \(pending.ts.map { NaradaTimeFormat.human($0) } ?? "active")"
                ))
            }

            let syncEntry = auditChrono.last { $0.tool.contains("handoff") || $0.tool.contains("sync") || $0.tool.contains("context") }
            return TraceWaterfallModel(
                source: .auditAndEvents,
                runLabel: hubStore.tasks.first(where: { $0.status == "claimed" })?.id ?? "audit",
                spans: spans,
                totalDurationLabel: formatDurationMs(totalDurationMs),
                totalSecondaryLabel: formatBytes(totalBytes),
                rulerLabels: buildRuler(totalSeconds: Double(totalDurationMs) / 1000.0),
                syncLatencyLabel: syncEntry.map { "Sync · \(formatDurationMs($0.durationMs))" }
            )
        }

        // Secondary: real StoreEvent timeline (no fabricated durations/tokens!)
        if !eventsChrono.isEmpty {
            let parsedTimes = eventsChrono.compactMap { LeaseFormatter.parse($0.ts) }
            let minTime = parsedTimes.min()
            let maxTime = parsedTimes.max()
            let spanSeconds = max(1.0, (minTime != nil && maxTime != nil) ? maxTime!.timeIntervalSince(minTime!) : 1.0)
            let count = max(1, eventsChrono.count)

            var spans: [TraceSpan] = []
            for (idx, event) in eventsChrono.enumerated() {
                let startFrac: Double
                if let minTime, let t = LeaseFormatter.parse(event.ts), maxTime != minTime {
                    startFrac = max(0, min(0.92, t.timeIntervalSince(minTime) / spanSeconds * 0.92))
                } else {
                    startFrac = Double(idx) / Double(count) * 0.92
                }
                let isHandoff = event.type == "handoff"
                let isFail = event.type == "goal_check" && (event.payload?["passed"]?.boolValue == false || event.summary.lowercased().contains("fail"))
                let isApproval = event.type.contains("approval")
                let tone: TraceSpanTone = isFail ? .error : (isHandoff ? .sync : (isApproval ? .paused : .recorded))

                let payloadText = formatJSONValue(event.payload) ?? "{\"note\": \"No payload JSON attached to this event\"}"

                spans.append(TraceSpan(
                    id: "event_\(event.id)",
                    name: event.type,
                    actor: cleanAgentLabel(event.actor.nilIfEmpty ?? "unknown"),
                    tone: tone,
                    isRoot: idx == 0,
                    startFraction: startFrac,
                    widthFraction: 0.06,
                    durationLabel: NaradaTimeFormat.human(event.ts),
                    secondaryMetric: "#\(event.id)",
                    idMetadata: "event_id: #\(event.id) · parent: none (not emitted)",
                    inputLabel: "Event payload JSON",
                    inputText: payloadText,
                    outputLabel: "Event summary",
                    outputText: event.summary.isEmpty ? "(no summary)" : event.summary,
                    metricsFooter: "Recorded: \(NaradaTimeFormat.human(event.ts))"
                ))
            }

            if let pending {
                spans.append(TraceSpan(
                    id: "gate_\(pending.id)",
                    name: "approval_gate",
                    actor: cleanAgentLabel(pending.agent),
                    tone: .paused,
                    isRoot: false,
                    startFraction: 0.94,
                    widthFraction: 0.06,
                    durationLabel: "Waiting",
                    secondaryMetric: "gate",
                    idMetadata: "approval_id: \(pending.id) · status: \(pending.status)",
                    inputLabel: "Approval request",
                    inputText: pending.diff?.nilIfEmpty ?? pending.summary,
                    outputLabel: "Gate status",
                    outputText: "Paused awaiting operator approval · \(pending.summary)",
                    metricsFooter: "Status: pending"
                ))
            }

            return TraceWaterfallModel(
                source: .eventsOnly,
                runLabel: hubStore.tasks.first(where: { $0.status == "claimed" })?.id ?? "events",
                spans: spans,
                totalDurationLabel: formatDurationSeconds(spanSeconds),
                totalSecondaryLabel: "",
                rulerLabels: buildRuler(totalSeconds: spanSeconds),
                syncLatencyLabel: nil
            )
        }

        // Tertiary: approval gate only
        if let pending {
            let gate = TraceSpan(
                id: "gate_\(pending.id)",
                name: "approval_gate",
                actor: cleanAgentLabel(pending.agent),
                tone: .paused,
                isRoot: true,
                startFraction: 0,
                widthFraction: 0.12,
                durationLabel: "Waiting",
                secondaryMetric: "gate",
                idMetadata: "approval_id: \(pending.id) · status: \(pending.status)",
                inputLabel: "Approval request",
                inputText: pending.diff?.nilIfEmpty ?? pending.summary,
                outputLabel: "Gate status",
                outputText: "Paused awaiting operator approval · \(pending.summary)",
                metricsFooter: "Status: pending"
            )
            return TraceWaterfallModel(
                source: .approvalOnly,
                runLabel: nil,
                spans: [gate],
                totalDurationLabel: "Paused",
                totalSecondaryLabel: "",
                rulerLabels: ["0s", "—", "—", "Paused"],
                syncLatencyLabel: nil
            )
        }

        return TraceWaterfallModel(
            source: .empty,
            runLabel: nil,
            spans: [],
            totalDurationLabel: "0s",
            totalSecondaryLabel: "",
            rulerLabels: ["0s", "—", "—", "—"],
            syncLatencyLabel: nil
        )
    }

    private func buildRuler(totalSeconds: Double) -> [String] {
        let s = max(0.001, totalSeconds)
        return [
            "0s",
            formatDurationSeconds(s * 0.25),
            formatDurationSeconds(s * 0.5),
            formatDurationSeconds(s),
        ]
    }

    private func formatDurationMs(_ ms: Int) -> String {
        if ms < 1000 { return "\(ms)ms" }
        return formatDurationSeconds(Double(ms) / 1000.0)
    }

    private func formatDurationSeconds(_ seconds: Double) -> String {
        if seconds < 1 { return "\(Int((seconds * 1000).rounded()))ms" }
        if seconds < 60 { return String(format: "%.1fs", seconds) }
        let total = Int(seconds.rounded())
        let m = total / 60
        let s = total % 60
        return "\(m)m \(s)s"
    }

    private func formatBytes(_ bytes: Int) -> String {
        if bytes <= 0 { return "0B" }
        if bytes < 1024 { return "\(bytes)B" }
        return String(format: "%.1fKB", Double(bytes) / 1024.0)
    }

    private func prettyJSON(_ dict: [String: Any]) -> String {
        guard JSONSerialization.isValidJSONObject(dict),
              let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    private func formatJSONValue(_ value: JSONValue?) -> String? {
        guard let value else { return nil }
        guard let data = try? JSONEncoder().encode(value),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: pretty, encoding: .utf8) else {
            return nil
        }
        return str
    }

    private func cleanAgentLabel(_ raw: String) -> String {
        let stripped = raw
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? "unknown" : stripped
    }

    private func resolveHandoffTarget(from event: StoreEvent) -> String {
        if let explicit = event.payload?["to"]?.stringValue, !explicit.isEmpty { return explicit }
        if let explicit = event.payload?["to_agent"]?.stringValue, !explicit.isEmpty { return explicit }
        if let explicit = event.payload?["target"]?.stringValue, !explicit.isEmpty { return explicit }
        let summary = event.summary
        if let range = summary.range(of: #"(?i)\bto\s+([a-zA-Z0-9._-]+)"#, options: .regularExpression) {
            let parts = String(summary[range]).split(separator: " ", maxSplits: 1)
            if parts.count == 2 { return String(parts[1]) }
        }
        return "next agent"
    }
}

private extension String {
    var nilIfEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
