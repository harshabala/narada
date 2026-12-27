import AppKit
import SwiftUI

private struct VolumeBucket: Identifiable {
    let index: Int
    let start: Date
    let end: Date
    let count: Int

    var id: Int { index }

    private static let hourFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "ha"
        return f
    }()

    var label: String {
        "\(Self.hourFormatter.string(from: start))–\(Self.hourFormatter.string(from: end))"
    }
}

struct GlobalLogsView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore

    @State private var selectedProjectFilter: String? = nil
    @State private var searchQuery = ""
    @State private var hoveredBucketIndex: Int? = nil
    @State private var chartAppeared = false
    @State private var selectedEventId: Int? = nil
    @State private var isDetailExpanded = false
    @FocusState private var searchFocused: Bool

    private var availableProjects: [String] {
        var names = Set<String>()
        for project in projectStore.projects { names.insert(project.name) }
        for event in hubStore.globalEvents { names.insert(event.project) }
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var eventCountsByProject: [String: Int] {
        var counts: [String: Int] = [:]
        for event in hubStore.globalEvents {
            counts[event.project, default: 0] += 1
        }
        return counts
    }

    private var filteredEvents: [StoreEvent] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return hubStore.globalEvents.filter { event in
            if let selectedProjectFilter, event.project != selectedProjectFilter {
                return false
            }
            if query.isEmpty { return true }
            return event.summary.lowercased().contains(query)
                || event.actor.lowercased().contains(query)
                || event.project.lowercased().contains(query)
                || event.type.lowercased().contains(query)
        }
    }

    private var activeEvent: StoreEvent? {
        if let selectedEventId, let match = filteredEvents.first(where: { $0.id == selectedEventId }) {
            return match
        }
        return filteredEvents.first
    }

    private var volumeBuckets: [VolumeBucket] {
        let now = Date()
        let bucketSeconds: TimeInterval = 2 * 3600
        let windowStart = now.addingTimeInterval(-24 * 3600)
        var counts = Array(repeating: 0, count: 12)

        for event in filteredEvents {
            guard let date = LeaseFormatter.parse(event.ts) else { continue }
            let offset = date.timeIntervalSince(windowStart)
            guard offset >= 0 && offset <= 24 * 3600 else { continue }
            let rawIdx = Int(offset / bucketSeconds)
            let idx = min(11, max(0, rawIdx))
            counts[idx] += 1
        }

        return (0..<12).map { idx in
            let start = windowStart.addingTimeInterval(Double(idx) * bucketSeconds)
            let end = start.addingTimeInterval(bucketSeconds)
            return VolumeBucket(index: idx, start: start, end: end, count: counts[idx])
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            NaradaHairline(subtle: false)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    projectFilterBar
                    volumeChartCard
                    eventLedgerCard
                    if let event = activeEvent {
                        selectedEventDetailBar(event)
                    }
                }
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                .padding(.vertical, 20)
                .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(NaradaTheme.canvas)
        .onAppear {
            Task { await hubStore.refreshGlobalLogs() }
            if Motion.reduce {
                chartAppeared = true
            } else {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
                    chartAppeared = true
                }
            }
        }
    }

    // MARK: - Top Header Bar

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Activity history")
                        .font(NaradaType.windowTitle)
                        .tracking(NaradaType.windowTitleTracking)
                        .foregroundStyle(NaradaTheme.ink)
                        .accessibilityAddTraits(.isHeader)

                    NaradaInfoTip(text: "Chronological history of the latest 250 events recorded across all tracked projects on the local sync bridge.")
                }

                Text("Activity across \(availableProjects.count) project\(availableProjects.count == 1 ? "" : "s")")
                    .font(NaradaType.meta)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    NaradaIcon(.magnifyingGlass, size: NaradaIconSize.small)
                        .foregroundStyle(NaradaTheme.muted)
                    TextField("Search activity…", text: $searchQuery)
                        .font(NaradaType.body)
                        .focused($searchFocused)
                }
                .naradaInputField(focused: searchFocused, height: NaradaTheme.buttonHeight, cornerRadius: NaradaTheme.radiusChrome)
                .frame(width: 200)

                Button {
                    NaradaSound.shared.play(.select)
                    Task { await hubStore.refreshGlobalLogs() }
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

    // MARK: - Project Scope Tabs (6px Squircles)

    private var projectFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                scopeTab(
                    title: "All projects",
                    count: hubStore.globalEvents.count,
                    isSelected: selectedProjectFilter == nil
                ) {
                    selectedProjectFilter = nil
                }

                ForEach(availableProjects, id: \.self) { name in
                    scopeTab(
                        title: name,
                        count: eventCountsByProject[name] ?? 0,
                        isSelected: selectedProjectFilter == name
                    ) {
                        selectedProjectFilter = (selectedProjectFilter == name) ? nil : name
                    }
                }
            }
        }
    }

    private func scopeTab(title: String, count: Int, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            NaradaSound.shared.play(.select)
            withAnimation(Motion.animation(.state)) {
                action()
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(NaradaType.chrome)
                    .foregroundStyle(isSelected ? NaradaTheme.ink : NaradaTheme.body)
                Text("\(count)")
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(isSelected ? NaradaTheme.canvasSoft : NaradaTheme.canvasCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .strokeBorder(
                        isSelected ? NaradaTheme.adaptiveHairlineStrong : NaradaTheme.adaptiveHairline,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(TactileButtonStyle(scale: 0.97))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - 24h Event Volume Bar Chart (1px Hairline Gridlines + 4px Caps)

    private var volumeChartCard: some View {
        let buckets = volumeBuckets
        let total24h = buckets.reduce(0) { $0 + $1.count }
        let maxCount = buckets.map(\.count).max() ?? 0
        let peak = max(1, maxCount)
        let scopeLabel = selectedProjectFilter ?? "All projects"
        let activeBucket = hoveredBucketIndex.flatMap { idx in buckets.first(where: { $0.index == idx }) }

        return NaradaHairlineCard(padding: 16, cornerRadius: NaradaTheme.radiusCard) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text("24h event volume")
                                .font(NaradaType.sectionLarge)
                                .foregroundStyle(NaradaTheme.ink)
                            NaradaInfoTip(text: "Real event counts grouped into twelve 2-hour windows over the past 24 hours. Hover any bar to inspect that window.")
                        }

                        if let activeBucket {
                            Text("\(activeBucket.label) · \(activeBucket.count) event\(activeBucket.count == 1 ? "" : "s") (\(scopeLabel))")
                                .font(NaradaType.mono)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.accent)
                        } else {
                            Text("\(scopeLabel) · \(total24h) event\(total24h == 1 ? "" : "s") in the last 24 hours")
                                .font(NaradaType.meta)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.muted)
                        }
                    }

                    Spacer(minLength: 8)

                    Text("peak \(maxCount)/2h")
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                }

                HStack(alignment: .top, spacing: 8) {
                    // Tabular Y-axis scale
                    VStack(alignment: .trailing) {
                        Text(maxCount == 0 ? "" : "\(maxCount)")
                        Spacer()
                        Text(maxCount > 1 ? "\(maxCount / 2)" : "")
                        Spacer()
                        Text("0")
                    }
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
                    .frame(width: 24, height: 68, alignment: .trailing)

                    VStack(spacing: 6) {
                        GeometryReader { geo in
                            let plotHeight = geo.size.height
                            let maxBarHeight = max(20, plotHeight - 4)
                            ZStack(alignment: .bottom) {
                                // 1px hairline horizontal gridlines
                                VStack(spacing: 0) {
                                    NaradaHairline(subtle: true)
                                    Spacer()
                                    NaradaHairline(subtle: true)
                                    Spacer()
                                    NaradaHairline(subtle: false)
                                }
                                .frame(height: plotHeight)

                                HStack(alignment: .bottom, spacing: 8) {
                                    ForEach(buckets) { bucket in
                                        let fraction = Double(bucket.count) / Double(peak)
                                        let animatedFraction = (Motion.reduce || chartAppeared) ? fraction : 0
                                        let barHeight = bucket.count > 0 ? max(4, maxBarHeight * animatedFraction) : 2
                                        let isHovered = hoveredBucketIndex == bucket.index
                                        let isLatest = bucket.index == buckets.count - 1

                                        VStack(spacing: 0) {
                                            Spacer(minLength: 0)
                                            UnevenRoundedRectangle(
                                                topLeadingRadius: 4,
                                                bottomLeadingRadius: 0,
                                                bottomTrailingRadius: 0,
                                                topTrailingRadius: 4,
                                                style: .continuous
                                            )
                                            .fill(barFill(count: bucket.count, isHovered: isHovered, isLatest: isLatest))
                                            .frame(height: barHeight)
                                        }
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .contentShape(Rectangle())
                                        .onHover { hovering in
                                            withAnimation(Motion.hover) {
                                                hoveredBucketIndex = hovering ? bucket.index : (hoveredBucketIndex == bucket.index ? nil : hoveredBucketIndex)
                                            }
                                        }
                                        .accessibilityLabel("\(bucket.label): \(bucket.count) events")
                                    }
                                }
                                .padding(.horizontal, 4)
                            }
                        }
                        .frame(height: 68)

                        HStack {
                            Text("24h ago")
                            Spacer()
                            Text("12h ago")
                            Spacer()
                            Text("Now")
                        }
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                    }
                }
            }
        }
    }

    private func barFill(count: Int, isHovered: Bool, isLatest: Bool) -> Color {
        if count == 0 {
            return NaradaTheme.canvasSoft
        }
        if isLatest {
            return isHovered ? NaradaTheme.success : NaradaTheme.success.opacity(0.80)
        }
        return isHovered ? NaradaTheme.accentHover : NaradaTheme.accent.opacity(0.75)
    }

    // MARK: - Unified Columnar Event Ledger

    private var eventLedgerCard: some View {
        NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard) {
            if hubStore.isLoadingLogs && hubStore.globalEvents.isEmpty {
                HStack(spacing: 8) {
                    NaradaIcon(.hourglass, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.muted)
                    Text("Loading activity history…")
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.muted)
                    Spacer()
                }
                .padding(16)
            } else if filteredEvents.isEmpty {
                HStack(spacing: 8) {
                    NaradaIcon(.scroll, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.muted)
                    Text(hubStore.globalEvents.isEmpty
                         ? "No events have been recorded by local sync yet."
                         : "No events match the current filter.")
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.muted)
                    Spacer()
                }
                .padding(16)
            } else {
                VStack(spacing: 0) {
                    NaradaMetricColumnHeader(columns: [
                        ("Event", nil, .leading),
                        ("Project", 104, .leading),
                        ("AI tool", 92, .leading),
                        ("Type", 106, .leading),
                        ("Time", 84, .trailing),
                    ])

                    let visible = Array(filteredEvents.prefix(150))
                    ForEach(Array(visible.enumerated()), id: \.element.id) { idx, event in
                        let isSelected = activeEvent?.id == event.id
                        Button {
                            NaradaSound.shared.play(.select)
                            selectedEventId = event.id
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                HStack(alignment: .top, spacing: 8) {
                                    Circle()
                                        .fill(eventColor(event.type))
                                        .frame(width: 6, height: 6)
                                        .padding(.top, 5)
                                        .accessibilityHidden(true)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(event.summary)
                                            .font(NaradaType.bodyEmphasis)
                                            .foregroundStyle(NaradaTheme.ink)
                                            .lineLimit(1)
                                        Text("#\(event.id) · \(event.type)")
                                            .font(NaradaType.mono)
                                            .monospacedDigit()
                                            .foregroundStyle(NaradaTheme.muted)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Text(event.project)
                                    .font(NaradaType.chrome)
                                    .foregroundStyle(NaradaTheme.ink)
                                    .lineLimit(1)
                                    .frame(width: 104, alignment: .leading)

                                Text(event.actor.isEmpty ? "—" : event.actor)
                                    .font(NaradaType.chrome)
                                    .foregroundStyle(NaradaTheme.body)
                                    .lineLimit(1)
                                    .frame(width: 92, alignment: .leading)

                                Text(plainEventType(event.type))
                                    .font(NaradaType.legend)
                                    .foregroundStyle(eventColor(event.type))
                                    .lineLimit(1)
                                    .frame(width: 106, alignment: .leading)

                                Text(NaradaTimeFormat.human(event.ts))
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                                    .lineLimit(1)
                                    .frame(width: 84, alignment: .trailing)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(isSelected ? NaradaTheme.canvasSoft.opacity(0.65) : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < visible.count - 1 {
                            NaradaHairline(subtle: true)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Progressive Disclosure Detail Bar

    private func selectedEventDetailBar(_ event: StoreEvent) -> some View {
        let jsonText = prettyJSON(for: event.payload)

        return NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Button {
                        NaradaSound.shared.play(.select)
                        withAnimation(Motion.animation(.state)) {
                            isDetailExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            NaradaIcon(isDetailExpanded ? .caretDown : .caretRight, size: NaradaIconSize.small)
                                .foregroundStyle(NaradaTheme.muted)

                            Text("Selected event")
                                .font(NaradaType.legend)
                                .foregroundStyle(NaradaTheme.muted)
                                .fixedSize()

                            Text("·")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)

                            Text(event.summary)
                                .font(NaradaType.chrome)
                                .foregroundStyle(NaradaTheme.body)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            Text(isDetailExpanded ? "Hide" : "Details")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                                .fixedSize()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        hubStore.select(project: event.project, tab: .activity)
                    } label: {
                        HStack(spacing: 4) {
                            Text("Open project")
                                .font(NaradaType.chrome)
                            NaradaIcon(.arrowRight, size: 11)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                    }
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                    .fixedSize()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                if isDetailExpanded {
                    NaradaHairline(subtle: true)

                    VStack(alignment: .leading, spacing: 10) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 16) {
                                detailMeta("ID", "#\(event.id)")
                                detailMeta("Type", event.type)
                                detailMeta("AI tool", event.actor.isEmpty ? "—" : event.actor)
                                detailMeta("Timestamp", event.ts)
                            }
                        }

                        if let jsonText {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Event payload (JSON)")
                                        .font(NaradaType.legend)
                                        .foregroundStyle(NaradaTheme.muted)
                                    Spacer()
                                    Button {
                                        NSPasteboard.copyText(jsonText)
                                        NaradaSound.shared.play(.copy)
                                        hubStore.showToast("Copied event JSON", tone: .success)
                                    } label: {
                                        HStack(spacing: 4) {
                                            NaradaIcon(.copy, size: 11)
                                            Text("Copy JSON")
                                                .font(NaradaType.legend)
                                        }
                                        .padding(.horizontal, 8)
                                        .frame(height: 24)
                                    }
                                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                                }

                                Text(jsonText)
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.body)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(10)
                                    .background(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                                            .fill(NaradaTheme.canvas)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                                    )
                            }
                        } else {
                            Text("No extra payload attached to this event.")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                    }
                    .padding(14)
                    .background(NaradaTheme.canvasSoft.opacity(0.30))
                    .transition(Motion.transition(.state))
                }
            }
        }
    }

    private func detailMeta(_ label: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            Text("\(label):")
                .font(NaradaType.mono)
                .foregroundStyle(NaradaTheme.muted)
            Text(value)
                .font(NaradaType.mono)
                .monospacedDigit()
                .foregroundStyle(NaradaTheme.ink)
                .lineLimit(1)
        }
    }

    // MARK: - Formatting Helpers

    private func plainEventType(_ type: String) -> String {
        switch type {
        case "done": return "Completed"
        case "goal_check": return "Goal check"
        case "blocked": return "Blocked"
        case "error", "executor_failed": return "Failed"
        case "needs_review": return "Needs review"
        case "approval_requested", "approval": return "Approval"
        case "handoff": return "Handoff"
        case "progress": return "Progress"
        case "artifact": return "Artifact"
        default:
            return type
                .replacingOccurrences(of: "_", with: " ")
                .capitalized
        }
    }

    private func eventColor(_ type: String) -> Color {
        switch type {
        case "done", "goal_check":
            return NaradaTheme.success
        case "blocked", "error", "executor_failed":
            return NaradaTheme.danger
        case "needs_review", "approval_requested", "approval":
            return NaradaTheme.warning
        case "handoff", "progress", "artifact":
            return NaradaTheme.accent
        default:
            return NaradaTheme.muted
        }
    }

    private func prettyJSON(for payload: JSONValue?) -> String? {
        guard let payload, payload != .null else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
