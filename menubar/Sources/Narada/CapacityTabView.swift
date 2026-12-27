import SwiftUI

struct CapacityReading: Codable, Equatable, Identifiable {
    let agent: String
    let window: String
    let usedPct: Double?
    let source: String
    let stale: Bool
    let note: String
    let plan: String?
    let resetsAt: String?
    let ageMinutes: Int?
    var id: String { "\(agent):\(window)" }
}

struct CapacityPayload: Codable, Equatable {
    let rows: [CapacityReading]
    let heavy: String?
    let standard: String?
}

enum SmartRouteWeight: String, CaseIterable, Identifiable {
    case light = "Light"
    case standard = "Standard"
    case heavy = "Heavy"
    var id: String { rawValue }
}

struct SmartRouteCandidate: Identifiable, Equatable {
    let agent: String
    let displayName: String
    let plan: String?
    let score: Double
    let headroom: Double
    let strength: Double
    let hasFreshReading: Bool
    let sourceLabel: String
    var id: String { agent }
}

enum CapacityCopy {
    static let activeAgentKeys: [String] = ["claude-code", "grok", "antigravity"]

    static func canonicalAgentKey(_ agent: String) -> String {
        let lower = agent.lowercased()
        if lower == "claude" || lower == "claude-code" { return "claude-code" }
        if lower == "agy" || lower == "antigravity" { return "antigravity" }
        if lower == "grok" { return "grok" }
        return lower
    }

    static func displayName(for agent: String) -> String {
        switch canonicalAgentKey(agent) {
        case "claude-code": return "Claude Code"
        case "grok": return "Grok"
        case "antigravity": return "Antigravity"
        default: return agent
        }
    }

    static func isActiveAgent(_ agent: String) -> Bool {
        activeAgentKeys.contains(canonicalAgentKey(agent))
    }

    static func rankedRoutes(
        from payload: CapacityPayload,
        weight: SmartRouteWeight,
        pathFilter: String = ""
    ) -> [SmartRouteCandidate] {
        let filterLower = pathFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isUIPath = !filterLower.isEmpty && (
            filterLower.contains("ui") || filterLower.contains("view") || filterLower.contains("html")
                || filterLower.contains("css") || filterLower.contains("browser") || filterLower.contains("stitch")
        )
        let isSpecPath = !filterLower.isEmpty && (
            filterLower.contains("doc") || filterLower.contains(".md") || filterLower.contains("spec")
                || filterLower.contains("readme") || filterLower.contains(".toml")
        )
        let isDeepPath = !filterLower.isEmpty && (
            filterLower.contains("test") || filterLower.contains("bridge") || filterLower.contains("store")
                || filterLower.contains("engine") || filterLower.contains("core")
        )

        func baseStrength(for key: String) -> Double {
            let base: Double = {
                switch (weight, key) {
                case (.heavy, "claude-code"): return 0.95
                case (.heavy, "antigravity"): return 0.55
                case (.heavy, "grok"): return 0.45
                case (.standard, "claude-code"): return 0.80
                case (.standard, "grok"): return 0.78
                case (.standard, "antigravity"): return 0.70
                case (.light, "grok"): return 0.92
                case (.light, "antigravity"): return 0.82
                case (.light, "claude-code"): return 0.65
                default: return 0.50
                }
            }()
            var boost = 0.0
            if isUIPath && key == "antigravity" { boost = 0.14 }
            if isSpecPath && key == "grok" { boost = 0.12 }
            if isDeepPath && key == "claude-code" { boost = 0.10 }
            return min(1.0, base + boost)
        }

        let candidates: [SmartRouteCandidate] = activeAgentKeys.compactMap { key in
            let rows = payload.rows.filter { canonicalAgentKey($0.agent) == key }
            let freshRows = rows.filter { !$0.stale && $0.source != "unknown" && $0.usedPct != nil }
            let headroom: Double
            let hasFresh: Bool
            let sourceLabel: String
            if let peakUsed = freshRows.compactMap(\.usedPct).max() {
                headroom = max(0.0, min(1.0, (100.0 - peakUsed) / 100.0))
                hasFresh = true
                let liveAny = freshRows.contains { $0.source == "live" }
                sourceLabel = liveAny ? "\(Int((headroom * 100).rounded()))% live" : "\(Int((headroom * 100).rounded()))% est."
            } else if let staleRow = rows.first(where: { $0.stale && $0.source != "unknown" }) {
                headroom = 0.5
                hasFresh = false
                sourceLabel = staleRow.ageMinutes.map { "stale \($0)m" } ?? "stale"
            } else {
                headroom = 0.5
                hasFresh = false
                sourceLabel = "unknown"
            }
            let strength = baseStrength(for: key)
            let score = headroom * 0.6 + strength * 0.4
            return SmartRouteCandidate(
                agent: key,
                displayName: displayName(for: key),
                plan: rows.first?.plan,
                score: score,
                headroom: headroom,
                strength: strength,
                hasFreshReading: hasFresh,
                sourceLabel: sourceLabel
            )
        }
        return candidates.sorted { $0.score > $1.score }
    }

