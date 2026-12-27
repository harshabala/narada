import AppKit
import CryptoKit
import Foundation
import SwiftUI

// MARK: - ProjectMemoryView (Stitch v2: ProjectMemory.html)
// Displays the 2,000-token Project Brief, ProjectMetaStore plan & goals,
// auto-expiring learnings status, read-only local references/*.md web refs,
// and a live 80-line handoff packet built strictly from real store data.

struct ProjectMemoryView: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore
    var scrollable: Bool = true

    @State private var contextSnapshot: MemoryBridgeContext?
    @State private var ownerBrief: OwnerViewDTO.Brief?
    @State private var briefResponse: BriefResponseDTO?
    @State private var verifiedLearnings: [LearningDTO] = []
    @State private var contextUnavailable: Bool = false
    @State private var isLoadingContext: Bool = false
    @State private var isBriefDrawerExpanded: Bool = false
    @State private var webReferences: [MemoryWebReference] = []
    @State private var copiedCommand: Bool = false
    @State private var copiedBrief: Bool = false
    @State private var copiedPacket: Bool = false
    @State private var expandedRefIDs: Set<String> = []
    @State private var refreshTick: Int = 0

    // ProjectMetaStore inline editing state
    @State private var metaDraft: NaradaProjectMeta?
    @State private var isAddingGoal: Bool = false
    @State private var newGoalTitle: String = ""
    @State private var isEditingPlan: Bool = false
    @State private var planDraft: String = ""
    @State private var planSavedFlash: Bool = false
    @FocusState private var goalFieldFocused: Bool

    private var activeProject: String {
        hubStore.selectedProject ?? projectStore.projects.first?.name ?? ""
    }

    private var currentMeta: NaradaProjectMeta {
        metaDraft ?? hubStore.metaStore.load(project: activeProject)
    }

    private var prefixId: String? {
        if let id = briefResponse?.prefixId, !id.isEmpty { return id }
        guard let ctx = contextSnapshot else { return nil }
        let raw = ctx.prd + "\n" + ctx.dashboard
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return MemoryDigest.shortSHA256(raw)
    }

    private var briefId: String? {
        if let id = briefResponse?.briefId, !id.isEmpty { return id }
        guard let ctx = contextSnapshot else { return nil }
        let raw = ctx.prd + "\n" + ctx.dashboard + "\n" + ctx.handoff
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return MemoryDigest.shortSHA256(raw)
    }

    private var briefSections: [MemoryBriefSection] {
        MemoryBriefParser.sections(from: contextSnapshot, briefText: briefResponse?.brief)
    }

    private var totalEstimatedTokens: Int? {
        if let briefResponse {
            return briefResponse.tokens
        }
        if let ownerBrief {
            return ownerBrief.tokens
        }
        guard let ctx = contextSnapshot else { return nil }
        let combined = [ctx.prd, ctx.dashboard, ctx.handoff].joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !combined.isEmpty else { return nil }
        return MemoryBriefParser.estimateTokens(combined)
    }

    private var handoffPacket: MemoryHandoffPacket {
        MemoryHandoffPacketBuilder.build(
            project: activeProject,
            tasks: hubStore.tasks.filter { $0.project == activeProject },
            issues: hubStore.issues.filter { $0.project == activeProject },
            events: hubStore.events.filter { $0.project == activeProject },
            contextHandoff: contextSnapshot?.handoff
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            pinnedHeader
            NaradaHairline(subtle: false)
            Group {
                if scrollable {
                    ScrollView {
                        contentStack
                    }
                } else {
                    contentStack
                }
            }
        }
        .background(NaradaTheme.canvas)
        .task(id: "\(activeProject)#\(refreshTick)") {
            guard !activeProject.isEmpty else {
                contextSnapshot = nil
                ownerBrief = nil
                webReferences = []
                contextUnavailable = true
                return
            }
            metaDraft = hubStore.metaStore.load(project: activeProject)
            await loadRealMemoryData(project: activeProject)
        }
        .onChange(of: activeProject) { _, next in
            isBriefDrawerExpanded = false
            isEditingPlan = false
            isAddingGoal = false
            newGoalTitle = ""
            expandedRefIDs = []
            metaDraft = next.isEmpty ? nil : hubStore.metaStore.load(project: next)
        }
    }

    // MARK: - Pinned Header

    private var pinnedHeader: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                NaradaIcon(.brain, size: NaradaIconSize.compact)
                    .foregroundStyle(NaradaTheme.accent)
                Text("Memory")
                    .font(NaradaType.sectionLarge)
                    .foregroundStyle(NaradaTheme.ink)
                Text("·")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                Text("Byte-stable 2,000-token brief & local refs")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.body)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                Text("prefixId: \(prefixId ?? "—")")
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(prefixId != nil ? NaradaTheme.ink : NaradaTheme.muted)
                Text("·")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                Text("briefId: \(briefId ?? "—")")
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(briefId != nil ? NaradaTheme.ink : NaradaTheme.muted)

                Button {
                    NaradaSound.shared.play(.select)
                    refreshTick += 1
                } label: {
                    NaradaIcon(.arrowClockwise, size: NaradaIconSize.small)
                        .foregroundStyle(isLoadingContext ? NaradaTheme.accent : NaradaTheme.muted)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )
                }
                .buttonStyle(TactileButtonStyle(scale: 0.96))
                .help("Reload context and local references")
                .accessibilityLabel("Reload memory context")
            }
            .fixedSize()
        }
        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        .padding(.vertical, 10)
        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NaradaTheme.canvas)
    }

    // MARK: - Main Content Stack

    private var contentStack: some View {
        VStack(alignment: .leading, spacing: 20) {
            if activeProject.isEmpty {
                emptyProjectNotice
            } else {
                briefSection
                planAndGoalsSection
                learningsAndReferencesRow
                handoffPacketSection
            }
        }
        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        .padding(.vertical, 24)
        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyProjectNotice: some View {
        NaradaHairlineCard(padding: 28, cornerRadius: NaradaTheme.radiusCard) {
            VStack(spacing: 12) {
                KartalHarmonicEmblem(size: 40, tint: NaradaTheme.accent)
                Text("Select a project to inspect memory")
                    .font(NaradaType.sectionLarge)
                    .foregroundStyle(NaradaTheme.ink)
                Text("Brief budgets, project goals, local web references, and the 80-line handoff packet load per project.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.body)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Section 1: Project Brief (2,000-token budget)

    private var briefSection: some View {
        let budget = briefResponse?.budget ?? ownerBrief?.budget ?? 2000
        let cliCommand = "narada context \"\(activeProject)\""
        let copyableBriefText: String? = {
            if let text = briefResponse?.brief.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                return text
            }
            if let text = contextSnapshot?.combinedText, !text.isEmpty {
                return text
            }
            return nil
        }()

        return VStack(alignment: .leading, spacing: 0) {
            // Summary header bar
            HStack(alignment: .center, spacing: 12) {
                Button {
                    NaradaSound.shared.play(.toggle)
                    withAnimation(Motion.animation(.state)) {
                        isBriefDrawerExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 10) {
                        NaradaIcon(isBriefDrawerExpanded ? .caretDown : .caretRight, size: NaradaIconSize.small)
                            .foregroundStyle(NaradaTheme.muted)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text("Project Brief")
                                    .font(NaradaType.sectionLarge)
                                    .foregroundStyle(NaradaTheme.ink)
                                if let total = totalEstimatedTokens {
                                    Text("\(OwnerOverviewText.number(total)) / \(OwnerOverviewText.number(budget)) tokens")
                                        .font(NaradaType.monoSmall)
                                        .monospacedDigit()
                                        .foregroundStyle(total <= budget ? NaradaTheme.body : NaradaTheme.warning)
                                } else {
                                    Text("— / \(OwnerOverviewText.number(budget)) tokens")
                                        .font(NaradaType.monoSmall)
                                        .monospacedDigit()
                                        .foregroundStyle(NaradaTheme.muted)
                                }
                                NaradaInfoTip(text: "Byte-stable prefix shared across Claude Code, Antigravity, and Grok. Loaded live from /api/brief (with local context chars/4 fallback if needed).")
                            }
                            Text(briefSubtitle)
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                                .lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    if let briefText = copyableBriefText {
                        Button {
                            NSPasteboard.copyText(briefText)
                            NaradaSound.shared.play(.copy)
                            flashFlag($copiedBrief)
                        } label: {
                            HStack(spacing: 5) {
                                NaradaIcon(copiedBrief ? .check : .copy, size: NaradaIconSize.small)
                                    .foregroundStyle(copiedBrief ? NaradaTheme.success : NaradaTheme.ink)
                                Text(copiedBrief ? "Copied" : "Copy brief")
                                    .font(NaradaType.chrome)
                                    .foregroundStyle(copiedBrief ? NaradaTheme.success : NaradaTheme.ink)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(NaradaTheme.canvasSoft)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                            )
                        }
                        .buttonStyle(TactileButtonStyle(scale: 0.96))
                    } else {
                        Button {
                            NSPasteboard.copyText(cliCommand)
                            NaradaSound.shared.play(.copy)
                            flashFlag($copiedCommand)
                        } label: {
                            HStack(spacing: 5) {
                                NaradaIcon(copiedCommand ? .check : .terminal, size: NaradaIconSize.small)
                                    .foregroundStyle(copiedCommand ? NaradaTheme.success : NaradaTheme.ink)
                                Text(copiedCommand ? "Copied" : "Copy narada context command")
                                    .font(NaradaType.chrome)
                                    .foregroundStyle(copiedCommand ? NaradaTheme.success : NaradaTheme.ink)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(NaradaTheme.canvasSoft)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                            )
                        }
                        .buttonStyle(TactileButtonStyle(scale: 0.96))
                    }
                }
                .fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            if contextSnapshot != nil || briefResponse != nil {
                HarmonicWaveStrip(height: 12, tint: NaradaTheme.accent)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                    .opacity(0.6)
            }

            NaradaHairline(subtle: true)

            // 8 fixed sections grid (total = 2,000 tokens)
            LazyVGrid(
                columns: [
                    GridItem(.flexible(minimum: 160), spacing: 10),
                    GridItem(.flexible(minimum: 160), spacing: 10),
                    GridItem(.flexible(minimum: 160), spacing: 10),
                    GridItem(.flexible(minimum: 160), spacing: 10),
                ],
                spacing: 10
            ) {
                ForEach(briefSections) { section in
                    MemoryBriefTile(section: section, hasBridgeData: contextSnapshot != nil || briefResponse != nil)
                }
            }
            .padding(14)

            // Expandable preview drawer
            if isBriefDrawerExpanded {
                NaradaHairline(subtle: false)
                VStack(alignment: .leading, spacing: 12) {
                    if let brief = briefResponse, !brief.brief.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        HStack {
                            Text("Live brief preview (/api/brief)")
                                .font(NaradaType.legend)
                                .foregroundStyle(NaradaTheme.ink)
                            Spacer(minLength: 0)
                            Text("prefixId: \(brief.prefixId) · \(OwnerOverviewText.number(brief.tokens)) tok")
                                .font(NaradaType.mono)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.muted)
                                .lineLimit(1)
                        }
                        briefPreviewBlock(title: "Shared Project Brief", body: brief.brief)
                    } else if let ctx = contextSnapshot, !ctx.combinedText.isEmpty {
                        HStack {
                            Text("Fetched context preview (/api/context)")
                                .font(NaradaType.legend)
                                .foregroundStyle(NaradaTheme.ink)
                            Spacer(minLength: 0)
                            if let path = ctx.path, !path.isEmpty {
                                Text(path)
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.muted)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                        briefPreviewBlock(title: "00-PRD.md", body: ctx.prd)
                        briefPreviewBlock(title: "01-Dashboard.md", body: ctx.dashboard)
                        briefPreviewBlock(title: "02-Handoff.md", body: ctx.handoff)
                    } else {
                        HStack(alignment: .top, spacing: 10) {
                            NaradaIcon(.wifiSlash, size: NaradaIconSize.compact)
                                .foregroundStyle(NaradaTheme.warning)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Bridge brief preview unavailable")
                                    .font(NaradaType.bodyEmphasis)
                                    .foregroundStyle(NaradaTheme.ink)
                                Text("Start the local Narada bridge or run the CLI command below to inspect the raw brief prefix for this project.")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.body)
                                    .fixedSize(horizontal: false, vertical: true)
                                NaradaCommandChip(command: cliCommand, help: "Copy narada context command")
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )
                    }
                }
                .padding(14)
                .background(NaradaTheme.chrome.opacity(0.65))
                .transition(.opacity)
            }
        }
        .naradaSquircle(cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard, litTop: true)
    }

    private var briefSubtitle: String {
        if isLoadingContext {
            return "Checking local bridge /api/brief…"
        }
        if let brief = briefResponse, !brief.brief.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Live from /api/brief · 8 fixed sections"
        }
        if ownerBrief != nil {
            return "Byte-stable prefix shared across all agents · 8 fixed sections"
        }
        if contextSnapshot != nil {
            return "Derived from local context (chars/4 estimate) · 8 fixed sections"
        }
        if contextUnavailable {
            return "Bridge brief preview unavailable · 8 fixed sections totaling 2,000 tokens"
        }
        return "Byte-stable prefix shared across all agents · 8 fixed sections"
    }

    @ViewBuilder
    private func briefPreviewBlock(title: String, body: String) -> some View {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(NaradaType.monoSmall)
                    .foregroundStyle(NaradaTheme.accent)
                Spacer(minLength: 0)
                Text(trimmed.isEmpty ? "empty" : "\(trimmed.split(whereSeparator: \.isNewline).count) lines")
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
            }
            if !trimmed.isEmpty {
                Text(String(trimmed.prefix(1200)))
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.body)
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.canvas)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )
            }
        }
    }

    // MARK: - Section 2: Formatted Project Plan & Goals (ProjectMetaStore)

    private var planAndGoalsSection: some View {
        let m = currentMeta
        let doneCount = m.goals.filter(\.done).count
        let prdTrimmed = m.prdMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    NaradaIcon(.listChecks, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.accent)
                    Text("Project Plan & Goals")
                        .font(NaradaType.sectionLarge)
                        .foregroundStyle(NaradaTheme.ink)
                    Text("·")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                    Text(m.productType.rawValue)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.body)
                    if planSavedFlash {
                        NaradaStatusCapsule(text: "Saved", color: NaradaTheme.success, showDot: false)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    Text("\(doneCount)/\(m.goals.count) goals")
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                    Button {
                        NaradaSound.shared.play(.select)
                        hubStore.selectWorkspaceTab(.story)
                    } label: {
                        HStack(spacing: 4) {
                            Text("Open Story")
                                .font(NaradaType.chrome)
                                .foregroundStyle(NaradaTheme.body)
                            NaradaIcon(.arrowRight, size: NaradaIconSize.small)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(TactileButtonStyle(scale: 0.96))
                }
                .fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            NaradaHairline(subtle: false)

            HStack(alignment: .top, spacing: 18) {
                // Left column: Goals checklist
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Goals")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.ink)
                        Spacer(minLength: 0)
                        Button {
                            NaradaSound.shared.play(.select)
                            isAddingGoal = true
                            goalFieldFocused = true
                        } label: {
                            HStack(spacing: 3) {
                                NaradaIcon(.plus, size: NaradaIconSize.small)
                                Text("Add goal")
                            }
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.accent)
                        }
                        .buttonStyle(.plain)
                    }

                    if m.goals.isEmpty && !isAddingGoal {
                        Text("No goals recorded yet in local project metadata.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                            .padding(.vertical, 6)
                    } else {
                        VStack(spacing: 5) {
                            ForEach(m.goals) { goal in
                                HStack(spacing: 8) {
                                    Button {
                                        var updated = currentMeta
                                        if let idx = updated.goals.firstIndex(where: { $0.id == goal.id }) {
                                            updated.goals[idx].done.toggle()
                                            persistMeta(updated)
                                        }
                                    } label: {
                                        NaradaIcon(goal.done ? .checkCircle : .circle, size: NaradaIconSize.compact)
                                            .foregroundStyle(goal.done ? NaradaTheme.success : NaradaTheme.accent)
                                            .frame(width: 18, height: 18)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(goal.done ? "Mark \(goal.title) incomplete" : "Mark \(goal.title) done")

                                    Text(goal.title)
                                        .font(NaradaType.meta)
                                        .foregroundStyle(goal.done ? NaradaTheme.muted : NaradaTheme.ink)
                                        .strikethrough(goal.done)
                                        .lineLimit(2)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    Button {
                                        var updated = currentMeta
                                        updated.goals.removeAll { $0.id == goal.id }
                                        persistMeta(updated)
                                    } label: {
                                        NaradaIcon(.trash, size: NaradaIconSize.small)
                                            .foregroundStyle(NaradaTheme.muted)
                                            .frame(width: 20, height: 20)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Remove goal")
                                    .accessibilityLabel("Remove goal \(goal.title)")
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .fill(NaradaTheme.canvasSoft)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .strokeBorder(NaradaTheme.adaptiveHairlineSubtle, lineWidth: 1)
                                )
                            }
                        }
                    }

                    if isAddingGoal {
                        HStack(spacing: 6) {
                            TextField("New goal…", text: $newGoalTitle)
                                .textFieldStyle(.plain)
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.ink)
                                .focused($goalFieldFocused)
                                .onSubmit { commitNewGoal() }
                                .naradaInputField(focused: goalFieldFocused, height: 28, cornerRadius: NaradaTheme.radiusChrome)

                            ActionButton(title: "Add", kind: .primary) {
                                commitNewGoal()
                            }
                            ActionButton(title: "Cancel", kind: .ghost) {
                                newGoalTitle = ""
                                isAddingGoal = false
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(NaradaTheme.adaptiveHairline)
                    .frame(width: 1)
                    .frame(minHeight: 80)

                // Right column: Formatted plan (PRD)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Formatted Plan (PRD)")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.ink)
                        Spacer(minLength: 0)
                        if isEditingPlan {
                            HStack(spacing: 6) {
                                Button("Cancel") {
                                    planDraft = m.prdMarkdown
                                    isEditingPlan = false
                                }
                                .buttonStyle(.plain)
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)

                                Button("Save") {
                                    var updated = currentMeta
                                    updated.prdMarkdown = planDraft
                                    persistMeta(updated)
                                    isEditingPlan = false
                                }
                                .buttonStyle(.plain)
                                .font(NaradaType.legend)
                                .foregroundStyle(NaradaTheme.accent)
                            }
                        } else {
                            Button {
                                planDraft = m.prdMarkdown
                                isEditingPlan = true
                            } label: {
                                HStack(spacing: 4) {
                                    NaradaIcon(.pencilSimple, size: NaradaIconSize.small)
                                    Text(prdTrimmed.isEmpty ? "Write plan" : "Edit plan")
                                }
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.accent)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if isEditingPlan {
                        TextEditor(text: $planDraft)
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.ink)
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .frame(minHeight: 110, maxHeight: 180)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(NaradaTheme.canvas)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .strokeBorder(NaradaTheme.accent.opacity(0.55), lineWidth: 1)
                            )
                    } else if prdTrimmed.isEmpty {
                        Text("No project plan written yet. Store goals and architectural context in ~/.narada/project-meta/ so every session shares the same intent.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(parseMarkdown(String(prdTrimmed.prefix(1600))))
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.body)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(NaradaTheme.canvasSoft)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .strokeBorder(NaradaTheme.adaptiveHairlineSubtle, lineWidth: 1)
                            )
                    }

                    Text("Updated \(NaradaTimeFormat.human(m.updatedAt))")
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
        }
        .naradaSquircle(cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard, litTop: true)
    }

    // MARK: - Section 3 & 4: Auto-Expiring Learnings & Local Web References

    private var learningsAndReferencesRow: some View {
        HStack(alignment: .top, spacing: 16) {
            learningsPanel
                .frame(maxWidth: .infinity, alignment: .topLeading)
            localWebReferencesPanel
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private var learningsPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    NaradaIcon(.shieldCheck, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.success)
                    Text("Auto-Expiring Learnings")
                        .font(NaradaType.sectionLarge)
                        .foregroundStyle(NaradaTheme.ink)
                }
                Spacer(minLength: 8)
                Text("\(verifiedLearnings.count) loaded")
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            NaradaHairline(subtle: false)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    learningStateLegend(label: "Valid", detail: "SHA-256 matches", color: NaradaTheme.success)
                    learningStateLegend(label: "Stale", detail: "File changed", color: NaradaTheme.warning)
                }

                if verifiedLearnings.isEmpty {
                    VStack(spacing: 8) {
                        KartalHarmonicEmblem(size: 30, tint: NaradaTheme.muted)
                        Text("No active learnings for this project")
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.ink)
                        Text("Decisions, dead ends, gotchas, and module maps tie to a file's SHA-256 digest and automatically expire when that file changes.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.body)
                            .multilineTextAlignment(.center)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.canvasSoft)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairlineSubtle, lineWidth: 1)
                    )
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(verifiedLearnings.prefix(8)) { learning in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(NaradaTheme.success)
                                        .frame(width: 6, height: 6)
                                    Text(learning.type.replacingOccurrences(of: "_", with: " "))
                                        .font(NaradaType.mono)
                                        .foregroundStyle(NaradaTheme.success)
                                    Spacer(minLength: 4)
                                    Text(learning.files.first ?? "")
                                        .font(NaradaType.mono)
                                        .foregroundStyle(NaradaTheme.muted)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Text(learning.text)
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.ink)
                                    .lineLimit(2)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(NaradaTheme.canvasSoft)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .strokeBorder(NaradaTheme.adaptiveHairlineSubtle, lineWidth: 1)
                            )
                        }
                    }
                }
            }
            .padding(14)
        }
        .naradaSquircle(cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard, litTop: true)
    }

    private func learningStateLegend(label: String, detail: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(NaradaType.mono)
                .foregroundStyle(color)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Text("· \(detail)")
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.muted)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .fill(color.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .strokeBorder(color.opacity(0.24), lineWidth: 1)
        )
    }

    private var localWebReferencesPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        NaradaIcon(.link, size: NaradaIconSize.compact)
                            .foregroundStyle(NaradaTheme.accent)
                        Text("Local Web References")
                            .font(NaradaType.sectionLarge)
                            .foregroundStyle(NaradaTheme.ink)
                    }
                    Text("FIRECRAWL_CLOUD=off · local references/*.md only")
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text("\(webReferences.count)")
                    .font(NaradaType.monoSmall)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.body)
                    .padding(.horizontal, 7)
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
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            NaradaHairline(subtle: false)

            if webReferences.isEmpty {
                VStack(spacing: 8) {
                    NaradaIcon(.lockSimple, size: NaradaIconSize.regular)
                        .foregroundStyle(NaradaTheme.muted)
                    Text("No cached web references found")
                        .font(NaradaType.bodyEmphasis)
                        .foregroundStyle(NaradaTheme.ink)
                    Text("FIRECRAWL_CLOUD=off — Narada reads only local Markdown snapshots placed in references/*.md inside this project's export folder.")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.body)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(MemoryWebReference.expectedDisplayPath(project: activeProject))
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.vertical, 22)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(webReferences.enumerated()), id: \.element.id) { index, ref in
                        if index > 0 {
                            NaradaHairline(subtle: true)
                        }
                        webReferenceRow(ref)
                    }
                }
            }
        }
        .naradaSquircle(cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard, litTop: true)
    }

    private func webReferenceRow(_ ref: MemoryWebReference) -> some View {
        let isExpanded = expandedRefIDs.contains(ref.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                NaradaSound.shared.play(.toggle)
                withAnimation(Motion.animation(.micro)) {
                    if isExpanded {
                        expandedRefIDs.remove(ref.id)
                    } else {
                        expandedRefIDs.insert(ref.id)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    NaradaIcon(isExpanded ? .caretDown : .caretRight, size: NaradaIconSize.small)
                        .foregroundStyle(NaradaTheme.muted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ref.displayLabel)
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        HStack(spacing: 6) {
                            if let fetched = ref.fetchedAt, !fetched.isEmpty {
                                Text(fetched)
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                            if let sha = ref.sha256, !sha.isEmpty {
                                Text("sha256:\(String(sha.prefix(8)))")
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // Untrusted web content shield badge
                    HStack(spacing: 4) {
                        NaradaIcon(.shieldWarning, size: NaradaIconSize.small)
                            .foregroundStyle(NaradaTheme.warning)
                        Text("Untrusted web content")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.warning)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.warning.opacity(0.12))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.warning.opacity(0.28), lineWidth: 1)
                    )
                    .fixedSize()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    if let url = ref.url, !url.isEmpty {
                        Text("Source: \(url)")
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.body)
                            .textSelection(.enabled)
                    }
                    Text(ref.previewText)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineSpacing(2)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvas)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 12)
                .transition(.opacity)
            }
        }
    }

    // MARK: - Section 5: 80-line Handoff Packet

    private var handoffPacketSection: some View {
        let packet = handoffPacket
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    NaradaIcon(.scroll, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.accent)
                    Text("80-Line Handoff Packet")
                        .font(NaradaType.sectionLarge)
                        .foregroundStyle(NaradaTheme.ink)
                    Text("\(packet.lineCount) / 80 lines")
                        .font(NaradaType.monoSmall)
                        .monospacedDigit()
                        .foregroundStyle(packet.lineCount <= 80 ? NaradaTheme.success : NaradaTheme.warning)
                        .padding(.horizontal, 7)
                        .frame(height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill((packet.lineCount <= 80 ? NaradaTheme.success : NaradaTheme.warning).opacity(0.12))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder((packet.lineCount <= 80 ? NaradaTheme.success : NaradaTheme.warning).opacity(0.26), lineWidth: 1)
                        )
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    NSPasteboard.copyText(packet.text)
                    NaradaSound.shared.play(.copy)
                    flashFlag($copiedPacket)
                } label: {
                    HStack(spacing: 5) {
                        NaradaIcon(copiedPacket ? .check : .copy, size: NaradaIconSize.small)
                            .foregroundStyle(copiedPacket ? NaradaTheme.success : NaradaTheme.ink)
                        Text(copiedPacket ? "Copied" : "Copy packet")
                            .font(NaradaType.chrome)
                            .foregroundStyle(copiedPacket ? NaradaTheme.success : NaradaTheme.ink)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.canvasSoft)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                    )
                }
                .buttonStyle(TactileButtonStyle(scale: 0.96))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            NaradaHairline(subtle: false)

            VStack(alignment: .leading, spacing: 8) {
                Text("Built live from tasks, open issues, and recent events for \(activeProject).")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                Text(packet.text)
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.body)
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.canvas)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )
            }
            .padding(14)
        }
        .naradaSquircle(cornerRadius: NaradaTheme.radiusCard, fill: NaradaTheme.canvasCard, litTop: true)
    }

    // MARK: - Actions & Read-Only Loading

    private func commitNewGoal() {
        let trimmed = newGoalTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var updated = currentMeta
        updated.goals.append(NaradaProjectGoal(title: trimmed, done: false))
        persistMeta(updated)
        newGoalTitle = ""
        isAddingGoal = false
    }

    private func persistMeta(_ updated: NaradaProjectMeta) {
        hubStore.metaStore.save(updated)
        metaDraft = hubStore.metaStore.load(project: updated.project)
        NaradaSound.shared.play(.toggle)
        flashFlag($planSavedFlash)
    }

    private func flashFlag(_ binding: Binding<Bool>) {
        withAnimation(Motion.micro) { binding.wrappedValue = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            withAnimation(Motion.micro) { binding.wrappedValue = false }
        }
    }

    private func loadRealMemoryData(project: String) async {
        isLoadingContext = true
        defer { isLoadingContext = false }

        async let fetchedCtx = MemoryBridgeClient.fetchContext(client: hubStore.client, project: project)
        async let fetchedOwner = try? hubStore.client.ownerView(project: project)
        async let fetchedBrief = try? hubStore.client.brief(project: project)
        async let fetchedLearnings = try? hubStore.client.learnings(project: project)

        let (ctx, owner, brief, learnings) = await (fetchedCtx, fetchedOwner, fetchedBrief, fetchedLearnings)
        guard activeProject == project else { return }

        contextSnapshot = ctx
        contextUnavailable = (ctx == nil)
        ownerBrief = owner?.brief
        briefResponse = brief
        verifiedLearnings = learnings ?? []
        webReferences = MemoryWebReference.scan(project: project, contextPath: ctx?.path)
    }
}

