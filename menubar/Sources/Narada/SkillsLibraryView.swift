import AppKit
import SwiftUI

struct SkillsLibraryView: View {
    @ObservedObject var hubStore: HubStore

    var body: some View {
        SkillsLibraryContent(hubStore: hubStore, skillStore: hubStore.skillStore)
    }
}

private struct SkillsLibraryContent: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var skillStore: SkillLibraryStore

    @State private var selectedCategory: SkillCategory = .all
    @State private var searchQuery = ""
    @State private var chartAppeared = false
    @State private var editingSkill: NaradaSkill?
    @State private var editorDraft = ""
    @State private var editorError: String?
    @State private var isShowingNewSheet = false
    @FocusState private var searchFocused: Bool

    private var filteredSkills: [NaradaSkill] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return skillStore.skills.filter { skill in
            let matchesCategory = selectedCategory == .all || skill.category == selectedCategory
            guard matchesCategory else { return false }
            if query.isEmpty { return true }
            return skill.name.lowercased().contains(query)
                || skill.description.lowercased().contains(query)
                || skill.category.rawValue.lowercased().contains(query)
        }
    }

    private var categoryCounts: [SkillCategory: Int] {
        var counts: [SkillCategory: Int] = [.all: skillStore.skills.count]
        for skill in skillStore.skills {
            counts[skill.category, default: 0] += 1
        }
        return counts
    }

    private var breakdownCategories: [(category: SkillCategory, count: Int)] {
        SkillCategory.allCases
            .filter { $0 != .all }
            .map { ($0, categoryCounts[$0] ?? 0) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            NaradaHairline(subtle: false)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    categoryFilterTabs
                    categoryBreakdownCard
                    skillsListSection
                }
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                .padding(.vertical, 20)
                .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(NaradaTheme.canvas)
        .onAppear {
            if skillStore.skills.isEmpty && !skillStore.isLoading {
                skillStore.scan()
            }
            if Motion.reduce {
                chartAppeared = true
            } else {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
                    chartAppeared = true
                }
            }
        }
        .sheet(isPresented: $isShowingNewSheet) {
            NewSkillSheet(skillStore: skillStore) { createdName in
                hubStore.showToast("Created skill \(createdName)", tone: .success)
            }
        }
        .sheet(item: $editingSkill) { skill in
            SkillMarkdownEditorSheet(
                skill: skill,
                markdown: $editorDraft,
                errorMessage: $editorError,
                onSave: {
                    do {
                        try skillStore.saveSkill(skill, newMarkdown: editorDraft)
                        editingSkill = nil
                        hubStore.showToast("Saved \(skill.name)/SKILL.md", tone: .success)
                    } catch {
                        editorError = error.localizedDescription
                    }
                },
                onDelete: {
                    do {
                        try skillStore.deleteSkill(skill)
                        editingSkill = nil
                        hubStore.showToast("Moved \(skill.name) to Trash", tone: .neutral)
                    } catch {
                        editorError = error.localizedDescription
                    }
                },
                onCancel: {
                    editingSkill = nil
                }
            )
        }
    }

    // MARK: - Top Header Bar

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Skills Library")
                        .font(NaradaType.windowTitle)
                        .tracking(NaradaType.windowTitleTracking)
                        .foregroundStyle(NaradaTheme.ink)
                        .accessibilityAddTraits(.isHeader)

                    NaradaInfoTip(text: "Browse, edit, and share reusable instructions (SKILL.md) across ~/.agents/skills and ~/.gemini/antigravity/skills on this Mac.")
                }

                Text("\(skillStore.skills.count) installed skill\(skillStore.skills.count == 1 ? "" : "s") on this Mac")
                    .font(NaradaType.meta)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    NaradaIcon(.magnifyingGlass, size: NaradaIconSize.small)
                        .foregroundStyle(NaradaTheme.muted)
                    TextField("Search skills…", text: $searchQuery)
                        .font(NaradaType.body)
                        .focused($searchFocused)
                }
                .naradaInputField(focused: searchFocused, height: NaradaTheme.buttonHeight, cornerRadius: NaradaTheme.radiusChrome)
                .frame(width: 190)

                Button {
                    NaradaSound.shared.play(.select)
                    skillStore.scan()
                } label: {
                    HStack(spacing: 5) {
                        NaradaIcon(.arrowsClockwise, size: NaradaIconSize.small)
                            .rotationEffect(.degrees(skillStore.isLoading && !Motion.reduce ? 360 : 0))
                            .animation(
                                skillStore.isLoading && !Motion.reduce
                                    ? .linear(duration: 0.7).repeatForever(autoreverses: false)
                                    : .default,
                                value: skillStore.isLoading
                            )
                        Text("Refresh")
                            .font(NaradaType.chrome)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: NaradaTheme.buttonHeight)
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))
                .help("Rescan local skill folders")

                ActionButton(title: "New skill", icon: .plus, kind: .primary) {
                    isShowingNewSheet = true
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        .padding(.vertical, 16)
        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Crisp 6px Squircle Category Filter Tabs

    private var categoryFilterTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(SkillCategory.allCases) { category in
                    let count = categoryCounts[category] ?? 0
                    let isSelected = selectedCategory == category
                    Button {
                        NaradaSound.shared.play(.select)
                        withAnimation(Motion.animation(.state)) {
                            selectedCategory = category
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(category.rawValue)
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
            }
        }
    }

    // MARK: - Most Used Skill Categories Bar Chart (1px Hairline Gridlines + 4px Caps)

    private var categoryBreakdownCard: some View {
        let total = max(1, skillStore.skills.count)
        let rows = breakdownCategories

        return NaradaHairlineCard(padding: 16, cornerRadius: NaradaTheme.radiusCard) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Text("Most used skill categories")
                        .font(NaradaType.sectionLarge)
                        .foregroundStyle(NaradaTheme.ink)
                    NaradaInfoTip(text: "Click any category row to filter installed skills below.")
                    Spacer()
                    Text("\(skillStore.skills.count) total")
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                }

                if rows.isEmpty {
                    Text("No skills found yet. Refresh or create a new SKILL.md.")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                } else {
                    VStack(spacing: 10) {
                        ForEach(rows, id: \.category) { item in
                            let fraction = Double(item.count) / Double(total)
                            let isActive = selectedCategory == item.category
                            let isDimmed = selectedCategory != .all && !isActive
                            Button {
                                NaradaSound.shared.play(.select)
                                withAnimation(Motion.animation(.state)) {
                                    selectedCategory = isActive ? .all : item.category
                                }
                            } label: {
                                HStack(spacing: 14) {
                                    Text(item.category.rawValue)
                                        .font(NaradaType.chrome)
                                        .foregroundStyle(isActive ? NaradaTheme.accent : NaradaTheme.ink)
                                        .lineLimit(1)
                                        .frame(width: 122, alignment: .leading)

                                    GeometryReader { geo in
                                        let w = geo.size.width
                                        let activeFraction = (Motion.reduce || chartAppeared) ? fraction : 0
                                        ZStack(alignment: .leading) {
                                            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                                .fill(NaradaTheme.canvasSoft)
                                                .frame(height: 8)

                                            // 1px hairline gridlines at 25%, 50%, 75%
                                            ForEach([0.25, 0.5, 0.75], id: \.self) { tick in
                                                Rectangle()
                                                    .fill(NaradaTheme.adaptiveHairline)
                                                    .frame(width: 1, height: 14)
                                                    .offset(x: w * tick)
                                            }

                                            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                                .fill(isActive ? NaradaTheme.accent : categoryColor(item.category))
                                                .frame(
                                                    width: item.count > 0 && activeFraction > 0
                                                        ? max(6, w * activeFraction)
                                                        : 0,
                                                    height: 8
                                                )
                                        }
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                                    }
                                    .frame(height: 14)

                                    Text("\(item.count) · \(Int((fraction * 100).rounded()))%")
                                        .font(NaradaType.mono)
                                        .monospacedDigit()
                                        .foregroundStyle(isActive ? NaradaTheme.ink : NaradaTheme.body)
                                        .frame(width: 72, alignment: .trailing)
                                }
                                .opacity(isDimmed ? 0.45 : 1.0)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        // Axis labels aligned directly under the bar plot area
                        HStack(spacing: 14) {
                            Spacer().frame(width: 122)
                            GeometryReader { geo in
                                let w = geo.size.width
                                let midY = geo.size.height / 2
                                ZStack(alignment: .leading) {
                                    Text("0%")
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    ForEach([0.25, 0.5, 0.75], id: \.self) { tick in
                                        Text("\(Int(tick * 100))%")
                                            .fixedSize()
                                            .position(x: w * tick, y: midY)
                                    }
                                    Text("100%")
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                }
                                .font(NaradaType.mono)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.muted)
                            }
                            .frame(height: 14)
                            Spacer().frame(width: 72)
                        }
                        .padding(.top, 2)
                    }
                }
            }
        }
    }

    // MARK: - Installed Skills Grid

    private var skillsListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text("Installed skills")
                        .font(NaradaType.sectionLarge)
                        .foregroundStyle(NaradaTheme.ink)
                    Text("\(filteredSkills.count)")
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                }
                Text(selectedCategory == .all
                     ? "Click any skill card to view or edit its instructions"
                     : "Filtered by \(selectedCategory.rawValue) · Click any card to edit")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
            }

            if skillStore.isLoading && skillStore.skills.isEmpty {
                NaradaHairlineCard(padding: 20) {
                    HStack(spacing: 8) {
                        NaradaIcon(.hourglass, size: NaradaIconSize.compact)
                            .foregroundStyle(NaradaTheme.muted)
                        Text("Scanning local skill directories…")
                            .font(NaradaType.body)
                            .foregroundStyle(NaradaTheme.muted)
                        Spacer()
                    }
                }
            } else if filteredSkills.isEmpty {
                NaradaHairlineCard(padding: 20) {
                    HStack(spacing: 8) {
                        NaradaIcon(.code, size: NaradaIconSize.compact)
                            .foregroundStyle(NaradaTheme.muted)
                        Text(searchQuery.isEmpty ? "No skills match this category." : "No skills match \"\(searchQuery)\".")
                            .font(NaradaType.body)
                            .foregroundStyle(NaradaTheme.muted)
                        Spacer()
                    }
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 320, maximum: 520), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(filteredSkills) { skill in
                        skillCard(skill)
                    }
                }
            }
        }
    }

    private func skillCard(_ skill: NaradaSkill) -> some View {
        NaradaHairlineCard(padding: 16, cornerRadius: NaradaTheme.radiusCard) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    NaradaSound.shared.play(.select)
                    openEditor(for: skill)
                } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(skill.name)
                                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(NaradaTheme.ink)
                                    .lineLimit(1)

                                Text(skill.modifiedAt.map { "Updated \(NaradaTimeFormat.human($0))" } ?? "Local SKILL.md")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)
                            }

                            Spacer(minLength: 6)

                            categoryBadge(skill.category)
                        }

                        Text(skill.description.isEmpty ? "No description provided in frontmatter." : skill.description)
                            .font(NaradaType.body)
                            .foregroundStyle(skill.description.isEmpty ? NaradaTheme.muted : NaradaTheme.body)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                NaradaHairline(subtle: true)

                HStack(spacing: 8) {
                    Text(formatBytes(skill.byteCount))
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)

                    Spacer(minLength: 4)

                    Button {
                        NaradaSound.shared.play(.select)
                        openEditor(for: skill)
                    } label: {
                        HStack(spacing: 4) {
                            NaradaIcon(.pencilSimple, size: 11)
                            Text("Edit MD")
                                .font(NaradaType.legend)
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 25)
                    }
                    .buttonStyle(NaradaActionStyle(kind: .secondary))

                    Button {
                        NSPasteboard.copyText(skill.markdown)
                        NaradaSound.shared.play(.copy)
                        hubStore.showToast("Copied \(skill.name) SKILL.md", tone: .success)
                    } label: {
                        HStack(spacing: 4) {
                            NaradaIcon(.copy, size: 11)
                            Text("Copy")
                                .font(NaradaType.legend)
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 25)
                    }
                    .buttonStyle(NaradaActionStyle(kind: .ghost))
                }
            }
        }
    }

    private func categoryBadge(_ category: SkillCategory) -> some View {
        let color = categoryColor(category)
        return Text(category.rawValue)
            .font(NaradaType.legend)
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(color.opacity(0.11))
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .strokeBorder(color.opacity(0.24), lineWidth: 1)
            )
            .fixedSize()
    }

    private func openEditor(for skill: NaradaSkill) {
        editorDraft = skill.markdown
        editorError = nil
        editingSkill = skill
    }

    private func categoryColor(_ category: SkillCategory) -> Color {
        switch category {
        case .ui: return NaradaTheme.accent
        case .backend: return NaradaTheme.success
        case .quality: return NaradaTheme.warning
        case .brand: return NaradaTheme.accentHover
        case .workflow: return NaradaTheme.body
        case .other, .all: return NaradaTheme.muted
        }
    }

    private func formatBytes(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024.0
        return String(format: "%.1f KB", kb)
    }
}

