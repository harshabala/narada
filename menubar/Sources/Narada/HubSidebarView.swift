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
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(NaradaTheme.muted)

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
                        .foregroundStyle(NaradaTheme.body)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(NaradaTheme.canvasSoft))
                        .overlay(Circle().stroke(NaradaTheme.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Create New Project (⌘N)")
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 8)

            // Search filter as a clean Pill with magnifying glass
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(NaradaTheme.muted)

                TextField("Filter projects…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(NaradaTheme.body)

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(NaradaTheme.canvasSoft))
            .overlay(Capsule().stroke(NaradaTheme.hairline, lineWidth: 1))
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            // Projects List
            if filteredProjects.isEmpty {
                VStack(spacing: 8) {
                    Text(searchText.isEmpty ? "No projects tracked" : "No matching projects")
                        .font(.system(size: 11))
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
                                onArchive: { projectStore.archive(project) }
                            )
                            .animation(.spring(response: 0.32, dampingFraction: 0.86), value: hubStore.selectedProject)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }

            Rectangle()
                .fill(NaradaTheme.hairline)
                .frame(height: 1)

            // Footer with clean Settings button (⌘,)
            HStack(spacing: 8) {
                Button {
                    projectStore.openSettings()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 11))
                            .offset(y: -0.5)
                        Text("Settings")
                            .font(.system(size: 11, weight: .medium))
                        Spacer()
                        Text("⌘,")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .foregroundStyle(NaradaTheme.body)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.04)))
                    .overlay(Capsule().stroke(NaradaTheme.hairline, lineWidth: 1))
                }
                .buttonStyle(TactileButtonStyle(scale: 0.97))
                .keyboardShortcut(",", modifiers: .command)
                .help("Settings (⌘,)")

                Button {
                    projectStore.openExportFolder()
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 11))
                        .offset(y: -0.5)
                        .foregroundStyle(NaradaTheme.body)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.white.opacity(0.04)))
                        .overlay(Circle().stroke(NaradaTheme.hairline, lineWidth: 1))
                }
                .buttonStyle(TactileButtonStyle(scale: 0.97))
                .help("Open Export Folder")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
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
            HStack(spacing: 8) {
                Circle()
                    .fill(needsAttn ? NaradaTheme.accentSunset : Color.clear)
                    .frame(width: 6, height: 6)
                    .help(needsAttn ? "Needs attention: \(project.activeFocus)" : "")
                    .accessibilityLabel(needsAttn ? "Needs attention: \(project.activeFocus)" : "All clear")

                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name)
                        .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.ink : NaradaTheme.body))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if !project.activeFocus.isEmpty {
                        Text(project.activeFocus)
                            .font(.system(size: 10))
                            .foregroundStyle(NaradaTheme.muted)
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
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? NaradaTheme.canvasCard : (isHovered ? Color.white.opacity(0.04) : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isSelected ? NaradaTheme.hairline : (isHovered ? NaradaTheme.hairline.opacity(0.6) : Color.clear), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(TactileButtonStyle(scale: 0.98))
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
            Button("Archive Project", role: .destructive) {
                onArchive()
            }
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
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(color))
                .contentTransition(.numericText())
                .animation(.spring(response: 0.32, dampingFraction: 0.86), value: count)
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
                    .offset(y: -0.5)
                    .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.body : NaradaTheme.muted))

                Text(tab.rawValue)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.body : NaradaTheme.muted))
                    .lineLimit(1)
                    .fixedSize()

                if badgeCount > 0 {
                    HubTabBadge(count: badgeCount, color: badgeColor)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(
                        isSelected
                            ? NaradaTheme.canvasSoft
                            : (isHovered ? Color.white.opacity(0.04) : Color.clear)
                    )
            )
            .overlay(
                Capsule()
                    .stroke(
                        isSelected
                            ? Color.white.opacity(0.35)
                            : (isHovered ? NaradaTheme.hairline : Color.clear),
                        lineWidth: 1
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(TactileButtonStyle(scale: 0.97))
        .focusable()
        .focused($isFocused)
        .naradaFocusRing(isFocused: isFocused, cornerRadius: 14)
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
        .help("\(tab.rawValue) (⌘\(index + 1))")
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.1), value: isHovered)
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: isSelected)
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

    private func badgeColor(for tab: HubTab) -> Color {
        switch tab {
        case .attention:
            let pendingApprovals = hubStore.approvals.filter { $0.status == "pending" || $0.status.isEmpty }.count
            if pendingApprovals > 0 {
                return NaradaTheme.accentSunset
            }
            return NaradaTheme.accentSunset
        case .activity:
            return NaradaTheme.accentDusk
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(HubTab.allCases.enumerated()), id: \.element) { index, tab in
                HubTabBarItem(
                    tab: tab,
                    index: index,
                    isSelected: selectedTab == tab,
                    badgeCount: badgeCount(for: tab),
                    badgeColor: badgeColor(for: tab)
                ) {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        selectedTab = tab
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.02)))
        .overlay(Capsule().stroke(NaradaTheme.hairline, lineWidth: 1))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}