// MARK: - Brief Tile Component

private struct MemoryBriefTile: View {
    let section: MemoryBriefSection
    let hasBridgeData: Bool

    private var fraction: Double {
        guard hasBridgeData, let used = section.estimatedTokens, section.budget > 0 else { return 0 }
        return min(1.0, Double(used) / Double(section.budget))
    }

    private var barColor: Color {
        if !hasBridgeData { return NaradaTheme.muted.opacity(0.35) }
        if section.title == "Decisions & why" { return NaradaTheme.success }
        if section.title == "Dead ends" { return NaradaTheme.warning }
        return NaradaTheme.accent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text(section.title)
                    .font(NaradaType.meta)
                    .fontWeight(.medium)
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(hasBridgeData && section.estimatedTokens != nil
                     ? "\(section.estimatedTokens!)/\(section.budget)"
                     : "—/\(section.budget)")
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)
            }
            NaradaAnimatedBar(fraction: fraction, color: barColor, height: 5)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .fill(NaradaTheme.canvasSoft)
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .strokeBorder(NaradaTheme.adaptiveHairlineSubtle, lineWidth: 1)
        )
        .help(section.hint)
    }
}

// MARK: - Read-Only Models & Helpers

private struct MemoryBridgeContext: Codable, Equatable {
    let project: String
    let path: String?
    let prd: String
    let dashboard: String
    let handoff: String
    let timeline: String?