// MARK: - Skill Markdown Editor Sheet (with Inline Delete Confirmation Banner)

private struct SkillMarkdownEditorSheet: View {
    let skill: NaradaSkill
    @Binding var markdown: String
    @Binding var errorMessage: String?
    let onSave: () -> Void
    let onDelete: () -> Void
    let onCancel: () -> Void

    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .fill(NaradaTheme.canvasSoft)
                        .frame(width: 28, height: 28)
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                        )
                    NaradaIcon(.code, size: 14)
                        .foregroundStyle(NaradaTheme.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(skill.name)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundStyle(NaradaTheme.ink)
                    Text(skill.filePath)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            NaradaHairline(subtle: false)

            // Editor body
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $markdown)
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.ink)
                    .scrollContentBackground(.hidden)
                    .focusEffectDisabled()
                    .padding(12)
                    .frame(minHeight: 340)
                    .naradaSquircle(
                        cornerRadius: NaradaTheme.radiusMd,
                        fill: NaradaTheme.canvasSoft,
                        strokeColor: NaradaTheme.adaptiveHairline
                    )

                if let errorMessage, !errorMessage.isEmpty {
                    HStack(spacing: 6) {
                        NaradaIcon(.warningCircle, size: NaradaIconSize.small)
                            .foregroundStyle(NaradaTheme.danger)
                        Text(errorMessage)
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.danger)
                    }
                }
            }
            .padding(16)
            .background(NaradaTheme.chrome.opacity(0.4))

            // Inline Delete Confirmation Banner
            if confirmDelete {
                NaradaHairline(subtle: false)
                HStack(spacing: 12) {
                    Text("Move \(skill.name) to macOS Trash? You can restore it from Trash later.")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.ink)

                    Spacer(minLength: 8)

                    ActionButton(title: "Keep skill", kind: .secondary) {
                        withAnimation(Motion.animation(.state)) {
                            confirmDelete = false
                        }
                    }

                    Button(action: onDelete) {
                        Text("Confirm delete")
                            .font(NaradaType.chrome)
                            .foregroundStyle(NaradaTheme.onAccent)
                            .padding(.horizontal, 12)
                            .frame(height: NaradaTheme.buttonHeight)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(NaradaTheme.danger)
                            )
                    }
                    .buttonStyle(TactileButtonStyle(scale: 0.97))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 11)
                .background(NaradaTheme.danger.opacity(0.10))
                .transition(Motion.transition(.state))
            }

            NaradaHairline(subtle: false)

            // Footer
            HStack(spacing: 8) {
                Button {
                    NSPasteboard.copyText(markdown)
                    NaradaSound.shared.play(.copy)
                } label: {
                    HStack(spacing: 5) {
                        NaradaIcon(.copy, size: NaradaIconSize.small)
                        Text("Copy MD")
                            .font(NaradaType.chrome)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: NaradaTheme.buttonHeight)
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))

                Button {
                    NaradaSound.shared.play(.select)
                    withAnimation(Motion.animation(.state)) {
                        confirmDelete = true
                    }
                } label: {
                    HStack(spacing: 5) {
                        NaradaIcon(.trash, size: NaradaIconSize.small)
                        Text("Delete skill")
                            .font(NaradaType.chrome)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: NaradaTheme.buttonHeight)
                }
                .buttonStyle(NaradaActionStyle(kind: .destructive))

                Spacer()

                ActionButton(title: "Cancel", kind: .secondary, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                ActionButton(title: "Save SKILL.md", icon: .check, kind: .primary, action: onSave)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(NaradaTheme.canvasCard)
        }
        .frame(width: 680, height: confirmDelete ? 550 : 500)
        .background(NaradaTheme.canvas)
    }
}

