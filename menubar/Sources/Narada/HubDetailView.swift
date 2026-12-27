import AppKit
import SwiftUI

struct HubDetail: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @ObservedObject var eventStream: HubStreamBridge

    var body: some View {
        Group {
            if hubStore.isShowingSettings {
                HubSettingsDetailView(projectStore: projectStore, hubStore: hubStore)
            } else {
                switch hubStore.navSection {
                case .projects:
                    if projectStore.projects.isEmpty {
                        EmptyProjectsView(projectStore: projectStore, hubStore: hubStore)
                    } else {
                        HubProjectDetailView(projectStore: projectStore, hubStore: hubStore, eventStream: eventStream)
                    }
                case .digest:
                    MorningSummaryView(projectStore: projectStore, hubStore: hubStore)
                        .frame(maxWidth: NaradaLayout.contentMaxWidth + NaradaLayout.contentHorizontalPadding * 2, alignment: .leading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(NaradaTheme.canvas)
                case .skills:
                    SkillsLibraryView(hubStore: hubStore)
                        .frame(maxWidth: NaradaLayout.contentMaxWidth + NaradaLayout.contentHorizontalPadding * 2, alignment: .leading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(NaradaTheme.canvas)
                case .logs:
                    GlobalLogsView(projectStore: projectStore, hubStore: hubStore)
                        .frame(maxWidth: NaradaLayout.contentMaxWidth + NaradaLayout.contentHorizontalPadding * 2, alignment: .leading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(NaradaTheme.canvas)
                }
            }
        }
        .animation(Motion.animation(.state), value: hubStore.isShowingSettings)
        .animation(Motion.animation(.state), value: hubStore.navSection)
        .animation(Motion.animation(.state), value: projectStore.projects.isEmpty)
    }
}

struct HubSettingsDetailView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @Namespace private var settingsTabNS

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Row 1: Breadcrumb back button (< Projects / Settings)
            HStack(alignment: .center, spacing: 10) {
                Button {
                    NaradaSound.shared.play(.select)
                    withAnimation(Motion.animation(.state)) {
                        hubStore.closeSettings()
                    }
                } label: {
                    HStack(spacing: 5) {
                        NaradaIcon(.caretLeft, size: NaradaIconSize.small)
                        Text(hubStore.navSection.rawValue)
                            .font(NaradaType.chrome)
                    }
                    .foregroundStyle(NaradaTheme.muted)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .naradaSquircle(
                        cornerRadius: NaradaTheme.radiusChrome,
                        fill: NaradaTheme.canvasSoft,
                        litTop: false
                    )
                }
                .buttonStyle(TactileButtonStyle(scale: 0.96))
                .help("Back to \(hubStore.navSection.rawValue) (Esc)")
                .keyboardShortcut(.cancelAction)

                Text("/")
                    .font(NaradaType.body)
                    .foregroundStyle(NaradaTheme.muted.opacity(0.6))

                Text("Settings")
                    .font(NaradaType.windowTitle)
                    .tracking(NaradaType.windowTitleTracking)
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
            .frame(height: 40)
            .background(WindowDragArea())
            .padding(.bottom, 6)

            // Row 2: Horizontal non-wrapping underline tab strip iterating AppSettingsTab.allCases dynamically
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(Array(AppSettingsTab.allCases.enumerated()), id: \.element) { index, tab in
                        HubSettingsTabItem(
                            tab: tab,
                            index: index,
                            isSelected: hubStore.selectedSettingsTab == tab,
                            namespace: settingsTabNS
                        ) {
                            NaradaSound.shared.play(.select)
                            withAnimation(Motion.glide) {
                                hubStore.selectedSettingsTab = tab
                            }
                        }
                    }
                }
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
            }

            NaradaHairline(subtle: false)

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    settingsSectionContent(for: hubStore.selectedSettingsTab)
                }
                .id(hubStore.selectedSettingsTab)
                .transition(Motion.transition(.state))
                .animation(Motion.animation(.state), value: hubStore.selectedSettingsTab)
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                .padding(.vertical, 24)
                .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NaradaTheme.canvas)
    }

    @ViewBuilder
    private func settingsSectionContent(for tab: AppSettingsTab) -> some View {
        switch tab.rawValue {
        case "General":
            GeneralSettingsSection(projectStore: projectStore)
        case "AI tools", "AI Tools", "Coding Agents":
            CodingAgentsSettingsSection(projectStore: projectStore)
        case "Shortcuts":
            ShortcutsSettingsSection()
        case "Local sync & Security", "Bridge & Security":
            BridgeSecuritySettingsSection(projectStore: projectStore)
        default:
            AboutSettingsSection(projectStore: projectStore)
        }
    }
}

