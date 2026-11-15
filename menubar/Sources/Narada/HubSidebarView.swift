import AppKit
import SwiftUI

struct HubSidebar: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @State private var searchText = ""

    private func computeProjectsAndAttention(from projects: [ProjectItem]) -> (projects: [ProjectItem], attentionCount: Int, attentionMap: [String: Bool]) {
        var map = [String: Bool](minimumCapacity: projects.count)
        var count = 0
        for p in projects {
            let attn = projectStore.needsAttentionEffective(p)
            map[p.id] = attn
            if attn { count += 1 }
        }
        let sorted = projects.sorted { p1, p2 in
            let a1 = map[p1.id] ?? false
            let a2 = map[p2.id] ?? false
            if a1 != a2 { return a1 && !a2 }
            return p1.name.localizedCaseInsensitiveCompare(p2.name) == .orderedAscending
        }
        let trimmed = searchText.trimmingCharacters(in: .whitespaces)
        let filtered = trimmed.isEmpty ? sorted : sorted.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
        return (filtered, count, map)
    }

    private func ensureSelection(filtered: [ProjectItem]) {
        let hasValidSelection = hubStore.selectedProject.map { current in
            projectStore.projects.contains { $0.name.caseInsensitiveCompare(current) == .orderedSame }
        } ?? false

        if !hasValidSelection, let first = filtered.first {
            hubStore.select(project: first.name)
        }
    }

    var body: some View {
        let computed = computeProjectsAndAttention(from: projectStore.projects)
        let filteredProjects = computed.projects
        let attentionCount = computed.attentionCount
        let attentionMap = computed.attentionMap

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Projects")
                    .font(NaradaType.sidebarHeading)
                    .foregroundStyle(NaradaTheme.ink)
                Text("\(projectStore.projects.count)")
                    .font(NaradaType.listMeta)
                    .foregroundStyle(NaradaTheme.muted)
                    .monospacedDigit()
                    .accessibilityLabel("\(projectStore.projects.count) projects")
                if attentionCount > 0 {
                    Text("\(attentionCount)")
                        .font(NaradaType.listMeta)
                        .foregroundStyle(NaradaTheme.accentSunset)
                        .monospacedDigit()
                        .help("\(attentionCount) need attention")
                        .accessibilityLabel("\(attentionCount) need attention")
                }
                Spacer(minLength: 0)
                Button {
                    projectStore.isShowingNewProject = true
                } label: {
                    Image(systemName: "plus")
                        .font(NaradaType.iconChrome)
                        .foregroundStyle(NaradaTheme.body)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("New project (⌘N)")
                .accessibilityLabel("New project")
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 8)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(NaradaType.iconChrome)
                    .foregroundStyle(NaradaTheme.muted)
                    .frame(width: 16)

                TextField("Filter projects", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(NaradaType.chrome)
                    .foregroundStyle(NaradaTheme.body)

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(NaradaType.iconChrome)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(NaradaTheme.canvasSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .stroke(NaradaTheme.hairline, lineWidth: 1)
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            // Projects List
            if filteredProjects.isEmpty {
                VStack(spacing: 8) {
                    Text(searchText.isEmpty ? "No projects tracked" : "No matching projects")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(filteredProjects) { project in
                            let isSelected = hubStore.selectedProject.map { $0.caseInsensitiveCompare(project.name) == .orderedSame } ?? false
                            let needsAttn = attentionMap[project.id] ?? false
                            SidebarProjectRow(
                                project: project,
                                isSelected: isSelected,
                                needsAttn: needsAttn,
                                onSelect: { hubStore.select(project: project.name) },
                                onCopyContext: { projectStore.copyContext(for: project) },
                                onCopyHandoff: { projectStore.copyHandoff(for: project) },
                                onOpenFolder: { projectStore.openProjectFolder(project) },
                                onOpenObsidian: (projectStore.enableObsidianIntegration && NaradaPaths.isObsidianConfigured) ? { projectStore.openProjectInObsidian(project) } : nil,
                                onArchive: { projectStore.pendingArchive = project }
                            )
                            .animation(Motion.animation(.state), value: hubStore.selectedProject)
                        }
                    }
                    .padding(.horizontal, 8)
                }
            }

            Rectangle()
                .fill(NaradaTheme.hairline)
                .frame(height: 1)

            HStack(spacing: 4) {
                Button {
                    projectStore.openSettings()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "gearshape")
                            .font(NaradaType.iconChrome)
                        Text("Settings")
                            .font(NaradaType.chrome)
                    }
                    .foregroundStyle(NaradaTheme.body)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(",", modifiers: .command)
                .help("Settings (⌘,)")
                .accessibilityLabel("Settings")

                Spacer(minLength: 0)

                Button {
                    projectStore.openExportFolder()
                } label: {
                    Image(systemName: "folder")
                        .font(NaradaType.iconChrome)
                        .foregroundStyle(NaradaTheme.body)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open project folder")
                .accessibilityLabel("Open project folder")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .background(NaradaTheme.canvas)
        .onAppear {
            ensureSelection(filtered: filteredProjects)
        }
        .onChange(of: projectStore.projects) { _ in
            ensureSelection(filtered: filteredProjects)
        }
    }
}

struct SidebarProjectRow: View {
    let project: Project
    let isSelected: Bool
    let needsAttn: Bool
    let onSelect: () -> Void
    let onCopyContext: () -> Void
    let onCopyHandoff: () -> Void
    let onOpenFolder: () -> Void
    let onOpenObsidian: (() -> Void)?
    let onArchive: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .center, spacing: 8) {
                Circle()
                    .fill(needsAttn ? NaradaTheme.accentSunset : Color.clear)
                    .frame(width: 6, height: 6)
                    .accessibilityLabel(needsAttn ? "Needs attention: \(project.activeFocus)" : "All clear")

                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name)
                        .font(isSelected ? NaradaType.listTitleActive : NaradaType.listTitle)
                        .foregroundStyle(isSelected ? NaradaTheme.ink : NaradaTheme.body)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if !project.activeFocus.isEmpty {
                        Text(project.activeFocus)
                            .font(NaradaType.listMeta)
                            .foregroundStyle(NaradaTheme.muted)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(isSelected ? NaradaTheme.canvasSoft : (isHovered ? Color.white.opacity(0.03) : Color.clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.1), value: isHovered)
        .contextMenu {
            Button("Copy Context") {
                onCopyContext()
            }
            Button("Copy Handoff") {
                onCopyHandoff()
            }
            Button("Reveal in Finder") {
                onOpenFolder()
            }
            if let onOpenObsidian = onOpenObsidian {
                Button("Open in Obsidian") {
                    onOpenObsidian()
                }
            }
            Divider()
            Button("Archive Project…", role: .destructive) {
                onArchive()
            }
        }
    }
}