// MARK: - New Skill Sheet

private struct NewSkillSheet: View {
    @ObservedObject var skillStore: SkillLibraryStore
    let onCreated: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var description = ""
    @State private var category: SkillCategory = .workflow
    @State private var bodyText = "# Overview\n\nDescribe when and how AI tools should use this skill.\n"
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .fill(NaradaTheme.canvasSoft)
                        .frame(width: 28, height: 28)
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                        )
                    NaradaIcon(.plus, size: 14)
                        .foregroundStyle(NaradaTheme.accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("New skill")
                        .font(NaradaType.windowTitle)
                        .tracking(NaradaType.windowTitleTracking)
                        .foregroundStyle(NaradaTheme.ink)
                    Text("Saves to ~/.agents/skills/<name>/SKILL.md")
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Name")
                    .font(NaradaType.legend)
                    .foregroundStyle(NaradaTheme.ink)
                TextField("e.g. api-guidelines", text: $name)
                    .font(NaradaType.body)
                    .naradaInputField(height: 30)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Description")
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.ink)
                    TextField("When should AI tools use this skill?", text: $description)
                        .font(NaradaType.body)
                        .naradaInputField(height: 30)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Category")
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.ink)
                    NaradaSelectMenu(
                        options: SkillCategory.allCases.filter { $0 != .all }.map { (value: $0, label: $0.rawValue) },
                        selection: $category,
                        width: 150,
                        accessibilityLabel: "Category"
                    )
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Markdown body")
                    .font(NaradaType.legend)
                    .foregroundStyle(NaradaTheme.ink)
                TextEditor(text: $bodyText)
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.ink)
                    .scrollContentBackground(.hidden)
                    .focusEffectDisabled()
                    .padding(10)
                    .frame(minHeight: 200)
                    .naradaSquircle(
                        cornerRadius: NaradaTheme.radiusMd,
                        fill: NaradaTheme.canvasSoft,
                        strokeColor: NaradaTheme.adaptiveHairline
                    )
            }

            if let errorMessage, !errorMessage.isEmpty {
                HStack(spacing: 6) {
                    NaradaIcon(.warningCircle, size: NaradaIconSize.small)
                        .foregroundStyle(NaradaTheme.danger)
                    Text(errorMessage)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.danger)
                }
            }

            HStack {
                Spacer()
                ActionButton(title: "Cancel", kind: .secondary) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                ActionButton(title: "Create skill", icon: .check, kind: .primary) {
                    do {
                        try skillStore.createSkill(
                            name: name,
                            description: description,
                            category: category,
                            body: bodyText
                        )
                        onCreated(name.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 600, height: 470)
        .background(NaradaTheme.canvas)
    }
}
