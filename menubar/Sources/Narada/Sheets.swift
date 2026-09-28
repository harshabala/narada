import AppKit
import SwiftUI

struct LayerHeader: View {
    let title: String
    let back: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            IconButton(systemName: "chevron.left", help: "Back", action: back)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .tracking(-0.2)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }
}

struct NewProjectSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: ProjectStore
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LayerHeader(title: "New project") {
                store.isShowingNewProject = false
            }
            KolamRule()

            VStack(alignment: .leading, spacing: 16) {
                Text("Creates PRD, dashboard, and handoff notes in your Obsidian vault.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Name")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("Subsume", text: $store.newProjectName)
                        .textFieldStyle(.roundedBorder)
                        .focused($isNameFocused)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Goal")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("What should the next agent ship?", text: $store.newProjectGoal)
                        .textFieldStyle(.roundedBorder)
                }

                if let error = store.lastError {
                    Text(error)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk)
                }

                Spacer()

                HStack {
                    Button("Cancel") { store.isShowingNewProject = false }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    ActionButton(
                        title: "Create in Obsidian",
                        systemName: "plus",
                        kind: .primary
                    ) {
                        if store.createProject(name: store.newProjectName, goal: store.newProjectGoal) {
                            store.newProjectName = ""
                            store.newProjectGoal = ""
                            store.isShowingNewProject = false
                        }
                    }
                    .disabled(store.newProjectName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
        }
        .onAppear {
            isNameFocused = true
        }
    }
}

struct ArchiveConfirmLayer: View {
    @Environment(\.colorScheme) private var colorScheme
    let project: ProjectItem
    @ObservedObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LayerHeader(title: "Archive") {
                store.pendingArchive = nil
            }
            KolamRule()
            VStack(alignment: .leading, spacing: 14) {
                Text(project.name)
                    .font(.system(size: 14, weight: .semibold))
                    .tracking(-0.2)
                Text("Moves this project to My Projects/.archive. It leaves the hub. Restore it from that folder if you need it back.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let error = store.lastError {
                    Text(error)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk)
                }
                Spacer()
                HStack {
                    Button("Cancel") { store.pendingArchive = nil }
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Archive") { store.archive(project) }
                        .keyboardShortcut(.defaultAction)
                }
                .font(.system(size: 12, weight: .medium))
            }
            .padding(20)
        }
    }
}

struct SettingsLayer: View {
    @ObservedObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LayerHeader(title: "Settings") {
                store.isShowingSettings = false
            }
            KolamRule()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    settingsSection("General") {
                        Toggle("Open Narada at login", isOn: Binding(
                            get: { store.launchesAtLogin },
                            set: { _ in store.toggleLoginItem() }
                        ))
                        .toggleStyle(.checkbox)
                        Toggle("Notify when a project needs attention", isOn: Binding(
                            get: { store.notifyOnAttention },
                            set: { store.setNotifyOnAttention($0) }
                        ))
                        .toggleStyle(.checkbox)
                        if let error = store.loginItemError {
                            Text(error)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(NaradaTheme.blocked)
                        }
                    }

                    settingsSection("Appearance") {
                        HStack(spacing: 16) {
                            ForEach(NaradaAppearance.allCases) { mode in
                                let selected = store.appearanceMode == mode
                                Button {
                                    store.setAppearance(mode)
                                } label: {
                                    VStack(spacing: 6) {
                                        Text(mode.label)
                                            .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                            .tracking(0.2)
                                        Rectangle()
                                            .fill(selected ? NaradaTheme.accent : Color.clear)
                                            .frame(height: 2)
                                    }
                                    .foregroundStyle(selected ? NaradaTheme.accentInk : Color.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selected ? [.isSelected] : [])
                            }
                        }
                        Text("Accent stays cinnabar.")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    settingsSection("Vault") {
                        Text(NaradaPaths.projects)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(action: store.openVaultInObsidian) {
                            HStack(spacing: 7) {
                                ObsidianShard()
                                Text("Open vault in Obsidian")
                                    .font(.system(size: 12, weight: .medium))
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    settingsSection("About") {
                        Text("Narada \(store.appVersion)")
                            .font(.system(size: 12, weight: .medium))
                        Text("Personal local relay. No telemetry.")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    Button("Quit Narada") {
                        NSApplication.shared.terminate(nil)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                }
                .font(.system(size: 12))
                .padding(16)
            }
        }
    }

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(.secondary)
            content()
        }
    }
}