    var combinedText: String {
        [prd, dashboard, handoff]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }
}

private enum MemoryBridgeClient {
    static func fetchContext(client: BridgeClient, project: String) async -> MemoryBridgeContext? {
        guard let token = client.currentToken() ?? client.currentToken(forceReload: true) else {
            return nil
        }
        let session = URLSession(configuration: .ephemeral)
        if let ctx = await sendOnce(session: session, baseURL: client.baseURL, project: project, token: token) {
            return ctx
        }
        return nil
    }

    private static func sendOnce(
        session: URLSession,
        baseURL: URL,
        project: String,
        token: String
    ) async -> MemoryBridgeContext? {
        var components = URLComponents(url: baseURL.appendingPathComponent("/api/context"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "project", value: project)]
        guard let url = components?.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3.5
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              http.statusCode == 200 else {
            return nil
        }
        return try? JSONDecoder().decode(MemoryBridgeContext.self, from: data)
    }
}

private enum MemoryDigest {
    static func shortSHA256(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.prefix(4).map { String(format: "%02x", $0) }.joined()
    }
}

private struct MemoryBriefSection: Identifiable {
    let title: String
    let budget: Int
    let hint: String
    let estimatedTokens: Int?
    var id: String { title }
}

private enum MemoryBriefParser {
    static let fixedSpec: [(title: String, budget: Int, hint: String, keywords: [String])] = [
        ("Purpose", 250, "Why the project exists and what success looks like.", ["purpose", "overview", "goal", "summary", "problem"]),
        ("Layout map", 450, "Key directories, modules, and entry points.", ["layout", "architecture", "structure", "map", "files"]),
        ("References", 200, "Authoritative docs, specs, and local references/.", ["reference", "refs", "docs", "links", "spec"]),
        ("How to build & test", 250, "Exact build, lint, and verification commands.", ["build", "test", "verify", "run", "command"]),
        ("Decisions & why", 400, "Settled architectural decisions and constraints.", ["decision", "constraint", "invariant", "why"]),
        ("Dead ends", 150, "Approaches already tried and rejected.", ["dead end", "avoid", "rejected", "gotcha", "pitfall"]),
        ("In flight", 250, "Current task focus, active baton, and next step.", ["in flight", "active focus", "current", "handoff", "next"]),
        ("Open questions", 150, "Unresolved choices awaiting operator input.", ["open question", "question", "pending", "todo", "tbd"]),
    ]

