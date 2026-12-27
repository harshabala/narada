import AppKit
import SwiftUI

private enum DigestSubMode: String, CaseIterable, Identifiable {
    case summary = "Morning summary"
    case map = "Resonance map"
    var id: String { rawValue }
}

private enum DigestWindow: String, CaseIterable, Identifiable {
    case day = "Last 24h"
    case week = "Last 7 days"
    var id: String { rawValue }

    var seconds: TimeInterval {
        switch self {
        case .day: return 24 * 3600
        case .week: return 7 * 24 * 3600
        }
    }

    var shortLabel: String {
        switch self {
        case .day: return "24h"
        case .week: return "7d"
        }
    }
}

private struct ProjectDigestSummary: Identifiable {
    let project: ProjectItem
    let windowEvents: [StoreEvent]
    let handoffCount: Int
    let completedCount: Int
    let actors: [String]
    let hasPendingApproval: Bool
    let isStaleHandoff: Bool
    let isRunning: Bool
    let needsAttention: Bool

    var id: String { project.id }
}

struct MorningSummaryView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore

    @State private var subMode: DigestSubMode = .summary
    @State private var window: DigestWindow = .day
    @State private var copiedDigest = false
    @State private var recipeRuns: [RecipeRunDTO] = []

    private var allEvents: [StoreEvent] {
        ResonanceGraphBuilder.mergedEvents(
            globalEvents: hubStore.globalEvents,
            projectEvents: hubStore.events
        )
    }

    private var windowEvents: [StoreEvent] {
        let now = Date()
        return allEvents.filter { event in
            guard let date = LeaseFormatter.parse(event.ts) else { return false }
            return now.timeIntervalSince(date) <= window.seconds
        }
    }

    private var pendingApprovals: [ApprovalDTO] {
        projectStore.pendingApprovals.filter { $0.status == "pending" }
    }

    private var handoffEventsInWindow: [StoreEvent] {
        windowEvents.filter { $0.type.lowercased().contains("handoff") }
    }

    private var staleProjectCount: Int {
        projectStore.projects.filter(\.staleHandoff).count
    }

    private var projectSummaries: [ProjectDigestSummary] {
        var eventsByProject: [String: [StoreEvent]] = [:]
        for event in windowEvents {
            eventsByProject[event.project.lowercased(), default: []].append(event)
        }

        return projectStore.projects.map { project in
            let evts = (eventsByProject[project.name.lowercased()] ?? []).sorted { $0.id > $1.id }
            let handoffs = evts.filter { $0.type.lowercased().contains("handoff") }.count
            let completed = evts.filter {
                let t = $0.type.lowercased()
                return t == "task_completed" || t == "done" || t == "completed"
            }.count
            var seenActors = Set<String>()
            var orderedActors: [String] = []
            for e in evts {
                let label = ResonanceGraphBuilder.normalizeTool(from: e.actor)?.label ?? e.actor
                if !label.isEmpty && seenActors.insert(label).inserted {
                    orderedActors.append(label)
                }
            }
            let hasApproval = project.pendingApprovalId != nil
                || pendingApprovals.contains(where: { $0.project.caseInsensitiveCompare(project.name) == .orderedSame })

            return ProjectDigestSummary(
                project: project,
                windowEvents: evts,
                handoffCount: handoffs,
                completedCount: completed,
                actors: orderedActors,
                hasPendingApproval: hasApproval,
                isStaleHandoff: project.staleHandoff,
                isRunning: projectStore.isExecutorRunning(for: project),
                needsAttention: projectStore.needsAttentionEffective(project)
            )
        }
        .sorted { lhs, rhs in
            if lhs.needsAttention != rhs.needsAttention { return lhs.needsAttention }
            if lhs.windowEvents.count != rhs.windowEvents.count { return lhs.windowEvents.count > rhs.windowEvents.count }
            return lhs.project.name.localizedCaseInsensitiveCompare(rhs.project.name) == .orderedAscending
        }
    }

    private var activeProjectCount: Int {
        Set(windowEvents.map { $0.project.lowercased() }).count
    }

    private var runningRecipeCount: Int {
        recipeRuns.filter { $0.ended_ts == nil && $0.outcome.lowercased() != "done" }.count
    }

    private var generatedDigestText: String {
        let df = DateFormatter()
        df.dateFormat = "EEE MMM d"
        let headerDate = df.string(from: Date())
        var lines: [String] = []
        lines.append("NARADA DIGEST — \(headerDate) (\(window.rawValue))")
        var summaryParts = [
            "Events: \(windowEvents.count)",
            "Active projects: \(activeProjectCount)",
            "Approvals waiting: \(pendingApprovals.count)",
            "Handoffs: \(handoffEventsInWindow.count)",
            "Stale >48h: \(staleProjectCount)",
        ]
        if !recipeRuns.isEmpty {
            summaryParts.append("Recipes: \(recipeRuns.count)\(runningRecipeCount > 0 ? " (\(runningRecipeCount) open)" : "")")
        }
        lines.append(summaryParts.joined(separator: " | "))
        lines.append("")

        let activeSummaries = projectSummaries.filter {
            !$0.windowEvents.isEmpty || $0.hasPendingApproval || $0.isStaleHandoff || $0.isRunning
        }

        if activeSummaries.isEmpty {
            lines.append("No project activity recorded in the last \(window.shortLabel).")
            return lines.joined(separator: "\n")
        }

        for item in activeSummaries.prefix(6) {
            let actorSuffix = item.actors.isEmpty ? "" : " · \(item.actors.joined(separator: ", "))"
            var flags: [String] = []
            if item.hasPendingApproval { flags.append("approval waiting") }
            if item.isStaleHandoff { flags.append("stale >48h") }
            if item.isRunning { flags.append("running") }
            let flagText = flags.isEmpty ? "" : " [\(flags.joined(separator: ", "))]"
            lines.append("[\(item.project.name)] \(item.windowEvents.count) event\(item.windowEvents.count == 1 ? "" : "s")\(actorSuffix)\(flagText)")
            for event in item.windowEvents.prefix(2) {
                lines.append("  - \(event.type): \(event.summary) (\(NaradaTimeFormat.human(event.ts)))")
            }
            lines.append("")
        }

        if let nextApproval = pendingApprovals.first {
            lines.append("Next step: Review pending approval on \(nextApproval.project) — \(nextApproval.summary)")
        } else if let stale = projectSummaries.first(where: \.isStaleHandoff) {
            lines.append("Next step: Check stale >48h handoff on \(stale.project.name).")
        } else {
            lines.append("Next step: All projects are clear of pending approvals.")
        }

        return lines.joined(separator: "\n")
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            NaradaHairline(subtle: false)

            if subMode == .map {
                ResonanceMapView(
                    projectStore: projectStore,
                    hubStore: hubStore,
                    showsHeader: true,
                    isCompact: false
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        kpiRow

                        if allEvents.isEmpty && pendingApprovals.isEmpty {
                            honestEmptyState
                        } else {
                            // Hero Resonance Map Band (matches MorningSummary.html)
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .center, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Kartal Resonance Constellation")
                                            .font(NaradaType.sectionLarge)
                                            .foregroundStyle(NaradaTheme.ink)
                                        Text("Live links across AI tools, handoffs, and approval gates.")
                                            .font(NaradaType.meta)
                                            .foregroundStyle(NaradaTheme.muted)
                                    }
                                    Spacer()
                                }

                                ResonanceMapView(
                                    projectStore: projectStore,
                                    hubStore: hubStore,
                                    showsHeader: false,
                                    isCompact: true,
                                    onExpandRequested: {
                                        withAnimation(Motion.animation(.state)) {
                                            subMode = .map
                                        }
                                    }
                                )
                            }

                            // Plain-English Daily Digest block
                            digestTextCard

                            // Per-project breakdown cards
                            projectBreakdownSection
                        }
                    }
                    .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                    .padding(.vertical, 22)
                    .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(NaradaTheme.canvas)
        .onAppear {
            refreshDigestData()
        }
    }

    private func refreshDigestData() {
        Task {
            async let logs: Void = hubStore.refreshGlobalLogs()
            async let approvals: Void = projectStore.refreshApprovals()
            async let runsResp = try? hubStore.client.recipeRuns(project: nil)
            let (_, _, runs) = await (logs, approvals, runsResp)
            recipeRuns = runs?.runs ?? []
        }
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("Digest")
                        .font(NaradaType.windowTitle)
                        .tracking(NaradaType.windowTitleTracking)
                        .foregroundStyle(NaradaTheme.ink)
                        .accessibilityAddTraits(.isHeader)

                    Text("/")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)

                    Text(window.rawValue)
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.body)
                        .lineLimit(1)
                        .fixedSize()
                }

                Text("Local events, approvals, and tracked projects.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                // Sub-mode switcher: Morning summary vs Resonance map
                HStack(spacing: 2) {
                    ForEach(DigestSubMode.allCases) { mode in
                        let active = subMode == mode
                        Button {
                            NaradaSound.shared.play(.select)
                            withAnimation(Motion.animation(.state)) {
                                subMode = mode
                            }
                        } label: {
                            Text(mode.rawValue)
                                .font(NaradaType.legend)
                                .foregroundStyle(active ? NaradaTheme.ink : NaradaTheme.muted)
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .fill(active ? NaradaTheme.canvasSoft : Color.clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .strokeBorder(active ? NaradaTheme.adaptiveHairlineStrong : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(TactileButtonStyle(scale: 0.97))
                        .accessibilityAddTraits(active ? [.isSelected] : [])
                    }
                }
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .fill(NaradaTheme.chrome)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                )

                if subMode == .summary {
                    HStack(spacing: 2) {
                        ForEach(DigestWindow.allCases) { w in
                            let active = window == w
                            Button {
                                NaradaSound.shared.play(.select)
                                withAnimation(Motion.animation(.micro)) {
                                    window = w
                                }
                            } label: {
                                Text(w.shortLabel)
                                    .font(NaradaType.legend)
                                    .monospacedDigit()
                                    .foregroundStyle(active ? NaradaTheme.ink : NaradaTheme.muted)
                                    .padding(.horizontal, 8)
                                    .frame(height: 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                            .fill(active ? NaradaTheme.canvasSoft : Color.clear)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                            .fill(NaradaTheme.chrome)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )

                    Button {
                        NSPasteboard.copyText(generatedDigestText)
                        NaradaSound.shared.play(.copy)
                        withAnimation(Motion.micro) { copiedDigest = true }
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            withAnimation(Motion.micro) { copiedDigest = false }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            NaradaIcon(copiedDigest ? .check : .copy, size: NaradaIconSize.small)
                            Text(copiedDigest ? "Copied" : "Copy digest")
                                .font(NaradaType.chrome)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: NaradaTheme.buttonHeight)
                    }
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                }

                Button {
                    NaradaSound.shared.play(.select)
                    refreshDigestData()
                } label: {
                    HStack(spacing: 5) {
                        NaradaIcon(.arrowsClockwise, size: NaradaIconSize.small)
                            .rotationEffect(.degrees(hubStore.isLoadingLogs && !Motion.reduce ? 360 : 0))
                            .animation(
                                hubStore.isLoadingLogs && !Motion.reduce
                                    ? .linear(duration: 0.7).repeatForever(autoreverses: false)
                                    : .default,
                                value: hubStore.isLoadingLogs
                            )
                        Text("Refresh")
                            .font(NaradaType.chrome)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: NaradaTheme.buttonHeight)
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))
                .disabled(hubStore.isLoadingLogs)
            }
            .fixedSize()
        }
        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        .padding(.vertical, 16)
        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 4 Real-Data KPIs

    private var kpiRow: some View {
        let approvalCount = pendingApprovals.count
        let runningCount = projectStore.projects.filter { projectStore.isExecutorRunning(for: $0) }.count
        let staleCount = staleProjectCount

        return HStack(spacing: 14) {
            kpiCard(
                label: "Events (\(window.shortLabel))",
                value: "\(windowEvents.count)",
                valueColor: NaradaTheme.ink,
                subtext: "\(activeProjectCount) active project\(activeProjectCount == 1 ? "" : "s")"
            )
            kpiCard(
                label: "Waiting on you",
                value: "\(approvalCount)",
                valueColor: approvalCount > 0 ? NaradaTheme.warning : NaradaTheme.success,
                subtext: approvalCount > 0 ? "Pending approval\(approvalCount == 1 ? "" : "s")" : "No approvals waiting"
            )
            kpiCard(
                label: "Handoffs",
                value: "\(handoffEventsInWindow.count)",
                valueColor: staleCount > 0 ? NaradaTheme.warning : NaradaTheme.ink,
                subtext: staleCount > 0 ? "\(staleCount) stale >48h" : "None stale >48h"
            )
            kpiCard(
                label: "Tracked projects",
                value: "\(projectStore.projects.count)",
                valueColor: NaradaTheme.ink,
                subtext: runningCount > 0 ? "\(runningCount) running now" : (runningRecipeCount > 0 ? "\(runningRecipeCount) open recipe\(runningRecipeCount == 1 ? "" : "s")" : (projectStore.isBridgeRunning ? "Local sync online" : "Local sync paused"))
            )
        }
    }

    private func kpiCard(label: String, value: String, valueColor: Color, subtext: String) -> some View {
        NaradaHairlineCard(padding: 15, cornerRadius: NaradaTheme.radiusChrome) {
            VStack(alignment: .leading, spacing: 5) {
                Text(label)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)

                Text(value)
                    .font(NaradaType.readout(22))
                    .foregroundStyle(valueColor)

                Text(subtext)
                    .font(NaradaType.meta)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.body)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Plain-English Digest Card

    private var digestTextCard: some View {
        let linesCount = generatedDigestText.components(separatedBy: "\n").count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Daily Digest")
                    .font(NaradaType.sectionLarge)
                    .foregroundStyle(NaradaTheme.ink)
                Text("\(linesCount) lines")
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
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
                Spacer()
                Text("Plain-English local summary")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            NaradaHairline(subtle: false)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(generatedDigestText)
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.body)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .padding(18)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NaradaTheme.chrome.opacity(0.6))
        }
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusChrome,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }

    // MARK: - Project Breakdown Section

    private var projectBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            NaradaQuietSectionHeader(
                title: "Project Breakdown",
                count: projectSummaries.count,
                caption: "Click any project to open its Live workspace."
            )

            if projectSummaries.isEmpty {
                NaradaHairlineCard(padding: 20, cornerRadius: NaradaTheme.radiusChrome) {
                    Text("No projects registered yet.")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                }
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(minimum: 260), spacing: 14, alignment: .top),
                        GridItem(.flexible(minimum: 260), spacing: 14, alignment: .top),
                    ],
                    spacing: 14
                ) {
                    ForEach(projectSummaries) { item in
                        projectCard(item)
                    }
                }
            }
        }
    }

    private func projectCard(_ item: ProjectDigestSummary) -> some View {
        let dotColor: Color = {
            if item.hasPendingApproval || item.needsAttention { return NaradaTheme.warning }
            if item.isRunning { return NaradaTheme.accent }
            if item.project.status == .completed { return NaradaTheme.success }
            if !item.windowEvents.isEmpty { return NaradaTheme.accent }
            return NaradaTheme.muted
        }()

        return Button {
            NaradaSound.shared.play(.select)
            hubStore.select(project: item.project.name)
            hubStore.selectWorkspaceTab(.live)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)

                    Text(item.project.name)
                        .font(NaradaType.sectionLarge)
                        .foregroundStyle(NaradaTheme.ink)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text("\(item.windowEvents.count) event\(item.windowEvents.count == 1 ? "" : "s")")
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                }

                if item.windowEvents.isEmpty {
                    Text(item.project.activeFocus.isEmpty ? "No events recorded in the last \(window.shortLabel)." : item.project.activeFocus)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(item.windowEvents.prefix(2)) { event in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("•")
                                    .foregroundStyle(NaradaTheme.muted)
                                Text(event.summary)
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.body)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength: 4)
                                Text(NaradaTimeFormat.human(event.ts))
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                        }
                    }
                }

                HStack(spacing: 10) {
                    if item.hasPendingApproval {
                        Text("Approval waiting")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.warning)
                    } else if item.isStaleHandoff {
                        Text("Stale >48h handoff")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.warning)
                    } else if !item.actors.isEmpty {
                        Text(item.actors.joined(separator: " · "))
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.muted)
                            .lineLimit(1)
                    } else {
                        Text(item.project.status.label)
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 3) {
                        Text("Open Live")
                            .font(NaradaType.legend)
                        NaradaIcon(.arrowRight, size: NaradaIconSize.small)
                    }
                    .foregroundStyle(NaradaTheme.accent)
                }
                .padding(.top, 2)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .naradaSquircle(
                cornerRadius: NaradaTheme.radiusChrome,
                fill: NaradaTheme.canvasCard,
                strokeColor: item.hasPendingApproval ? NaradaTheme.warning.opacity(0.45) : NaradaTheme.adaptiveHairline,
                litTop: true
            )
        }
        .buttonStyle(TactileButtonStyle(scale: 0.99))
        .accessibilityLabel("\(item.project.name), \(item.windowEvents.count) events")
    }

    // MARK: - Honest Empty State

    private var honestEmptyState: some View {
        NaradaHairlineCard(padding: 40, cornerRadius: NaradaTheme.radiusChrome) {
            VStack(spacing: 14) {
                KartalHarmonicEmblem(size: 52, tint: NaradaTheme.accent)

                Text("No recent activity recorded yet")
                    .font(NaradaType.sectionLarge)
                    .foregroundStyle(NaradaTheme.ink)

                Text("Events, handoffs, and approvals will appear here automatically once an AI tool syncs with Narada.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)

                HStack(spacing: 10) {
                    Button {
                        NaradaSound.shared.play(.select)
                        Task {
                            await hubStore.refreshGlobalLogs()
                            await projectStore.refreshApprovals()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            NaradaIcon(.arrowsClockwise, size: NaradaIconSize.small)
                            Text("Refresh")
                                .font(NaradaType.chrome)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: NaradaTheme.buttonHeight)
                    }
                    .buttonStyle(NaradaActionStyle(kind: .secondary))

                    Button {
                        NaradaSound.shared.play(.select)
                        withAnimation(Motion.animation(.state)) {
                            subMode = .map
                        }
                    } label: {
                        HStack(spacing: 5) {
                            NaradaIcon(.shareNetwork, size: NaradaIconSize.small)
                            Text("View Resonance map")
                                .font(NaradaType.chrome)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: NaradaTheme.buttonHeight)
                    }
                    .buttonStyle(NaradaActionStyle(kind: .ghost))
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
        }
    }
}
