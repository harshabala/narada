import AppKit
import SwiftUI

struct HubView: View {
    @ObservedObject var store: ProjectStore
    /// Offscreen screenshots (StateRenderer) cannot draw a ScrollView.
    var scrollable: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch store.activeSheet {
            case .archiveConfirm(let pending):
                ArchiveConfirmLayer(project: pending, store: store)
                    .transition(Motion.transition(.panel))
            case .settings:
                SettingsLayer(store: store)
                    .transition(Motion.transition(.panel))
            case .newProject:
                NewProjectSheet(store: store)
                    .transition(Motion.transition(.panel))
            case .welcomeWizard, .none:
                HeaderBar(store: store)
                FilterBar(store: store)
                ScrollContainer(scrollable: scrollable, showsIndicators: false) {
                    if !store.hasCompletedInitialLoad {
                        StateView(state: .loadingSkeleton)
                    } else if store.projects.isEmpty {
                        EmptyVault(store: store)
                    } else if store.visibleProjects.isEmpty {
                        EmptyFilter(filter: store.filter, store: store)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(store.visibleProjects) { project in
                                ProjectCard(project: project, store: store)
                                    .transition(Motion.transition(.panel))
                            }
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .animation(Motion.animation(.state), value: store.visibleProjects.map(\.id))
                    }
                }
                .frame(maxHeight: 460)

                Rectangle()
                    .fill(NaradaTheme.hairline)
                    .frame(height: 1)

                FooterBar(store: store)
            }
        }
        .animation(Motion.animation(.panel), value: store.activeSheet)
        .frame(width: NaradaTheme.popoverWidth, height: NaradaTheme.popoverHeight)
        .background(NaradaTheme.canvas)
        .overlay(
            Rectangle()
                .stroke(NaradaTheme.hairline, lineWidth: 1)
        )
        .foregroundStyle(NaradaTheme.body)
        .preferredColorScheme(.dark)
        .onExitCommand {
            _ = store.dismissLayer()
        }
    }
}

struct HeaderBar: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                VeenaMark(size: 26)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Narada")
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(NaradaTheme.ink)
                    Text("Shared project memory for coding agents")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                HeaderBridgeStatusButton(store: store)

                IconButton(systemName: "macwindow", help: "Open Hub") {
                    store.openHub()
                }
                IconButton(
                    systemName: store.isPopoverPinned ? "pin.fill" : "pin",
                    help: store.isPopoverPinned ? "Unpin (auto-close on click away)" : "Pin (stay open until closed)"
                ) {
                    store.togglePin()
                }
                IconButton(systemName: "plus", help: "New project") {
                    store.isShowingNewProject = true
                }
                IconButton(systemName: "gearshape", help: "Settings (⌘,)") {
                    store.openSettings()
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, store.lastError == nil ? 10 : 6)

            if let error = store.lastError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(NaradaTheme.accentSunset)
                        .offset(y: 1.5)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Notice")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(1.0)
                            .foregroundStyle(NaradaTheme.accentSunset)

                        Text(error)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(NaradaTheme.body)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 4)

                    Button {
                        store.lastError = nil
                        store.refresh()
                    } label: {
                        Text("Dismiss")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(NaradaTheme.muted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .fill(NaradaTheme.canvasSoft)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                    .stroke(NaradaTheme.hairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                        .fill(NaradaTheme.canvasCard)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                        .stroke(NaradaTheme.hairline, lineWidth: 1)
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
                .transition(.opacity.combined(with: .move(edge: .top)))
                .animation(Motion.animation(.state), value: store.lastError)
            }
        }
        .animation(Motion.animation(.state), value: store.lastError)
    }
}

struct FilterBar: View {
    @ObservedObject var store: ProjectStore
    @FocusState private var focusedFilter: ProjectFilter?
    @Namespace private var filterNamespace

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(ProjectFilter.allCases) { (filter: ProjectFilter) in
                    let isSelected = store.filter == filter
                    FilterSegmentPill(
                        filter: filter,
                        isSelected: isSelected,
                        count: filter == .attention ? store.attentionCount : nil,
                        namespace: filterNamespace,
                        action: {
                            withAnimation(Motion.animation(.state)) {
                                store.selectFilter(filter)
                            }
                        }
                    )
                    .focused($focusedFilter, equals: filter)
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.black.opacity(0.35))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(NaradaTheme.hairline, lineWidth: 1)
            )

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .overlay(alignment: .bottom) {
            Rectangle().fill(NaradaTheme.hairline).frame(height: 1)
        }
        .animation(Motion.animation(.state), value: store.filter)
    }
}

