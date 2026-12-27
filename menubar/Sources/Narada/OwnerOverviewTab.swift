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

private enum OverviewBreakdownMode: String, CaseIterable, Identifiable {
    case byAgent = "By AI tool"
    case bySurface = "By focus area"
    var id: String { rawValue }
}

private enum OverviewContextPanel {
    case goals
    case prd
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
            if scrollable {
                SuperHoverRegion(name: "overviewHover") { hoveredId in
                    ScrollView { column(hoveredId: hoveredId) }
                }
            } else {
                column(hoveredId: nil)
            }
        }
        .task(id: hubStore.selectedProject) {
            guard preset == nil else { return }
            while !Task.isCancelled {
                await load()
                if case .loaded(let v) = phase, v.tokens.ready { return }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    private func column(hoveredId: String?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // 1. Compact Project Context Strip (About + Goals + Plan in progressive disclosure)
            if let project = hubStore.selectedProject {
                OverviewAboutCard(hubStore: hubStore, project: project)
            }

            switch shown {
            case .loading:
                VStack(alignment: .leading, spacing: 14) {
                    OverviewNote(text: "Loading the overview…", icon: .hourglass)
                    SkeletonRowsView(rowCount: 2)
                }
            case .failed:
                VStack(alignment: .leading, spacing: 12) {
                    OverviewNote(text: "Could not load the overview. The local Narada bridge may be offline.", icon: .wifiSlash)
                    ActionButton(title: "Try again", icon: .arrowClockwise, kind: .secondary) {
                        Task { await load() }
                    }
                }
                .padding(16)
                .naradaSquircle(cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard, litTop: true)
            case .loaded(let view):
                OverviewContent(view: view, hoveredId: hoveredId)
                    .transition(Motion.transition(.state))
            }
        }
        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        .padding(.vertical, 24)
        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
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
            if case .loaded = phase { return }
            phase = .failed
        }
    }
}