struct HubSettingsTabItem: View {
    let tab: AppSettingsTab
    let index: Int
    let isSelected: Bool
    var namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    NaradaIcon(tab.phosphorIcon, size: NaradaIconSize.small)
                        .foregroundStyle(isSelected ? NaradaTheme.accent : (isHovered ? NaradaTheme.ink : NaradaTheme.muted))
                    Text(tab.rawValue)
                        .font(NaradaType.tab)
                        .lineLimit(1)
                        .fixedSize()
                }
                .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.body : NaradaTheme.muted))
                .padding(.horizontal, 2)
                .padding(.vertical, 9)

                ZStack {
                    Color.clear.frame(height: 2)
                    if isSelected {
                        Rectangle()
                            .fill(NaradaTheme.accent)
                            .frame(height: 2)
                            .matchedGeometryEffect(id: "hubSettingsUnderline", in: namespace)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .focusEffectDisabled()
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
        .help("\(tab.rawValue) (⌘\(index + 1))")
        .onHover { isHovered = $0 }
        .animation(Motion.hover, value: isHovered)
        .animation(Motion.glide, value: isSelected)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

struct HubProjectDetailView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @ObservedObject var eventStream: HubStreamBridge
    @State private var isShowingArchiveAlert = false

    private var currentProject: ProjectItem? {
        guard let name = hubStore.selectedProject else { return nil }
        return projectStore.projects.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    private var currentMeta: NaradaProjectMeta? {
        guard let name = hubStore.selectedProject else { return nil }
        return hubStore.metaStore.load(project: name)
    }

    private var projectionIssue: IssueDTO? {
        hubStore.issues.first(where: { $0.status == "open" && ($0.title.contains("Projection") || $0.title.contains("cannot write iCloud")) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Minimal Stitch top header: project title / product type + quiet options menu
            HStack(alignment: .center, spacing: 10) {
                Text(hubStore.selectedProject ?? "No project selected")
                    .font(NaradaType.windowTitle)
                    .tracking(NaradaType.windowTitleTracking)
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let meta = currentMeta, meta.productType != .other {
                    Text("/")
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.muted.opacity(0.6))
                    Text(meta.productType.rawValue)
                        .font(NaradaType.chrome)
                        .foregroundStyle(NaradaTheme.body)
                        .lineLimit(1)
                }

                Spacer(minLength: 12)

                if let project = currentProject {
                    Menu {
                        Button("Copy Context") {
                            projectStore.copyContext(for: project)
                            NaradaSound.shared.play(.copy)
                            hubStore.showToast("Copied context for \(project.name)", tone: .success)
                        }
                        Button("Copy Handoff") {
                            projectStore.copyHandoff(for: project)
                            NaradaSound.shared.play(.copy)
                            hubStore.showToast("Copied handoff for \(project.name)", tone: .success)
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
                        Button("Archive Project…", role: .destructive) {
                            isShowingArchiveAlert = true
                        }
                    } label: {
                        Image(nsImage: PhosphorCache.nsImage(.dotsThree, size: NaradaIconSize.regular))
                            .renderingMode(.template)
                            .foregroundStyle(NaradaTheme.muted)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Project actions")
                    .accessibilityLabel("Project actions")
                }
            }
            .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
            .frame(height: 40)
            .background(WindowDragArea())
            .padding(.bottom, 8)
            .alert("Archive '\(hubStore.selectedProject ?? "")'?", isPresented: $isShowingArchiveAlert) {
                Button("Archive Project", role: .destructive) {
                    if let project = currentProject {
                        projectStore.archive(project)
                        hubStore.selectNext(projects: projectStore.projects)
                    }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Archiving removes this project from your active sidebar. Its events and handoff history remain intact in the local store.")
            }

            // Quiet bridge retry banner shown ONLY when the bridge is down or errored
            TimelineView(.periodic(from: .now, by: 2.0)) { timeline in
                let status = eventStream.status(at: timeline.date)
                let iconName: NaradaIconName = {
                    if case .reconnecting = status { return .arrowsClockwise }
                    return .wifiSlash
                }()
                if case .live = status {
                    EmptyView()
                } else {
                    HStack(alignment: .center, spacing: 10) {
                        NaradaIcon(iconName, size: NaradaIconSize.compact)
                            .foregroundStyle(status.color)

                        Text(status.label)
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.body)

                        Spacer(minLength: 8)

                        if case .down = status {
                            Button("Start bridge") {
                                NaradaSound.shared.play(.dispatch)
                                Task {
                                    await projectStore.startBridge()
                                    await hubStore.refreshAll()
                                }
                            }
                            .buttonStyle(NaradaActionStyle(kind: .secondary))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .naradaSquircle(
                        cornerRadius: NaradaTheme.radiusMd,
                        fill: NaradaTheme.canvasCard,
                        strokeColor: NaradaTheme.adaptiveHairlineStrong,
                        litTop: false
                    )
                    .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                    .padding(.bottom, 10)
                    .frame(maxWidth: NaradaLayout.contentMaxWidth + NaradaLayout.contentHorizontalPadding * 2, alignment: .leading)
                }
            }

            // Projection issue banner (calm continuous squircle)
            if let projectionIssue {
                HStack(alignment: .center, spacing: 10) {
                    NaradaIcon(.warning, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.warning)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(projectionIssue.title)
                            .font(NaradaType.chrome)
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(1)
                        if let ev = projectionIssue.evidence, !ev.isEmpty {
                            Text(ev)
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    Button("View Issues") {
                        hubStore.selectWorkspaceTab(.attention)
                    }
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusMd,
                    fill: NaradaTheme.warning.opacity(0.09),
                    strokeColor: NaradaTheme.warning.opacity(0.28),
                    litTop: false
                )
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                .padding(.bottom, 10)
                .frame(maxWidth: NaradaLayout.contentMaxWidth + NaradaLayout.contentHorizontalPadding * 2, alignment: .leading)
                .transition(.opacity.combined(with: .move(edge: .top)))
                .animation(Motion.animation(.state), value: projectionIssue.id)
            }

            // Inline error banner: never unmounts the workspace
            if let error = hubStore.lastError {
                HStack(alignment: .center, spacing: 10) {
                    NaradaIcon(.xCircle, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.danger)

                    Text(error)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.ink)
                        .lineLimit(2)

                    Spacer(minLength: 8)

                    Button("Retry") {
                        switch hubStore.errorRetry {
                        case .reloadToken:
                            _ = hubStore.client.currentToken(forceReload: true)
                            Task { await hubStore.refreshAll() }
                        case .saveSettings:
                            Task { await hubStore.saveSupervisorConfig() }
                        case .resolveApproval(let id, let approve):
                            hubStore.resolveApproval(id: id, approve: approve)
                        case .startBridge:
                            Task {
                                await projectStore.startBridge()
                                await hubStore.refreshAll()
                            }
                        }
                    }
                    .buttonStyle(NaradaActionStyle(kind: .secondary))

                    Button {
                        withAnimation(Motion.animation(.state)) {
                            hubStore.lastError = nil
                        }
                    } label: {
                        NaradaIcon(.x, size: NaradaIconSize.small)
                            .foregroundStyle(NaradaTheme.muted)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss error")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusMd,
                    fill: NaradaTheme.danger.opacity(0.10),
                    strokeColor: NaradaTheme.danger.opacity(0.30),
                    litTop: false
                )
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                .padding(.bottom, 10)
                .frame(maxWidth: NaradaLayout.contentMaxWidth + NaradaLayout.contentHorizontalPadding * 2, alignment: .leading)
                .transition(.opacity.combined(with: .move(edge: .top)))
                .animation(Motion.animation(.state), value: hubStore.lastError)
            }

            HubWorkspaceTabBar(hubStore: hubStore)

            NaradaHairline(subtle: false)

            // Main workspace canvas capped at 980pt + outer horizontal padding (28pt each side)
            Group {
                if hubStore.isLoading && hubStore.tasks.isEmpty && hubStore.events.isEmpty {
                    StateView(state: .loadingSkeleton)
                        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                        .padding(.vertical, 16)
                } else {
                    switch hubStore.selectedWorkspaceTab {
                    case .live:
                        LiveHudView(hubStore: hubStore, projectStore: projectStore)
                    case .attention:
                        AttentionTab(hubStore: hubStore, scrollable: true)
                    case .activity:
                        ActivityTab(hubStore: hubStore, projectStore: projectStore, eventStream: eventStream, scrollable: true)
                    case .story:
                        ProjectStoryView(hubStore: hubStore, projectStore: projectStore)
                    case .recipes:
                        ProjectRecipesView(hubStore: hubStore, projectStore: projectStore)
                    case .memory:
                        ProjectMemoryView(hubStore: hubStore, projectStore: projectStore)
                    case .usage:
                        ProjectUsageView(hubStore: hubStore, projectStore: projectStore)
                    case .capacity:
                        CapacityTabView(hubStore: hubStore)
                    case .settings:
                        ProjectSettingsTabView(hubStore: hubStore, projectStore: projectStore)
                    }
                }
            }
            .frame(maxWidth: NaradaLayout.contentMaxWidth + NaradaLayout.contentHorizontalPadding * 2, alignment: .leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(Motion.animation(.state), value: hubStore.selectedWorkspaceTab)
            .transition(Motion.transition(.state))
        }
        .background(NaradaTheme.canvas)
        .animation(Motion.animation(.state), value: projectionIssue != nil)
        .task(id: hubStore.selectedProject) {
            await hubStore.refreshAll()
        }
    }
}

struct ConnectionPill: View {
    let status: HubConnectionStatus
    var onStartBridge: (() -> Void)? = nil

    @ViewBuilder
    private var statusMarker: some View {
        if NaradaTheme.isDifferentiateWithoutColor {
            switch status {
            case .live:
                NaradaIcon(.checkCircle, size: 11, bold: true)
                    .foregroundStyle(status.color)
                    .accessibilityHidden(true)
            case .reconnecting:
                NaradaIcon(.arrowsClockwise, size: 11, bold: true)
                    .foregroundStyle(status.color)
                    .accessibilityHidden(true)
            case .down:
                NaradaIcon(.wifiSlash, size: 11, bold: true)
                    .foregroundStyle(status.color)
                    .accessibilityHidden(true)
            }
        } else {
            BreathingStatusDot(color: status.color, isLive: {
                if case .live = status { return true }
                return false
            }())
            .accessibilityHidden(true)
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            statusMarker
            Text(status.label)
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.muted)
                .monospacedDigit()

            if case .down = status, let onStart = onStartBridge {
                Button("Start bridge") {
                    NaradaSound.shared.play(.dispatch)
                    onStart()
                }
                .font(NaradaType.chrome)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .buttonStyle(NaradaActionStyle(kind: .primary))
            }
        }
        .animation(Motion.animation(.state), value: status)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(status.label)
    }
}
