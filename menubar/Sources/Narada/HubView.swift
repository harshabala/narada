import AppKit
import SwiftUI

struct HubView: View {
    @ObservedObject var store: ProjectStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let pending = store.pendingArchive {
                ArchiveConfirmLayer(project: pending, store: store)
            } else if store.isShowingSettings {
                SettingsLayer(store: store)
            } else if store.isShowingNewProject {
                NewProjectSheet(store: store)
            } else {
                HeaderBar(store: store)
                FilterBar(store: store)
                ScrollView(.vertical, showsIndicators: false) {
                    if store.projects.isEmpty {
                        EmptyVault(store: store)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 20)
                    } else if store.visibleProjects.isEmpty {
                        EmptyFilter(filter: store.filter)
                            .padding(.horizontal, 16)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(store.visibleProjects.enumerated()), id: \.element.id) { index, project in
                                ProjectCard(project: project, store: store)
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
                    }
                }
                .frame(maxHeight: 460)
                Rectangle().fill(Color.primary.opacity(0.10)).frame(height: 1)
                FooterBar(store: store)
            }
        }
        .frame(width: NaradaTheme.popoverWidth, height: NaradaTheme.popoverHeight)
        .background(
            ZStack {
                VisualEffect()
                parchmentFill.opacity(reduceTransparency || store.appearanceMode == .parchment ? 1 : 0.88)
            }
        )
        .foregroundStyle(ink)
        .preferredColorScheme(store.appearanceMode.colorScheme)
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
    @ObservedObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VeenaMark()

                VStack(alignment: .leading, spacing: 1) {
                    Text("Narada")
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(-0.2)
                    Text("Relay for your agents")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Button(action: store.toggleBridge) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.isBridgeRunning ? NaradaTheme.success : NaradaTheme.planning)
                            .frame(width: 7, height: 7)
                        Text(store.isBridgeRunning ? "Live" : "Bridge off")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: NaradaTheme.buttonHeight)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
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
                    .foregroundStyle(NaradaTheme.blocked)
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
                    store.selectFilter(filter)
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
        .animation(.easeInOut(duration: 0.1), value: focusedFilter)
    }
}

struct EmptyVault: View {
    @ObservedObject var store: ProjectStore
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VeenaMark(size: 36)
            Text("No projects yet")
                .font(.system(size: 15, weight: .semibold))
                .tracking(-0.2)
            Text("Your vault is empty. Create a project so the next agent can pick up where you stop.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Vault: \(NaradaPaths.vault)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                Text("Or from a terminal: narada init <folder>")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                ActionButton(title: "New project", systemName: "plus", kind: .primary) {
                    store.isShowingNewProject = true
                }
                ActionButton(title: "Open vault in Obsidian", systemName: "book.closed", kind: .secondary) {
                    store.openVaultInObsidian()
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct EmptyFilter: View {
    let filter: ProjectFilter

    private var copy: String {
        switch filter {
        case .attention: return "Nothing needs attention right now."
        case .active: return "No active projects."
        case .all: return "The vault is empty."
        case .done: return "No completed projects."
        }
    }

    var body: some View {
        Text(copy)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FooterBar: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        HStack(spacing: 10) {
            Button(action: store.openVaultInObsidian) {
                HStack(spacing: 7) {
                    ObsidianShard()
                    Text("Open vault in Obsidian")
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 4)
                .frame(height: NaradaTheme.buttonHeight)
            }
            .buttonStyle(.plain)
            .help("Opens My Projects in your Obsidian vault")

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
