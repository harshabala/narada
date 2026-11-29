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

enum CapacityCopy {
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

struct CapacityTabView: View {
    var hubStore: HubStore?
    var preset: CapacityPayload?
    var scrollable = true
    var now = Date()
    var reduceMotion = Motion.reduce

    @State private var loaded: CapacityPayload?
    @State private var failed = false

    private var shown: CapacityPayload? { preset ?? loaded }

    var body: some View {
        Group {
            if scrollable {
                ScrollView { column }
            } else {
                column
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

    private var column: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let shown {
                content(shown)
            } else if failed {
                Text("Could not load capacity. The local Narada bridge may be offline.")
                    .font(NaradaType.body)
                    .foregroundStyle(NaradaTheme.body)
            } else {
                Text("Loading capacity…")
                    .font(NaradaType.body)
                    .foregroundStyle(NaradaTheme.muted)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func content(_ payload: CapacityPayload) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(CapacityCopy.bestLine("heavy", payload.heavy, payload))
                .font(NaradaType.body)
                .foregroundStyle(NaradaTheme.ink)
            Text(CapacityCopy.bestLine("standard", payload.standard, payload))
                .font(NaradaType.body)
                .foregroundStyle(NaradaTheme.body)
            ForEach(grouped(payload), id: \.agent) { card in
                cardView(card)
            }
        }
    }

    private func cardView(_ card: (agent: String, plan: String, rows: [CapacityReading])) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(card.agent)
                    .font(NaradaType.body)
                    .foregroundStyle(NaradaTheme.ink)
                if !card.plan.isEmpty {
                    Text(card.plan)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                }
                Spacer(minLength: 0)
            }
            ForEach(card.rows) { row in
                windowRow(row)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NaradaTheme.canvasCard)
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                .stroke(NaradaTheme.hairline, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func windowRow(_ row: CapacityReading) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(row.window)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                Text(CapacityCopy.windowValue(row))
                    .font(NaradaType.body)
                    .foregroundStyle(row.stale || row.source == "unknown" ? NaradaTheme.accentSunset : NaradaTheme.ink)
                    .monospacedDigit()
                Spacer(minLength: 0)
                if row.source == "live" || row.source == "estimated" {
                    Text(row.source)
                        .font(NaradaType.meta)
                        .foregroundStyle(row.source == "live" ? NaradaTheme.success : NaradaTheme.muted)
                }
            }
            bar(for: row)
            if let reset = CapacityCopy.resetLine(row.resetsAt, now: now) {
                Text(reset)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
            }
        }
    }

    private func bar(for row: CapacityReading) -> some View {
        let fraction = (row.stale || row.usedPct == nil) ? 0 : min(1, max(0, (row.usedPct ?? 0) / 100))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(NaradaTheme.canvasSoft)
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(row.source == "estimated" ? NaradaTheme.muted : NaradaTheme.success)
                    .frame(width: geo.size.width * fraction)
            }
        }
        .frame(height: 6)
        .animation(CapacityCopy.animatesBars(reduceMotion: reduceMotion) ? Motion.animation(.state) : nil, value: fraction)
        .accessibilityHidden(true)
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