    static func animatesBars(reduceMotion: Bool) -> Bool {
        !reduceMotion
    }

    static func cards(from payload: CapacityPayload) -> [String] {
        agentOrder(payload).map { cardText(payload, agent: $0) }
    }

    static func renderText(_ payload: CapacityPayload, now: Date) -> String {
        ([bestLine("heavy", payload.heavy, payload), bestLine("standard", payload.standard, payload)] + cards(from: payload) + resetLines(payload, now: now))
            .joined(separator: "\n")
    }

    static func bestLine(_ weight: String, _ agent: String?, _ payload: CapacityPayload) -> String {
        let missing = payload.rows.contains { $0.note.contains("Add your plan to ~/.narada/plans.toml") }
        let label = agent ?? (missing ? "Add your plan to ~/.narada/plans.toml" : "none")
        return "Best for \(weight) work now: \(label)"
    }

    static func windowValue(_ row: CapacityReading) -> String {
        if row.source != "unknown", row.stale, let age = row.ageMinutes {
            return "stale, \(age) min old"
        }
        if row.usedPct == nil || row.source == "unknown" {
            return "unknown"
        }
        let pct = row.usedPct ?? 0
        return pct.rounded() == pct ? "\(Int(pct))%" : "\(pct)%"
    }

    static func resetLine(_ iso: String?, now: Date) -> String? {
        guard let iso, let at = parse(iso) else { return nil }
        let delta = at.timeIntervalSince(now)
        if delta <= 0 { return "reset passed" }
        let minutes = Int((delta / 60).rounded())
        let hours = minutes / 60
        let rest = minutes % 60
        return hours > 0 ? "resets in \(hours) h \(rest) m" : "resets in \(rest) m"
    }

    static let screenshotFixture = CapacityPayload(
        rows: [
            .init(agent: "claude-code", window: "5h", usedPct: 42, source: "live", stale: false, note: "", plan: "pro", resetsAt: "2026-11-24T14:10:00Z", ageMinutes: 2),
            .init(agent: "grok", window: "plan", usedPct: nil, source: "estimated", stale: true, note: "Reading is stale", plan: "basic", resetsAt: nil, ageMinutes: 42),
            .init(agent: "antigravity", window: "plan", usedPct: nil, source: "unknown", stale: true, note: "No reading yet", plan: "free", resetsAt: nil, ageMinutes: nil),
        ],
        heavy: "claude-code",
        standard: "grok"
    )

    static let screenshotNow = parse("2026-11-24T12:00:00Z") ?? Date(timeIntervalSince1970: 0)

    private static func agentOrder(_ payload: CapacityPayload) -> [String] {
        var seen: [String] = []
        for row in payload.rows where !seen.contains(row.agent) {
            seen.append(row.agent)
        }
        return seen
    }