struct FilterSegmentPill: View {
    let filter: ProjectFilter
    let isSelected: Bool
    var count: Int? = nil
    var namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(filter.rawValue)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.body : NaradaTheme.muted))

                if let count = count, count > 0 {
                    AttentionBadge(count: count)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(NaradaTheme.canvasSoft)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .stroke(Color.white.opacity(0.18), lineWidth: 1)
                        )
                        .matchedGeometryEffect(id: "activeFilterPill", in: namespace)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.white.opacity(0.04))
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(Motion.animation(.state), value: isSelected)
        .animation(Motion.animation(.micro), value: isHovered)
    }
}

struct HeaderBridgeStatusButton: View {
    @ObservedObject var store: ProjectStore
    @State private var isHovered = false

    var body: some View {
        Button(action: store.toggleBridge) {
            HStack(spacing: 5) {
                BreathingStatusDot(
                    color: store.isBridgeRunning ? NaradaTheme.success : NaradaTheme.muted,
                    isLive: store.isBridgeRunning
                )
                .accessibilityHidden(true)
                Text(store.isBridgeRunning ? "Live" : "Bridge off")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(store.isBridgeRunning ? NaradaTheme.body : NaradaTheme.muted)
                    .contentTransition(.opacity)
            }
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(isHovered ? NaradaTheme.canvasSoft : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .stroke(isHovered ? NaradaTheme.hairline : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(
            store.lastError
                ?? (store.isBridgeRunning ? "Pause the local HTTP bridge" : "Start the local HTTP bridge")
        )
        .accessibilityLabel(store.isBridgeRunning ? "Pause bridge" : "Start bridge")
        .animation(Motion.animation(.micro), value: isHovered)
        .animation(Motion.animation(.state), value: store.isBridgeRunning)
    }
}

struct EmptyVault: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        StateView(
            state: .firstRunNoProjects(
                bridgeUp: store.isBridgeRunning,
                agentConnected: store.hasConnectedAgent,
                firstProject: !store.projects.isEmpty,
                firstEvent: store.hasAnyStoreEvent
            ),
            onPrimaryAction: {
                store.isShowingNewProject = true
            },
            onStepAction: { stepId in
                switch stepId {
                case "bridge":
                    Task { await store.startBridge() }
                case "agent":
                    store.connectAgents()
                case "project":
                    store.isShowingNewProject = true
                case "event":
                    store.sendTestEvent()
                default:
                    break
                }
            }
        )
    }
}

struct EmptyFilter: View {
    let filter: ProjectFilter
    var store: ProjectStore? = nil

    var body: some View {
        if filter == .attention {
            let lastActivity = store?.projects.first.map { relativeStamp($0.lastUpdated) }
            StateView(state: .allClear(lastActivity: lastActivity), actionTitle: "Clear Filter", onPrimaryAction: {
                store?.selectFilter(.all)
            })
        } else if filter == .done {
            StateView(state: .noCompletedProjects, actionTitle: "Clear Filter") {
                store?.selectFilter(.all)
            }
        } else if filter == .active {
            StateView(state: .noActiveProjects, actionTitle: "Clear Filter") {
                store?.selectFilter(.all)
            }
        } else {
            StateView(state: .noProjectsMatchFilter, actionTitle: "Clear Filter") {
                store?.selectFilter(.all)
            }
        }
    }
}

struct FooterBar: View {
    @ObservedObject var store: ProjectStore
    @State private var folderHovered = false
    @State private var vaultHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: store.openExportFolder) {
                HStack(spacing: 6) {
                    Image(systemName: "folder")
                        .font(.system(size: 11, weight: .semibold))
                        .offset(y: -0.5)
                    Text("Open folder")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(folderHovered ? NaradaTheme.ink : NaradaTheme.body)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .fill(folderHovered ? NaradaTheme.canvasSoft : Color.white.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .stroke(folderHovered ? Color.white.opacity(0.35) : NaradaTheme.hairline, lineWidth: 1)
                )
            }
            .buttonStyle(FilterPillStyle())
            .help("Reveal project folder in Finder")
            .onHover { folderHovered = $0 }
            .animation(.easeOut(duration: 0.1), value: folderHovered)

            if NaradaPaths.isObsidianConfigured {
                Button(action: store.openVaultInObsidian) {
                    HStack(spacing: 5) {
                        ObsidianShard()
                            .offset(y: -0.5)
                        Text("Open notes")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(vaultHovered ? NaradaTheme.ink : NaradaTheme.body)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(vaultHovered ? NaradaTheme.canvasSoft : Color.white.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .stroke(vaultHovered ? Color.white.opacity(0.35) : NaradaTheme.hairline, lineWidth: 1)
                    )
                }
                .buttonStyle(FilterPillStyle())
                .help("Open notes in Obsidian")
                .onHover { vaultHovered = $0 }
                .animation(.easeOut(duration: 0.1), value: vaultHovered)
            }

            Spacer()

            IconButton(systemName: "arrow.clockwise", help: "Refresh") {
                store.refresh()
            }
            IconButton(systemName: "power", help: "Quit Narada") {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
