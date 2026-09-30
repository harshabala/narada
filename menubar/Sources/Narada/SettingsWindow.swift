import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "General"
    case storage = "Storage"
    case integrations = "Integrations"
    case agents = "Agents & Automation"
    case security = "Security & Advanced"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .storage: return "externaldrive"
        case .integrations: return "puzzlepiece.extension"
        case .agents: return "person.2"
        case .security: return "lock.shield"
        }
    }
}

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let projectStore: ProjectStore
    private var tabState = SettingsTabState()

    init(projectStore: ProjectStore) {
        self.projectStore = projectStore

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 480),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Narada Settings"
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("NaradaSettingsWindow")
        window.center()

        super.init(window: window)
        window.delegate = self
        window.contentViewController = NSHostingController(
            rootView: SettingsRootView(projectStore: projectStore, tabState: tabState)
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("unavailable") }

    func selectTab(_ tab: SettingsTab) {
        tabState.current = tab
    }

    func windowWillClose(_ notification: Notification) {
        AppDelegate.shared?.updateActivationPolicy()
    }
}

final class SettingsTabState: ObservableObject {
    @Published var current: SettingsTab = .general
}

struct SettingsRootView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var tabState: SettingsTabState

    var body: some View {
        VStack(spacing: 0) {
            // Tab picker header
            HStack(spacing: 8) {
                ForEach(SettingsTab.allCases) { tab in
                    let selected = tabState.current == tab
                    Button {
                        withAnimation(Motion.animation(.state)) {
                            tabState.current = tab
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                            Text(tab.rawValue)
                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                .fill(selected ? NaradaTheme.accent.opacity(0.12) : Color.clear)
                        )
                        .foregroundStyle(selected ? NaradaTheme.accentInk : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    switch tabState.current {
                    case .general:
                        GeneralSettingsSection(projectStore: projectStore)
                    case .storage:
                        StorageSettingsSection(projectStore: projectStore)
                    case .integrations:
                        IntegrationsSettingsSection(projectStore: projectStore)
                    case .agents:
                        AgentsSettingsSection(projectStore: projectStore)
                    case .security:
                        SecuritySettingsSection(projectStore: projectStore)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 620, height: 480)
        .background(VisualEffect())
    }
}

// MARK: - General Section

struct GeneralSettingsSection: View {
    @ObservedObject var projectStore: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(title: "Startup & System") {
                Toggle("Open Narada automatically at login", isOn: Binding(
                    get: { projectStore.launchesAtLogin },
                    set: { _ in projectStore.toggleLoginItem() }
                ))
                .toggleStyle(.checkbox)

                Toggle("Show Narada in the Dock and App Switcher (⌘-Tab)", isOn: Binding(
                    get: { projectStore.showInDock },
                    set: { _ in projectStore.toggleShowInDock() }
                ))
                .toggleStyle(.checkbox)
                Text("When disabled, Narada lives quietly in your menu bar until you open the Hub.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            SettingsGroup(title: "Notifications") {
                Toggle("Notify when a project needs attention or a task completes", isOn: Binding(
                    get: { projectStore.notifyOnAttention },
                    set: { projectStore.setNotifyOnAttention($0) }
                ))
                .toggleStyle(.checkbox)

                HStack(spacing: 8) {
                    Button("Open macOS Notification Settings…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(NaradaTheme.accent)
                }
            }

            SettingsGroup(title: "Appearance") {
                HStack(spacing: 16) {
                    ForEach(NaradaAppearance.allCases) { mode in
                        let selected = projectStore.appearanceMode == mode
                        Button {
                            withAnimation(Motion.animation(.state)) {
                                projectStore.setAppearance(mode)
                            }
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
            }
        }
    }
}

// MARK: - Storage Section

struct StorageSettingsSection: View {
    @ObservedObject var projectStore: ProjectStore
    @State private var projectionMode: String = NaradaPaths.projectionMode

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(title: "Data Architecture") {
                Text("Narada stores all state (leases, events, tasks, issues) in a local SQLite database at ~/.narada/narada.db. Markdown files are an optional export.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
            }

            SettingsGroup(title: "Export Directory") {
                Text(NaradaPaths.exportDir)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.primary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(Color.primary.opacity(0.04)))

                Text("Source: \(NaradaPaths.vaultSource)")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Button("Choose Folder…") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.allowsMultipleSelection = false
                        panel.prompt = "Select Export Folder"
                        if panel.runModal() == .OK, let url = panel.url {
                            projectStore.updateExportFolder(url.path)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))

                    Button("Reveal in Finder") {
                        projectStore.openExportFolder()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
            }

            SettingsGroup(title: "Projection Mode") {
                Picker("Projection:", selection: $projectionMode) {
                    Text("Store Mode (Default)").tag("store")
                    Text("Off (Database only, no markdown export)").tag("off")
                }
                .pickerStyle(.radioGroup)
                .onChange(of: projectionMode) { _, newMode in
                    projectStore.updateProjectionMode(newMode)
                }
            }
        }
    }
}

// MARK: - Integrations Section

struct IntegrationsSettingsSection: View {
    @ObservedObject var projectStore: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(title: "Optional Markdown Integration") {
                Text("Obsidian is an optional integration. When configured, Narada can project notes into your Obsidian vault and provide direct obsidian:// open links.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)

                let configured = NaradaPaths.isObsidianConfigured
                HStack(spacing: 8) {
                    Circle()
                        .fill(configured ? NaradaTheme.success : NaradaTheme.statusIdle)
                        .frame(width: 8, height: 8)
                    Text(configured ? "Obsidian vault configured" : "No Obsidian vault configured (optional)")
                        .font(.system(size: 11, weight: .medium))
                    Spacer()
                    if configured {
                        Button("Unlink Vault") {
                            projectStore.clearObsidianVaultConfig()
                        }
                        .buttonStyle(NaradaActionStyle(kind: .secondary))
                        .font(.system(size: 11))
                    }
                }
                .padding(.vertical, 4)

                Toggle("Enable Obsidian integration shortcuts in UI", isOn: Binding(
                    get: { projectStore.enableObsidianIntegration && configured },
                    set: { newVal in
                        if !newVal {
                            projectStore.clearObsidianVaultConfig()
                        } else {
                            projectStore.enableObsidianIntegration = true
                        }
                    }
                ))
                .toggleStyle(.checkbox)
                .disabled(!configured)

                if !configured {
                    Text("To link an Obsidian vault, run `narada export link <vault-path> --yes` or choose an Obsidian vault folder in Storage settings.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Agents & Automation Section

struct AgentsSettingsSection: View {
    @ObservedObject var projectStore: ProjectStore
    @State private var setupSummary: String = "Loading checklist…"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(title: "Agent Setup Checklist") {
                Text("Verify MCP tool registration, session-start context injection, and session-end handoffs.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Button("Connect Agents (Dry-Run)") {
                        let out = projectStore.runCLIOutput(["connect"])
                        setupSummary = out.output
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))

                    Button("Apply All Connections") {
                        projectStore.connectAgents()
                        let out = projectStore.runCLIOutput(["connect", "--status"])
                        setupSummary = out.output
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(NaradaTheme.accent.opacity(0.15)))
                    .foregroundStyle(NaradaTheme.accentInk)
                }

                ScrollView {
                    Text(setupSummary)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 140)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(Color.primary.opacity(0.04)))
            }

            SettingsGroup(title: "Background Daemon") {
                Text("Runs the supervisor scheduler loop in the background to dispatch unattended agents when tasks are ready.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Button("Install LaunchAgent") {
                        let res = projectStore.runCLIOutput(["daemon", "install"])
                        setupSummary = res.output
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))

                    Button("Uninstall LaunchAgent") {
                        let res = projectStore.runCLIOutput(["daemon", "uninstall"])
                        setupSummary = res.output
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
            }
        }
        .onAppear {
            let out = projectStore.runCLIOutput(["connect", "--status"])
            setupSummary = out.output
        }
    }
}

// MARK: - Security & Advanced Section

struct SecuritySettingsSection: View {
    @ObservedObject var projectStore: ProjectStore
    @State private var doctorOutput: String? = nil
    @State private var isRunningDoctor: Bool = false
    @State private var tokenRotatedMessage: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsGroup(title: "HTTP Bridge & Security") {
                HStack {
                    Text("Bridge Port:")
                        .font(.system(size: 11, weight: .medium))
                    Text("\(NaradaPaths.bridgePort)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    Button("Rotate Bridge Token") {
                        let res = projectStore.runCLIOutput(["token", "rotate"])
                        tokenRotatedMessage = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))

                    if let msg = tokenRotatedMessage {
                        Text(msg)
                            .font(.system(size: 10))
                            .foregroundStyle(NaradaTheme.success)
                    }
                }

                Text("Audit log: ~/.narada/audit.jsonl (records security events)")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            SettingsGroup(title: "Diagnostic Doctor") {
                HStack {
                    Button(isRunningDoctor ? "Running Doctor…" : "Run Doctor Diagnostics") {
                        isRunningDoctor = true
                        Task {
                            let out = projectStore.runCLIOutput(["doctor"])
                            doctorOutput = out.output
                            isRunningDoctor = false
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(NaradaTheme.accent.opacity(0.12)))
                    .foregroundStyle(NaradaTheme.accentInk)
                    .disabled(isRunningDoctor)
                }

                if let doctorOutput {
                    ScrollView {
                        Text(doctorOutput)
                            .font(.system(size: 10, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 180)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(Color.primary.opacity(0.04)))
                }
            }
        }
    }
}

// MARK: - Reusable Settings Group

struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            content()
        }
    }
}