    private static func cardText(_ payload: CapacityPayload, agent: String) -> String {
        let rows = payload.rows.filter { $0.agent == agent }
        let plan = rows.first?.plan ?? ""
        let windows = rows.map { "\($0.window) \(windowValue($0)) \($0.source)" }
        return ([agent, plan] + windows).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func resetLines(_ payload: CapacityPayload, now: Date) -> [String] {
        payload.rows.compactMap { resetLine($0.resetsAt, now: now) }
    }

    private static func parse(_ iso: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
    }
}

private enum CapacityMode: String, CaseIterable, Identifiable {
    case usageLimit = "Usage limit"
    case liveTPM = "Live TPM"
    var id: String { rawValue }
}

struct CapacityTabView: View {
    var hubStore: HubStore? = nil
    var preset: CapacityPayload? = nil
    var scrollable = true
    var now = Date()
    var reduceMotion = Motion.reduce

    @State private var loaded: CapacityPayload?
    @State private var failed = false
    @State private var mode: CapacityMode = .usageLimit
    @State private var isPolicyExpanded = false
    @State private var isHistoricalExpanded = false
    @State private var routeWeight: SmartRouteWeight = .standard
    @State private var routePathFilter: String = ""
    @Namespace private var modeNS
    @Namespace private var routeWeightNS

    private var shown: CapacityPayload? { preset ?? loaded }

    private var activeClaims: [TaskDTO] {
        guard let hubStore else { return [] }
        return hubStore.tasks.filter { $0.status == "claimed" || ($0.claimOwner != nil && $0.status != "done") }
    }

    var body: some View {
        Group {
            if scrollable {
                SuperHoverRegion(name: "capacityHover") { hoveredId in
                    ScrollView { column(hoveredId: hoveredId) }
                }
            } else {
                column(hoveredId: nil)
            }
        }
        .task {
            guard preset == nil, let hubStore else { return }
            do {
                loaded = try await hubStore.client.capacity()
                failed = false
            } catch {
                if loaded == nil { failed = true }
            }
        }
    }

