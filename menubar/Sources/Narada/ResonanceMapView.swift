import AppKit
import SwiftUI

// MARK: - Resonance Data Model (100% derived from real local store & events)

enum ResonanceFilter: String, CaseIterable, Identifiable {
    case all = "All threads"
    case handoff = "Handoffs"
    case approval = "Approvals"
    case stale = "Stale >48h"

    var id: String { rawValue }
}

enum ResonanceThreadKind: String, Equatable {
    case active
    case handoff
    case completed
    case approval
    case stale
}

struct ResonanceToolNode: Identifiable, Equatable {
    let id: String
    let label: String
    let monogram: String
    let isHistorical: Bool
    let eventCount: Int
    let latestEventAt: Date?
    let hasPendingApproval: Bool
    let hasActiveActivity: Bool
    let transportHint: String
}

struct ResonanceProjectNode: Identifiable, Equatable {
    let id: String
    let name: String
    let status: ProjectStatus
    let needsAttention: Bool
    let hasPendingApproval: Bool
    let isExecutorRunning: Bool
    let staleHandoff: Bool
    let handoffTarget: String?
    let activeFocus: String
    let eventCount: Int
    let latestEventAt: Date?
}

struct ResonanceThread: Identifiable, Equatable {
    let id: String
    let toolId: String
    let toolLabel: String
    let projectName: String
    let kind: ResonanceThreadKind
    let eventCount: Int
    let latestEvent: StoreEvent?
    let latestEventAt: Date?
    let isStaleHandoff: Bool
    let hasPendingApproval: Bool
    let events: [StoreEvent]

    var strokeWidth: CGFloat {
        let base = 1.6 + log2(Double(max(1, eventCount)) + 1.0) * 0.78
        return CGFloat(min(4.0, max(1.6, base)))
    }
}

enum ResonanceSelection: Equatable {
    case thread(String)
    case tool(String)
    case project(String)
}

enum ResonanceGraphBuilder {
    static let staleThresholdSeconds: TimeInterval = 48 * 3600

