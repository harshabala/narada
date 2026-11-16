import SwiftUI

// The owner's view of one project, in plain language: what starting an agent costs,
// how big the shared brief is, who asked whom to do what, and what each agent last said.

struct OwnerViewDTO: Codable, Equatable {
    struct TokenRow: Codable, Equatable, Identifiable {
        let agent: String
        let sessions: Int
        let withEdit: Int
        let fresh: Int?
        let total: Int?
        let exact: Bool
        var id: String { agent }
    }
    struct Tokens: Codable, Equatable {
        let ready: Bool
        let rows: [TokenRow]
    }
    struct Brief: Codable, Equatable {
        let tokens: Int
        let budget: Int
    }
    struct Assignment: Codable, Equatable, Identifiable {
        let id: String
        let from: String
        let to: String
        let goal: String
        let state: String
        let result: String
    }
    struct Report: Codable, Equatable, Identifiable {
        let agent: String
        let summary: String
        let ts: String
        var id: String { agent }
    }
    let project: String
    let tokens: Tokens
    let brief: Brief?
    let assignments: [Assignment]
    let lastReported: [Report]
}

enum OwnerOverviewPhase: Equatable {
    case loading
    case failed
    case loaded(OwnerViewDTO)
}

/// Plain-language wording kept apart from the view so it can be tested.
enum OwnerOverviewText {
    static func number(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }

    static func state(_ raw: String) -> String {
        switch raw {
        case "pending": return "Waiting to be picked up"
        case "picked_up": return "In progress"
        case "done": return "Done"
        case "declined": return "Declined"
        case "superseded": return "Replaced or withdrawn"
        default: return raw
        }
    }

    static func tokenLine(_ row: OwnerViewDTO.TokenRow) -> String {
        guard let fresh = row.fresh, let total = row.total else { return "No measurement yet" }
        let bound = row.exact ? "" : " (an upper bound: this agent only reports per turn)"
        return "\(number(fresh)) new tokens, \(number(total)) counting everything re-read\(bound)"
    }

    static func briefLine(_ brief: OwnerViewDTO.Brief) -> String {
        "A new agent starts from a summary of about \(number(brief.tokens)) tokens (the limit is \(number(brief.budget)))."
    }

    static func relative(_ iso: String, now: Date = Date()) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        guard let date = f.date(from: iso) ?? plain.date(from: iso) else { return "" }
        let r = RelativeDateTimeFormatter()
        r.unitsStyle = .full
        return r.localizedString(for: date, relativeTo: now)
    }
}

struct OwnerOverviewTab: View {
    @ObservedObject var hubStore: HubStore
    /// Set by screenshots and tests; otherwise the tab loads from the bridge.
    var preset: OwnerOverviewPhase? = nil
    /// Offscreen screenshots (StateRenderer) cannot draw a ScrollView.
    var scrollable = true
    @State private var phase: OwnerOverviewPhase = .loading

    private var shown: OwnerOverviewPhase { preset ?? phase }

    var body: some View {
        Group {
            if scrollable { ScrollView { column } } else { column }
        }
        .task(id: hubStore.selectedProject) {
            guard preset == nil else { return }
            // The first look at past sessions runs in the background, so keep asking until it is ready.
            while !Task.isCancelled {
                await load()
                if case .loaded(let v) = phase, v.tokens.ready { return }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    private var column: some View {
            VStack(alignment: .leading, spacing: 20) {
                switch shown {
                case .loading:
                    OverviewNote(text: "Loading the overview…", symbol: "ellipsis")
                case .failed:
                    VStack(alignment: .leading, spacing: 10) {
                        OverviewNote(text: "Could not load the overview. The local Narada bridge may be offline.", symbol: "bolt.slash")
                        ActionButton(title: "Try again", systemName: "arrow.clockwise", kind: .secondary) {
                            Task { await load() }
                        }
                    }
                case .loaded(let view):
                    OverviewContent(view: view)
                        .transition(Motion.transition(.state))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(Motion.animation(.state), value: shown)
    }

    private func load() async {
        guard let project = hubStore.selectedProject else { return }
        do {
            let v = try await hubStore.client.ownerView(project: project)
            guard hubStore.selectedProject == project else { return }
            phase = .loaded(v)
        } catch {
            if case .loaded = phase { return } // keep showing the last good data
            phase = .failed
        }
    }
}

private struct OverviewNote: View {
    let text: String
    let symbol: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .font(NaradaType.iconChrome)
                .foregroundStyle(NaradaTheme.muted)
                .accessibilityHidden(true)
            Text(text)
                .font(NaradaType.body)
                .foregroundStyle(NaradaTheme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct OverviewSection<Content: View>: View {
    let title: String
    let caption: String?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(NaradaType.section)
                .foregroundStyle(NaradaTheme.ink)
            if let caption {
                Text(caption)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 8) { content }
            Rectangle().fill(NaradaTheme.hairline).frame(height: 1).padding(.top, 4)
        }
    }
}

private struct OverviewContent: View {
    let view: OwnerViewDTO

    var body: some View {
        OverviewSection(
            title: "What it costs an agent to get started",
            caption: "Typical tokens an agent used before its first edit, from past sessions that began fresh. Lower is better."
        ) {
            if !view.tokens.ready {
                OverviewNote(text: "Reading past sessions…", symbol: "ellipsis")
            } else if view.tokens.rows.isEmpty {
                OverviewNote(text: "No past sessions with an edit were found for this project.", symbol: "tray")
            } else {
                ForEach(view.tokens.rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.agent).font(NaradaType.body).foregroundStyle(NaradaTheme.ink)
                        Text(OwnerOverviewText.tokenLine(row)).font(NaradaType.meta).foregroundStyle(NaradaTheme.body)
                        Text("Based on \(row.withEdit) session\(row.withEdit == 1 ? "" : "s")")
                            .font(NaradaType.meta).foregroundStyle(NaradaTheme.muted)
                    }
                }
            }
        }

        OverviewSection(title: "The shared project summary", caption: nil) {
            if let brief = view.brief {
                Text(OwnerOverviewText.briefLine(brief)).font(NaradaType.body).foregroundStyle(NaradaTheme.body)
            } else {
                OverviewNote(text: "No summary has been built for this project yet.", symbol: "tray")
            }
        }

        OverviewSection(title: "Instructions passed between agents", caption: nil) {
            if view.assignments.isEmpty {
                OverviewNote(text: "No instructions have been left for other agents yet.", symbol: "tray")
            } else {
                ForEach(view.assignments) { a in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(a.from) asked \(a.to): \(a.goal)")
                            .font(NaradaType.body).foregroundStyle(NaradaTheme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(OwnerOverviewText.state(a.state))
                            .font(NaradaType.meta)
                            .foregroundStyle(a.state == "declined" ? NaradaTheme.accentSunset : (a.state == "done" ? NaradaTheme.success : NaradaTheme.muted))
                        if !a.result.isEmpty {
                            Text(a.result).font(NaradaType.meta).foregroundStyle(NaradaTheme.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }

        OverviewSection(title: "What each agent last reported", caption: nil) {
            if view.lastReported.isEmpty {
                OverviewNote(text: "No agent has reported on this project yet.", symbol: "tray")
            } else {
                ForEach(view.lastReported) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(r.agent).font(NaradaType.body).foregroundStyle(NaradaTheme.ink)
                            Text(OwnerOverviewText.relative(r.ts)).font(NaradaType.meta).foregroundStyle(NaradaTheme.muted)
                        }
                        Text(r.summary).font(NaradaType.meta).foregroundStyle(NaradaTheme.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