    private func column(hoveredId: String?) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if let shown {
                content(shown, hoveredId: hoveredId)
            } else if failed {
                HStack(spacing: 8) {
                    NaradaIcon(.wifiSlash, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.muted)
                    Text("Could not load usage limits. The local Narada bridge may be offline.")
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.body)
                }
                .padding(16)
                .naradaSquircle(cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard, litTop: true)
            } else {
                HStack(spacing: 8) {
                    NaradaIcon(.hourglass, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.muted)
                    Text("Loading usage limits…")
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.muted)
                }
            }
        }
        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        .padding(.vertical, 20)
        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func content(_ payload: CapacityPayload, hoveredId: String?) -> some View {
        let activeRows = payload.rows.filter { CapacityCopy.isActiveAgent($0.agent) }
        let historicalRows = payload.rows.filter { !CapacityCopy.isActiveAgent($0.agent) }
        let activePayload = CapacityPayload(
            rows: activeRows,
            heavy: payload.heavy.flatMap { CapacityCopy.isActiveAgent($0) ? $0 : nil },
            standard: payload.standard.flatMap { CapacityCopy.isActiveAgent($0) ? $0 : nil }
        )
        let liveCount = activeRows.filter { $0.source == "live" && !$0.stale }.count
        let alertCount = activeRows.filter { $0.stale || $0.source == "unknown" }.count
        let agentCount = grouped(activePayload).count

        return VStack(alignment: .leading, spacing: 20) {
            // 1. 4-Column Summary Strip (strictly active 3 plans: Claude Code, Grok, Antigravity)
            HStack(spacing: 12) {
                summaryTile(
                    label: "Best for heavy work",
                    tip: "Selected from active AI tools reporting the most remaining usage limit headroom right now.",
                    value: activePayload.heavy.map { CapacityCopy.displayName(for: $0) } ?? "none",
                    sublabel: activePayload.heavy == nil ? "No live pick available" : "Most available headroom",
                    subColor: activePayload.heavy == nil ? NaradaTheme.muted : NaradaTheme.success
                )
                summaryTile(
                    label: "Best for standard work",
                    tip: "Balanced pick for routine edits, reviews, and focused subtasks.",
                    value: activePayload.standard.map { CapacityCopy.displayName(for: $0) } ?? "none",
                    sublabel: activePayload.standard == nil ? "No reading configured" : "Suited for routine tasks",
                    subColor: NaradaTheme.body
                )
                summaryTile(
                    label: "Live readings",
                    tip: "Windows currently receiving fresh percentages directly from local AI tool hooks.",
                    value: "\(liveCount) / \(activeRows.count)",
                    sublabel: liveCount > 0 ? "Reporting live headroom" : "Awaiting fresh hook data",
                    subColor: liveCount > 0 ? NaradaTheme.success : NaradaTheme.muted
                )
                summaryTile(
                    label: "Stale or unknown",
                    tip: "Windows without a fresh reading are never fabricated as exact percentages.",
                    value: "\(alertCount)",
                    sublabel: alertCount > 0 ? "Needs refresh or plan setup" : "All windows current",
                    subColor: alertCount > 0 ? NaradaTheme.warning : NaradaTheme.success
                )
            }

            // 1b. Smart Route Suggestion Card (headroom * 0.6 + strengths * 0.4)
            smartRouteCard(activePayload)

            // 2. Usage Limit & Live TPM Card (active 3 plans only)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(mode == .usageLimit ? "Active plans & quota windows" : "Live TPM Readings")
                                .font(NaradaType.sectionLarge)
                                .foregroundStyle(NaradaTheme.ink)
                            NaradaInfoTip(
                                text: mode == .usageLimit
                                    ? "Live readings come directly from local AI tool hooks for Claude Code, Grok, and Antigravity. Stale or unknown windows are never plotted as exact percentages."
                                    : "Shows real-time source status for each window. Narada does not fabricate TPM counts when a hook does not emit throughput."
                            )
                        }
                        Text(mode == .usageLimit
                             ? "\(agentCount) active plan\(agentCount == 1 ? "" : "s") · Threshold ticks at 50% and 80%"
                             : "Real-time source age and hook status across active windows")
                            .font(NaradaType.meta)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.muted)
                    }

                    Spacer(minLength: 8)

                    modeToggle
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(NaradaTheme.chrome.opacity(0.6))

                NaradaHairline(subtle: false)

                if mode == .usageLimit {
                    usageLimitChartStrip(activePayload)
                    NaradaHairline(subtle: false)

                    VStack(spacing: 0) {
                        let groups = grouped(activePayload)
                        ForEach(Array(groups.enumerated()), id: \.element.agent) { index, card in
                            agentRow(card, payload: activePayload, isHovered: hoveredId == card.agent)
                                .superHoverItem(id: card.agent, in: "capacityHover")
                            if index < groups.count - 1 {
                                NaradaHairline(subtle: false)
                            }
                        }
                    }
                } else {
                    liveTPMTable(activePayload, hoveredId: hoveredId)
                }
            }
            .naradaSquircle(
                cornerRadius: NaradaTheme.radiusCard,
                fill: NaradaTheme.canvasCard,
                strokeColor: NaradaTheme.adaptiveHairline,
                litTop: true
            )

            // 3. Active File Locks & Timers (shown only when real HubStore is attached & locks exist)
            if hubStore != nil && !activeClaims.isEmpty {
                activeLocksCard(hoveredId: hoveredId)
            }

            // 3b. Historical / legacy agent readings (collapsed, only when present)
            if !historicalRows.isEmpty {
                let historicalPayload = CapacityPayload(rows: historicalRows, heavy: nil, standard: nil)
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        NaradaSound.shared.play(.toggle)
                        withAnimation(Motion.animation(.state)) {
                            isHistoricalExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Text("Historical")
                                .font(NaradaType.chrome)
                                .foregroundStyle(NaradaTheme.body)
                            Text("\(historicalRows.count) legacy reading\(historicalRows.count == 1 ? "" : "s")")
                                .font(NaradaType.mono)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.muted)
                            Spacer(minLength: 8)
                            NaradaIcon(isHistoricalExpanded ? .caretDown : .caretRight, size: 11)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if isHistoricalExpanded {
                        NaradaHairline(subtle: true)
                        VStack(spacing: 0) {
                            let groups = grouped(historicalPayload)
                            ForEach(Array(groups.enumerated()), id: \.element.agent) { index, card in
                                agentRow(card, payload: historicalPayload, isHovered: hoveredId == "hist-\(card.agent)")
                                    .superHoverItem(id: "hist-\(card.agent)", in: "capacityHover")
                                if index < groups.count - 1 {
                                    NaradaHairline(subtle: true)
                                }
                            }
                        }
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

            // 4. Expandable Policy & Source Details (progressive disclosure)
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    NaradaSound.shared.play(.toggle)
                    withAnimation(Motion.animation(.state)) {
                        isPolicyExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 12) {
                        Text("Usage limit & reading source details")
                            .font(NaradaType.chrome)
                            .foregroundStyle(NaradaTheme.body)
                        Spacer(minLength: 8)
                        Text("\(agentCount) tools · \(activeRows.count) windows")
                            .font(NaradaType.mono)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.muted)
                        NaradaIcon(isPolicyExpanded ? .caretDown : .caretRight, size: 11)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isPolicyExpanded {
                    NaradaHairline(subtle: true)
                    HStack(alignment: .top, spacing: 20) {
                        policyColumn(title: "Live source", detail: "Reported directly by local AI tool hooks.")
                        policyColumn(title: "Warning ticks", detail: "Hairline markers at 50% and 80% usage.")
                        policyColumn(title: "Plan config", detail: "~/.narada/plans.toml")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(NaradaTheme.canvasSoft.opacity(0.35))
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
    }

    private func smartRouteCard(_ payload: CapacityPayload) -> some View {
        let ranked = CapacityCopy.rankedRoutes(from: payload, weight: routeWeight, pathFilter: routePathFilter)
        let top = ranked.first

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Smart Route Suggestion")
                            .font(NaradaType.sectionLarge)
                            .foregroundStyle(NaradaTheme.ink)
                        NaradaInfoTip(text: "Ranks Claude Code, Grok, and Antigravity using headroom × 0.6 + strengths × 0.4 from current quota readings. Stale or unknown readings use neutral headroom (0.5).")
                    }
                    if let top {
                        Text("Recommended for \(routeWeight.rawValue.lowercased()) work: \(top.displayName)\(top.plan.map { " (\($0))" } ?? "") · score \(String(format: "%.2f", top.score))")
                            .font(NaradaType.meta)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.body)
                    } else {
                        Text("Waiting for quota readings from active plans.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 2) {
                    ForEach(SmartRouteWeight.allCases) { weight in
                        let selected = routeWeight == weight
                        Button {
                            NaradaSound.shared.play(.select)
                            withAnimation(Motion.glide) {
                                routeWeight = weight
                            }
                        } label: {
                            Text(weight.rawValue)
                                .font(NaradaType.legend)
                                .foregroundStyle(selected ? NaradaTheme.ink : NaradaTheme.muted)
                                .padding(.horizontal, 9)
                                .frame(height: 22)
                                .background {
                                    if selected {
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                            .fill(NaradaTheme.canvasCard)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                                    .strokeBorder(NaradaTheme.accentBorder, lineWidth: 1)
                                            )
                                            .matchedGeometryEffect(id: "smartRouteWeightThumb", in: routeWeightNS)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusMd,
                    fill: NaradaTheme.chrome,
                    strokeColor: NaradaTheme.adaptiveHairline,
                    litTop: false
                )
            }

            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    NaradaIcon(.magnifyingGlass, size: NaradaIconSize.small)
                        .foregroundStyle(NaradaTheme.muted)
                    TextField("Optional path filter (e.g. Sources/UI/*)", text: $routePathFilter)
                        .textFieldStyle(.plain)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.ink)
                        .accessibilityLabel("Optional path filter")
                    if !routePathFilter.isEmpty {
                        Button {
                            routePathFilter = ""
                        } label: {
                            NaradaIcon(.xCircle, size: NaradaIconSize.small)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .frame(maxWidth: 260)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusChrome,
                    fill: NaradaTheme.canvasCard,
                    strokeColor: NaradaTheme.adaptiveHairline,
                    litTop: false
                )

                Spacer(minLength: 8)

                HStack(spacing: 14) {
                    ForEach(Array(ranked.enumerated()), id: \.element.id) { idx, item in
                        HStack(spacing: 6) {
                            Text("\(idx + 1).")
                                .font(NaradaType.mono)
                                .monospacedDigit()
                                .foregroundStyle(idx == 0 ? NaradaTheme.accent : NaradaTheme.muted)
                            Text(item.displayName)
                                .font(NaradaType.chrome)
                                .foregroundStyle(idx == 0 ? NaradaTheme.ink : NaradaTheme.body)
                                .lineLimit(1)
                            Text(String(format: "%.2f", item.score))
                                .font(NaradaType.monoSmall)
                                .monospacedDigit()
                                .foregroundStyle(idx == 0 ? NaradaTheme.success : NaradaTheme.muted)
                            Text("(\(item.sourceLabel))")
                                .font(NaradaType.meta)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.muted)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusCard,
            fill: NaradaTheme.accentSubtle,
            strokeColor: NaradaTheme.accentBorder,
            litTop: true
        )
    }

    private func summaryTile(
        label: String,
        tip: String,
        value: String,
        sublabel: String,
        subColor: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(label)
                    .font(NaradaType.legend)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)
                NaradaInfoTip(text: tip)
            }
            Text(value)
                .font(NaradaType.readout(18))
                .foregroundStyle(NaradaTheme.ink)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(sublabel)
                .font(NaradaType.meta)
                .foregroundStyle(subColor)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusCard,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }

    private func usageLimitChartStrip(_ payload: CapacityPayload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottom) {
                // 1px hairline horizontal gridlines (0%, 50%, 100%)
                VStack(spacing: 0) {
                    Rectangle().fill(NaradaTheme.adaptiveHairline).frame(height: 1)
                    Spacer(minLength: 0)
                    Rectangle().fill(NaradaTheme.adaptiveHairlineSubtle).frame(height: 1)
                    Spacer(minLength: 0)
                    Rectangle().fill(NaradaTheme.adaptiveHairline).frame(height: 1)
                }
                .frame(height: 60)

                HStack(alignment: .bottom, spacing: 14) {
                    ForEach(payload.rows) { row in
                        let hasReading = !row.stale && row.source != "unknown" && row.usedPct != nil
                        let frac = hasReading ? min(1.0, max(0.0, (row.usedPct ?? 0) / 100.0)) : 0.0
                        let barColor: Color = {
                            if !hasReading { return NaradaTheme.warning.opacity(0.35) }
                            if (row.usedPct ?? 0) >= 80 { return NaradaTheme.danger }
                            if (row.usedPct ?? 0) >= 50 { return NaradaTheme.warning }
                            return NaradaTheme.accent
                        }()

                        VStack(spacing: 6) {
                            ZStack(alignment: .bottom) {
                                Color.clear.frame(height: 60)
                                if hasReading {
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                        .fill(barColor)
                                        .frame(height: 60 * frac)
                                } else {
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                        .strokeBorder(NaradaTheme.adaptiveHairlineStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                                        .frame(height: 18)
                                }
                            }
                            .frame(maxWidth: .infinity)

                            Text("\(row.agent) · \(row.window)")
                                .font(NaradaType.meta)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.muted)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(NaradaTheme.canvasSoft.opacity(0.22))
    }

    private func policyColumn(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.muted)
            Text(detail)
                .font(NaradaType.mono)
                .foregroundStyle(NaradaTheme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var modeToggle: some View {
        HStack(spacing: 2) {
            ForEach(CapacityMode.allCases) { item in
                let isSelected = mode == item
                Button {
                    NaradaSound.shared.play(.select)
                    withAnimation(Motion.glide) {
                        mode = item
                    }
                } label: {
                    Text(item.rawValue)
                        .font(NaradaType.legend)
                        .foregroundStyle(isSelected ? NaradaTheme.ink : NaradaTheme.muted)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(NaradaTheme.canvasCard)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                            .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                                    )
                                    .matchedGeometryEffect(id: "capacityModeThumb", in: modeNS)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.chrome,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: false
        )
    }

    private func agentRow(
        _ card: (agent: String, plan: String, rows: [CapacityReading]),
        payload: CapacityPayload,
        isHovered: Bool
    ) -> some View {
        let isBestHeavy = payload.heavy == card.agent
        let isBestStd = payload.standard == card.agent && !isBestHeavy

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text(card.agent)
                    .font(NaradaType.bodyEmphasis)
                    .foregroundStyle(NaradaTheme.ink)

                if !card.plan.isEmpty {
                    Text(card.plan)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                }

                if isBestHeavy {
                    NaradaStatusCapsule(text: "Best headroom", color: NaradaTheme.success, showDot: false)
                } else if isBestStd {
                    NaradaStatusCapsule(text: "Standard pick", color: NaradaTheme.accent, showDot: false)
                }

                Spacer(minLength: 0)
            }

            ForEach(card.rows) { row in
                windowRow(row)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isHovered ? NaradaTheme.hoverWash : Color.clear)
        .animation(Motion.hover, value: isHovered)
        .accessibilityElement(children: .combine)
    }

    private func windowRow(_ row: CapacityReading) -> some View {
        let isAlert = row.stale || row.source == "unknown"
        let fraction = (row.stale || row.usedPct == nil) ? 0 : min(1, max(0, (row.usedPct ?? 0) / 100))
        let fillColor: Color = {
            if isAlert { return NaradaTheme.warning }
            if (row.usedPct ?? 0) >= 80 { return NaradaTheme.danger }
            if (row.usedPct ?? 0) >= 50 { return NaradaTheme.warning }
            return row.source == "estimated" ? NaradaTheme.muted : NaradaTheme.accent
        }()

        let tipText: String = {
            if !row.note.isEmpty { return row.note }
            if row.source == "live" && !row.stale {
                return "Live percentage reported directly by local AI tool hook."
            }
            if row.source == "estimated" {
                return "Estimated reading — verify exact usage limit inside the tool CLI before heavy runs."
            }
            return "No recent reading reported yet for this window."
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text(row.window)
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.muted)
                    .frame(width: 48, alignment: .leading)

                Text(CapacityCopy.windowValue(row))
                    .font(NaradaType.bodyEmphasis)
                    .foregroundStyle(isAlert ? NaradaTheme.warning : NaradaTheme.ink)
                    .monospacedDigit()

                NaradaInfoTip(text: tipText)

                Spacer(minLength: 0)

                sourceBadge(row.source, stale: row.stale)
            }

            // Threshold-ticked animated bar (50% and 80% adaptive hairline ticks)
            NaradaAnimatedBar(
                fraction: fraction,
                color: fillColor,
                height: 6,
                showThresholdTicks: true
            )
            .accessibilityHidden(true)

            HStack(spacing: 12) {
                if let reset = CapacityCopy.resetLine(row.resetsAt, now: now) {
                    Text(reset)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
                if !row.stale && row.usedPct != nil {
                    Text("Ticks at 50% · 80%")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                }
            }
        }
    }

    private func liveTPMTable(_ payload: CapacityPayload, hoveredId: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            NaradaMetricColumnHeader(columns: [
                ("Agent", 120, .leading),
                ("Window", 72, .leading),
                ("Source", nil, .leading),
                ("Age", 80, .trailing),
                ("Reading", 110, .trailing),
            ])

            ForEach(Array(payload.rows.enumerated()), id: \.element.id) { index, row in
                let rowId = "tpm-\(row.id)"
                let isHovered = hoveredId == rowId
                HStack(spacing: 12) {
                    Text(row.agent)
                        .font(NaradaType.monoSmall)
                        .foregroundStyle(NaradaTheme.ink)
                        .lineLimit(1)
                        .frame(width: 120, alignment: .leading)

                    Text(row.window)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .frame(width: 72, alignment: .leading)

                    HStack(spacing: 6) {
                        sourceBadge(row.source, stale: row.stale)
                        if !row.note.isEmpty {
                            Text(row.note)
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(row.ageMinutes.map { "\($0)m" } ?? "—")
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                        .frame(width: 80, alignment: .trailing)

                    Text(row.source == "live" && !row.stale ? CapacityCopy.windowValue(row) : "No live TPM")
                        .font(NaradaType.monoSmall)
                        .monospacedDigit()
                        .foregroundStyle(row.source == "live" && !row.stale ? NaradaTheme.ink : NaradaTheme.muted)
                        .frame(width: 110, alignment: .trailing)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(isHovered ? NaradaTheme.hoverWash : Color.clear)
                .superHoverItem(id: rowId, in: "capacityHover")

                if index < payload.rows.count - 1 {
                    NaradaHairline(subtle: true)
                }
            }

            HStack(spacing: 6) {
                NaradaIcon(.info, size: 12)
                    .foregroundStyle(NaradaTheme.muted)
                Text("Live TPM updates appear here when an AI tool hook emits token-per-minute telemetry.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NaradaTheme.chrome)
        }
    }

    private func activeLocksCard(hoveredId: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Active file locks & timers")
                    .font(NaradaType.sectionLarge)
                    .foregroundStyle(NaradaTheme.ink)
                NaradaInfoTip(text: "Locks expire automatically when the timer reaches zero or when an AI tool finishes its run.")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(NaradaTheme.chrome.opacity(0.6))

            NaradaHairline(subtle: false)

            NaradaMetricColumnHeader(columns: [
                ("Lock ID", 110, .leading),
                ("AI tool", 116, .leading),
                ("Locked task", nil, .leading),
                ("Time left", 116, .leading),
                ("Controls", 110, .trailing),
            ])

            ForEach(Array(activeClaims.enumerated()), id: \.element.id) { index, task in
                let rowId = "cap-lock-\(task.id)"
                let isHovered = hoveredId == rowId
                HStack(spacing: 12) {
                    Text(task.id)
                        .font(NaradaType.monoSmall)
                        .foregroundStyle(NaradaTheme.ink)
                        .lineLimit(1)
                        .frame(width: 110, alignment: .leading)

                    Text(task.claimOwner ?? "—")
                        .font(NaradaType.chrome)
                        .foregroundStyle(NaradaTheme.body)
                        .lineLimit(1)
                        .frame(width: 116, alignment: .leading)

                    Text(task.title)
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Group {
                        if let until = task.claimUntil {
                            LeaseCountdownText(claimUntil: until)
                        } else {
                            Text("Active")
                                .font(NaradaType.monoSmall)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                    }
                    .frame(width: 116, alignment: .leading)

                    HStack(spacing: 6) {
                        Button("Unlock") {
                            NaradaSound.shared.play(.toggle)
                            hubStore?.unclaimTask(taskId: task.id, claimId: task.claimId)
                        }
                        .buttonStyle(NaradaActionStyle(kind: .secondary))
                        .disabled(task.status != "claimed" || hubStore == nil)
                        .help("Release this claim lock so another agent can pick it up")
                        .accessibilityLabel("Unlock task \(task.id)")
                    }
                    .frame(width: 110, alignment: .trailing)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(isHovered ? NaradaTheme.hoverWash : Color.clear)
                .superHoverItem(id: rowId, in: "capacityHover")

                if index < activeClaims.count - 1 {
                    NaradaHairline(subtle: true)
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

    private func sourceBadge(_ source: String, stale: Bool) -> some View {
        let color: Color = {
            if stale || source == "estimated" { return NaradaTheme.warning }
            if source == "live" { return NaradaTheme.success }
            return NaradaTheme.muted
        }()
        return NaradaStatusCapsule(
            text: source,
            color: color,
            showDot: source == "live" && !stale,
            live: source == "live" && !stale
        )
    }

    private func grouped(_ payload: CapacityPayload) -> [(agent: String, plan: String, rows: [CapacityReading])] {
        var order: [String] = []
        for row in payload.rows where !order.contains(row.agent) {
            order.append(row.agent)
        }
        return order.map { agent in
            let rows = payload.rows.filter { $0.agent == agent }
            return (agent, rows.first?.plan ?? "", rows)
        }
    }
}