    static func normalizeTool(from rawActor: String) -> (id: String, label: String, monogram: String, isLegacyCodex: Bool)? {
        let lower = rawActor.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }
        if lower.contains("claude") || lower == "cc" {
            return ("claude", "Claude Code", "CC", false)
        }
        if lower.contains("grok") || lower == "gk" {
            return ("grok", "Grok", "GK", false)
        }
        if lower.contains("antigravity") || lower == "agy" || lower == "ag" || lower.contains("gemini") {
            return ("antigravity", "Antigravity", "AG", false)
        }
        if lower.contains("codex") {
            return ("codex", "Codex", "CX", true)
        }
        if lower == "human" || lower == "user" || lower == "system" || lower == "narada" || lower == "supervisor" {
            return nil
        }
        let cleaned = rawActor.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = String(cleaned.prefix(2)).uppercased()
        return (lower, cleaned, prefix.isEmpty ? "AI" : prefix, false)
    }

    static func mergedEvents(globalEvents: [StoreEvent], projectEvents: [StoreEvent]) -> [StoreEvent] {
        var seen = Set<Int>()
        var combined: [StoreEvent] = []
        for event in globalEvents + projectEvents {
            if seen.insert(event.id).inserted {
                combined.append(event)
            }
        }
        return combined.sorted { $0.id > $1.id }
    }

    @MainActor
    static func build(
        projects: [ProjectItem],
        events: [StoreEvent],
        pendingApprovals: [ApprovalDTO],
        needsAttention: (ProjectItem) -> Bool,
        isRunning: (ProjectItem) -> Bool,
        now: Date = Date()
    ) -> (tools: [ResonanceToolNode], projects: [ResonanceProjectNode], threads: [ResonanceThread]) {
        // Canonical active AI tools (Codex is intentionally excluded from active rings)
        let canonicalActive: [(id: String, label: String, monogram: String, transport: String)] = [
            ("claude", "Claude Code", "CC", "MCP · Local"),
            ("grok", "Grok", "GK", "HTTP · Local"),
            ("antigravity", "Antigravity", "AG", "MCP · Local"),
        ]

        var toolOrder: [String] = canonicalActive.map(\.id)
        var toolMeta: [String: (label: String, monogram: String, isHistorical: Bool, transport: String)] = [:]
        for item in canonicalActive {
            toolMeta[item.id] = (item.label, item.monogram, false, item.transport)
        }

        // Index events by (toolId, projectName)
        var grouped: [String: [StoreEvent]] = [:]
        var toolEventCounts: [String: Int] = [:]
        var toolLatest: [String: Date] = [:]
        var projectEventCounts: [String: Int] = [:]
        var projectLatest: [String: Date] = [:]
        var eventProjectNames: [String] = []
        var eventProjectSet = Set<String>()

        for event in events {
            let proj = event.project.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !proj.isEmpty else { continue }
            if eventProjectSet.insert(proj.lowercased()).inserted {
                eventProjectNames.append(proj)
            }
            projectEventCounts[proj.lowercased(), default: 0] += 1
            if let date = LeaseFormatter.parse(event.ts) {
                if let existing = projectLatest[proj.lowercased()] {
                    if date > existing { projectLatest[proj.lowercased()] = date }
                } else {
                    projectLatest[proj.lowercased()] = date
                }
            }

            if let tool = normalizeTool(from: event.actor) {
                if toolMeta[tool.id] == nil {
                    toolMeta[tool.id] = (tool.label, tool.monogram, tool.isLegacyCodex, "Historical")
                    toolOrder.append(tool.id)
                }
                toolEventCounts[tool.id, default: 0] += 1
                if let date = LeaseFormatter.parse(event.ts) {
                    if let existing = toolLatest[tool.id] {
                        if date > existing { toolLatest[tool.id] = date }
                    } else {
                        toolLatest[tool.id] = date
                    }
                }
                let key = "\(tool.id)||\(proj.lowercased())"
                grouped[key, default: []].append(event)
            }
        }

        // Build project nodes from real tracked projects (plus any orphaned event projects)
        var projectByLower: [String: ProjectItem] = [:]
        for p in projects {
            projectByLower[p.name.lowercased()] = p
        }

        var pendingByProjectLower: [String: [ApprovalDTO]] = [:]
        for approval in pendingApprovals where approval.status == "pending" {
            pendingByProjectLower[approval.project.lowercased(), default: []].append(approval)
        }

        var projectNodes: [ResonanceProjectNode] = projects.map { project in
            let key = project.name.lowercased()
            let hasApproval = project.pendingApprovalId != nil || !(pendingByProjectLower[key] ?? []).isEmpty
            let fallbackDate = parseTimestamp(project.lastUpdated)
            let latest = projectLatest[key] ?? fallbackDate
            return ResonanceProjectNode(
                id: key,
                name: project.name,
                status: project.status,
                needsAttention: needsAttention(project),
                hasPendingApproval: hasApproval,
                isExecutorRunning: isRunning(project),
                staleHandoff: project.staleHandoff,
                handoffTarget: project.handoffTarget,
                activeFocus: project.activeFocus,
                eventCount: projectEventCounts[key] ?? 0,
                latestEventAt: latest
            )
        }

        for orphan in eventProjectNames where projectByLower[orphan.lowercased()] == nil {
            let key = orphan.lowercased()
            let hasApproval = !(pendingByProjectLower[key] ?? []).isEmpty
            projectNodes.append(
                ResonanceProjectNode(
                    id: key,
                    name: orphan,
                    status: .unknown,
                    needsAttention: hasApproval,
                    hasPendingApproval: hasApproval,
                    isExecutorRunning: false,
                    staleHandoff: false,
                    handoffTarget: nil,
                    activeFocus: "",
                    eventCount: projectEventCounts[key] ?? 0,
                    latestEventAt: projectLatest[key]
                )
            )
        }

        // Sort projects: attention first, then running, then event count, then name
        projectNodes.sort { lhs, rhs in
            if lhs.needsAttention != rhs.needsAttention { return lhs.needsAttention }
            if lhs.isExecutorRunning != rhs.isExecutorRunning { return lhs.isExecutorRunning }
            if lhs.eventCount != rhs.eventCount { return lhs.eventCount > rhs.eventCount }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        // Ensure pending approvals also create an approval thread if no event exists yet
        for approval in pendingApprovals where approval.status == "pending" {
            guard let tool = normalizeTool(from: approval.agent) else { continue }
            if toolMeta[tool.id] == nil {
                toolMeta[tool.id] = (tool.label, tool.monogram, tool.isLegacyCodex, "Historical")
                toolOrder.append(tool.id)
            }
            let key = "\(tool.id)||\(approval.project.lowercased())"
            if grouped[key] == nil {
                grouped[key] = []
            }
        }

        // Ensure stale handoffs / handoffTarget from ProjectItem create visible threads when relevant
        for project in projects {
            if let target = project.handoffTarget,
               let tool = normalizeTool(from: target),
               !tool.isLegacyCodex {
                let key = "\(tool.id)||\(project.name.lowercased())"
                if grouped[key] == nil && project.staleHandoff {
                    grouped[key] = []
                }
            }
        }

        // Build threads
        var threads: [ResonanceThread] = []
        var toolHasApproval = Set<String>()
        var toolHasActive = Set<String>()
        var projectNameByLower: [String: String] = [:]
        for p in projectNodes { projectNameByLower[p.id] = p.name }

        for (key, threadEvents) in grouped {
            let parts = key.components(separatedBy: "||")
            guard parts.count == 2 else { continue }
            let toolId = parts[0]
            let projLower = parts[1]
            guard let meta = toolMeta[toolId],
                  let projectName = projectNameByLower[projLower] else { continue }

            let sortedEvents = threadEvents.sorted { $0.id > $1.id }
            let latest = sortedEvents.first
            let latestDate = latest.flatMap { LeaseFormatter.parse($0.ts) }
                ?? projectNodes.first(where: { $0.id == projLower })?.latestEventAt

            let matchingApprovals = (pendingByProjectLower[projLower] ?? []).filter {
                normalizeTool(from: $0.agent)?.id == toolId
            }
            let projectNode = projectNodes.first(where: { $0.id == projLower })
            let isApproval = !matchingApprovals.isEmpty || (latest?.type.lowercased().contains("approval") == true)

            let isHandoffEvent = latest?.type.lowercased().contains("handoff") == true
            let age = latestDate.map { now.timeIntervalSince($0) } ?? 0
            let isStale = (isHandoffEvent && age >= staleThresholdSeconds)
                || (projectNode?.staleHandoff == true && normalizeTool(from: projectNode?.handoffTarget ?? "")?.id == toolId)

            let isCompleted: Bool = {
                guard let t = latest?.type.lowercased() else { return false }
                if t == "task_completed" || t == "done" || t == "completed" { return true }
                if t == "goal_check", let code = latest?.payload?["exitCode"]?.intValue {
                    return code == 0
                }
                return false
            }()

            let kind: ResonanceThreadKind
            if isApproval {
                kind = .approval
                toolHasApproval.insert(toolId)
            } else if isStale {
                kind = .stale
            } else if isCompleted {
                kind = .completed
            } else if isHandoffEvent {
                kind = .handoff
                toolHasActive.insert(toolId)
            } else {
                kind = .active
                toolHasActive.insert(toolId)
            }

            threads.append(
                ResonanceThread(
                    id: key,
                    toolId: toolId,
                    toolLabel: meta.label,
                    projectName: projectName,
                    kind: kind,
                    eventCount: max(sortedEvents.count, isApproval || isStale ? 1 : 0),
                    latestEvent: latest,
                    latestEventAt: latestDate,
                    isStaleHandoff: isStale,
                    hasPendingApproval: isApproval,
                    events: sortedEvents
                )
            )
        }

        // Order threads deterministically so attention/approvals draw cleanly on top
        threads.sort { lhs, rhs in
            func rank(_ k: ResonanceThreadKind) -> Int {
                switch k {
                case .approval: return 0
                case .stale: return 1
                case .handoff: return 2
                case .active: return 3
                case .completed: return 4
                }
            }
            if rank(lhs.kind) != rank(rhs.kind) { return rank(lhs.kind) < rank(rhs.kind) }
            if lhs.eventCount != rhs.eventCount { return lhs.eventCount > rhs.eventCount }
            return lhs.id < rhs.id
        }

        let toolNodes: [ResonanceToolNode] = toolOrder.compactMap { id in
            guard let meta = toolMeta[id] else { return nil }
            return ResonanceToolNode(
                id: id,
                label: meta.label,
                monogram: meta.monogram,
                isHistorical: meta.isHistorical,
                eventCount: toolEventCounts[id] ?? 0,
                latestEventAt: toolLatest[id],
                hasPendingApproval: toolHasApproval.contains(id),
                hasActiveActivity: toolHasActive.contains(id),
                transportHint: meta.transport
            )
        }

        return (toolNodes, projectNodes, threads)
    }

    static func cubicPoint(p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint, t: CGFloat) -> CGPoint {
        let u = 1 - t
        let tt = t * t
        let uu = u * u
        let uuu = uu * u
        let ttt = tt * t
        return CGPoint(
            x: uuu * p0.x + 3 * uu * t * p1.x + 3 * u * tt * p2.x + ttt * p3.x,
            y: uuu * p0.y + 3 * uu * t * p1.y + 3 * u * tt * p2.y + ttt * p3.y
        )
    }

    static func distanceToCubic(point: CGPoint, p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint) -> CGFloat {
        var best = CGFloat.greatestFiniteMagnitude
        let steps = 24
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let sample = cubicPoint(p0: p0, p1: p1, p2: p2, p3: p3, t: t)
            let d = hypot(point.x - sample.x, point.y - sample.y)
            if d < best { best = d }
        }
        return best
    }

    static func prettyJSON(for event: StoreEvent) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(event),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return "{\"id\":\(event.id),\"type\":\"\(event.type)\",\"project\":\"\(event.project)\",\"actor\":\"\(event.actor)\"}"
    }
}