    static func estimateTokens(_ text: String) -> Int {
        let count = text.trimmingCharacters(in: .whitespacesAndNewlines).count
        guard count > 0 else { return 0 }
        return max(1, (count + 3) / 4)
    }

    static func sections(from ctx: MemoryBridgeContext?, briefText: String? = nil) -> [MemoryBriefSection] {
        let sourceText: String = {
            if let briefText = briefText?.trimmingCharacters(in: .whitespacesAndNewlines), !briefText.isEmpty {
                return briefText
            }
            return ctx?.combinedText ?? ""
        }()
        guard !sourceText.isEmpty else {
            return fixedSpec.map {
                MemoryBriefSection(title: $0.title, budget: $0.budget, hint: $0.hint, estimatedTokens: nil)
            }
        }
        // Bucket real markdown headings into the 8 fixed brief sections; leave unmatched sections at 0 (no fake filler).
        var buckets = Array(repeating: "", count: fixedSpec.count)
        let lines = sourceText.components(separatedBy: .newlines)
        var currentIndex: Int? = nil

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") {
                let heading = trimmed.drop(while: { $0 == "#" || $0 == " " }).lowercased()
                if let match = fixedSpec.firstIndex(where: { spec in spec.keywords.contains(where: { heading.contains($0) }) }) {
                    currentIndex = match
                } else if heading.contains("focus") || heading.contains("status") {
                    currentIndex = 6
                } else {
                    currentIndex = nil
                }
            }
            if let idx = currentIndex {
                buckets[idx] += line + "\n"
            }
        }

        return fixedSpec.enumerated().map { idx, spec in
            let text = buckets[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            let est = text.isEmpty ? 0 : estimateTokens(text)
            return MemoryBriefSection(title: spec.title, budget: spec.budget, hint: spec.hint, estimatedTokens: est)
        }
    }
}