private struct OverviewNote: View {
    let text: String
    let icon: NaradaIconName
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            NaradaIcon(icon, size: NaradaIconSize.compact)
                .foregroundStyle(NaradaTheme.muted)
                .accessibilityHidden(true)
            Text(text)
                .font(NaradaType.body)
                .foregroundStyle(NaradaTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - 1. Compact Project Context Strip (About + Goals + Project Plan)

private struct OverviewAboutCard: View {
    @ObservedObject var hubStore: HubStore
    let project: String

    @State private var meta: NaradaProjectMeta?
    @State private var aboutDraft: String = ""
    @State private var isEditingAbout: Bool = false
    @State private var activePanel: OverviewContextPanel? = nil
    @State private var isAddingGoal: Bool = false
    @State private var newGoalTitle: String = ""
    @State private var isEditingPRD: Bool = false
    @State private var prdDraft: String = ""
    @State private var justSaved: Bool = false
    @FocusState private var goalInputFocused: Bool
    @FocusState private var aboutInputFocused: Bool

    private var currentMeta: NaradaProjectMeta {
        meta ?? hubStore.metaStore.load(project: project)
    }

    private var aboutDirty: Bool {
        aboutDraft.trimmingCharacters(in: .whitespacesAndNewlines) != currentMeta.about.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        let m = currentMeta
        let completedGoals = m.goals.filter(\.done).count
        let prdLines = m.prdMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? 0
            : m.prdMarkdown.split(whereSeparator: \.isNewline).count

        VStack(alignment: .leading, spacing: 0) {
            // Compact summary header row
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    if isEditingAbout {
                        HStack(alignment: .top, spacing: 8) {
                            TextField("Short description of what this project does…", text: $aboutDraft, axis: .vertical)
                                .textFieldStyle(.plain)
                                .font(NaradaType.body)
                                .foregroundStyle(NaradaTheme.ink)
                                .lineLimit(1...3)
                                .focused($aboutInputFocused)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(NaradaTheme.canvasSoft, in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .strokeBorder(NaradaTheme.accent.opacity(0.6), lineWidth: 1)
                                )

                            Button("Save") {
                                var updated = currentMeta
                                updated.about = aboutDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                persist(updated)
                                isEditingAbout = false
                            }
                            .buttonStyle(NaradaActionStyle(kind: .primary))
                            .disabled(!aboutDirty)

                            Button("Cancel") {
                                aboutDraft = m.about
                                isEditingAbout = false
                            }
                            .buttonStyle(NaradaActionStyle(kind: .secondary))
                        }
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(m.about.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                 ? "Add a short project description so every AI tool starts with clear context."
                                 : m.about)
                                .font(NaradaType.body)
                                .foregroundStyle(m.about.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? NaradaTheme.muted : NaradaTheme.ink)
                                .lineLimit(2)

                            Button {
                                aboutDraft = m.about
                                isEditingAbout = true
                                aboutInputFocused = true
                            } label: {
                                NaradaIcon(.pencilSimple, size: NaradaIconSize.small)
                                    .foregroundStyle(NaradaTheme.muted)
                                    .frame(width: 20, height: 20)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Edit project description")
                            .accessibilityLabel("Edit project description")

                            if justSaved {
                                NaradaStatusCapsule(text: "Saved", color: NaradaTheme.success, showDot: false)
                                    .transition(.opacity)
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        Menu {
                            ForEach(NaradaProductType.allCases) { type in
                                Button {
                                    var updated = currentMeta
                                    updated.productType = type
                                    persist(updated)
                                } label: {
                                    HStack {
                                        Text(type.rawValue)
                                        if m.productType == type {
                                            Text("✓")
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(m.productType.rawValue)
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.body)
                                Image(nsImage: PhosphorCache.nsImage(.caretUpDown, size: 11))
                                    .renderingMode(.template)
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                            .contentShape(Rectangle())
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Change product type")

                        Text("·")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)

                        Text(prdLines > 0 ? "Project plan · \(prdLines) lines" : "No project plan yet")
                            .font(NaradaType.meta)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.muted)

                        Text("·")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)

                        Text("Updated \(NaradaTimeFormat.human(m.updatedAt))")
                            .font(NaradaType.meta)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Right progressive-disclosure toggles
                HStack(spacing: 8) {
                    Button {
                        NaradaSound.shared.play(.toggle)
                        withAnimation(Motion.animation(.state)) {
                            activePanel = activePanel == .goals ? nil : .goals
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(m.goals.isEmpty ? "0 goals" : "\(completedGoals)/\(m.goals.count) goals")
                                .font(NaradaType.chrome)
                                .monospacedDigit()
                                .foregroundStyle(activePanel == .goals ? NaradaTheme.ink : NaradaTheme.body)
                            NaradaIcon(activePanel == .goals ? .caretDown : .caretRight, size: 11)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(activePanel == .goals ? NaradaTheme.canvasHover : NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(activePanel == .goals ? NaradaTheme.adaptiveHairlineStrong : NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize()

                    Button {
                        NaradaSound.shared.play(.toggle)
                        withAnimation(Motion.animation(.state)) {
                            activePanel = activePanel == .prd ? nil : .prd
                        }
                    } label: {
                        HStack(spacing: 5) {
                            NaradaIcon(.textAlignLeft, size: NaradaIconSize.small)
                                .foregroundStyle(NaradaTheme.body)
                            Text("View plan")
                                .font(NaradaType.chrome)
                                .foregroundStyle(NaradaTheme.ink)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(activePanel == .prd ? NaradaTheme.canvasHover : NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            // Expandable inline drawer for Goals & Project plan
            if let panel = activePanel {
                NaradaHairline(subtle: false)
                VStack(alignment: .leading, spacing: 10) {
                    if panel == .goals {
                        HStack {
                            Text("Product goals")
                                .font(NaradaType.legend)
                                .foregroundStyle(NaradaTheme.ink)
                            Spacer(minLength: 0)
                            Button {
                                isAddingGoal = true
                                goalInputFocused = true
                            } label: {
                                Text("+ Add goal")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.accent)
                            }
                            .buttonStyle(.plain)
                        }

                        if m.goals.isEmpty && !isAddingGoal {
                            Text("No product goals added yet.")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        } else {
                            VStack(spacing: 6) {
                                ForEach(m.goals) { goal in
                                    HStack(spacing: 9) {
                                        Button {
                                            var updated = currentMeta
                                            if let idx = updated.goals.firstIndex(where: { $0.id == goal.id }) {
                                                updated.goals[idx].done.toggle()
                                                persist(updated)
                                            }
                                        } label: {
                                            NaradaIcon(goal.done ? .checkCircle : .circle, size: NaradaIconSize.compact)
                                                .foregroundStyle(goal.done ? NaradaTheme.success : NaradaTheme.accent)
                                                .frame(width: 20, height: 20)
                                        }
                                        .buttonStyle(.plain)

                                        Text(goal.title)
                                            .font(NaradaType.body)
                                            .strikethrough(goal.done, color: NaradaTheme.muted)
                                            .foregroundStyle(goal.done ? NaradaTheme.muted : NaradaTheme.body)
                                            .frame(maxWidth: .infinity, alignment: .leading)

                                        Button {
                                            var updated = currentMeta
                                            updated.goals.removeAll { $0.id == goal.id }
                                            persist(updated)
                                        } label: {
                                            NaradaIcon(.x, size: 11)
                                                .foregroundStyle(NaradaTheme.muted)
                                                .frame(width: 20, height: 20)
                                        }
                                        .buttonStyle(.plain)
                                        .help("Remove goal")
                                    }
                                }
                            }
                        }

                        if isAddingGoal {
                            HStack(spacing: 8) {
                                TextField("Add a product goal…", text: $newGoalTitle)
                                    .textFieldStyle(.plain)
                                    .font(NaradaType.body)
                                    .foregroundStyle(NaradaTheme.ink)
                                    .focused($goalInputFocused)
                                    .padding(.horizontal, 10)
                                    .frame(height: 28)
                                    .background(NaradaTheme.canvasCard, in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                            .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                                    )
                                    .onSubmit { appendGoal() }

                                Button("Save") { appendGoal() }
                                    .buttonStyle(NaradaActionStyle(kind: .primary))
                                    .disabled(newGoalTitle.trimmingCharacters(in: .whitespaces).isEmpty)

                                Button("Cancel") {
                                    newGoalTitle = ""
                                    isAddingGoal = false
                                }
                                .buttonStyle(NaradaActionStyle(kind: .secondary))
                            }
                        }
                    } else {
                        HStack {
                            HStack(spacing: 8) {
                                Text("Project plan")
                                    .font(NaradaType.legend)
                                    .foregroundStyle(NaradaTheme.ink)
                                Text(isEditingPRD ? "Editing" : "Saved")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                            Spacer(minLength: 0)
                            if !isEditingPRD {
                                Button("Edit plan") {
                                    prdDraft = m.prdMarkdown
                                    withAnimation(Motion.animation(.state)) {
                                        isEditingPRD = true
                                    }
                                }
                                .buttonStyle(NaradaActionStyle(kind: .secondary))
                            }
                        }

                        if isEditingPRD {
                            TextEditor(text: $prdDraft)
                                .font(NaradaType.mono)
                                .foregroundStyle(NaradaTheme.ink)
                                .scrollContentBackground(.hidden)
                                .padding(10)
                                .frame(minHeight: 132)
                                .background(NaradaTheme.canvasCard, in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .strokeBorder(NaradaTheme.accent.opacity(0.6), lineWidth: 1)
                                )

                            HStack(spacing: 8) {
                                Spacer(minLength: 0)
                                Button("Cancel") {
                                    prdDraft = m.prdMarkdown
                                    withAnimation(Motion.animation(.state)) {
                                        isEditingPRD = false
                                    }
                                }
                                .buttonStyle(NaradaActionStyle(kind: .secondary))

                                Button("Save plan") {
                                    var updated = currentMeta
                                    updated.prdMarkdown = prdDraft
                                    persist(updated)
                                    withAnimation(Motion.animation(.state)) {
                                        isEditingPRD = false
                                    }
                                }
                                .buttonStyle(NaradaActionStyle(kind: .primary))
                            }
                        } else if m.prdMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("No project plan written yet. Click Edit plan to capture scope, constraints, and acceptance criteria.")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        } else {
                            FormattedMarkdownView(markdown: m.prdMarkdown)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .fill(NaradaTheme.canvasCard)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                                )
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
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
        .onAppear { reload() }
        .onChange(of: project) { _, _ in reload() }
    }

    private func reload() {
        let loaded = hubStore.metaStore.load(project: project)
        meta = loaded
        aboutDraft = loaded.about
        prdDraft = loaded.prdMarkdown
        isEditingAbout = false
        isEditingPRD = false
        isAddingGoal = false
        newGoalTitle = ""
    }

    private func appendGoal() {
        let trimmed = newGoalTitle.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        var updated = currentMeta
        updated.goals.append(NaradaProjectGoal(title: trimmed))
        persist(updated)
        newGoalTitle = ""
        isAddingGoal = false
    }

    private func persist(_ updated: NaradaProjectMeta) {
        hubStore.metaStore.save(updated)
        meta = updated
        aboutDraft = updated.about
        prdDraft = updated.prdMarkdown
        NaradaSound.shared.play(.complete)
        withAnimation(Motion.animation(.state)) {
            justSaved = true
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            withAnimation(Motion.animation(.state)) {
                justSaved = false
            }
        }
    }
}

// MARK: - 2. Who Worked on This & How Much + Summary Metrics

private struct OverviewContent: View {
    let view: OwnerViewDTO
    let hoveredId: String?
    @State private var breakdownMode: OverviewBreakdownMode = .byAgent
    @State private var expandedAgentId: String? = nil
    @State private var isAssignmentsExpanded: Bool = true
    @Namespace private var breakdownNS

    private var summarySubtitle: String {
        let totalFresh = view.tokens.rows.compactMap(\.fresh).reduce(0, +)
        let totalAll = view.tokens.rows.compactMap(\.total).reduce(0, +)
        let totalSessions = view.tokens.rows.map(\.sessions).reduce(0, +)
        if view.tokens.rows.isEmpty {
            return "No sessions recorded yet"
        }
        return "\(view.tokens.rows.count) active · \(compactNumber(totalFresh)) new · \(compactNumber(totalAll)) total · \(totalSessions) sessions"
    }

    private func compactNumber(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.2fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return "\(n / 1_000)K" }
        return "\(n)"
    }

    var body: some View {
        OverviewHeroCard(view: view)

        // Who worked on this & how much (exact Stitch minimal card)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Who worked on this & how much")
                            .font(NaradaType.sectionLarge)
                            .foregroundStyle(NaradaTheme.ink)
                            .accessibilityAddTraits(.isHeader)
                        NaradaInfoTip(text: "Click any AI tool row to inspect its session counts and measurement type, or switch to the focus area view.")
                    }
                    Text(summarySubtitle)
                        .font(NaradaType.meta)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                }

                Spacer(minLength: 8)

                HStack(spacing: 2) {
                    ForEach(OverviewBreakdownMode.allCases) { item in
                        let selected = breakdownMode == item
                        Button {
                            NaradaSound.shared.play(.select)
                            withAnimation(Motion.glide) {
                                breakdownMode = item
                            }
                        } label: {
                            Text(item.rawValue)
                                .font(NaradaType.legend)
                                .foregroundStyle(selected ? NaradaTheme.ink : NaradaTheme.muted)
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background {
                                    if selected {
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                            .fill(NaradaTheme.canvasCard)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                                    .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                                            )
                                            .matchedGeometryEffect(id: "overviewBreakdownThumb", in: breakdownNS)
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
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(NaradaTheme.chrome.opacity(0.6))

            NaradaHairline(subtle: false)

            if !view.tokens.ready {
                OverviewNote(text: "Reading past sessions…", icon: .hourglass)
                    .padding(16)
            } else if view.tokens.rows.isEmpty && view.brief == nil {
                OverviewNote(text: "No past sessions with an edit were found for this project.", icon: .tray)
                    .padding(16)
            } else if breakdownMode == .byAgent {
                byAgentBreakdown
            } else {
                bySurfaceBreakdown
                    .padding(16)
            }
        }
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusCard,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )

        // Quiet editorial footer strips for Assignments & Latest Reports
        VStack(alignment: .leading, spacing: 0) {
            Button {
                NaradaSound.shared.play(.toggle)
                withAnimation(Motion.animation(.state)) {
                    isAssignmentsExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Text("Instructions passed between agents")
                        .font(NaradaType.bodyEmphasis)
                        .foregroundStyle(NaradaTheme.ink)
                    Text("\(view.assignments.count)")
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                    Spacer(minLength: 0)
                    Text(isAssignmentsExpanded ? "Hide" : "Show")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                    NaradaIcon(isAssignmentsExpanded ? .caretDown : .caretRight, size: 11)
                        .foregroundStyle(NaradaTheme.muted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isAssignmentsExpanded {
                NaradaHairline(subtle: true)
                if view.assignments.isEmpty {
                    OverviewNote(text: "No instructions have been left for other agents yet.", icon: .tray)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(view.assignments.enumerated()), id: \.element.id) { index, a in
                            let rowId = "asg-\(a.id)"
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(a.from) asked \(a.to): \(a.goal)")
                                        .font(NaradaType.body)
                                        .foregroundStyle(NaradaTheme.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if !a.result.isEmpty {
                                        Text(a.result)
                                            .font(NaradaType.meta)
                                            .foregroundStyle(NaradaTheme.muted)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                Spacer(minLength: 10)
                                NaradaStatusCapsule(
                                    text: OwnerOverviewText.state(a.state),
                                    color: stateColor(a.state),
                                    showDot: true
                                )
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(hoveredId == rowId ? NaradaTheme.hoverWash : Color.clear)
                            .superHoverItem(id: rowId, in: "overviewHover")

                            if index < view.assignments.count - 1 {
                                NaradaHairline(subtle: true)
                            }
                        }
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

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("What each agent last reported")
                    .font(NaradaType.bodyEmphasis)
                    .foregroundStyle(NaradaTheme.ink)
                Text("\(view.lastReported.count)")
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)

            NaradaHairline(subtle: true)

            if view.lastReported.isEmpty {
                OverviewNote(text: "No agent has reported on this project yet.", icon: .tray)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(view.lastReported.enumerated()), id: \.element.id) { index, r in
                        let rowId = "rep-\(r.id)"
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.agent)
                                    .font(NaradaType.bodyEmphasis)
                                    .foregroundStyle(NaradaTheme.ink)
                                Text(r.summary)
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.body)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 10)
                            Text(OwnerOverviewText.relative(r.ts))
                                .font(NaradaType.mono)
                                .foregroundStyle(NaradaTheme.muted)
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(hoveredId == rowId ? NaradaTheme.hoverWash : Color.clear)
                        .superHoverItem(id: rowId, in: "overviewHover")

                        if index < view.lastReported.count - 1 {
                            NaradaHairline(subtle: true)
                        }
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

    private var byAgentBreakdown: some View {
        let totalFreshAll = max(1, view.tokens.rows.compactMap(\.fresh).reduce(0, +))
        let maxFresh = max(1, view.tokens.rows.compactMap(\.fresh).max() ?? 1)

        return VStack(spacing: 0) {
            ForEach(Array(view.tokens.rows.enumerated()), id: \.element.id) { index, row in
                let rowId = "tok-\(row.id)"
                let isExpanded = expandedAgentId == row.id
                let fraction = row.fresh.map { Double($0) / Double(maxFresh) } ?? 0
                let sharePct = row.fresh.map { Int((Double($0) / Double(totalFreshAll) * 100).rounded()) }
                let barColor: Color = {
                    if !row.exact { return NaradaTheme.warning }
                    switch index % 3 {
                    case 0: return NaradaTheme.accent
                    case 1: return NaradaTheme.success
                    default: return NaradaTheme.body
                    }
                }()

                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        NaradaSound.shared.play(.toggle)
                        withAnimation(Motion.animation(.state)) {
                            expandedAgentId = isExpanded ? nil : row.id
                        }
                    } label: {
                        HStack(alignment: .center, spacing: 14) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 7) {
                                    Circle()
                                        .fill(barColor)
                                        .frame(width: 7, height: 7)
                                        .accessibilityHidden(true)
                                    Text(row.agent)
                                        .font(NaradaType.bodyEmphasis)
                                        .foregroundStyle(NaradaTheme.ink)
                                        .lineLimit(1)
                                }
                                Text("\(row.withEdit) of \(row.sessions) sessions with edit")
                                    .font(NaradaType.meta)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                                    .padding(.leading, 14)
                            }
                            .frame(width: 176, alignment: .leading)

                            NaradaAnimatedBar(
                                fraction: fraction,
                                color: barColor,
                                height: 6,
                                showThresholdTicks: false
                            )
                            .frame(maxWidth: .infinity)

                            Text(row.fresh != nil && row.total != nil
                                 ? "\(compactNumber(row.fresh!)) new · \(compactNumber(row.total!)) total"
                                 : "No measurement")
                                .font(NaradaType.mono)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.body)
                                .lineLimit(1)
                                .frame(width: 164, alignment: .trailing)

                            Text(sharePct.map { "\($0)%" } ?? "—")
                                .font(NaradaType.monoSmall)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.ink)
                                .frame(width: 44, alignment: .trailing)

                            NaradaIcon(isExpanded ? .caretDown : .caretRight, size: 11)
                                .foregroundStyle(NaradaTheme.muted)
                                .frame(width: 14)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .background(hoveredId == rowId || isExpanded ? NaradaTheme.hoverWash : Color.clear)
                    .superHoverItem(id: rowId, in: "overviewHover")

                    if isExpanded {
                        NaradaHairline(subtle: true)
                        HStack(alignment: .top, spacing: 20) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Measurement summary")
                                    .font(NaradaType.legend)
                                    .foregroundStyle(NaradaTheme.muted)
                                Text(OwnerOverviewText.tokenLine(row))
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.body)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Source precision")
                                    .font(NaradaType.legend)
                                    .foregroundStyle(NaradaTheme.muted)
                                HStack(spacing: 5) {
                                    Text(row.exact ? "Exact per-tool count" : "Upper bound (per turn)")
                                        .font(NaradaType.meta)
                                        .foregroundStyle(row.exact ? NaradaTheme.success : NaradaTheme.warning)
                                    if !row.exact {
                                        NaradaInfoTip(text: "This agent only reports token usage per turn rather than per tool call, so the figure is an upper bound.")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(NaradaTheme.canvasSoft.opacity(0.35))
                        .transition(Motion.transition(.state))
                    }
                }

                if index < view.tokens.rows.count - 1 {
                    NaradaHairline(subtle: false)
                }
            }
        }
    }

    private var bySurfaceBreakdown: some View {
        let totalFresh = view.tokens.rows.compactMap(\.fresh).reduce(0, +)
        let totalAll = view.tokens.rows.compactMap(\.total).reduce(0, +)
        let totalReread = max(0, totalAll - totalFresh)
        let hasUpperBound = view.tokens.rows.contains { !$0.exact }
        let briefTokens = view.brief?.tokens ?? 0
        let briefBudget = max(1, view.brief?.budget ?? 1)
        let maxTokenSlice = max(1, max(briefTokens, max(totalFresh, totalReread)))

        return VStack(spacing: 14) {
            if let brief = view.brief {
                surfaceRow(
                    title: "Shared project brief",
                    value: "\(OwnerOverviewText.number(brief.tokens)) / \(OwnerOverviewText.number(brief.budget))",
                    fraction: Double(brief.tokens) / Double(briefBudget),
                    color: Double(brief.tokens) / Double(briefBudget) > 0.85 ? NaradaTheme.warning : NaradaTheme.success,
                    tip: "Approximate size of the shared summary loaded when a new agent starts on this project."
                )
            }

            surfaceRow(
                title: "Fresh startup tokens",
                value: totalFresh > 0 ? OwnerOverviewText.number(totalFresh) : "—",
                fraction: Double(totalFresh) / Double(maxTokenSlice),
                color: hasUpperBound ? NaradaTheme.warning : NaradaTheme.accent,
                tip: hasUpperBound
                    ? "Combined new tokens across agents before their first edit. Includes at least one upper-bound estimate."
                    : "Exact combined new tokens across agents before their first edit."
            )

            surfaceRow(
                title: "Re-read context tokens",
                value: totalReread > 0 ? OwnerOverviewText.number(totalReread) : "—",
                fraction: Double(totalReread) / Double(maxTokenSlice),
                color: NaradaTheme.muted,
                tip: "Tokens re-read from cached or repeated context prior to the first edit."
            )
        }
    }

    private func surfaceRow(title: String, value: String, fraction: Double, color: Color, tip: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title)
                    .font(NaradaType.bodyEmphasis)
                    .foregroundStyle(NaradaTheme.ink)
                NaradaInfoTip(text: tip)
                Spacer(minLength: 8)
                Text(value)
                    .font(NaradaType.monoSmall)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.body)
            }
            NaradaAnimatedBar(fraction: fraction, color: color, height: 6, showThresholdTicks: true)
        }
    }

    private func stateColor(_ state: String) -> Color {
        switch state {
        case "done": return NaradaTheme.success
        case "declined": return NaradaTheme.warning
        case "picked_up": return NaradaTheme.accent
        default: return NaradaTheme.muted
        }
    }
}

private struct OverviewHeroCard: View {
    let view: OwnerViewDTO

    private var medianFreshTokens: Int? {
        let values = view.tokens.rows.compactMap(\.fresh).sorted()
        guard !values.isEmpty else { return nil }
        return values[values.count / 2]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text("Shared project summary")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.muted)
                        NaradaInfoTip(text: "Size of the shared brief injected into newly started agent sessions.")
                    }
                    if let brief = view.brief {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(OwnerOverviewText.number(brief.tokens))
                                .font(NaradaType.readout(22))
                                .foregroundStyle(NaradaTheme.ink)
                            Text("tokens")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                    } else {
                        Text("—")
                            .font(NaradaType.readout(22))
                            .foregroundStyle(NaradaTheme.muted)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text("Median first-edit cost")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.muted)
                        NaradaInfoTip(text: "Median new tokens consumed before an AI tool makes its first file edit.")
                    }
                    if let med = medianFreshTokens {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(OwnerOverviewText.number(med))
                                .font(NaradaType.readout(22))
                                .foregroundStyle(NaradaTheme.ink)
                            Text("new")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                    } else {
                        Text("—")
                            .font(NaradaType.readout(22))
                            .foregroundStyle(NaradaTheme.muted)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Reporting agents")
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.muted)
                    Text("\(view.lastReported.count)")
                        .font(NaradaType.readout(22))
                        .foregroundStyle(NaradaTheme.ink)
                }

                Spacer(minLength: 8)

                HarmonicWaveStrip(height: 18, tint: NaradaTheme.accent)
                    .frame(width: 56)
                    .padding(.top, 8)
            }

            if let brief = view.brief {
                let ratio = brief.budget > 0 ? min(1.0, max(0.0, Double(brief.tokens) / Double(brief.budget))) : 0
                VStack(alignment: .leading, spacing: 6) {
                    NaradaAnimatedBar(
                        fraction: ratio,
                        color: ratio > 0.85 ? NaradaTheme.warning : NaradaTheme.success,
                        height: 6,
                        showThresholdTicks: true
                    )
                    Text(OwnerOverviewText.briefLine(brief))
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                }
            } else {
                Text("No summary has been built for this project yet.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusCard,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }
}

/// Lightweight native Markdown renderer for the Overview Project Plan (PRD).
/// Supports headings (`#`/`##`/`###`), bullet and numbered lists, horizontal rules,
/// and inline bold/italic/code formatting via `AttributedString(markdown:)`.
private struct FormattedMarkdownView: View {
    let markdown: String

    private enum Block: Identifiable {
        case heading(level: Int, text: String, id: Int)
        case bullet(text: String, id: Int)
        case numbered(prefix: String, text: String, id: Int)
        case rule(id: Int)
        case paragraph(text: String, id: Int)

        var id: Int {
            switch self {
            case .heading(_, _, let id),
                 .bullet(_, let id),
                 .numbered(_, _, let id),
                 .rule(let id),
                 .paragraph(_, let id):
                return id
            }
        }
    }

    private var blocks: [Block] {
        var result: [Block] = []
        var nextId = 0
        var paraBuffer: [String] = []

        func flushParagraph() {
            guard !paraBuffer.isEmpty else { return }
            result.append(.paragraph(text: paraBuffer.joined(separator: " "), id: nextId))
            nextId += 1
            paraBuffer.removeAll(keepingCapacity: true)
        }

        for rawLine in markdown.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                flushParagraph()
                continue
            }
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                result.append(.rule(id: nextId)); nextId += 1
                continue
            }
            if trimmed.hasPrefix("### ") {
                flushParagraph()
                result.append(.heading(level: 3, text: String(trimmed.dropFirst(4)), id: nextId)); nextId += 1
                continue
            }
            if trimmed.hasPrefix("## ") {
                flushParagraph()
                result.append(.heading(level: 2, text: String(trimmed.dropFirst(3)), id: nextId)); nextId += 1
                continue
            }
            if trimmed.hasPrefix("# ") {
                flushParagraph()
                result.append(.heading(level: 1, text: String(trimmed.dropFirst(2)), id: nextId)); nextId += 1
                continue
            }
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                flushParagraph()
                result.append(.bullet(text: String(trimmed.dropFirst(2)), id: nextId)); nextId += 1
                continue
            }
            if let dot = trimmed.firstIndex(of: "."), dot != trimmed.startIndex {
                let prefix = trimmed[..<dot]
                let restIndex = trimmed.index(after: dot)
                if prefix.allSatisfy(\.isNumber),
                   restIndex < trimmed.endIndex,
                   trimmed[restIndex] == " " {
                    flushParagraph()
                    let textStart = trimmed.index(after: restIndex)
                    result.append(.numbered(prefix: "\(prefix).", text: String(trimmed[textStart...]), id: nextId))
                    nextId += 1
                    continue
                }
            }
            paraBuffer.append(trimmed)
        }
        flushParagraph()
        return result
    }

    private func inlineAttributed(_ raw: String, baseColor: Color) -> AttributedString {
        if let parsed = try? AttributedString(
            markdown: raw,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return parsed
        }
        return AttributedString(raw)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks) { block in
                switch block {
                case .heading(let level, let text, _):
                    Text(inlineAttributed(text, baseColor: NaradaTheme.ink))
                        .font(level == 1 ? .system(size: 15, weight: .semibold) : (level == 2 ? NaradaType.sectionLarge : NaradaType.section))
                        .foregroundStyle(NaradaTheme.ink)
                        .padding(.top, level == 1 ? 2 : 4)
                case .bullet(let text, _):
                    HStack(alignment: .top, spacing: 8) {
                        Text("•")
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.accent)
                        Text(inlineAttributed(text, baseColor: NaradaTheme.body))
                            .font(NaradaType.body)
                            .foregroundStyle(NaradaTheme.body)
                            .lineSpacing(2)
                    }
                    .padding(.leading, 4)
                case .numbered(let prefix, let text, _):
                    HStack(alignment: .top, spacing: 8) {
                        Text(prefix)
                            .font(NaradaType.monoSmall)
                            .foregroundStyle(NaradaTheme.accent)
                            .frame(minWidth: 18, alignment: .trailing)
                        Text(inlineAttributed(text, baseColor: NaradaTheme.body))
                            .font(NaradaType.body)
                            .foregroundStyle(NaradaTheme.body)
                            .lineSpacing(2)
                    }
                    .padding(.leading, 2)
                case .rule:
                    NaradaHairline(subtle: false)
                        .padding(.vertical, 4)
                case .paragraph(let text, _):
                    Text(inlineAttributed(text, baseColor: NaradaTheme.body))
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.body)
                        .lineSpacing(3)
                }
            }
        }
    }
}