// MARK: - Full Resonance Map View

struct ResonanceMapView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    var showsHeader: Bool = true
    var isCompact: Bool = false
    var onExpandRequested: (() -> Void)? = nil

    @State private var filter: ResonanceFilter = .all
    @State private var selection: ResonanceSelection? = nil
    @State private var isRawJSONExpanded = false
    @ObservedObject private var a11y = MotionAccessibilityObserver.shared

    private var mergedEvents: [StoreEvent] {
        ResonanceGraphBuilder.mergedEvents(
            globalEvents: hubStore.globalEvents,
            projectEvents: hubStore.events
        )
    }

    private var graph: (tools: [ResonanceToolNode], projects: [ResonanceProjectNode], threads: [ResonanceThread]) {
        ResonanceGraphBuilder.build(
            projects: projectStore.projects,
            events: mergedEvents,
            pendingApprovals: projectStore.pendingApprovals,
            needsAttention: { projectStore.needsAttentionEffective($0) },
            isRunning: { projectStore.isExecutorRunning(for: $0) }
        )
    }

    private var visibleProjects: [ResonanceProjectNode] {
        let all = graph.projects
        if isCompact && all.count > 6 {
            return Array(all.prefix(6))
        }
        return all
    }

    private var activeThreadMatches: (ResonanceThread) -> Bool {
        { thread in
            switch filter {
            case .all: return true
            case .handoff: return thread.kind == .handoff || thread.kind == .stale
            case .approval: return thread.kind == .approval
            case .stale: return thread.kind == .stale
            }
        }
    }

    private var isDimmedThread: (ResonanceThread) -> Bool {
        { thread in
            if !activeThreadMatches(thread) { return true }
            guard let selection else { return false }
            switch selection {
            case .thread(let id): return thread.id != id
            case .tool(let id): return thread.toolId != id
            case .project(let id): return thread.projectName.lowercased() != id
            }
        }
    }

    private var isDimmedTool: (ResonanceToolNode) -> Bool {
        { tool in
            guard let selection else { return false }
            switch selection {
            case .tool(let id): return tool.id != id
            case .thread(let tid):
                return graph.threads.first(where: { $0.id == tid })?.toolId != tool.id
            case .project(let pid):
                return !graph.threads.contains(where: { $0.projectName.lowercased() == pid && $0.toolId == tool.id })
            }
        }
    }

    private var isDimmedProject: (ResonanceProjectNode) -> Bool {
        { project in
            guard let selection else { return false }
            switch selection {
            case .project(let id): return project.id != id
            case .thread(let tid):
                return graph.threads.first(where: { $0.id == tid })?.projectName.lowercased() != project.id
            case .tool(let tid):
                return !graph.threads.contains(where: { $0.toolId == tid && $0.projectName.lowercased() == project.id })
            }
        }
    }

    private var resolvedSelectedThread: ResonanceThread? {
        if let selection {
            switch selection {
            case .thread(let id):
                return graph.threads.first(where: { $0.id == id })
            case .tool(let id):
                return graph.threads.first(where: { $0.toolId == id && activeThreadMatches($0) })
                    ?? graph.threads.first(where: { $0.toolId == id })
            case .project(let id):
                return graph.threads.first(where: { $0.projectName.lowercased() == id && activeThreadMatches($0) })
                    ?? graph.threads.first(where: { $0.projectName.lowercased() == id })
            }
        }
        return graph.threads.first(where: { $0.kind == .approval }) ?? graph.threads.first
    }

    var body: some View {
        let content = VStack(alignment: .leading, spacing: isCompact ? 12 : 16) {
            if !isCompact {
                summaryTiles
            }

            if graph.projects.isEmpty && mergedEvents.isEmpty {
                emptyState
            } else {
                constellationSurface
                if !isCompact {
                    inspectorDrawer
                }
            }
        }

        if isCompact {
            content
        } else {
            VStack(spacing: 0) {
                if showsHeader {
                    headerBar
                    NaradaHairline(subtle: false)
                }

                ScrollView {
                    content
                        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                        .padding(.vertical, 20)
                        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(NaradaTheme.canvas)
            .onAppear {
                if hubStore.globalEvents.isEmpty {
                    Task { await hubStore.refreshGlobalLogs() }
                }
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .fill(NaradaTheme.canvasSoft)
                        .frame(width: 32, height: 32)
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                        )
                    KartalHarmonicEmblem(size: 22, tint: NaradaTheme.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Kartal Resonance Map")
                        .font(NaradaType.windowTitle)
                        .tracking(NaradaType.windowTitleTracking)
                        .foregroundStyle(NaradaTheme.ink)
                        .accessibilityAddTraits(.isHeader)

                    Text("AI tool ↔ project relay constellation from local events, handoffs, and approvals")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            filterPills
        }
        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        .padding(.vertical, 16)
        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var filterPills: some View {
        HStack(spacing: 2) {
            ForEach(ResonanceFilter.allCases) { item in
                let active = filter == item
                Button {
                    NaradaSound.shared.play(.select)
                    withAnimation(Motion.animation(.state)) {
                        filter = item
                        selection = nil
                    }
                } label: {
                    Text(item.rawValue)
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
        .fixedSize()
    }

    // MARK: - 4 Summary Tiles (Real Local Data Only)

    private var summaryTiles: some View {
        let g = graph
        let activeToolsWithEvents = g.tools.filter { !$0.isHistorical && $0.eventCount > 0 }.count
        let activeThreadCount = g.threads.filter { $0.kind != .stale }.count
        let staleThreadCount = g.threads.filter { $0.kind == .stale }.count
        let approvalThreadCount = g.threads.filter { $0.kind == .approval }.count
        let approvalCount = max(
            projectStore.pendingApprovals.filter { $0.status == "pending" }.count,
            max(g.projects.filter(\.hasPendingApproval).count, approvalThreadCount)
        )
        let last24hCount = mergedEvents.filter { event in
            guard let date = LeaseFormatter.parse(event.ts) else { return false }
            return Date().timeIntervalSince(date) <= 24 * 3600
        }.count

        return HStack(spacing: 12) {
            summaryTile(
                label: "Active AI tools",
                value: "\(activeToolsWithEvents)",
                valueColor: NaradaTheme.ink,
                meta: activeToolsWithEvents > 0 ? "Observed in events" : "Claude · Grok · AG"
            )
            summaryTile(
                label: "Relay threads",
                value: "\(g.threads.count)",
                valueColor: NaradaTheme.ink,
                meta: "\(activeThreadCount) active · \(staleThreadCount) stale"
            )
            summaryTile(
                label: "Approval gates",
                value: "\(approvalCount)",
                valueColor: approvalCount > 0 ? NaradaTheme.warning : NaradaTheme.success,
                meta: approvalCount > 0 ? "Waiting on you" : "All clear"
            )
            summaryTile(
                label: "Recorded events",
                value: "\(mergedEvents.count)",
                valueColor: NaradaTheme.ink,
                meta: "\(last24hCount) in last 24h"
            )
        }
    }

    private func summaryTile(label: String, value: String, valueColor: Color, meta: String) -> some View {
        NaradaHairlineCard(padding: 13, cornerRadius: NaradaTheme.radiusChrome) {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)

                Text(value)
                    .font(NaradaType.readout(22))
                    .foregroundStyle(valueColor)
                    .lineLimit(1)

                Text(meta)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Hero Constellation Surface

    private var constellationSurface: some View {
        let g = graph
        let allTools = g.tools
        let maxCompactTools = 6
        let tools = isCompact && allTools.count > maxCompactTools ? Array(allTools.prefix(maxCompactTools)) : allTools
        let hiddenToolCount = max(0, allTools.count - tools.count)
        let shownToolIds = Set(tools.map(\.id))
        let projs = visibleProjects
        let threads = isCompact ? g.threads.filter { shownToolIds.contains($0.toolId) } : g.threads
        let rowCount = max(max(tools.count, projs.count), 3)
        let rowPitch: CGFloat = isCompact ? 62 : 76
        let vPad: CGFloat = isCompact ? 14 : 20
        let canvasHeight: CGFloat = max(isCompact ? 220 : 340, CGFloat(rowCount) * rowPitch)
        let toolCardWidth: CGFloat = isCompact ? 184 : 210
        let projectCardWidth: CGFloat = isCompact ? 184 : 210

        return VStack(spacing: 0) {
            // Legend header bar
            HStack(spacing: 14) {
                legendItem(color: NaradaTheme.accent, label: "Active relay", style: .solid)
                legendItem(color: NaradaTheme.success, label: "Completed", style: .solid)
                legendItem(color: NaradaTheme.warning, label: "Stale >48h", style: .dashed)
                legendItem(color: NaradaTheme.warning, label: "Approval gate", style: .diamond)

                Spacer(minLength: 8)

                if isCompact, let onExpandRequested {
                    Button {
                        NaradaSound.shared.play(.select)
                        onExpandRequested()
                    } label: {
                        HStack(spacing: 4) {
                            Text(hiddenToolCount > 0 ? "+\(hiddenToolCount) more · Expand map" : "Expand map")
                                .font(NaradaType.legend)
                            NaradaIcon(.arrowRight, size: NaradaIconSize.small)
                        }
                        .foregroundStyle(NaradaTheme.accent)
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                } else if selection != nil {
                    Button {
                        NaradaSound.shared.play(.select)
                        withAnimation(Motion.animation(.micro)) { selection = nil }
                    } label: {
                        Text("Clear selection")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.accent)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("Click any thread or node to inspect")
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(NaradaTheme.canvasSoft.opacity(0.55))

            NaradaHairline(subtle: false)

            // Main constellation layout: Left Tools | Center Harmonic Canvas | Right Projects
            HStack(alignment: .center, spacing: 0) {
                // Left Kartal Clapper: AI Tools
                VStack(spacing: isCompact ? 8 : 12) {
                    ForEach(tools) { tool in
                        toolNodeCard(tool: tool, dimmed: isDimmedTool(tool))
                            .frame(maxHeight: .infinity)
                    }
                }
                .frame(width: toolCardWidth)

                // Center Harmonic Threads Canvas (60fps, Reduce Motion aware)
                ResonanceThreadsCanvas(
                    tools: tools,
                    projects: projs,
                    threads: threads,
                    isDimmed: isDimmedThread,
                    selectedThreadId: {
                        if case .thread(let id) = selection { return id }
                        return nil
                    }(),
                    reduceMotion: a11y.reduceMotion || Motion.reduce,
                    isCompact: isCompact,
                    onSelectThread: { thread in
                        NaradaSound.shared.play(.select)
                        withAnimation(Motion.animation(.micro)) {
                            if case .thread(let existing) = selection, existing == thread.id {
                                selection = nil
                            } else {
                                selection = .thread(thread.id)
                            }
                        }
                    }
                )
                .frame(maxWidth: .infinity)

                // Right Kartal Clapper: Projects
                VStack(spacing: isCompact ? 8 : 12) {
                    ForEach(projs) { project in
                        projectNodeCard(project: project, dimmed: isDimmedProject(project))
                            .frame(maxHeight: .infinity)
                    }
                }
                .frame(width: projectCardWidth)
            }
            .frame(height: canvasHeight)
            .padding(vPad)
            .background(NaradaTheme.chrome.opacity(0.45))
            .clipped()
        }
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusChrome,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }

    private enum LegendStyle { case solid, dashed, diamond }

    private func legendItem(color: Color, label: String, style: LegendStyle) -> some View {
        HStack(spacing: 6) {
            switch style {
            case .solid:
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(color)
                    .frame(width: 14, height: 2)
            case .dashed:
                HStack(spacing: 2) {
                    Rectangle().fill(color).frame(width: 5, height: 2)
                    Rectangle().fill(color).frame(width: 5, height: 2)
                }
                .frame(width: 14)
            case .diamond:
                Diamond()
                    .fill(color.opacity(0.25))
                    .overlay(Diamond().stroke(color, lineWidth: 1.5))
                    .frame(width: 9, height: 9)
            }
            Text(label)
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.muted)
                .lineLimit(1)
        }
    }

    private func toolNodeCard(tool: ResonanceToolNode, dimmed: Bool) -> some View {
        let isSelected: Bool = {
            if case .tool(let id) = selection { return id == tool.id }
            return false
        }()
        let borderColor: Color = isSelected
            ? NaradaTheme.accent.opacity(0.75)
            : (tool.hasPendingApproval ? NaradaTheme.warning.opacity(0.55) : NaradaTheme.adaptiveHairline)

        return Button {
            NaradaSound.shared.play(.select)
            withAnimation(Motion.animation(.micro)) {
                selection = isSelected ? nil : .tool(tool.id)
            }
        } label: {
            VStack(alignment: .leading, spacing: isCompact ? 3 : 5) {
                HStack(spacing: 6) {
                    Text(tool.label)
                        .font(.system(size: isCompact ? 12 : 12.5, weight: .semibold))
                        .foregroundStyle(tool.isHistorical ? NaradaTheme.muted : NaradaTheme.ink)
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    Text(tool.isHistorical ? "Past" : tool.monogram)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )
                }

                HStack(spacing: 6) {
                    if tool.hasPendingApproval {
                        Text(isCompact ? "Gate" : "Gate waiting")
                            .foregroundStyle(NaradaTheme.warning)
                            .fixedSize(horizontal: true, vertical: false)
                    } else if tool.eventCount > 0 {
                        Text("\(tool.eventCount) event\(tool.eventCount == 1 ? "" : "s")")
                            .foregroundStyle(tool.isHistorical ? NaradaTheme.muted : NaradaTheme.body)
                            .fixedSize(horizontal: true, vertical: false)
                    } else {
                        Text("Idle")
                            .foregroundStyle(NaradaTheme.muted)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    Spacer(minLength: 2)
                    Text(tool.latestEventAt.map { NaradaTimeFormat.human($0) } ?? "—")
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                }
                .font(NaradaType.mono)
                .monospacedDigit()
                .lineLimit(1)
            }
            .padding(.horizontal, isCompact ? 10 : 12)
            .padding(.vertical, isCompact ? 7 : 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(NaradaTheme.canvasCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(TactileButtonStyle(scale: 0.985))
        .opacity(dimmed ? 0.24 : (tool.isHistorical ? 0.65 : 1.0))
        .animation(Motion.animation(.micro), value: dimmed)
        .accessibilityLabel("\(tool.label), \(tool.eventCount) events")
    }

    private func projectNodeCard(project: ResonanceProjectNode, dimmed: Bool) -> some View {
        let isSelected: Bool = {
            if case .project(let id) = selection { return id == project.id }
            return false
        }()
        let borderColor: Color = isSelected
            ? NaradaTheme.accent.opacity(0.75)
            : (project.hasPendingApproval || project.needsAttention ? NaradaTheme.warning.opacity(0.55) : NaradaTheme.adaptiveHairline)

        let dotColor: Color = {
            if project.hasPendingApproval || project.needsAttention { return NaradaTheme.warning }
            if project.isExecutorRunning { return NaradaTheme.accent }
            if project.status == .completed { return NaradaTheme.success }
            if project.status == .inProgress { return NaradaTheme.accent }
            return NaradaTheme.muted
        }()

        return Button {
            NaradaSound.shared.play(.select)
            withAnimation(Motion.animation(.micro)) {
                selection = isSelected ? nil : .project(project.id)
            }
        } label: {
            VStack(alignment: .leading, spacing: isCompact ? 3 : 5) {
                HStack(spacing: 6) {
                    Text(project.name)
                        .font(.system(size: isCompact ? 12 : 12.5, weight: .semibold))
                        .foregroundStyle(NaradaTheme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4)

                    if project.hasPendingApproval {
                        Diamond()
                            .fill(NaradaTheme.warning.opacity(0.28))
                            .overlay(Diamond().stroke(NaradaTheme.warning, lineWidth: 1.5))
                            .frame(width: 9, height: 9)
                            .accessibilityLabel("Pending approval")
                    } else {
                        Circle()
                            .fill(dotColor)
                            .frame(width: 7, height: 7)
                    }
                }

                HStack(spacing: 6) {
                    if project.hasPendingApproval {
                        Text("Needs approval")
                            .foregroundStyle(NaradaTheme.warning)
                    } else if project.staleHandoff {
                        Text("Stale >48h")
                            .foregroundStyle(NaradaTheme.warning)
                    } else if project.eventCount > 0 {
                        Text("\(project.eventCount) event\(project.eventCount == 1 ? "" : "s")")
                            .foregroundStyle(NaradaTheme.body)
                    } else {
                        Text(project.status.label)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    Spacer(minLength: 2)
                    Text(project.latestEventAt.map { NaradaTimeFormat.human($0) } ?? "—")
                        .foregroundStyle(NaradaTheme.muted)
                }
                .font(NaradaType.mono)
                .monospacedDigit()
                .lineLimit(1)
            }
            .padding(.horizontal, isCompact ? 10 : 12)
            .padding(.vertical, isCompact ? 7 : 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(NaradaTheme.canvasCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(TactileButtonStyle(scale: 0.985))
        .opacity(dimmed ? 0.24 : 1.0)
        .animation(Motion.animation(.micro), value: dimmed)
        .accessibilityLabel("\(project.name), \(project.status.label)")
    }

    // MARK: - Progressive Disclosure Inspection Drawer

    @ViewBuilder
    private var inspectorDrawer: some View {
        if let thread = resolvedSelectedThread {
            threadInspector(thread)
        } else if case .project(let projId) = selection,
                  let proj = graph.projects.first(where: { $0.id == projId }) {
            projectFallbackInspector(proj)
        } else if case .tool(let toolId) = selection,
                  let tool = graph.tools.first(where: { $0.id == toolId }) {
            toolFallbackInspector(tool)
        } else {
            NaradaHairlineCard(padding: 14, cornerRadius: NaradaTheme.radiusChrome) {
                HStack(spacing: 10) {
                    NaradaIcon(.shareNetwork, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.muted)
                    Text("No active relay threads match the current filter. Select a project or tool to inspect.")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                    Spacer()
                }
            }
        }
    }

    private func threadInspector(_ thread: ResonanceThread) -> some View {
        let badgeColor: Color = {
            switch thread.kind {
            case .approval, .stale: return NaradaTheme.warning
            case .completed: return NaradaTheme.success
            case .handoff, .active: return NaradaTheme.accent
            }
        }()

        let statusText: String = {
            switch thread.kind {
            case .approval: return "pending_approval"
            case .stale: return "stale_handoff (>48h)"
            case .completed: return "completed"
            case .handoff: return "handoff"
            case .active: return "active"
            }
        }()

        let matchingAudits = hubStore.auditEntries.filter {
            ($0.project ?? "").caseInsensitiveCompare(thread.projectName) == .orderedSame
        }
        let medianDuration: String = {
            let durations = matchingAudits.map(\.durationMs).sorted()
            guard !durations.isEmpty else { return "—" }
            return "\(durations[durations.count / 2]) ms"
        }()

        return VStack(alignment: .leading, spacing: 0) {
            // Drawer Header
            HStack(alignment: .center, spacing: 10) {
                Text("Selected thread")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                Text("·")
                    .foregroundStyle(NaradaTheme.muted)
                Text("\(thread.toolLabel) ↔ \(thread.projectName)")
                    .font(NaradaType.sectionLarge)
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(1)

                Text(thread.latestEvent.map { "\($0.type) · \(NaradaTimeFormat.human($0.ts))" } ?? statusText)
                    .font(NaradaType.mono)
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(badgeColor.opacity(0.12), in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(badgeColor.opacity(0.28), lineWidth: 1)
                    )
                    .lineLimit(1)

                Spacer(minLength: 8)

                Button {
                    NaradaSound.shared.play(.select)
                    hubStore.select(project: thread.projectName)
                    hubStore.selectWorkspaceTab(thread.hasPendingApproval ? .attention : .live)
                } label: {
                    HStack(spacing: 4) {
                        Text("Open project")
                            .font(NaradaType.chrome)
                        NaradaIcon(.arrowRight, size: NaradaIconSize.small)
                    }
                    .foregroundStyle(NaradaTheme.accent)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            NaradaHairline(subtle: true)

            // 4 honest metadata columns
            HStack(spacing: 16) {
                inspectorField(label: "Events", value: "\(thread.eventCount)", mono: true, color: NaradaTheme.ink)
                inspectorField(label: "Status", value: statusText, mono: true, color: badgeColor)
                inspectorField(label: "Audit median", value: medianDuration, mono: true, color: NaradaTheme.ink)
                inspectorField(
                    label: "Last activity",
                    value: thread.latestEventAt.map { NaradaTimeFormat.human($0) } ?? "—",
                    mono: true,
                    color: NaradaTheme.body
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            // Recent real events list (up to 4)
            if !thread.events.isEmpty {
                NaradaHairline(subtle: true)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(thread.events.prefix(4).enumerated()), id: \.element.id) { idx, event in
                        HStack(spacing: 10) {
                            Text(event.type)
                                .font(NaradaType.mono)
                                .foregroundStyle(event.type.lowercased().contains("approval") ? NaradaTheme.warning : NaradaTheme.accent)
                                .frame(width: 156, alignment: .leading)
                                .lineLimit(1)
                            Text(event.summary)
                                .font(NaradaType.body)
                                .foregroundStyle(NaradaTheme.body)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 8)
                            Text(NaradaTimeFormat.human(event.ts))
                                .font(NaradaType.mono)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.muted)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)

                        if idx < min(thread.events.count, 4) - 1 {
                            NaradaHairline(subtle: true)
                        }
                    }
                }
            }

            // Expandable raw JSON drawer
            if let latest = thread.latestEvent {
                NaradaHairline(subtle: true)
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        NaradaSound.shared.play(.select)
                        withAnimation(Motion.animation(.micro)) {
                            isRawJSONExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            NaradaIcon(isRawJSONExpanded ? .caretDown : .caretRight, size: NaradaIconSize.small)
                                .foregroundStyle(NaradaTheme.muted)
                            Text("Inspect raw event JSON")
                                .font(NaradaType.legend)
                                .foregroundStyle(NaradaTheme.body)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)

                    if isRawJSONExpanded {
                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(ResonanceGraphBuilder.prettyJSON(for: latest))
                                .font(NaradaType.mono)
                                .foregroundStyle(NaradaTheme.body)
                                .textSelection(.enabled)
                                .padding(10)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.chrome)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(NaradaTheme.chrome.opacity(0.45))
            }
        }
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusChrome,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }

    private func projectFallbackInspector(_ proj: ResonanceProjectNode) -> some View {
        NaradaHairlineCard(padding: 14, cornerRadius: NaradaTheme.radiusChrome) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(proj.name)
                        .font(NaradaType.sectionLarge)
                        .foregroundStyle(NaradaTheme.ink)
                    Text(proj.activeFocus.isEmpty ? "No tool relay events recorded yet for this project." : proj.activeFocus)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(2)
                }
                Spacer()
                Button {
                    NaradaSound.shared.play(.select)
                    hubStore.select(project: proj.name)
                    hubStore.selectWorkspaceTab(.live)
                } label: {
                    HStack(spacing: 4) {
                        Text("Open project")
                            .font(NaradaType.chrome)
                        NaradaIcon(.arrowRight, size: NaradaIconSize.small)
                    }
                    .foregroundStyle(NaradaTheme.accent)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func toolFallbackInspector(_ tool: ResonanceToolNode) -> some View {
        NaradaHairlineCard(padding: 14, cornerRadius: NaradaTheme.radiusChrome) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tool.label)
                        .font(NaradaType.sectionLarge)
                        .foregroundStyle(NaradaTheme.ink)
                    Text("No relay events recorded for \(tool.label) yet.")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                }
                Spacer()
                Text(tool.transportHint)
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.muted)
            }
        }
    }

    private func inspectorField(label: String, value: String, mono: Bool, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.muted)
            Text(value)
                .font(mono ? NaradaType.mono : NaradaType.bodyEmphasis)
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Honest Empty State

    private var emptyState: some View {
        NaradaHairlineCard(padding: 36, cornerRadius: NaradaTheme.radiusChrome) {
            VStack(spacing: 12) {
                KartalHarmonicEmblem(size: 52, tint: NaradaTheme.accent)
                Text("No resonance threads recorded yet")
                    .font(NaradaType.sectionLarge)
                    .foregroundStyle(NaradaTheme.ink)
                Text("Relay threads appear automatically as Claude Code, Grok, and Antigravity record events, handoffs, or approvals.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - 60fps Harmonic Bezier Threads Canvas

private struct ResonanceThreadsCanvas: View {
    let tools: [ResonanceToolNode]
    let projects: [ResonanceProjectNode]
    let threads: [ResonanceThread]
    let isDimmed: (ResonanceThread) -> Bool
    let selectedThreadId: String?
    let reduceMotion: Bool
    let isCompact: Bool
    let onSelectThread: (ResonanceThread) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let toolAnchors = anchorYPositions(count: tools.count, totalHeight: size.height, spacing: isCompact ? 8 : 12)
            let projAnchors = anchorYPositions(count: projects.count, totalHeight: size.height, spacing: isCompact ? 8 : 12)
            let toolIndex = Dictionary(uniqueKeysWithValues: tools.enumerated().map { ($1.id, $0) })
            let projIndex = Dictionary(uniqueKeysWithValues: projects.enumerated().map { ($1.id, $0) })

            let accentColor = NaradaTheme.accent
            let successColor = NaradaTheme.success
            let warningColor = NaradaTheme.warning
            let hairlineColor = colorScheme == .dark
                ? Color.white.opacity(0.08)
                : Color.black.opacity(0.10)
            let nodeFill = NaradaTheme.canvasCard

            TimelineView(.animation(paused: reduceMotion)) { timeline in
                let t = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
                Canvas { ctx, sz in
                    let w = sz.width
                    let h = sz.height
                    let midX = w * 0.5
                    let midY = h * 0.5

                    // Subtle twin Kartal resonance ellipses behind the threads
                    let rx = max(36, w * 0.34)
                    let ry = max(32, h * 0.38)
                    var leftEllipse = Path()
                    leftEllipse.addEllipse(in: CGRect(x: midX - rx * 1.15, y: midY - ry, width: rx * 1.5, height: ry * 2))
                    ctx.stroke(leftEllipse, with: .color(hairlineColor.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [4, 5]))

                    var rightEllipse = Path()
                    rightEllipse.addEllipse(in: CGRect(x: midX - rx * 0.35, y: midY - ry, width: rx * 1.5, height: ry * 2))
                    ctx.stroke(rightEllipse, with: .color(hairlineColor.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [4, 5]))

                    // Subtle vertical Kartal spine
                    var spine = Path()
                    spine.move(to: CGPoint(x: midX, y: 10))
                    spine.addLine(to: CGPoint(x: midX, y: h - 10))
                    ctx.stroke(spine, with: .color(hairlineColor), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))

                    if threads.isEmpty {
                        // Quiet centered harmonic indicator when no events exist yet
                        let pulse = reduceMotion ? 1.0 : (0.94 + 0.06 * sin(t * 1.6))
                        let r = 6.0 * pulse
                        var diamond = Path()
                        diamond.move(to: CGPoint(x: midX, y: midY - r))
                        diamond.addLine(to: CGPoint(x: midX + r, y: midY))
                        diamond.addLine(to: CGPoint(x: midX, y: midY + r))
                        diamond.addLine(to: CGPoint(x: midX - r, y: midY))
                        diamond.closeSubpath()
                        ctx.fill(diamond, with: .color(accentColor.opacity(0.22)))
                        ctx.stroke(diamond, with: .color(accentColor.opacity(0.55)), lineWidth: 1.2)
                    }

                    // Draw each real thread as a smooth cubic Bezier curve
                    for (idx, thread) in threads.enumerated() {
                        guard let ti = toolIndex[thread.toolId],
                              let pi = projIndex[thread.projectName.lowercased()],
                              ti < toolAnchors.count,
                              pi < projAnchors.count else { continue }

                        let y0 = toolAnchors[ti]
                        let y1 = projAnchors[pi]
                        let p0 = CGPoint(x: 0, y: y0)
                        let p1 = CGPoint(x: w * 0.38, y: y0)
                        let p2 = CGPoint(x: w * 0.62, y: y1)
                        let p3 = CGPoint(x: w, y: y1)

                        var path = Path()
                        path.move(to: p0)
                        path.addCurve(to: p3, control1: p1, control2: p2)

                        let dimmed = isDimmed(thread)
                        let isSelected = selectedThreadId == thread.id
                        let opacity = dimmed ? 0.16 : (isSelected ? 1.0 : 0.82)
                        let lw = isSelected ? (thread.strokeWidth + 0.9) : thread.strokeWidth

                        let strokeColor: Color
                        let dash: [CGFloat]
                        switch thread.kind {
                        case .approval:
                            strokeColor = warningColor
                            dash = [6, 4]
                        case .stale:
                            strokeColor = warningColor.opacity(0.85)
                            dash = [5, 5]
                        case .completed:
                            strokeColor = successColor
                            dash = []
                        case .handoff, .active:
                            strokeColor = accentColor
                            dash = []
                        }

                        ctx.stroke(
                            path,
                            with: .color(strokeColor.opacity(opacity)),
                            style: StrokeStyle(lineWidth: lw, lineCap: .round, dash: dash)
                        )

                        // Endpoint anchor dots
                        let rDot: CGFloat = 3.2
                        ctx.fill(Path(ellipseIn: CGRect(x: p0.x - rDot, y: p0.y - rDot, width: rDot * 2, height: rDot * 2)), with: .color(strokeColor.opacity(opacity)))
                        ctx.fill(Path(ellipseIn: CGRect(x: p3.x - rDot, y: p3.y - rDot, width: rDot * 2, height: rDot * 2)), with: .color(strokeColor.opacity(opacity)))

                        // Gentle flowing bead along active/handoff threads when motion is allowed
                        if !reduceMotion && !dimmed && (thread.kind == .active || thread.kind == .handoff) {
                            let speed = 0.18 + Double(idx % 3) * 0.04
                            let phase = CGFloat((t * speed + Double(idx) * 0.27).truncatingRemainder(dividingBy: 1.0))
                            let bead = ResonanceGraphBuilder.cubicPoint(p0: p0, p1: p1, p2: p2, p3: p3, t: phase)
                            let br: CGFloat = 3.0
                            ctx.fill(Path(ellipseIn: CGRect(x: bead.x - br, y: bead.y - br, width: br * 2, height: br * 2)), with: .color(strokeColor))
                        }

                        // Pulsing warning/gold diamond Bindu node on approval threads
                        if thread.kind == .approval {
                            let mid = ResonanceGraphBuilder.cubicPoint(p0: p0, p1: p1, p2: p2, p3: p3, t: 0.5)
                            let pulse = reduceMotion ? 1.0 : (0.90 + 0.18 * sin(t * 2.8))
                            if !reduceMotion && !dimmed {
                                let haloR: CGFloat = 11.0 * pulse
                                var halo = Path()
                                halo.move(to: CGPoint(x: mid.x, y: mid.y - haloR))
                                halo.addLine(to: CGPoint(x: mid.x + haloR, y: mid.y))
                                halo.addLine(to: CGPoint(x: mid.x, y: mid.y + haloR))
                                halo.addLine(to: CGPoint(x: mid.x - haloR, y: mid.y))
                                halo.closeSubpath()
                                ctx.fill(halo, with: .color(warningColor.opacity(0.16 * opacity)))
                            }
                            let dr: CGFloat = 6.5
                            var diamond = Path()
                            diamond.move(to: CGPoint(x: mid.x, y: mid.y - dr))
                            diamond.addLine(to: CGPoint(x: mid.x + dr, y: mid.y))
                            diamond.addLine(to: CGPoint(x: mid.x, y: mid.y + dr))
                            diamond.addLine(to: CGPoint(x: mid.x - dr, y: mid.y))
                            diamond.closeSubpath()
                            ctx.fill(diamond, with: .color(nodeFill))
                            ctx.stroke(diamond, with: .color(warningColor.opacity(opacity)), lineWidth: 2)
                        } else if thread.kind == .handoff && !dimmed {
                            let mid = ResonanceGraphBuilder.cubicPoint(p0: p0, p1: p1, p2: p2, p3: p3, t: 0.5)
                            let rr: CGFloat = 4.5
                            ctx.fill(Path(ellipseIn: CGRect(x: mid.x - rr, y: mid.y - rr, width: rr * 2, height: rr * 2)), with: .color(nodeFill))
                            ctx.stroke(Path(ellipseIn: CGRect(x: mid.x - rr, y: mid.y - rr, width: rr * 2, height: rr * 2)), with: .color(accentColor.opacity(opacity)), lineWidth: 1.8)
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in
                        let loc = value.location
                        var bestThread: ResonanceThread? = nil
                        var bestDist: CGFloat = 18.0
                        for thread in threads {
                            guard let ti = toolIndex[thread.toolId],
                                  let pi = projIndex[thread.projectName.lowercased()],
                                  ti < toolAnchors.count,
                                  pi < projAnchors.count else { continue }
                            let y0 = toolAnchors[ti]
                            let y1 = projAnchors[pi]
                            let d = ResonanceGraphBuilder.distanceToCubic(
                                point: loc,
                                p0: CGPoint(x: 0, y: y0),
                                p1: CGPoint(x: size.width * 0.38, y: y0),
                                p2: CGPoint(x: size.width * 0.62, y: y1),
                                p3: CGPoint(x: size.width, y: y1)
                            )
                            if d < bestDist {
                                bestDist = d
                                bestThread = thread
                            }
                        }
                        if let bestThread {
                            onSelectThread(bestThread)
                        }
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Resonance constellation linking \(tools.count) AI tools and \(projects.count) projects with \(threads.count) threads")
        }
    }

    private func anchorYPositions(count: Int, totalHeight: CGFloat, spacing: CGFloat) -> [CGFloat] {
        guard count > 0 else { return [] }
        let totalSpacing = spacing * CGFloat(max(0, count - 1))
        let cardHeight = (totalHeight - totalSpacing) / CGFloat(count)
        return (0..<count).map { idx in
            CGFloat(idx) * (cardHeight + spacing) + cardHeight * 0.5
        }
    }
}