private struct MemoryWebReference: Identifiable, Equatable {
    let id: String
    let fileName: String
    let url: String?
    let fetchedAt: String?
    let sha256: String?
    let previewText: String

    var displayLabel: String {
        if let url, !url.isEmpty {
            return url
                .replacingOccurrences(of: "https://", with: "")
                .replacingOccurrences(of: "http://", with: "")
        }
        return fileName
    }

    static func expectedDisplayPath(project: String) -> String {
        let safe = sanitizedProjectComponent(project)
        return "\(NaradaPaths.projects)/\(safe)/references/"
    }

    private static func sanitizedProjectComponent(_ project: String) -> String {
        let trimmed = project.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              trimmed != ".",
              trimmed != ".." else {
            return ProjectMetaStore.sanitizeSlug(project)
        }
        return trimmed
    }

    static func scan(project: String, contextPath: String?) -> [MemoryWebReference] {
        let fm = FileManager.default
        let safe = sanitizedProjectComponent(project)
        var candidateDirs: [URL] = []

        if let contextPath, !contextPath.isEmpty {
            let ctxRef = URL(fileURLWithPath: contextPath, isDirectory: true)
                .appendingPathComponent("references", isDirectory: true)
                .standardizedFileURL
            candidateDirs.append(ctxRef)
        }

        let exportRef = URL(fileURLWithPath: NaradaPaths.projects, isDirectory: true)
            .appendingPathComponent(safe, isDirectory: true)
            .appendingPathComponent("references", isDirectory: true)
            .standardizedFileURL
        if !candidateDirs.contains(exportRef) {
            candidateDirs.append(exportRef)
        }

        var results: [MemoryWebReference] = []
        var seenFiles: Set<String> = []

        for dir in candidateDirs {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue,
                  let contents = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                continue
            }
            for fileURL in contents.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                guard fileURL.pathExtension.lowercased() == "md" else { continue }
                let resolved = fileURL.standardizedFileURL
                guard resolved.deletingLastPathComponent() == dir else { continue }
                guard !seenFiles.contains(resolved.lastPathComponent) else { continue }
                guard let content = try? String(contentsOf: resolved, encoding: .utf8) else { continue }
                seenFiles.insert(resolved.lastPathComponent)
                results.append(parse(fileName: resolved.lastPathComponent, content: content))
            }
        }
        return results
    }

    private static func parse(fileName: String, content: String) -> MemoryWebReference {
        var url: String?
        var fetchedAt: String?
        var sha256: String?
        var body = content

        if content.hasPrefix("---\n") || content.hasPrefix("---\r\n") {
            let lines = content.components(separatedBy: .newlines)
            if let endIdx = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
                for line in lines[1..<endIdx] {
                    let parts = line.split(separator: ":", maxSplits: 1)
                    guard parts.count == 2 else { continue }
                    let key = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
                    let val = parts[1]
                        .trimmingCharacters(in: .whitespaces)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                    guard !val.isEmpty else { continue }
                    switch key {
                    case "url": url = val
                    case "fetched_at": fetchedAt = val
                    case "sha256": sha256 = val
                    default: break
                    }
                }
                body = lines[(endIdx + 1)...].joined(separator: "\n")
            }
        }

        let cleanBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let preview = cleanBody.isEmpty ? "(No body content)" : String(cleanBody.prefix(600))
        return MemoryWebReference(
            id: fileName,
            fileName: fileName,
            url: url,
            fetchedAt: fetchedAt,
            sha256: sha256,
            previewText: preview
        )
    }
}

