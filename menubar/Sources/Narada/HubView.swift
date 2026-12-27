import AppKit
import SwiftUI

struct HubView: View {
    @ObservedObject var store: ProjectStore
    @AppStorage("narada.hideLiveText") private var hideLiveText: Bool = false
    /// Offscreen screenshots (StateRenderer) cannot draw a ScrollView.
    var scrollable: Bool = true

    private var sortedVisibleProjects: [ProjectItem] {
        let base = store.visibleProjects
        return base.enumerated().sorted { lhs, rhs in
            let lPriority = sortPriority(lhs.element)
            let rPriority = sortPriority(rhs.element)
            if lPriority != rPriority { return lPriority < rPriority }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    private func sortPriority(_ project: ProjectItem) -> Int {
        if store.pendingApprovalId(for: project) != nil { return 0 }
        if project.status == .blocked { return 1 }
        if project.status == .needsReview || store.needsAttentionEffective(project) { return 2 }
        if store.isExecutorRunning(for: project) { return 3 }
        if project.staleHandoff { return 4 }
        return 5 + project.status.rank
    }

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
                HeaderBar(store: store, hideLiveText: $hideLiveText)
                MenuBarStateLegendStrip(store: store)
                FilterBar(store: store)

                SuperHoverRegion(name: "popoverHover") { hoveredId in
                    ScrollView(.vertical, showsIndicators: false) {
                        if !store.hasCompletedInitialLoad {
                            StateView(state: .loadingSkeleton)
                        } else if store.projects.isEmpty {
                            EmptyVault(store: store)
                        } else if sortedVisibleProjects.isEmpty {
                            EmptyFilter(filter: store.filter, store: store)
                        } else {
                            LazyVStack(alignment: .leading, spacing: 10) {
                                ForEach(sortedVisibleProjects) { project in
                                    ProjectCard(
                                        project: project,
                                        store: store,
                                        isHoveredExternal: hoveredId == project.id,
                                        hideLiveText: hideLiveText
                                    )
                                    .superHoverItem(id: project.id, in: "popoverHover")
                                    .transition(Motion.transition(.panel))
                                }
                            }
                            .padding(.vertical, 12)
                            .padding(.horizontal, 14)
                            .animation(Motion.animation(.state), value: sortedVisibleProjects.map(\.id))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                NaradaHairline(subtle: false)

                FooterBar(store: store)
            }
        }
        .animation(Motion.animation(.panel), value: store.activeSheet)
        .frame(width: NaradaLayout.popoverWidth, height: NaradaLayout.popoverHeight)
        .background(NaradaTheme.canvas)
        .overlay(
            Rectangle()
                .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                .allowsHitTesting(false)
        )
        .foregroundStyle(NaradaTheme.body)
        .tint(NaradaTheme.accent)
        .preferredColorScheme(store.appearanceMode.colorScheme)
        .onExitCommand {
            _ = store.dismissLayer()
        }
    }
}

struct HeaderBar: View {
    @ObservedObject var store: ProjectStore
    @Binding var hideLiveText: Bool

    private var sessionSubtitle: String {
        let liveCount = store.projects.filter {
            store.isExecutorRunning(for: $0) || store.pendingApprovalId(for: $0) != nil
        }.count
        if liveCount > 0 {
            return liveCount == 1 ? "Live HUD · 1 session" : "Live HUD · \(liveCount) sessions"
        }
        let activeCount = store.projects.filter { $0.status != .completed }.count
        if activeCount > 0 {
            return activeCount == 1 ? "Live HUD · 1 active" : "Live HUD · \(activeCount) active"
        }
        return "Live HUD · Idle"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                KartalAppIcon(size: 32, cornerRadius: NaradaTheme.radiusMd)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Narada")
                        .font(.system(size: 14, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(NaradaTheme.ink)
                    Text(sessionSubtitle)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Spacer(minLength: 4)

                HeaderBridgeStatusButton(store: store)

                NaradaGlassGroup(spacing: 5) {
                    HStack(spacing: 5) {
                        HideTextIconButton(isHidden: $hideLiveText)
                        IconButton(icon: .appWindow, help: "Open Hub") {
                            NaradaSound.shared.play(.select)
                            store.openHub()
                        }
                        IconButton(
                            icon: store.isPopoverPinned ? .pushPinSlash : .pushPin,
                            help: store.isPopoverPinned ? "Unpin popover" : "Pin popover"
                        ) {
                            NaradaSound.shared.play(.toggle)
                            store.togglePin()
                        }
                        IconButton(icon: .gearSix, help: "Settings (⌘,)") {
                            store.openSettings()
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, store.lastError == nil ? 8 : 6)

            if let error = store.lastError {
                HStack(alignment: .top, spacing: 8) {
                    NaradaIcon(.warning, size: NaradaIconSize.compact)
                        .foregroundStyle(NaradaTheme.warning)
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Notice")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.warning)

                        Text(error)
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.body)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 4)

                    Button("Dismiss") {
                        store.lastError = nil
                        store.refresh()
                    }
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.body)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(
                        Capsule()
                            .fill(NaradaTheme.canvasSoft)
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )
                    .buttonStyle(.plain)
                }
                .padding(10)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusCard,
                    fill: NaradaTheme.canvasCard,
                    strokeColor: NaradaTheme.warning.opacity(0.32),
                    litTop: true
                )
                .padding(.horizontal, 16)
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
            NaradaGlassGroup(spacing: 2) {
                HStack(spacing: 2) {
                    ForEach(ProjectFilter.allCases) { (filter: ProjectFilter) in
                        let isSelected = store.filter == filter
                        FilterSegmentPill(
                            filter: filter,
                            isSelected: isSelected,
                            isFocused: focusedFilter == filter,
                            count: filter == .attention ? store.attentionCount : nil,
                            namespace: filterNamespace,
                            action: {
                                if store.filter != filter {
                                    NaradaSound.shared.play(.select)
                                }
                                withAnimation(Motion.glide) {
                                    store.selectFilter(filter)
                                }
                            }
                        )
                        .focused($focusedFilter, equals: filter)
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    }
                }
                .padding(3)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusMd,
                    fill: NaradaTheme.chrome,
                    strokeColor: NaradaTheme.adaptiveHairline,
                    litTop: false
                )
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) {
            NaradaHairline(subtle: false)
        }
        .animation(Motion.glide, value: store.filter)
    }
}

struct FilterSegmentPill: View {
    let filter: ProjectFilter
    let isSelected: Bool
    var isFocused: Bool = false
    var count: Int? = nil
    var namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let thumbRadius = NaradaTheme.concentric(outer: NaradaTheme.radiusMd, padding: 3)
        Button(action: action) {
            HStack(spacing: 5) {
                Text(filter.rawValue)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isSelected ? NaradaTheme.ink : (isHovered ? NaradaTheme.ink : NaradaTheme.muted))

                if let count, count > 0 {
                    Text("\(count)")
                        .font(NaradaType.monoSmall)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.warning)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 0.5)
                        .background(Capsule().fill(NaradaTheme.warning.opacity(0.14)))
                }
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                        .fill(NaradaTheme.canvasSoft)
                        .overlay(
                            RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                        )
                        .matchedGeometryEffect(id: "activeFilterPill", in: namespace)
                } else if isHovered {
                    RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                        .fill(NaradaTheme.hoverWash)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: thumbRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .naradaFocusRing(isFocused: isFocused, cornerRadius: NaradaTheme.radiusPill)
        .onHover { isHovered = $0 }
        .animation(Motion.glide, value: isSelected)
        .animation(Motion.hover, value: isHovered)
    }
}

