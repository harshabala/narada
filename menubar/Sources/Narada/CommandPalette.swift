import AppKit
import SwiftUI

// MARK: - Floating Liquid Glass Toast & Undo Banner

enum NaradaToastTone: Equatable {
    case neutral
    case success
    case warning
    case danger

    var color: Color {
        switch self {
        case .neutral: return NaradaTheme.muted
        case .success: return NaradaTheme.success
        case .warning: return NaradaTheme.warning
        case .danger: return NaradaTheme.danger
        }
    }

    var icon: NaradaIconName {
        switch self {
        case .neutral: return .info
        case .success: return .checkCircle
        case .warning: return .warningCircle
        case .danger: return .xCircle
        }
    }
}

struct NaradaToast: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let tone: NaradaToastTone
    var actionTitle: String? = nil
    var hasUndo: Bool = false

    static func == (lhs: NaradaToast, rhs: NaradaToast) -> Bool {
        lhs.id == rhs.id && lhs.message == rhs.message && lhs.tone == rhs.tone
    }
}

struct NaradaToastOverlay: View {
    let toast: NaradaToast
    var onAction: (() -> Void)? = nil
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            NaradaIcon(toast.tone.icon, size: NaradaIconSize.compact)
                .foregroundStyle(toast.tone.color)

            Text(toast.message)
                .font(NaradaType.chrome)
                .foregroundStyle(NaradaTheme.ink)
                .lineLimit(2)

            if let actionTitle = toast.actionTitle, let onAction {
                Button(actionTitle) {
                    NaradaSound.shared.play(.select)
                    onAction()
                    onDismiss()
                }
                .font(NaradaType.legend)
                .foregroundStyle(toast.tone == .danger ? NaradaTheme.danger : NaradaTheme.accent)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                        .fill((toast.tone == .danger ? NaradaTheme.danger : NaradaTheme.accent).opacity(0.12))
                )
                .buttonStyle(TactileButtonStyle(scale: 0.96))
            }

            Button(action: onDismiss) {
                NaradaIcon(.x, size: NaradaIconSize.small)
                    .foregroundStyle(NaradaTheme.muted)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss notification")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Capsule(style: .continuous)
                .fill(NaradaTheme.canvasCard)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(toast.tone == .neutral ? NaradaTheme.adaptiveHairlineStrong : toast.tone.color.opacity(0.35), lineWidth: 1)
        )
        .shadow(color: NaradaTheme.scrim.opacity(0.35), radius: 16, y: 6)
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.96)),
            removal: .opacity.combined(with: .scale(scale: 0.97))
        ))
    }
}

// MARK: - Linear / Cursor Command Palette (⌘K)

struct PaletteEntry: Identifiable, Equatable {
    let id: String
    let section: String
    let title: String
    let subtitle: String?
    let icon: NaradaIconName
    let shortcut: String?
    let isCurrent: Bool
    let perform: () -> Void

    static func == (lhs: PaletteEntry, rhs: PaletteEntry) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.isCurrent == rhs.isCurrent
    }
}

