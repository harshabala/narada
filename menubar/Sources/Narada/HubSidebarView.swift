import AppKit
import SwiftUI

private enum SidebarFilterMode: String, CaseIterable, Identifiable {
    case all = "All"
    case needsReview = "Needs review"
    case live = "Live"
    case idle = "Idle"
    var id: String { rawValue }
}

struct HubSidebar: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @State private var searchText = ""
    @State private var isFilterMenuOpen = false
    @State private var activeFilter: SidebarFilterMode = .all
    @State private var isProfilePopoverOpen = false
    @State private var isProfileHovered = false
    @FocusState private var searchFocused: Bool
    @Namespace private var sidebarSelectionNS
    @Namespace private var navSegmentNS

    private var localDisplayName: String {
        let full = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        if !full.isEmpty { return full }
        let user = NSUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        return user.isEmpty ? "Local User" : user
    }

    private var localInitial: String {
        localDisplayName.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "N"
    }

    private var searchPlaceholder: String {
        switch hubStore.navSection {
        case .projects: return "Filter projects..."
        case .digest: return "Filter digest..."
        case .skills: return "Filter skills..."
        case .logs: return "Filter logs..."
        }
    }

    private func computeProjectsAndAttention(from projects: [ProjectItem]) -> (projects: [ProjectItem], attentionMap: [String: Bool]) {
        var map = [String: Bool](minimumCapacity: projects.count)
        for p in projects {
            map[p.id] = projectStore.needsAttentionEffective(p)
        }
        let sorted = projects.sorted { p1, p2 in
            let a1 = map[p1.id] ?? false
            let a2 = map[p2.id] ?? false
            if a1 != a2 { return a1 && !a2 }
            return p1.name.localizedCaseInsensitiveCompare(p2.name) == .orderedAscending
        }
        let modeFiltered: [ProjectItem]
        switch activeFilter {
        case .all:
            modeFiltered = sorted
        case .needsReview:
            modeFiltered = sorted.filter { (map[$0.id] ?? false) || $0.status == .needsReview || $0.status == .blocked }
        case .live:
            modeFiltered = sorted.filter { $0.status == .inProgress || projectStore.isExecutorRunning(for: $0) }
        case .idle:
            modeFiltered = sorted.filter {
                let needs = (map[$0.id] ?? false) || $0.status == .needsReview || $0.status == .blocked
                let live = $0.status == .inProgress || projectStore.isExecutorRunning(for: $0)
                return !needs && !live
            }
        }
        let trimmed = searchText.trimmingCharacters(in: .whitespaces)
        let filtered = trimmed.isEmpty
            ? modeFiltered
            : modeFiltered.filter {
                $0.name.localizedCaseInsensitiveContains(trimmed)
                    || $0.activeFocus.localizedCaseInsensitiveContains(trimmed)
            }
        return (filtered, map)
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
        let isEmptyProjects = hubStore.navSection == .projects && projectStore.projects.isEmpty

        VStack(alignment: .leading, spacing: 0) {
            // Unified Top Bar: macOS unifiedCompact titlebar (40pt, traffic lights x=12..72, midY=20pt)
            // + inline KartalAppIcon + Narada wordmark directly beside the traffic lights.
            HStack(spacing: 7) {
                KartalAppIcon(size: 20)
                Text("Narada")
                    .font(NaradaType.windowTitle)
                    .tracking(NaradaType.windowTitleTracking)
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(1)
            }
            .padding(.leading, 84)
            .padding(.trailing, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 40)
            .background(WindowDragArea())

            NaradaHairline(subtle: true)
                .padding(.horizontal, 14)

            // Primary section switcher: Projects · Digest · Skills · Logs (6px squircle thumb)
            HStack(spacing: 2) {
                ForEach(HubNavSection.allCases) { section in
                    SidebarNavSegmentItem(
                        section: section,
                        isSelected: !hubStore.isShowingSettings && hubStore.navSection == section,
                        namespace: navSegmentNS
                    ) {
                        NaradaSound.shared.play(.select)
                        withAnimation(Motion.glide) {
                            hubStore.isShowingSettings = false
                            hubStore.navSection = section
                            if section != .projects {
                                isFilterMenuOpen = false
                            }
                        }
                        if section == .logs || section == .digest {
                            Task { await hubStore.refreshGlobalLogs() }
                        }
                    }
                }
            }
            .padding(2)
            .naradaSquircle(
                cornerRadius: NaradaTheme.radiusMd,
                fill: NaradaTheme.canvasCard,
                strokeColor: NaradaTheme.adaptiveHairline,
                litTop: false
            )
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 10)

            // 32px context-aware search bar with embedded ⌘K trigger + equal-height 32×32px filter button
            HStack(spacing: 6) {
                HStack(spacing: 6) {
                    NaradaIcon(.magnifyingGlass, size: NaradaIconSize.small)
                        .foregroundStyle(searchFocused ? NaradaTheme.accent : NaradaTheme.muted)
                        .frame(width: 14)

                    TextField(searchPlaceholder, text: $searchText)
                        .textFieldStyle(.plain)
                        .font(NaradaType.chrome)
                        .foregroundStyle(NaradaTheme.ink)
                        .focused($searchFocused)
                        .disabled(isEmptyProjects)
                        .accessibilityLabel(searchPlaceholder)

                    if !searchText.isEmpty && !isEmptyProjects {
                        Button {
                            searchText = ""
                        } label: {
                            NaradaIcon(.xCircle, size: NaradaIconSize.small)
                                .foregroundStyle(NaradaTheme.muted)
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Clear search")
                        .accessibilityLabel("Clear search")
                    }

                    Button {
                        withAnimation(Motion.palette) {
                            hubStore.isCommandPaletteOpen = true
                        }
                    } label: {
                        Text("⌘K")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(NaradaTheme.muted)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                    .fill(NaradaTheme.hoverWash)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Quick switcher (⌘K)")
                    .accessibilityLabel("Open quick switcher")
                }
                .padding(.horizontal, 8)
                .frame(height: 32)
                .frame(maxWidth: .infinity)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusChrome,
                    fill: NaradaTheme.canvasCard,
                    strokeColor: searchFocused ? NaradaTheme.accent.opacity(0.65) : NaradaTheme.adaptiveHairline,
                    litTop: false
                )
                .opacity(isEmptyProjects ? 0.6 : 1.0)

                SidebarFilterToggleButton(
                    isActive: isFilterMenuOpen || activeFilter != .all,
                    isDisabled: isEmptyProjects
                ) {
                    NaradaSound.shared.play(.select)
                    withAnimation(Motion.snappy) {
                        isFilterMenuOpen.toggle()
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, isFilterMenuOpen && hubStore.navSection == .projects ? 8 : 12)

            // Collapsible inline filter menu (matches NaradaWorkspace.html #rail-filter-menu)
            if isFilterMenuOpen && hubStore.navSection == .projects && !isEmptyProjects {
                HStack(spacing: 4) {
                    ForEach(SidebarFilterMode.allCases) { mode in
                        let selected = activeFilter == mode
                        Button {
                            NaradaSound.shared.play(.select)
                            withAnimation(Motion.snappy) {
                                activeFilter = mode
                            }
                        } label: {
                            Text(mode.rawValue)
                                .font(NaradaType.legend)
                                .foregroundStyle(selected ? NaradaTheme.ink : NaradaTheme.body)
                                .lineLimit(1)
                                .padding(.horizontal, 6)
                                .frame(height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .fill(selected ? NaradaTheme.canvasSoft : Color.clear)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                                .strokeBorder(selected ? NaradaTheme.adaptiveHairlineStrong : Color.clear, lineWidth: 1)
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusChrome,
                    fill: NaradaTheme.canvasCard,
                    strokeColor: NaradaTheme.adaptiveHairline,
                    litTop: false
                )
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if hubStore.navSection == .projects {
                // Quiet section header
                HStack(alignment: .center, spacing: 6) {
                    Text("Projects")
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.muted)
                        .accessibilityAddTraits(.isHeader)

                    Text("\(projectStore.projects.count)")
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .monospacedDigit()
                        .accessibilityLabel("\(projectStore.projects.count) projects")

                    Spacer(minLength: 0)

                    SidebarIconButton(
                        icon: .plus,
                        help: "New project (⌘N)",
                        accessibilityLabel: "New project"
                    ) {
                        projectStore.isShowingNewProject = true
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 6)

                if projectStore.projects.isEmpty {
                    // Empty-state sidebar card matching EmptyProjects.html
                    VStack(spacing: 8) {
                        KartalHarmonicEmblem(size: 20, tint: NaradaTheme.accent.opacity(0.8))
                        Text("No projects connected yet")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                            .multilineTextAlignment(.center)
                            .lineSpacing(2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 16)
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                            .stroke(
                                NaradaTheme.adaptiveHairlineStrong,
                                style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                            )
                    )
                    .padding(.horizontal, 14)
                    .padding(.top, 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else if filteredProjects.isEmpty {
                    VStack(spacing: 6) {
                        NaradaIcon(.magnifyingGlass, size: NaradaIconSize.regular)
                            .foregroundStyle(NaradaTheme.muted)
                        Text("No matching projects")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    SuperHoverRegion(name: "sidebarHover") { hoveredId in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: 2) {
                                ForEach(filteredProjects) { project in
                                    let isSelected = !hubStore.isShowingSettings
                                        && hubStore.navSection == .projects
                                        && (hubStore.selectedProject.map { $0.caseInsensitiveCompare(project.name) == .orderedSame } ?? false)
                                    let needsAttn = attentionMap[project.id] ?? false
                                    SidebarProjectRow(
                                        project: project,
                                        isSelected: isSelected,
                                        isHoveredExternal: hoveredId == project.id,
                                        needsAttn: needsAttn,
                                        selectionNamespace: sidebarSelectionNS,
                                        onSelect: {
                                            hubStore.isShowingSettings = false
                                            hubStore.navSection = .projects
                                            hubStore.select(project: project.name)
                                        },
                                        onCopyContext: {
                                            projectStore.copyContext(for: project)
                                            NaradaSound.shared.play(.copy)
                                            hubStore.showToast("Copied context for \(project.name)", tone: .success)
                                        },
                                        onCopyHandoff: {
                                            projectStore.copyHandoff(for: project)
                                            NaradaSound.shared.play(.copy)
                                            hubStore.showToast("Copied handoff for \(project.name)", tone: .success)
                                        },
                                        onOpenFolder: { projectStore.openProjectFolder(project) },
                                        onOpenObsidian: (projectStore.enableObsidianIntegration && NaradaPaths.isObsidianConfigured) ? { projectStore.openProjectInObsidian(project) } : nil,
                                        onArchive: { projectStore.pendingArchive = project }
                                    )
                                    .superHoverItem(id: project.id, in: "sidebarHover")
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.bottom, 10)
                        }
                    }
                }
            } else {
                // Quiet context panel for Digest / Skills / Logs sections
                let sectionTitle: String = {
                    switch hubStore.navSection {
                    case .digest: return "Daily digest"
                    case .skills: return "Skills library"
                    case .logs: return "Global logs"
                    case .projects: return "Projects"
                    }
                }()
                let sectionBody: String = {
                    switch hubStore.navSection {
                    case .digest: return "Review yesterday's summary, resonance map, and cross-project highlights."
                    case .skills: return "Browse, inspect, and sync reusable agent skills across your connected tools."
                    case .logs: return "Review recent events and agent actions across every tracked project."
                    case .projects: return ""
                    }
                }()
                VStack(alignment: .leading, spacing: 8) {
                    Text(sectionTitle)
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.muted)
                        .accessibilityAddTraits(.isHeader)

                    Text(sectionBody)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                    if hubStore.navSection == .logs || hubStore.navSection == .digest {
                        Button {
                            NaradaSound.shared.play(.select)
                            Task { await hubStore.refreshGlobalLogs() }
                        } label: {
                            HStack(spacing: 6) {
                                NaradaIcon(.arrowsClockwise, size: NaradaIconSize.small)
                                Text(hubStore.navSection == .digest ? "Refresh digest" : "Refresh logs")
                                    .font(NaradaType.meta)
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                        }
                        .buttonStyle(NaradaActionStyle(kind: .secondary))
                        .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            NaradaHairline(subtle: true)

            // Sidebar Footer: Profile & Workspace chip (left) + bare Settings gear icon (right)
            HStack(spacing: 8) {
                Button {
                    NaradaSound.shared.play(.select)
                    isProfilePopoverOpen.toggle()
                } label: {
                    HStack(spacing: 8) {
                        Text(localInitial)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(NaradaTheme.ink)
                            .frame(width: 24, height: 24)
                            .background(
                                Circle()
                                    .fill(NaradaTheme.canvasSoft)
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                            )
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(localDisplayName)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(NaradaTheme.ink)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Text("Personal")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill((isProfileHovered || isProfilePopoverOpen) ? NaradaTheme.hoverWash : Color.clear)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { isProfileHovered = $0 }
                .help("Profile & workspace preferences")
                .accessibilityLabel("Profile and workspace preferences")
                .popover(isPresented: $isProfilePopoverOpen, arrowEdge: .top) {
                    ProfilePopoverView(projectStore: projectStore, hubStore: hubStore) {
                        isProfilePopoverOpen = false
                    }
                }

                Spacer(minLength: 4)

                SidebarFooterIconButton(
                    icon: .gearSix,
                    help: "Settings",
                    accessibilityLabel: "Settings",
                    isSelected: hubStore.isShowingSettings
                ) {
                    NaradaSound.shared.play(.select)
                    withAnimation(Motion.animation(.state)) {
                        hubStore.isShowingSettings.toggle()
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: NaradaLayout.sidebarWidth)
        .background(NaradaTheme.chrome)
        .onAppear {
            ensureSelection(filtered: filteredProjects)
        }
        .onChange(of: projectStore.projects) { _, _ in
            ensureSelection(filtered: filteredProjects)
        }
    }
}

private struct SidebarFilterToggleButton: View {
    let isActive: Bool
    let isDisabled: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            NaradaIcon(.slidersHorizontal, size: NaradaIconSize.small)
                .foregroundStyle(isActive ? NaradaTheme.accent : (isHovered ? NaradaTheme.ink : NaradaTheme.body))
                .frame(width: 32, height: 32)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusChrome,
                    fill: isActive ? NaradaTheme.selectionWash : (isHovered ? NaradaTheme.hoverWash : NaradaTheme.canvasCard),
                    strokeColor: isActive ? NaradaTheme.accentBorder : NaradaTheme.adaptiveHairline,
                    litTop: false
                )
        }
        .buttonStyle(TactileButtonStyle(scale: 0.94))
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.6 : 1.0)
        .onHover { isHovered = $0 }
        .help("Filter projects")
        .accessibilityLabel("Filter projects")
        .animation(Motion.hover, value: isHovered)
    }
}

private struct SidebarFooterIconButton: View {
    let icon: NaradaIconName
    let help: String
    let accessibilityLabel: String
    var isSelected: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            NaradaIcon(icon, size: 16)
                .foregroundStyle(isSelected ? NaradaTheme.accent : (isHovered ? NaradaTheme.ink : NaradaTheme.muted))
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .fill(isSelected ? NaradaTheme.selectionWash : (isHovered ? NaradaTheme.hoverWash : Color.clear))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .strokeBorder(isSelected ? NaradaTheme.accentBorder : Color.clear, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
        }
        .buttonStyle(TactileButtonStyle(scale: 0.94))
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .animation(Motion.hover, value: isHovered)
        .animation(Motion.animation(.state), value: isSelected)
    }
}

private struct SidebarNavSegmentItem: View {
    let section: HubNavSection
    let isSelected: Bool
    var namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let thumbRadius = NaradaTheme.radiusChrome
        Button(action: action) {
            Text(section.rawValue)
                .font(NaradaType.legend)
                .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.ink : NaradaTheme.muted))
                .lineLimit(1)
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                            .fill(NaradaTheme.canvasSoft)
                            .overlay(
                                RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                                    .strokeBorder(NaradaTheme.accentBorder, lineWidth: 1)
                            )
                            .matchedGeometryEffect(id: "sidebarNavSegmentThumb", in: namespace)
                    } else if isHovered {
                        RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                            .fill(NaradaTheme.hoverWash)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: thumbRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .help(section.rawValue)
        .animation(Motion.hover, value: isHovered)
        .animation(Motion.glide, value: isSelected)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

struct SidebarIconButton: View {
    var systemName: String = ""
    var icon: NaradaIconName? = nil
    let help: String
    let accessibilityLabel: String
    let action: () -> Void

    @State private var isHovered = false

    init(systemName: String, help: String, accessibilityLabel: String, action: @escaping () -> Void) {
        self.systemName = systemName
        self.icon = nil
        self.help = help
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    init(icon: NaradaIconName, help: String, accessibilityLabel: String, action: @escaping () -> Void) {
        self.systemName = icon.rawValue
        self.icon = icon
        self.help = help
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let icon {
                    NaradaIcon(icon, size: NaradaIconSize.small)
                } else {
                    Image(systemName: systemName)
                        .font(NaradaType.iconChrome)
                }
            }
            .foregroundStyle(isHovered ? NaradaTheme.ink : NaradaTheme.muted)
            .frame(width: 24, height: 24)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(isHovered ? NaradaTheme.canvasHover : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle(scale: 0.93))
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(accessibilityLabel)
        .animation(Motion.hover, value: isHovered)
    }
}

struct SidebarFooterButton: View {
    let title: String?
    var icon: NaradaIconName = .gearSix
    let help: String
    let accessibilityLabel: String
    var isSelected: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                NaradaIcon(icon, size: NaradaIconSize.compact)
                if let title {
                    Text(title)
                        .font(NaradaType.chrome)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.ink : NaradaTheme.muted))
            .padding(.horizontal, title != nil ? 9 : 7)
            .frame(height: 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(isSelected ? NaradaTheme.selectionWash : (isHovered ? NaradaTheme.hoverWash : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .strokeBorder(isSelected ? NaradaTheme.accentBorder : Color.clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
        }
        .buttonStyle(TactileButtonStyle(scale: 0.97))
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .animation(Motion.hover, value: isHovered)
        .animation(Motion.animation(.state), value: isSelected)
    }
}

struct SidebarProjectRow: View {
    let project: Project
    let isSelected: Bool
    var isHoveredExternal: Bool = false
    let needsAttn: Bool
    var selectionNamespace: Namespace.ID
    let onSelect: () -> Void
    let onCopyContext: () -> Void
    let onCopyHandoff: () -> Void
    let onOpenFolder: () -> Void
    let onOpenObsidian: (() -> Void)?
    let onArchive: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(project.name)
                        .font(isSelected ? NaradaType.listTitleActive : NaradaType.listTitle)
                        .foregroundStyle(isSelected ? NaradaTheme.ink : (isHoveredExternal ? NaradaTheme.ink : NaradaTheme.body))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4)

                    if needsAttn {
                        if NaradaTheme.isDifferentiateWithoutColor {
                            NaradaIcon(.warning, size: 11, bold: true)
                                .foregroundStyle(NaradaTheme.warning)
                                .accessibilityHidden(true)
                        } else {
                            Circle()
                                .fill(NaradaTheme.warning)
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                        }
                    }
                }

                if needsAttn {
                    Text("Needs review")
                        .font(NaradaType.listMeta)
                        .foregroundStyle(NaradaTheme.body)
                        .lineLimit(1)
                } else if !project.activeFocus.isEmpty {
                    Text(project.activeFocus)
                        .font(NaradaType.listMeta)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .fill(NaradaTheme.canvasSoft)
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.accentBorder, lineWidth: 1)
                        )
                        .matchedGeometryEffect(id: "activeSidebarRow", in: selectionNamespace)
                } else if isHoveredExternal {
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .fill(NaradaTheme.hoverWash)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .animation(Motion.glide, value: isSelected)
        .animation(Motion.hover, value: isHoveredExternal)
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
            if let onOpenObsidian {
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

// MARK: - Stitch Workspace Underline Tab Bar

struct HubWorkspaceTabBarItem: View {
    let tab: HubWorkspaceTab
    let isSelected: Bool
    let badgeCount: Int
    var namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    NaradaIcon(tab.icon, size: NaradaIconSize.small)
                        .foregroundStyle(isSelected ? NaradaTheme.accent : (isHovered ? NaradaTheme.ink : NaradaTheme.muted))

                    Text(tab.rawValue)
                        .font(NaradaType.tab)
                        .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.ink : NaradaTheme.body))

                    if tab == .attention && badgeCount > 0 {
                        Text("\(badgeCount)")
                            .font(NaradaType.monoSmall)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.warning)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(NaradaTheme.warning.opacity(0.14))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                            .strokeBorder(NaradaTheme.warning.opacity(0.28), lineWidth: 1)
                                    )
                            )
                    }
                }
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 2)
                .padding(.top, 2)
                .padding(.bottom, 9)

                ZStack {
                    Color.clear.frame(height: 2)
                    if isSelected {
                        Rectangle()
                            .fill(NaradaTheme.accent)
                            .frame(height: 2)
                            .matchedGeometryEffect(id: "hubWorkspaceTabUnderline", in: namespace)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .modifier(OptionalDigitShortcut(digit: tab.shortcutDigit))
        .help(tab.shortcutDigit.map { "\(tab.rawValue) (⌘\($0))" } ?? tab.rawValue)
        .onHover { isHovered = $0 }
        .animation(Motion.hover, value: isHovered)
        .animation(Motion.glide, value: isSelected)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

private struct OptionalDigitShortcut: ViewModifier {
    let digit: Character?
    @ViewBuilder
    func body(content: Content) -> some View {
        if let digit {
            content.keyboardShortcut(KeyEquivalent(digit), modifiers: .command)
        } else {
            content
        }
    }
}

struct HubWorkspaceTabBar: View {
    @ObservedObject var hubStore: HubStore
    @Namespace private var tabNamespace

    private var attentionCount: Int {
        let pendingApprovals = hubStore.approvals.filter { $0.status == "pending" || $0.status.isEmpty }.count
        let openIssues = hubStore.issues.filter { $0.status == "open" && $0.severity != "info" }.count
        return pendingApprovals + openIssues
    }

    private var visibleTabs: [HubWorkspaceTab] {
        HubWorkspaceTab.allCases
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(visibleTabs) { tab in
                    HubWorkspaceTabBarItem(
                        tab: tab,
                        isSelected: hubStore.selectedWorkspaceTab == tab,
                        badgeCount: tab == .attention ? attentionCount : 0,
                        namespace: tabNamespace
                    ) {
                        if hubStore.selectedWorkspaceTab != tab {
                            hubStore.selectWorkspaceTab(tab)
                        }
                    }
                }
            }
            .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        }
    }
}

// MARK: - Legacy HubTabBar (preserved for StateRenderer & HubTabTests)

struct HubTabBarItem: View {
    let tab: HubTab
    let index: Int
    let isSelected: Bool
    let badgeCount: Int
    var namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let thumbRadius = NaradaTheme.concentric(outer: NaradaTheme.radiusMd, padding: 3)
        Button(action: action) {
            HStack(spacing: 6) {
                NaradaIcon(tab.phosphorIcon, size: NaradaIconSize.small)
                    .foregroundStyle(isSelected ? NaradaTheme.accent : (isHovered ? NaradaTheme.body : NaradaTheme.faint))

                Text(tab.rawValue)
                    .font(NaradaType.tab)
                    .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.body : NaradaTheme.muted))

                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(NaradaType.monoSmall)
                        .monospacedDigit()
                        .foregroundStyle(tab == .attention ? NaradaTheme.warning : NaradaTheme.muted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule()
                                .fill(tab == .attention ? NaradaTheme.warning.opacity(0.14) : NaradaTheme.canvasSoft)
                        )
                }
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                        .fill(NaradaTheme.canvasCard)
                        .overlay(
                            RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                        )
                        .matchedGeometryEffect(id: "hubTabThumb", in: namespace)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                        .fill(NaradaTheme.hoverWash)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: thumbRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
        .help("\(tab.rawValue) (⌘\(index + 1))")
        .onHover { isHovered = $0 }
        .animation(Motion.hover, value: isHovered)
        .animation(Motion.glide, value: isSelected)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

struct HubTabBar: View {
    @Binding var selectedTab: HubTab
    @ObservedObject var hubStore: HubStore
    @Namespace private var tabNamespace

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
        NaradaGlassGroup(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(Array(HubTab.allCases.enumerated()), id: \.element) { index, tab in
                    HubTabBarItem(
                        tab: tab,
                        index: index,
                        isSelected: selectedTab == tab,
                        badgeCount: badgeCount(for: tab),
                        namespace: tabNamespace
                    ) {
                        if selectedTab != tab {
                            NaradaSound.shared.play(.select)
                        }
                        withAnimation(Motion.glide) {
                            selectedTab = tab
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(3)
            .naradaSquircle(
                cornerRadius: NaradaTheme.radiusMd,
                fill: NaradaTheme.chrome,
                strokeColor: NaradaTheme.adaptiveHairline,
                litTop: false
            )
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 10)
    }
}