private struct MemoryHandoffPacket {
    let text: String
    let lineCount: Int
}

private enum MemoryHandoffPacketBuilder {
    static func build(
        project: String,
        tasks: [TaskDTO],
        issues: [IssueDTO],
        events: [StoreEvent],
        contextHandoff: String?
    ) -> MemoryHandoffPacket {
        var lines: [String] = []
        lines.append("# Handoff Packet — \(project)")
        lines.append("Generated locally from live store state (cap: 80 lines).")
        lines.append("")

        let openTasks = tasks.filter { $0.status != "done" }
        lines.append("## Tasks (\(openTasks.count) open / \(tasks.count) total)")
        if openTasks.isEmpty {
            lines.append("- None open")
        } else {
            for task in openTasks.prefix(15) {
                let owner = task.claimOwner.map { " [\($0)]" } ?? ""
                lines.append("- [\(task.status)] \(task.title)\(owner)")
            }
        }
        lines.append("")

        let openIssues = issues.filter { $0.status == "open" }
        lines.append("## Open Issues (\(openIssues.count))")
        if openIssues.isEmpty {
            lines.append("- None open")
        } else {
            for issue in openIssues.prefix(12) {
                lines.append("- [\(issue.severity)] \(issue.title)")
            }
        }
        lines.append("")

        let latestEvents = Array(events.sorted(by: { $0.id > $1.id }).prefix(16))
        lines.append("## Recent Events (\(latestEvents.count))")
        if latestEvents.isEmpty {
            lines.append("- No events recorded yet")
        } else {
            for event in latestEvents {
                let summary = event.summary
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespaces)
                lines.append("- [\(event.actor)] \(event.type): \(String(summary.prefix(120)))")
            }
        }

        if let contextHandoff {
            let trimmed = contextHandoff.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                lines.append("")
                lines.append("## Active Handoff Excerpt")
                let remaining = max(0, 80 - lines.count)
                for line in trimmed.components(separatedBy: .newlines).prefix(min(18, remaining)) {
                    lines.append(line)
                }
            }
        }

        let capped = Array(lines.prefix(80))
        return MemoryHandoffPacket(text: capped.joined(separator: "\n"), lineCount: capped.count)
    }
}
