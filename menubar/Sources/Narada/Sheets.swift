import AppKit
import SwiftUI

struct LayerHeader: View {
    let title: String
    let back: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            IconButton(icon: .caretLeft, help: "Back", action: back)
            Text(title)
                .font(NaradaType.windowTitle)
                .tracking(NaradaType.windowTitleTracking)
                .foregroundStyle(NaradaTheme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }
}

struct NewProjectSheet: View {
    @ObservedObject var store: ProjectStore
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LayerHeader(title: "New project") {
                store.isShowingNewProject = false
            }
            NaradaHairline(subtle: false)

            VStack(alignment: .leading, spacing: 16) {
                Text("Creates a project in your local Narada store and optionally exports markdown notes.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Name")
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.muted)
                    TextField("Subsume", text: $store.newProjectName)
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.ink)
                        .focused($isNameFocused)
                        .naradaInputField(focused: isNameFocused, height: 32)
                        .accessibilityLabel("Project Name")
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Goal")
                        .font(NaradaType.legend)
                        .foregroundStyle(NaradaTheme.muted)
                    TextField("What should the next AI tool ship?", text: $store.newProjectGoal)
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.ink)
                        .naradaInputField(height: 32)
                        .accessibilityLabel("Project Goal")
                }

                if let error = store.lastError {
                    Text(error)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.danger)
                }

                Spacer()

                HStack {
                    ActionButton(title: "Cancel", kind: .secondary) {
                        store.isShowingNewProject = false
                    }
                    .keyboardShortcut(.cancelAction)

                    Spacer()

                    ActionButton(
                        title: "Create project",
                        icon: .plus,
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
        .background(NaradaTheme.canvas)
        .foregroundStyle(NaradaTheme.body)
        .environment(\.naradaHubChrome, true)
        .onAppear {
            isNameFocused = true
        }
        .onExitCommand {
            store.isShowingNewProject = false
        }
    }
}

struct ArchiveConfirmLayer: View {
    let project: ProjectItem
    @ObservedObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LayerHeader(title: "Archive project") {
                store.pendingArchive = nil
            }
            NaradaHairline(subtle: false)

            VStack(alignment: .leading, spacing: 14) {
                Text(project.name)
                    .font(NaradaType.sectionLarge)
                    .foregroundStyle(NaradaTheme.ink)
                Text("Hides this project from your workspace list. Events and history remain safe in your local SQLite store.")
                    .font(NaradaType.body)
                    .foregroundStyle(NaradaTheme.body)
                    .fixedSize(horizontal: false, vertical: true)

                if let error = store.lastError {
                    Text(error)
                        .font(NaradaType.meta)
                        .foregroundStyle(NaradaTheme.danger)
                }

                Spacer()

                HStack {
                    ActionButton(title: "Cancel", kind: .secondary) {
                        store.pendingArchive = nil
                    }
                    .keyboardShortcut(.cancelAction)

                    Spacer()

                    ActionButton(title: "Archive project", icon: .archive, kind: .destructive) {
                        store.archive(project)
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
        }
        .background(NaradaTheme.canvas)
        .foregroundStyle(NaradaTheme.body)
        .environment(\.naradaHubChrome, true)
        .onExitCommand {
            store.pendingArchive = nil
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
            NaradaHairline(subtle: false)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    settingsSection("General") {
                        Toggle("Launch Narada at login", isOn: Binding(
                            get: { store.launchesAtLogin },
                            set: { _ in
                                NaradaSound.shared.play(.toggle)
                                store.toggleLoginItem()
                            }
                        ))
                        .toggleStyle(NaradaSwitchToggleStyle(trailingAligned: true))
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.ink)

                        Toggle("Notify when a project needs review", isOn: Binding(
                            get: { store.notifyOnAttention },
                            set: {
                                NaradaSound.shared.play(.toggle)
                                store.setNotifyOnAttention($0)
                            }
                        ))
                        .toggleStyle(NaradaSwitchToggleStyle(trailingAligned: true))
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.ink)

                        if let error = store.loginItemError {
                            Text(error)
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.danger)
                        }
                    }

                    settingsSection("Appearance") {
                        HStack(spacing: 8) {
                            Text(store.appearanceMode.label)
                                .font(NaradaType.legend)
                                .foregroundStyle(NaradaTheme.accent)
                            Rectangle()
                                .fill(NaradaTheme.accent)
                                .frame(width: 20, height: 2)
                        }
                        Text("Switch themes, manage AI tools, and run health checks in App Settings.")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }

                    settingsSection("Project folder") {
                        Text(NaradaPaths.projects)
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.body)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 8) {
                            ActionButton(title: "Open folder", icon: .folderOpen, kind: .secondary) {
                                store.openExportFolder()
                            }

                            if NaradaPaths.isObsidianConfigured {
                                ActionButton(title: "Open in Obsidian", kind: .secondary) {
                                    store.openVaultInObsidian()
                                }
                            }
                        }
                    }

                    settingsSection("About") {
                        HStack(spacing: 10) {
                            KartalAppIcon(size: 28, cornerRadius: NaradaTheme.radiusChrome)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Narada v\(store.appVersion)")
                                    .font(NaradaType.bodyEmphasis)
                                    .foregroundStyle(NaradaTheme.ink)
                                Text("Local-first · zero cloud calls")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        ActionButton(title: "Open full Settings…", icon: .gearSix, kind: .secondary) {
                            store.isShowingSettings = false
                            store.openSettings()
                        }
                        Spacer()
                        ActionButton(title: "Quit Narada", icon: .power, kind: .ghost) {
                            NSApplication.shared.terminate(nil)
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(16)
            }
        }
        .background(NaradaTheme.canvas)
        .foregroundStyle(NaradaTheme.body)
        .environment(\.naradaHubChrome, true)
        .onExitCommand {
            store.isShowingSettings = false
        }
    }

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(NaradaType.legend)
                .foregroundStyle(NaradaTheme.muted)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusCard,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }
}