struct HeaderBridgeStatusButton: View {
    @ObservedObject var store: ProjectStore
    @State private var isHovered = false

    var body: some View {
        Button {
            NaradaSound.shared.play(.toggle)
            store.toggleBridge()
        } label: {
            HStack(spacing: 6) {
                BreathingStatusDot(
                    color: store.isBridgeRunning ? NaradaTheme.success : NaradaTheme.muted,
                    isLive: store.isBridgeRunning
                )
                .accessibilityHidden(true)
                Text(store.isBridgeRunning ? "Synced" : "Off")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(store.isBridgeRunning ? NaradaTheme.body : NaradaTheme.muted)
                    .contentTransition(.opacity)
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                Capsule()
                    .fill(isHovered ? NaradaTheme.canvasHover : Color.clear)
            )
            .overlay(
                Capsule()
                    .strokeBorder(isHovered ? NaradaTheme.adaptiveHairline : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(
            store.lastError
                ?? (store.isBridgeRunning ? "Local sync active — click to pause" : "Local sync paused — click to start")
        )
        .accessibilityLabel(store.isBridgeRunning ? "Local sync active, pause sync" : "Local sync paused, start sync")
        .animation(Motion.hover, value: isHovered)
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
            let lastActivity = store?.projects.first.map { project -> String in
                if let date = LeaseFormatter.parse(project.lastUpdated) ?? parseTimestamp(project.lastUpdated) {
                    return NaradaTimeFormat.human(date)
                }
                return relativeStamp(project.lastUpdated)
            }
            StateView(state: .allClear(lastActivity: lastActivity), actionTitle: "Show all", onPrimaryAction: {
                store?.selectFilter(.all)
            })
        } else if filter == .done {
            StateView(state: .noCompletedProjects, actionTitle: "Show all") {
                store?.selectFilter(.all)
            }
        } else if filter == .active {
            StateView(state: .noActiveProjects, actionTitle: "Show all") {
                store?.selectFilter(.all)
            }
        } else {
            StateView(state: .noProjectsMatchFilter, actionTitle: "Show all") {
                store?.selectFilter(.all)
            }
        }
    }
}

struct HideTextIconButton: View {
    @Binding var isHidden: Bool
    @State private var isHovered = false

    var body: some View {
        Button {
            NaradaSound.shared.play(.toggle)
            withAnimation(Motion.animation(.micro)) {
                isHidden.toggle()
            }
        } label: {
            NaradaIcon(isHidden ? .eyeSlash : .eye, size: NaradaIconSize.compact)
                .foregroundStyle(isHidden ? NaradaTheme.accent : (isHovered ? NaradaTheme.ink : NaradaTheme.body))
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(isHidden ? NaradaTheme.accentSubtle : (isHovered ? NaradaTheme.canvasHover : NaradaTheme.canvasSoft.opacity(0.65)))
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isHidden ? NaradaTheme.accentBorder : (isHovered ? NaradaTheme.adaptiveHairlineStrong : NaradaTheme.adaptiveHairline),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(IconButtonStyle())
        .onHover { isHovered = $0 }
        .help(isHidden ? "Show live text" : "Hide text (screen-share safe)")
        .accessibilityLabel(isHidden ? "Show live text" : "Hide live text")
        .animation(Motion.hover, value: isHovered)
    }
}

struct MenuBarStateLegendStrip: View {
    @ObservedObject var store: ProjectStore

    private enum ActiveState { case idle, working, waiting, failed }

    private var currentState: ActiveState {
        if store.projects.contains(where: { $0.status == .blocked }) { return .failed }
        if store.projects.contains(where: { store.pendingApprovalId(for: $0) != nil || $0.status == .needsReview || $0.staleHandoff }) {
            return .waiting
        }
        if store.projects.contains(where: { store.isExecutorRunning(for: $0) || $0.status == .inProgress }) {
            return .working
        }
        return .idle
    }

    var body: some View {
        let state = currentState
        HStack(spacing: 8) {
            Text("States:")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(NaradaTheme.muted)

            Spacer(minLength: 4)

            HStack(spacing: 10) {
                stateChip(label: "Idle", color: NaradaTheme.muted.opacity(0.55), active: state == .idle)
                stateChip(label: "Working", color: NaradaTheme.success, active: state == .working)
                stateChip(label: "Waiting", color: NaradaTheme.warning, active: state == .waiting)
                stateChip(label: "Failed", color: NaradaTheme.danger, active: state == .failed)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.chrome,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: false
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func stateChip(label: String, color: Color, active: Bool) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 11, weight: active ? .medium : .regular))
                .foregroundStyle(active ? (label == "Idle" ? NaradaTheme.ink : color) : NaradaTheme.muted)
        }
        .opacity(active ? 1.0 : 0.65)
    }
}

struct FooterBar: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        HStack(spacing: 6) {
            PopoverFooterButton(title: "Open Hub", help: "Open full Narada workspace", action: {
                NaradaSound.shared.play(.select)
                store.openHub()
            }) {
                NaradaIcon(.appWindow, size: NaradaIconSize.small)
                    .foregroundStyle(NaradaTheme.ink)
            }

            PopoverFooterButton(title: "Open folder", help: "Reveal project folder in Finder", action: store.openExportFolder) {
                NaradaIcon(.folder, size: NaradaIconSize.small)
                    .foregroundStyle(NaradaTheme.body)
            }

            if NaradaPaths.isObsidianConfigured {
                PopoverFooterButton(title: "Open notes", help: "Open notes in Obsidian", action: store.openVaultInObsidian) {
                    ObsidianShard()
                }
            }

            Spacer(minLength: 4)

            IconButton(icon: .plus, help: "New task / project") {
                store.isShowingNewProject = true
            }
            IconButton(icon: .arrowClockwise, help: "Refresh") {
                NaradaSound.shared.play(.toggle)
                store.refresh()
            }
            IconButton(icon: .power, help: "Quit Narada") {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(NaradaTheme.chrome)
    }
}

private struct PopoverFooterButton<Icon: View>: View {
    let title: String
    let help: String
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                icon()
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .naradaSquircle(
                cornerRadius: NaradaTheme.radiusMd,
                fill: isHovered ? NaradaTheme.canvasHover : NaradaTheme.canvasCard,
                strokeColor: isHovered ? NaradaTheme.adaptiveHairlineStrong : NaradaTheme.adaptiveHairline,
                litTop: false
            )
        }
        .buttonStyle(TactileButtonStyle(scale: 0.96))
        .onHover { isHovered = $0 }
        .help(help)
        .animation(Motion.hover, value: isHovered)
    }
}
