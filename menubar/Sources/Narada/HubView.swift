import AppKit
import SwiftUI

struct HubView: View {
    @ObservedObject var store: ProjectStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let pending = store.pendingArchive {
                ArchiveConfirmLayer(project: pending, store: store)
                    .transition(Motion.transition(.panel))
            } else if store.isShowingSettings {
                SettingsLayer(store: store)
                    .transition(Motion.transition(.panel))
            } else if store.isShowingNewProject {
                NewProjectSheet(store: store)
                    .transition(Motion.transition(.panel))
            } else {
                HeaderBar(store: store)
                FilterBar(store: store)
                ScrollView(.vertical, showsIndicators: false) {
                    if !store.hasCompletedInitialLoad {
                        StateView(state: .loadingSkeleton)
                    } else if store.projects.isEmpty {
                        EmptyVault(store: store)
                    } else if store.visibleProjects.isEmpty {
                        EmptyFilter(filter: store.filter, store: store)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(store.visibleProjects.enumerated()), id: \.element.id) { index, project in
                                ProjectCard(project: project, store: store)
                                    .transition(Motion.transition(.panel))
                                if index < store.visibleProjects.count - 1 {
                                    Rectangle()
                                        .fill(Color.primary.opacity(0.08))
                                        .frame(height: 1)
                                        .padding(.leading, 20)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 10)
                        .animation(Motion.animation(.panel), value: store.visibleProjects.map(\.id))
                    }
                }
                .frame(maxHeight: 460)
                Rectangle().fill(Color.primary.opacity(0.10)).frame(height: 1)
                FooterBar(store: store)
            }
        }
        .animation(Motion.animation(.panel), value: store.isShowingSettings)
        .animation(Motion.animation(.panel), value: store.isShowingNewProject)
        .animation(Motion.animation(.panel), value: store.pendingArchive?.id)
        .frame(width: NaradaTheme.popoverWidth, height: NaradaTheme.popoverHeight)
        .background(
            ZStack {
                VisualEffect()
                parchmentFill.opacity(reduceTransparency || store.appearanceMode == .parchment ? 1 : 0.88)
            }
        )
        .foregroundStyle(ink)
        .preferredColorScheme(store.appearanceMode.colorScheme)
        .onExitCommand {
            _ = store.dismissLayer()
        }
    }

    private var isDarkMode: Bool {
        switch store.appearanceMode {
        case .dark: return true
        case .light, .parchment: return false
        case .system: return colorScheme == .dark
        }
    }

    private var parchmentFill: Color {
        if store.appearanceMode == .parchment { return NaradaTheme.paper }
        return isDarkMode ? NaradaTheme.parchmentDark : NaradaTheme.paper
    }

    private var ink: Color {
        if store.appearanceMode == .parchment { return NaradaTheme.lightInk }
        return isDarkMode ? NaradaTheme.darkInk : NaradaTheme.lightInk
    }

    private var reduceTransparency: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }
}

struct HeaderBar: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VeenaMark()

                VStack(alignment: .leading, spacing: 1) {
                    Text("Narada")
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(-0.2)
                    Text("Background agent runner")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Button(action: store.toggleBridge) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.isBridgeRunning ? NaradaTheme.success : NaradaTheme.planning)
                            .frame(width: 7, height: 7)
                            .accessibilityHidden(true)
                        Text(store.isBridgeRunning ? "Live" : "Bridge off")
                            .font(.system(size: 11, weight: .medium))
                            .contentTransition(.opacity)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: NaradaTheme.buttonHeight)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                    .animation(Motion.animation(.state), value: store.isBridgeRunning)
                }
                .buttonStyle(.plain)
                .help(
                    store.lastError
                        ?? (store.isBridgeRunning ? "Pause the local HTTP bridge" : "Start the local HTTP bridge")
                )
                .accessibilityLabel(store.isBridgeRunning ? "Pause bridge" : "Start bridge")
                .accessibilityAddTraits(store.isBridgeRunning ? [.isSelected] : [])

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
                IconButton(systemName: "gearshape", help: "Settings") {
                    store.isShowingSettings = true
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, store.lastError == nil ? 10 : 6)

            if let error = store.lastError {
                Text(error)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
    }
}

struct FilterBar: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: ProjectStore
    @FocusState private var focusedFilter: ProjectFilter?

    var body: some View {
        HStack(spacing: 16) {
            ForEach(ProjectFilter.allCases) { filter in
                let selected = store.filter == filter
                Button {
                    withAnimation(Motion.animation(.state)) {
                        store.selectFilter(filter)
                    }
                } label: {
                    VStack(spacing: 7) {
                        HStack(spacing: 5) {
                            Text(filter.rawValue)
                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                .tracking(0.2)
                            if filter == .attention, store.attentionCount > 0 {
                                Text("\(store.attentionCount)")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(NaradaTheme.accent))
                                    .contentTransition(.numericText())
                            }
                        }
                        .foregroundStyle(selected ? (colorScheme == .dark ? NaradaTheme.accentInkDark : NaradaTheme.accentInk) : Color.secondary)
                        Rectangle()
                            .fill(selected ? NaradaTheme.accent : Color.clear)
                            .frame(height: 2)
                    }
                    .padding(.horizontal, 4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(focusedFilter == filter ? NaradaTheme.accent : Color.clear, lineWidth: 2)
                            .padding(-4)
                    )
                }
                .buttonStyle(.plain)
                .focusable()
                .focused($focusedFilter, equals: filter)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
        }
        .animation(Motion.animation(.micro), value: focusedFilter)
        .animation(Motion.animation(.state), value: store.filter)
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
            StateView(state: .allClear(lastActivity: lastActivity))
        } else {
            StateView(state: .noProjectsMatchFilter) {
                store?.selectFilter(.all)
            }
        }
    }
}

struct FooterBar: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        HStack(spacing: 10) {
            Button(action: store.openExportFolder) {
                HStack(spacing: 7) {
                    Image(systemName: "folder")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: NaradaTheme.iconSlot, height: NaradaTheme.iconSlot)
                    Text("Open project folder")
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 4)
                .frame(height: NaradaTheme.buttonHeight)
            }
            .buttonStyle(.plain)
            .help("Reveal project folder in Finder")

            if NaradaPaths.isObsidianConfigured {
                Button(action: store.openVaultInObsidian) {
                    HStack(spacing: 5) {
                        ObsidianShard()
                        Text("Open in Obsidian")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 4)
                    .frame(height: NaradaTheme.buttonHeight)
                }
                .buttonStyle(.plain)
                .help("Opens project folder in Obsidian")
            }

            Spacer()

            IconButton(systemName: "arrow.clockwise", help: "Refresh") {
                store.refresh()
            }
            IconButton(systemName: "power", help: "Quit Narada") {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