struct HubTabBarItem: View {
    let tab: HubTab
    let index: Int
    let isSelected: Bool
    let badgeCount: Int
    let action: () -> Void

    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Text(tab.rawValue)
                        .font(NaradaType.tab)
                        .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.body : NaradaTheme.muted))
                    if badgeCount > 0 {
                        Text("\(badgeCount)")
                            .font(NaradaType.meta)
                            .monospacedDigit()
                            .foregroundStyle(tab == .attention ? NaradaTheme.accentSunset : NaradaTheme.muted)
                    }
                }
                Rectangle()
                    .fill(isSelected ? NaradaTheme.ink : Color.clear)
                    .frame(height: 1)
            }
            .padding(.horizontal, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
        .help("\(tab.rawValue) (⌘\(index + 1))")
        .onHover { isHovered = $0 }
        .animation(Motion.animation(.micro), value: isHovered)
        .animation(Motion.animation(.state), value: isSelected)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

struct HubTabBar: View {
    @Binding var selectedTab: HubTab
    @ObservedObject var hubStore: HubStore

    private func badgeCount(for tab: HubTab) -> Int {
        switch tab {
        case .activity:
            return hubStore.tasks.filter { $0.status == "claimed" || ($0.claimOwner != nil && $0.status != "done") }.count
        case .attention:
            let pendingApprovals = hubStore.approvals.filter { $0.status == "pending" || $0.status.isEmpty }.count
            let openIssues = hubStore.issues.filter { $0.status == "open" }.count
            return pendingApprovals + openIssues
        }
    }

    var body: some View {
        HStack(spacing: 20) {
            ForEach(Array(HubTab.allCases.enumerated()), id: \.element) { index, tab in
                HubTabBarItem(
                    tab: tab,
                    index: index,
                    isSelected: selectedTab == tab,
                    badgeCount: badgeCount(for: tab)
                ) {
                    withAnimation(Motion.animation(.state)) {
                        selectedTab = tab
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }
}
