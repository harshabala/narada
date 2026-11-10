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
            // Header: Title + count + action
            HStack(spacing: 8) {
                Text("PROJECTS (\(projectStore.projects.count))")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                if attentionCount > 0 {
                    AttentionBadge(count: attentionCount)
                        .help("\(attentionCount) project(s) need attention")
                }
                Spacer()
                Button {
                    projectStore.isShowingNewProject = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NaradaTheme.accent)
                }
                .buttonStyle(.plain)
                .help("Create New Project (⌘N)")
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 8)

            // Search filter
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("Filter projects…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(Color.primary.opacity(0.04)))
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            // Projects List
            if filteredProjects.isEmpty {
                VStack(spacing: 8) {
                    Text(searchText.isEmpty ? "No projects tracked" : "No matching projects")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(filteredProjects) { project in
                            let isSelected = hubStore.selectedProject.map { $0.caseInsensitiveCompare(project.name) == .orderedSame } ?? false
                            let needsAttn = attentionMap[project.id] ?? false
                            Button {
                                hubStore.select(project: project.name)
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(needsAttn ? project.railColor : Color.clear)
                                        .frame(width: 7, height: 7)
                                        .help(needsAttn ? "Needs attention: \(project.activeFocus)" : "")
                                        .accessibilityLabel(needsAttn ? "Needs attention: \(project.activeFocus)" : "All clear")
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(project.name)
                                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        if !project.activeFocus.isEmpty {
                                            Text(project.activeFocus)
                                                .font(.system(size: 10))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                        .fill(isSelected ? NaradaTheme.accent.opacity(0.14) : Color.clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                        .stroke(isSelected ? NaradaTheme.accent.opacity(0.3) : Color.clear, lineWidth: 1)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Copy Context") {
                                    projectStore.copyContext(for: project)
                                }
                                Button("Copy Handoff") {
                                    projectStore.copyHandoff(for: project)
                                }
                                Button("Reveal in Finder") {
                                    projectStore.openProjectFolder(project)
                                }
                                if projectStore.enableObsidianIntegration && NaradaPaths.isObsidianConfigured {
                                    Button("Open in Obsidian") {
                                        projectStore.openProjectInObsidian(project)
                                    }
                                }
                                Divider()
                                Button("Archive Project", role: .destructive) {
                                    projectStore.archive(project)
                                }
                            }
                            .animation(Motion.animation(.state), value: hubStore.selectedProject)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }

            Divider()

            // Footer
            HStack(spacing: 8) {
                Button {
                    projectStore.openSettings()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 11))
                        Text("Settings")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Settings (⌘,)")

                Spacer()

                Button {
                    projectStore.openExportFolder()
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Open Export Folder")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .onAppear {
            ensureSelection(filtered: filteredProjects)
        }
        .onChange(of: projectStore.projects) { _ in
            ensureSelection(filtered: filteredProjects)
        }
    }
}

struct HubTabBadge: View {
    let count: Int
    let color: Color

    var body: some View {
        if count > 0 {
            Text("\(count)")
                .font(.system(size: 9, weight: .bold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 4.5)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(color))
                .contentTransition(.numericText())
                .animation(Motion.animation(.state), value: count)
        }
    }
}

struct HubTabBarItem: View {
    let tab: HubTab
    let index: Int
    let isSelected: Bool
    let badgeCount: Int
    let badgeColor: Color
    let action: () -> Void

    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: tab.iconName)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? NaradaTheme.accent : (isHovered ? Color.primary : Color.secondary))

                Text(tab.rawValue)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.primary : (isHovered ? Color.primary : Color.secondary))
                    .lineLimit(1)

                if badgeCount > 0 {
                    HubTabBadge(count: badgeCount, color: badgeColor)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        isSelected
                            ? NaradaTheme.accent.opacity(0.12)
                            : (isHovered ? Color.primary.opacity(0.06) : Color.clear)
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(
                        isSelected
                            ? NaradaTheme.accent.opacity(0.35)
                            : (isHovered ? Color.primary.opacity(0.10) : Color.clear),
                        lineWidth: 1
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable()
        .focused($isFocused)
        .naradaFocusRing(isFocused: isFocused, cornerRadius: 14)
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
        .help("\(tab.rawValue) (⌘\(index + 1))")
        .onHover { hovering in
            isHovered = hovering
        }
        .animation(Motion.animation(.micro), value: isHovered)
        .animation(Motion.animation(.state), value: isSelected)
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
        case .system:
            return 0
        }
    }

    private func badgeColor(for tab: HubTab) -> Color {
        switch tab {
        case .attention:
            let pendingApprovals = hubStore.approvals.filter { $0.status == "pending" || $0.status.isEmpty }.count
            if pendingApprovals > 0 {
                return NaradaTheme.accent
            }
            return NaradaTheme.planning
        case .activity:
            return NaradaTheme.review
        case .system:
            return Color.secondary
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(HubTab.allCases.enumerated()), id: \.element) { index, tab in
                HubTabBarItem(
                    tab: tab,
                    index: index,
                    isSelected: selectedTab == tab,
                    badgeCount: badgeCount(for: tab),
                    badgeColor: badgeColor(for: tab)
                ) {
                    withAnimation(Motion.animation(.state)) {
                        selectedTab = tab
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd + 1, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd + 1, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}
