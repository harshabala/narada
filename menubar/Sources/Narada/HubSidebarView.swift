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
        let attentionMap = computed.attentionMap

        VStack(alignment: .leading, spacing: 0) {
            // Header: Projects title + subtle count badge + unobtrusive New Project button
            HStack(alignment: .center, spacing: 8) {
                Text("Projects")
                    .font(NaradaType.sidebarHeading)
                    .foregroundStyle(NaradaTheme.ink)
                    .accessibilityAddTraits(.isHeader)

                Text("\(projectStore.projects.count)")
                    .font(NaradaType.listMeta)
                    .foregroundStyle(NaradaTheme.muted)
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.06))
                    )
                    .accessibilityLabel("\(projectStore.projects.count) projects")

                Spacer(minLength: 0)

                SidebarIconButton(
                    systemName: "plus",
                    help: "New project (⌘N)",
                    accessibilityLabel: "New project"
                ) {
                    projectStore.isShowingNewProject = true
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 40)
            .padding(.bottom, 10)

            // Search filter field
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(NaradaType.iconChrome)
                    .foregroundStyle(NaradaTheme.muted)
                    .frame(width: 16)
                    .accessibilityHidden(true)

                TextField("Filter projects", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(NaradaType.chrome)
                    .foregroundStyle(NaradaTheme.body)
                    .accessibilityLabel("Filter projects")

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(NaradaType.iconChrome)
                            .foregroundStyle(NaradaTheme.muted)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Clear search (Esc)")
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
                    .stroke(NaradaTheme.adaptiveHairline, lineWidth: 1)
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
                    LazyVStack(alignment: .leading, spacing: NaradaTheme.spaceXs) {
                        ForEach(filteredProjects) { project in
                            let isSelected = !hubStore.isShowingSettings && (hubStore.selectedProject.map { $0.caseInsensitiveCompare(project.name) == .orderedSame } ?? false)
                            let needsAttn = attentionMap[project.id] ?? false
                            SidebarProjectRow(
                                project: project,
                                isSelected: isSelected,
                                needsAttn: needsAttn,
                                onSelect: {
                                    hubStore.isShowingSettings = false
                                    hubStore.select(project: project.name)
                                },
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
                .fill(NaradaTheme.adaptiveHairline)
                .frame(height: 1)

            // Footer: Polished Settings and Open Folder buttons with hover and press feedback
            HStack(spacing: 4) {
                SidebarFooterButton(
                    title: "Settings",
                    systemName: "gearshape",
                    shortcut: ",",
                    shortcutModifiers: .command,
                    help: "Settings (⌘,)",
                    accessibilityLabel: "Settings",
                    isSelected: hubStore.isShowingSettings
                ) {
                    withAnimation(Motion.animation(.state)) {
                        hubStore.isShowingSettings.toggle()
                    }
                }

                Spacer(minLength: 0)

                SidebarFooterButton(
                    title: nil,
                    systemName: "folder",
                    help: "Open project folder",
                    accessibilityLabel: "Open project folder"
                ) {
                    projectStore.openExportFolder()
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .background(NaradaTheme.canvas)
        .onAppear {
            ensureSelection(filtered: filteredProjects)
        }
        .onChange(of: projectStore.projects) { _, _ in
            ensureSelection(filtered: filteredProjects)
        }
    }
}

struct SidebarIconButton: View {
    let systemName: String
    let help: String
    let accessibilityLabel: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(NaradaType.iconChrome)
                .foregroundStyle(isHovered ? NaradaTheme.ink : NaradaTheme.body)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .fill(isHovered ? Color.white.opacity(0.06) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle(scale: 0.94))
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(accessibilityLabel)
        .animation(Motion.animation(.micro), value: isHovered)
    }
}

struct SidebarFooterButton: View {
    let title: String?
    let systemName: String
    var shortcut: KeyEquivalent? = nil
    var shortcutModifiers: EventModifiers = []
    let help: String
    let accessibilityLabel: String
    var isSelected: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemName)
                    .font(NaradaType.iconChrome)
                if let title {
                    Text(title)
                        .font(NaradaType.chrome)
                }
            }
            .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.ink : NaradaTheme.body))
            .padding(.horizontal, title != nil ? 8 : 6)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(isSelected ? NaradaTheme.canvasSoft : (isHovered ? Color.white.opacity(0.06) : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .stroke(isSelected ? Color.white.opacity(0.12) : Color.clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
        }
        .buttonStyle(TactileButtonStyle(scale: 0.96))
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .animation(Motion.animation(.micro), value: isHovered)
        .animation(Motion.animation(.state), value: isSelected)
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
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .center, spacing: 8) {
                // Subtle attention indicator: glows warm sunset ONLY when action is required
                if NaradaTheme.isDifferentiateWithoutColor && needsAttn {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(NaradaTheme.accentSunset)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                } else {
                    Circle()
                        .fill(needsAttn ? NaradaTheme.accentSunset : Color.clear)
                        .frame(width: 6, height: 6)
                        .shadow(color: needsAttn ? NaradaTheme.accentSunset.opacity(0.6) : Color.clear, radius: 3)
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name)
                        .font(isSelected ? NaradaType.listTitleActive : NaradaType.listTitle)
                        .foregroundStyle(isSelected ? NaradaTheme.ink : NaradaTheme.body)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if needsAttn {
                        Text("Needs attention")
                            .font(NaradaType.listMeta)
                            .foregroundStyle(NaradaTheme.body)
                            .lineLimit(1)
                    }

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
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(isSelected ? NaradaTheme.canvasSoft : (isHovered ? Color.white.opacity(0.04) : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .stroke(isSelected ? Color.white.opacity(0.08) : (isHovered ? Color.white.opacity(0.04) : Color.clear), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusable()
        .focused($isFocused)
        .naradaFocusRing(isFocused: isFocused, cornerRadius: NaradaTheme.radiusChrome)
        .onHover { isHovered = $0 }
        .animation(Motion.animation(.micro), value: isHovered)
        .contextMenu {
            Button("Copy Context") {
                onCopyContext()
                AccessibilityAnnouncer.announce("Copied context for \(project.name)")
            }
            Button("Copy Handoff") {
                onCopyHandoff()
                AccessibilityAnnouncer.announce("Copied handoff for \(project.name)")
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
            HStack(spacing: 6) {
                Text(tab.rawValue)
                    .font(NaradaType.tab)
                    .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.body : NaradaTheme.muted))

                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(NaradaType.monoSmall)
                        .monospacedDigit()
                        .foregroundStyle(tab == .attention ? NaradaTheme.accentSunset : NaradaTheme.muted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule()
                                .fill(tab == .attention ? NaradaTheme.accentSunset.opacity(0.16) : Color.white.opacity(0.08))
                        )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome - 1, style: .continuous)
                            .fill(NaradaTheme.canvasCard)
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome - 1, style: .continuous)
                                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
                            )
                    } else if isHovered {
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome - 1, style: .continuous)
                            .fill(Color.white.opacity(0.04))
                    } else {
                        Color.clear
                    }
                }
            )
            .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome - 1, style: .continuous))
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
            let openIssues = hubStore.issues.filter { $0.status == "open" && $0.severity != "info" }.count
            return pendingApprovals + openIssues
        case .overview, .capacity:
            return 0
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(HubTab.allCases.enumerated()), id: \.element) { index, tab in
                HubTabBarItem(
                    tab: tab,
                    index: index,
                    isSelected: selectedTab == tab,
                    badgeCount: badgeCount(for: tab)
                ) {
                    withAnimation(Motion.animation(.snappy)) {
                        selectedTab = tab
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .fill(NaradaTheme.canvasSoft)
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .stroke(NaradaTheme.hairline, lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }
}