struct CommandPaletteOverlay: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @ObservedObject private var sound = NaradaSound.shared
    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var searchFocused: Bool
    @Namespace private var paletteHoverNS

    private var allEntries: [PaletteEntry] {
        var entries: [PaletteEntry] = []

        // All 9 Stitch v2 workspace tabs (⌘1–⌘9 aligned 1:1)
        for tab in HubWorkspaceTab.allCases {
            let subtitle: String = {
                switch tab {
                case .live: return "Per-session live HUD & Fog of War"
                case .attention: return "Approvals, issues & folder trust gates"
                case .activity: return "Coordinator, roster & activity stream"
                case .story: return "Commit provenance & diffs"
                case .recipes: return "Seeded workflows & runs"
                case .memory: return "Project brief & shared learnings"
                case .usage: return "Token usage, cost & waste flags"
                case .capacity: return "Plans, quotas, routing & file locks"
                case .settings: return "Repository sync, hooks & supervisor config"
                }
            }()
            entries.append(PaletteEntry(
                id: "tab-\(tab.rawValue)",
                section: "View",
                title: "Go to \(tab.rawValue)",
                subtitle: subtitle,
                icon: tab.icon,
                shortcut: tab.shortcutDigit.map { "⌘\($0)" },
                isCurrent: !hubStore.isShowingSettings && hubStore.navSection == .projects && hubStore.selectedWorkspaceTab == tab,
                perform: {
                    hubStore.selectWorkspaceTab(tab)
                }
            ))
        }

        // Top-level sidebar sections
        entries.append(PaletteEntry(
            id: "nav-digest",
            section: "View",
            title: "Digest",
            subtitle: "Morning Summary & Resonance Map",
            icon: .shareNetwork,
            shortcut: nil,
            isCurrent: !hubStore.isShowingSettings && hubStore.navSection == .digest,
            perform: {
                hubStore.isShowingSettings = false
                withAnimation(Motion.snappy) { hubStore.navSection = .digest }
                NaradaSound.shared.play(.select)
                Task { await hubStore.refreshGlobalLogs() }
            }
        ))
        entries.append(PaletteEntry(
            id: "nav-skills",
            section: "View",
            title: "Skills Library",
            subtitle: "Browse and manage agent skills",
            icon: .code,
            shortcut: nil,
            isCurrent: !hubStore.isShowingSettings && hubStore.navSection == .skills,
            perform: {
                hubStore.isShowingSettings = false
                withAnimation(Motion.snappy) { hubStore.navSection = .skills }
                NaradaSound.shared.play(.select)
            }
        ))
        entries.append(PaletteEntry(
            id: "nav-logs",
            section: "View",
            title: "Global Change Logs",
            subtitle: "All events across every project",
            icon: .scroll,
            shortcut: nil,
            isCurrent: !hubStore.isShowingSettings && hubStore.navSection == .logs,
            perform: {
                hubStore.isShowingSettings = false
                withAnimation(Motion.snappy) { hubStore.navSection = .logs }
                NaradaSound.shared.play(.select)
                Task { await hubStore.refreshGlobalLogs() }
            }
        ))

        // Core Actions
        if let projectName = hubStore.selectedProject,
           let project = projectStore.projects.first(where: { $0.name.caseInsensitiveCompare(projectName) == .orderedSame }) {
            entries.append(PaletteEntry(
                id: "act-dispatch",
                section: "Actions",
                title: hubStore.isDispatching ? "Stop running agent" : "Dispatch next cycle",
                subtitle: projectName,
                icon: hubStore.isDispatching ? .stop : .play,
                shortcut: nil,
                isCurrent: false,
                perform: {
                    if hubStore.isDispatching {
                        hubStore.stopDispatch()
                    } else {
                        hubStore.dispatch()
                    }
                }
            ))
            entries.append(PaletteEntry(
                id: "act-copy-context",
                section: "Actions",
                title: "Copy context",
                subtitle: projectName,
                icon: .copy,
                shortcut: nil,
                isCurrent: false,
                perform: {
                    projectStore.copyContext(for: project)
                    NaradaSound.shared.play(.copy)
                    hubStore.showToast("Copied context for \(project.name)", tone: .success)
                }
            ))
            entries.append(PaletteEntry(
                id: "act-copy-handoff",
                section: "Actions",
                title: "Copy handoff",
                subtitle: projectName,
                icon: .paperPlaneRight,
                shortcut: nil,
                isCurrent: false,
                perform: {
                    projectStore.copyHandoff(for: project)
                    NaradaSound.shared.play(.copy)
                    hubStore.showToast("Copied handoff for \(project.name)", tone: .success)
                }
            ))
            entries.append(PaletteEntry(
                id: "act-reveal-folder",
                section: "Actions",
                title: "Reveal project folder in Finder",
                subtitle: projectName,
                icon: .folderOpen,
                shortcut: nil,
                isCurrent: false,
                perform: { projectStore.openProjectFolder(project) }
            ))
        }

        entries.append(PaletteEntry(
            id: "act-new-project",
            section: "Actions",
            title: "New project",
            subtitle: "Create in local Narada store",
            icon: .plus,
            shortcut: "⌘N",
            isCurrent: false,
            perform: { projectStore.isShowingNewProject = true }
        ))
        entries.append(PaletteEntry(
            id: "act-refresh",
            section: "Actions",
            title: "Refresh project state",
            subtitle: "Reload tasks, events, approvals",
            icon: .arrowClockwise,
            shortcut: "⌘R",
            isCurrent: false,
            perform: {
                projectStore.refresh()
                Task { await hubStore.refreshAll() }
                NaradaSound.shared.play(.toggle)
            }
        ))
        entries.append(PaletteEntry(
            id: "act-settings",
            section: "Actions",
            title: "Open Settings",
            subtitle: nil,
            icon: .gearSix,
            shortcut: "⌘,",
            isCurrent: hubStore.isShowingSettings,
            perform: {
                hubStore.showSettings()
                NaradaSound.shared.play(.select)
            }
        ))
        let isCurrentlyLight = projectStore.appearanceMode == .light || projectStore.appearanceMode == .parchment
        entries.append(PaletteEntry(
            id: "act-toggle-appearance",
            section: "Preferences",
            title: isCurrentlyLight ? "Switch to Dark appearance" : "Switch to Light appearance",
            subtitle: isCurrentlyLight ? "Obsidian & Ice Blue" : "Crisp Cobalt",
            icon: .slidersHorizontal,
            shortcut: nil,
            isCurrent: false,
            perform: {
                let next: NaradaAppearance = isCurrentlyLight ? .dark : .light
                projectStore.setAppearance(next)
                NaradaSound.shared.play(.toggle)
                hubStore.showToast("Switched to \(next.label) appearance", tone: .neutral)
            }
        ))
        entries.append(PaletteEntry(
            id: "act-toggle-sound",
            section: "Preferences",
            title: sound.isEnabled ? "Mute interface sounds" : "Enable interface sounds",
            subtitle: sound.isEnabled ? "Synthesized cues on" : "Muted",
            icon: sound.isEnabled ? .speakerSlash : .speakerHigh,
            shortcut: nil,
            isCurrent: false,
            perform: {
                let next = !sound.isEnabled
                sound.isEnabled = next
                if next { sound.play(.toggle, force: true) }
                hubStore.showToast(next ? "Interface sounds enabled" : "Interface sounds muted", tone: .neutral)
            }
        ))

        // Projects
        for project in projectStore.projects {
            entries.append(PaletteEntry(
                id: "proj-\(project.id)",
                section: "Projects",
                title: project.name,
                subtitle: project.activeFocus.isEmpty ? nil : project.activeFocus,
                icon: projectStore.needsAttentionEffective(project) ? .warningCircle : .gitBranch,
                shortcut: nil,
                isCurrent: hubStore.selectedProject?.caseInsensitiveCompare(project.name) == .orderedSame,
                perform: {
                    hubStore.select(project: project.name)
                }
            ))
        }

        return entries
    }

    private var filteredEntries: [PaletteEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return allEntries }
        return allEntries.filter { entry in
            entry.title.localizedCaseInsensitiveContains(q)
                || entry.section.localizedCaseInsensitiveContains(q)
                || (entry.subtitle?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    private func groupedEntries(_ items: [PaletteEntry]) -> [(String, [(Int, PaletteEntry)])] {
        var result: [(String, [(Int, PaletteEntry)])] = []
        var order: [String] = []
        var buckets: [String: [(Int, PaletteEntry)]] = [:]
        for (idx, item) in items.enumerated() {
            if buckets[item.section] == nil {
                order.append(item.section)
                buckets[item.section] = []
            }
            buckets[item.section]?.append((idx, item))
        }
        for key in order {
            result.append((key, buckets[key] ?? []))
        }
        return result
    }

    var body: some View {
        let items = filteredEntries
        let clampedIndex = items.isEmpty ? 0 : min(selectedIndex, items.count - 1)

        ZStack {
            // Dimming scrim
            NaradaTheme.scrim
                .ignoresSafeArea()
                .onTapGesture { close() }

            // Floating Liquid Glass Palette Sheet (concentric 18pt outer, 10pt inner)
            VStack(spacing: 0) {
                // Search header
                HStack(spacing: 10) {
                    NaradaIcon(.magnifyingGlass, size: NaradaIconSize.regular)
                        .foregroundStyle(NaradaTheme.muted)

                    TextField("Jump to project, view, or command…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(NaradaTheme.ink)
                        .focused($searchFocused)
                        .onSubmit { runSelected(items: items, index: clampedIndex) }
                        .accessibilityLabel("Command palette search")

                    if !query.isEmpty {
                        Button {
                            query = ""
                            selectedIndex = 0
                        } label: {
                            NaradaIcon(.xCircle, size: NaradaIconSize.compact)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                        .buttonStyle(.plain)
                    }

                    NaradaKeycap(label: "esc")
                }
                .padding(.horizontal, 16)
                .frame(height: 50)

                NaradaHairline()

                // Scrollable results with scroll-accurate super-hover
                if items.isEmpty {
                    VStack(spacing: 6) {
                        Text("No matching commands")
                            .font(NaradaType.body)
                            .foregroundStyle(NaradaTheme.muted)
                        Text("Try searching a project name, tab, or action.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.faint)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                } else {
                    SuperHoverRegion(name: "paletteHover") { hoveredId in
                        ScrollViewReader { proxy in
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 12) {
                                    ForEach(groupedEntries(items), id: \.0) { section, rows in
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(section)
                                                .font(NaradaType.legend)
                                                .foregroundStyle(NaradaTheme.faint)
                                                .padding(.horizontal, 10)
                                                .padding(.bottom, 2)

                                            ForEach(rows, id: \.1.id) { idx, entry in
                                                let active = (idx == clampedIndex) || (hoveredId == entry.id)
                                                Button {
                                                    selectedIndex = idx
                                                    close()
                                                    entry.perform()
                                                } label: {
                                                    HStack(spacing: 10) {
                                                        NaradaIcon(entry.icon, size: NaradaIconSize.compact)
                                                            .foregroundStyle(active ? NaradaTheme.ink : NaradaTheme.muted)
                                                            .frame(width: 16)

                                                        VStack(alignment: .leading, spacing: 1) {
                                                            Text(entry.title)
                                                                .font(active ? NaradaType.listTitleActive : NaradaType.listTitle)
                                                                .foregroundStyle(active ? NaradaTheme.ink : NaradaTheme.body)
                                                                .lineLimit(1)

                                                            if let sub = entry.subtitle, !sub.isEmpty {
                                                                Text(sub)
                                                                    .font(NaradaType.meta)
                                                                    .foregroundStyle(NaradaTheme.faint)
                                                                    .lineLimit(1)
                                                                    .truncationMode(.tail)
                                                            }
                                                        }

                                                        Spacer(minLength: 8)

                                                        if entry.isCurrent {
                                                            Text("Current")
                                                                .font(NaradaType.legend)
                                                                .foregroundStyle(NaradaTheme.accent)
                                                        }

                                                        if let shortcut = entry.shortcut {
                                                            NaradaKeycap(label: shortcut)
                                                        }
                                                    }
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 7)
                                                    .background {
                                                        if idx == clampedIndex {
                                                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                                                .fill(NaradaTheme.selectionWash)
                                                                .overlay(
                                                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                                                        .strokeBorder(NaradaTheme.accentBorder, lineWidth: 1)
                                                                )
                                                                .matchedGeometryEffect(id: "paletteSelection", in: paletteHoverNS)
                                                        } else if hoveredId == entry.id {
                                                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                                                .fill(NaradaTheme.hoverWash)
                                                        }
                                                    }
                                                    .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                                                }
                                                .buttonStyle(.plain)
                                                .superHoverItem(id: entry.id, in: "paletteHover")
                                                .id(idx)
                                            }
                                        }
                                    }
                                }
                                .padding(10)
                            }
                            .frame(maxHeight: 340)
                            .onChange(of: selectedIndex) { _, newIdx in
                                withAnimation(Motion.micro) {
                                    proxy.scrollTo(newIdx, anchor: .center)
                                }
                            }
                        }
                    }
                }

                NaradaHairline(subtle: true)

                // Footer keyboard hints
                HStack(spacing: 14) {
                    hint(keys: "↑↓", label: "Move")
                    hint(keys: "↩", label: "Run")
                    hint(keys: "esc", label: "Close")
                    Spacer()
                    Text("Narada")
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.faint)
                }
                .padding(.horizontal, 14)
                .frame(height: 34)
            }
            .frame(width: 560)
            .naradaSquircle(
                cornerRadius: NaradaTheme.radiusPanel,
                fill: NaradaTheme.canvasCard,
                strokeColor: NaradaTheme.adaptiveHairlineStrong,
                litTop: true,
                shadow: true
            )
            .padding(.top, 56)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
        }
        .onAppear {
            searchFocused = true
            selectedIndex = 0
            NaradaSound.shared.play(.select)
        }
        .onChange(of: query) { _, _ in
            selectedIndex = 0
        }
        .onKeyPress(.downArrow) {
            guard !items.isEmpty else { return .ignored }
            selectedIndex = min(items.count - 1, selectedIndex + 1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            guard !items.isEmpty else { return .ignored }
            selectedIndex = max(0, selectedIndex - 1)
            return .handled
        }
        .onKeyPress(.escape) {
            close()
            return .handled
        }
    }

    private func hint(keys: String, label: String) -> some View {
        HStack(spacing: 5) {
            NaradaKeycap(label: keys)
            Text(label)
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.faint)
        }
    }

    private func runSelected(items: [PaletteEntry], index: Int) {
        guard index >= 0, index < items.count else { return }
        let entry = items[index]
        close()
        entry.perform()
    }

    private func close() {
        withAnimation(Motion.palette) {
            hubStore.isCommandPaletteOpen = false
        }
    }
}
