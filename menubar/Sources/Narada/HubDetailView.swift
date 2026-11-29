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
                HubProjectDetailView(projectStore: projectStore, hubStore: hubStore, eventStream: eventStream)
            }
        }
        .animation(Motion.animation(.state), value: hubStore.isShowingSettings)
    }
}

struct HubSettingsDetailView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header bar: Back to Projects button + Title + Settings Tabs
            HStack(alignment: .center, spacing: 12) {
                Button {
                    withAnimation(Motion.animation(.state)) {
                        hubStore.closeSettings()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Projects")
                            .font(NaradaType.body)
                    }
                    .foregroundStyle(NaradaTheme.ink)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .stroke(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )
                }
                .buttonStyle(TactileButtonStyle(scale: 0.96))
                .help("Back to Projects (Esc)")
                .keyboardShortcut(.cancelAction)

                Text("Settings")
                    .font(NaradaType.windowTitle)
                    .tracking(NaradaType.windowTitleTracking)
                    .foregroundStyle(NaradaTheme.ink)

                Spacer(minLength: 8)

                // Segmented tab picker
                HStack(spacing: 4) {
                    ForEach(Array(AppSettingsTab.allCases.enumerated()), id: \.element) { index, tab in
                        HubSettingsTabItem(
                            tab: tab,
                            index: index,
                            isSelected: hubStore.selectedSettingsTab == tab
                        ) {
                            withAnimation(Motion.animation(.snappy)) {
                                hubStore.selectedSettingsTab = tab
                            }
                        }
                    }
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
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 12)

            Rectangle()
                .fill(NaradaTheme.adaptiveHairline)
                .frame(height: 1)

            // Settings Content
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    switch hubStore.selectedSettingsTab {
                    case .general:
                        GeneralSettingsSection(projectStore: projectStore)
                    case .agents:
                        CodingAgentsSettingsSection(projectStore: projectStore)
                    case .storage:
                        StorageSettingsSection(projectStore: projectStore)
                    case .security:
                        BridgeSecuritySettingsSection(projectStore: projectStore)
                    }
                }
                .id(hubStore.selectedSettingsTab)
                .transition(Motion.transition(.state))
                .animation(Motion.animation(.state), value: hubStore.selectedSettingsTab)
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(NaradaTheme.canvas)
    }
}

struct HubSettingsTabItem: View {
    let tab: AppSettingsTab
    let index: Int
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: tab.icon)
                    .font(NaradaType.iconChrome)
                Text(tab.rawValue)
                    .font(NaradaType.tab)
            }
            .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.body : NaradaTheme.muted))
            .padding(.horizontal, 10)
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

struct HubProjectDetailView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @ObservedObject var eventStream: HubStreamBridge
    @State private var isShowingArchiveAlert = false

    private var currentProject: ProjectItem? {
        guard let name = hubStore.selectedProject else { return nil }
        return projectStore.projects.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    private var projectionIssue: IssueDTO? {
        hubStore.issues.first(where: { $0.status == "open" && ($0.title.contains("Projection") || $0.title.contains("cannot write iCloud")) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header: Project title cleanly truncated if long, layoutPriority(1) on ConnectionPill
            HStack(alignment: .center, spacing: 10) {
                Text(hubStore.selectedProject ?? "No project selected")
                    .font(NaradaType.windowTitle)
                    .tracking(NaradaType.windowTitleTracking)
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let project = currentProject {
                    Menu {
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
                        Button("Archive Project…", role: .destructive) {
                            isShowingArchiveAlert = true
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(NaradaType.iconChrome)
                            .foregroundStyle(NaradaTheme.muted)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Project options")
                    .accessibilityLabel("Project options")
                }

                Spacer(minLength: 8)

                TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                    ConnectionPill(status: eventStream.status(at: timeline.date)) {
                        Task {
                            await projectStore.startBridge()
                            await hubStore.refreshAll()
                        }
                    }
                }
                .layoutPriority(1)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 6)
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

            // Projection issue banner (e.g. iCloud sync issue)
            if let projectionIssue = projectionIssue {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(NaradaType.iconChrome)
                        .foregroundStyle(NaradaTheme.accentSunset)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(projectionIssue.title)
                            .font(NaradaType.section)
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(1)
                        if let ev = projectionIssue.evidence, !ev.isEmpty {
                            Text(ev)
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Button("View Issues") {
                        withAnimation(Motion.animation(.state)) {
                            hubStore.selectedTab = .attention
                        }
                    }
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .fill(NaradaTheme.accentSunset.opacity(0.12))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .stroke(NaradaTheme.accentSunset.opacity(0.35), lineWidth: 1)
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
                .transition(.opacity.combined(with: .move(edge: .top)))
                .animation(Motion.animation(.state), value: projectionIssue.id)
            }

            // Inline error banner: Never wipe the entire workspace with "Bridge Down" for a localized error
            if let error = hubStore.lastError {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(NaradaType.iconChrome)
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
                        Image(systemName: "xmark")
                            .font(NaradaType.iconChrome)
                            .foregroundStyle(NaradaTheme.muted)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss error")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .fill(NaradaTheme.danger.opacity(0.12))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .stroke(NaradaTheme.danger.opacity(0.35), lineWidth: 1)
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
                .transition(.opacity.combined(with: .move(edge: .top)))
                .animation(Motion.animation(.state), value: hubStore.lastError)
            }

            // Segmented tab switcher between Activity and Attention
            HubTabBar(selectedTab: $hubStore.selectedTab, hubStore: hubStore)

            Rectangle()
                .fill(NaradaTheme.adaptiveHairline)
                .frame(height: 1)
                .offset(y: -1)

            Group {
                if hubStore.isLoading && hubStore.tasks.isEmpty && hubStore.events.isEmpty {
                    StateView(state: .loadingSkeleton)
                } else {
                    switch hubStore.selectedTab {
                    case .activity:
                        ActivityTab(hubStore: hubStore, projectStore: projectStore)
                    case .attention:
                        AttentionTab(hubStore: hubStore)
                    case .overview:
                        OwnerOverviewTab(hubStore: hubStore)
                    case .capacity:
                        CapacityTabView(hubStore: hubStore)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(Motion.animation(.state), value: hubStore.selectedTab)
            .transition(Motion.transition(.state))
        }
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
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(status.color)
                    .accessibilityHidden(true)
            case .reconnecting:
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(status.color)
                    .accessibilityHidden(true)
            case .down:
                Image(systemName: "bolt.slash.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(status.color)
                    .accessibilityHidden(true)
            }
        } else {
            Circle()
                .fill(status.color)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            statusMarker
            Text(status.label)
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.muted)

            if case .down = status, let onStart = onStartBridge {
                Button("Start bridge") {
                    onStart()
                }
                .font(NaradaType.chrome)
                .buttonStyle(NaradaActionStyle(kind: .primary))
            }
        }
        .animation(Motion.animation(.state), value: status)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(status.label)
    }
}
