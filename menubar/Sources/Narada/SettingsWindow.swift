import AppKit
import SwiftUI

enum AppSettingsTab: String, CaseIterable, Identifiable, Equatable {
    case general = "General"
    case agents = "Coding Agents"
    case storage = "Storage & Vault"
    case security = "Bridge & Security"

    var id: String { rawValue }

    static func == (lhs: AppSettingsTab, rhs: AppSettingsTab) -> Bool {
        lhs.rawValue == rhs.rawValue
    }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .agents: return "cpu"
        case .storage: return "externaldrive"
        case .security: return "lock.shield"
        }
    }

    // Backward-compatibility alias
    static let integrations: AppSettingsTab = .storage
}

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let projectStore: ProjectStore
    private var tabState = SettingsTabState()

    init(projectStore: ProjectStore) {
        self.projectStore = projectStore

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 520),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Narada Settings"
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("NaradaSettingsWindow")
        window.backgroundColor = NaradaTheme.nsCanvas
        window.center()
        // Enforce x.ai dark theme.
        window.appearance = NSAppearance(named: .darkAqua)

        super.init(window: window)
        window.delegate = self
        window.contentViewController = NSHostingController(
            rootView: SettingsRootView(projectStore: projectStore, tabState: tabState)
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("unavailable") }

    func selectTab(_ tab: AppSettingsTab) {
        tabState.current = tab
    }

    func windowWillClose(_ notification: Notification) {
        AppDelegate.shared?.updateActivationPolicy()
    }
}

final class SettingsTabState: ObservableObject {
    @Published var current: AppSettingsTab = .general
}

struct SettingsRootView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var tabState: SettingsTabState
    /// Offscreen screenshots (StateRenderer) cannot draw a ScrollView.
    var scrollable: Bool = true

    var body: some View {
        VStack(spacing: 0) {
            // Pill-based Tab Bar at the top
            HStack(spacing: 6) {
                ForEach(Array(AppSettingsTab.allCases.enumerated()), id: \.element) { index, tab in
                    SettingsTabButton(
                        tab: tab,
                        index: index,
                        isSelected: tabState.current == tab
                    ) {
                        withAnimation(Motion.animation(.state)) {
                            tabState.current = tab
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)

            Rectangle()
                .fill(NaradaTheme.hairline)
                .frame(height: 1)

            ScrollContainer(scrollable: scrollable) {
                VStack(alignment: .leading, spacing: 24) {
                    switch tabState.current {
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
                .id(tabState.current)
                .transition(Motion.transition(.state))
                .animation(Motion.animation(.state), value: tabState.current)
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 640, height: 520)
        .background(NaradaTheme.canvas)
        .foregroundStyle(NaradaTheme.body)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Reusable Settings Group with Monospace Eyebrow Headers

struct SettingsTabButton: View {
    let tab: AppSettingsTab
    let index: Int
    let isSelected: Bool
    let action: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: tab.icon)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .offset(y: -0.5)
                Text(tab.rawValue)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isSelected ? NaradaTheme.canvasSoft : Color.clear)
            )
            .overlay(
                Capsule()
                    .stroke(
                        isSelected ? Color.white.opacity(0.35) : Color.clear,
                        lineWidth: 1
                    )
            )
            .foregroundStyle(isSelected ? NaradaTheme.ink : NaradaTheme.muted)
        }
        .buttonStyle(TactileButtonStyle(scale: 0.97))
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .naradaFocusRing(isFocused: isFocused, cornerRadius: NaradaTheme.radiusPill)
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
        .help("\(tab.rawValue) (⌘\(index + 1))")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(NaradaType.section)
                .foregroundStyle(NaradaTheme.ink)
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                    .fill(NaradaTheme.canvasCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                    .stroke(NaradaTheme.adaptiveHairline, lineWidth: 1)
            )
        }
    }
}

// MARK: - 1. General Section

struct GeneralSettingsSection: View {
    @ObservedObject var projectStore: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            SettingsGroup(title: "Startup & System") {
                Toggle("Open Narada automatically at login", isOn: Binding(
                    get: { projectStore.launchesAtLogin },
                    set: { _ in projectStore.toggleLoginItem() }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 13))

                Toggle("Show Narada in the Dock and App Switcher (⌘-Tab)", isOn: Binding(
                    get: { projectStore.showInDock },
                    set: { _ in projectStore.toggleShowInDock() }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 13))

                Text("When disabled, Narada lives quietly in your menu bar until you open the Hub.")
                    .font(.system(size: 11))
                    .foregroundStyle(NaradaTheme.muted)
            }

            SettingsGroup(title: "Notifications") {
                Toggle("Notify when a project needs attention or a task completes", isOn: Binding(
                    get: { projectStore.notifyOnAttention },
                    set: { projectStore.setNotifyOnAttention($0) }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 13))

                Button("Open macOS Notification Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(NaradaTheme.accentSunset)
            }
        }
    }
}

// MARK: - 2. Coding Agents Section

struct AgentRowModel: Identifiable {
    let id: String
    let name: String
    var isChecking: Bool = true
    var installed: Bool
    var authStatus: String // "Ready", "Not logged in", "Can't verify"
    var authColor: Color
    var registered: Bool
    var fixCommand: String?
}

struct CodingAgentsSettingsSection: View {
    @ObservedObject var projectStore: ProjectStore
    @State private var agents: [AgentRowModel] = [
        AgentRowModel(id: "claude", name: "Claude Code", isChecking: true, installed: false, authStatus: "Can't verify", authColor: NaradaTheme.twilight, registered: false, fixCommand: "claude /login"),
        AgentRowModel(id: "codex", name: "Codex", isChecking: true, installed: false, authStatus: "Can't verify", authColor: NaradaTheme.twilight, registered: false, fixCommand: nil),
        AgentRowModel(id: "grok", name: "Grok", isChecking: true, installed: false, authStatus: "Can't verify", authColor: NaradaTheme.twilight, registered: false, fixCommand: nil),
        AgentRowModel(id: "agy", name: "Antigravity", isChecking: true, installed: false, authStatus: "Can't verify", authColor: NaradaTheme.twilight, registered: false, fixCommand: nil)
    ]
    @State private var isConnecting = false
    @State private var connectionFeedback: String? = nil
    @State private var maxCycles: Int = 20
    @State private var maxMinutes: Int = 240
    @State private var daemonStatus: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            SettingsGroup(title: "Coding Agent Integrations") {
                Text("Narada exposes shared project memory and permissions over local MCP to CLI agents.")
                    .font(.system(size: 12))
                    .foregroundStyle(NaradaTheme.muted)

                HStack {
                    ActionButton(
                        title: isConnecting ? "Connecting Agents…" : "Connect All Agents",
                        systemName: "link.badge.plus",
                        kind: .primary
                    ) {
                        isConnecting = true
                        projectStore.connectAgents()
                        loadAgentStatus()
                        isConnecting = false
                        connectionFeedback = "Agents connected successfully."
                    }

                    if let feedback = connectionFeedback {
                        Text(feedback)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(NaradaTheme.success)
                            .transition(.opacity)
                    }
                }

                Rectangle()
                    .fill(NaradaTheme.hairline)
                    .frame(height: 1)
                    .padding(.vertical, 2)

                ForEach(agents) { agent in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) {
                            Text(agent.name)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(NaradaTheme.ink)
                                .frame(width: 120, alignment: .leading)

                            MetricChip(
                                label: "CLI",
                                value: agent.isChecking ? "Checking…" : (agent.installed ? "Installed" : "Missing"),
                                tint: (agent.isChecking || !agent.installed) ? NaradaTheme.muted : NaradaTheme.success
                            )

                            MetricChip(
                                label: "Auth",
                                value: agent.isChecking ? "Checking…" : agent.authStatus,
                                tint: agent.isChecking ? NaradaTheme.muted : agent.authColor
                            )

                            MetricChip(
                                label: "MCP",
                                value: agent.isChecking ? "Checking…" : (agent.registered ? "Connected" : "Unregistered"),
                                tint: (agent.isChecking || !agent.registered) ? NaradaTheme.muted : NaradaTheme.success
                            )

                            Spacer()
                        }

                        if !agent.isChecking && agent.installed && agent.authStatus == "Not logged in", let fix = agent.fixCommand {
                            HStack(spacing: 8) {
                                Text(fix)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(NaradaTheme.accentSunset)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(NaradaTheme.canvasSoft))
                                    .overlay(Capsule().stroke(NaradaTheme.hairline, lineWidth: 1))

                                Button("Copy Command") {
                                    NSPasteboard.copyText(fix)
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(NaradaTheme.accentSunset)
                            }
                            .padding(.leading, 132)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            SettingsGroup(title: "Global Supervisor Defaults") {
                Text("Autonomous execution budgets applied to newly supervised tasks.")
                    .font(.system(size: 12))
                    .foregroundStyle(NaradaTheme.muted)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Max Cycles")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(NaradaTheme.ink)
                        Text("Maximum supervisor loops before pausing for review")
                            .font(.system(size: 11))
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    Spacer()
                    TextField("20", value: $maxCycles, format: .number)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .frame(width: 70)
                        .background(Capsule().fill(NaradaTheme.canvasSoft))
                        .overlay(Capsule().stroke(NaradaTheme.hairline, lineWidth: 1))
                    Stepper("", value: $maxCycles, in: 1...1000)
                        .labelsHidden()
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Max Minutes")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(NaradaTheme.ink)
                        Text("Total session time budget per supervisor run")
                            .font(.system(size: 11))
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    Spacer()
                    TextField("240", value: $maxMinutes, format: .number)
                        .textFieldStyle(.plain)
                        .font(NaradaType.monoSmall)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .frame(width: 70)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .stroke(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )
                    Stepper("", value: $maxMinutes, in: 1...2880)
                        .labelsHidden()
                }
            }

            SettingsGroup(title: "Background Daemon") {
                Text("Runs the scheduler loop in the background to dispatch unattended agents when tasks are ready.")
                    .font(.system(size: 12))
                    .foregroundStyle(NaradaTheme.muted)

                HStack(spacing: 10) {
                    ActionButton(title: "Install LaunchAgent", kind: .secondary) {
                        let res = projectStore.runCLIOutput(["daemon", "install"])
                        daemonStatus = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
                    }

                    ActionButton(title: "Uninstall LaunchAgent", kind: .secondary) {
                        let res = projectStore.runCLIOutput(["daemon", "uninstall"])
                        daemonStatus = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }

                if let daemonStatus, !daemonStatus.isEmpty {
                    Text(daemonStatus)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(NaradaTheme.muted)
                }
            }
        }
        .onAppear {
            loadAgentStatus()
        }
    }

    /// Same source as the Hub (HubStore.loadAgentStatuses), run off the main
    /// thread. Rows are updated by id so the display names stay as declared.
    private func loadAgentStatus() {
        Task {
            let statuses = await Task.detached { HubStore.loadAgentStatuses() }.value
            await MainActor.run {
                let byId = Dictionary(statuses.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                agents = agents.map { row in
                    guard let dto = byId[row.id] else {
                        var done = row
                        done.isChecking = false
                        return done
                    }
                    let (label, color): (String, Color) = switch dto.authStatus {
                    case .yes: ("Ready", NaradaTheme.success)
                    case .no: ("Not logged in", NaradaTheme.accentSunset)
                    default: ("Can't verify", NaradaTheme.twilight)
                    }
                    var updated = row
                    updated.isChecking = false
                    updated.installed = dto.installed
                    updated.authStatus = label
                    updated.authColor = color
                    updated.registered = dto.registered
                    updated.fixCommand = dto.fixCommand ?? row.fixCommand
                    return updated
                }
            }
        }
    }
}

// MARK: - 3. Storage & Vault Section

struct StorageSettingsSection: View {
    @ObservedObject var projectStore: ProjectStore
    @State private var projectionMode: String = NaradaPaths.projectionMode

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            SettingsGroup(title: "Storage Architecture") {
                Text("Narada stores all state (leases, events, tasks, issues) in a local SQLite database. Markdown files are an optional export.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)

                HStack {
                    Text("Database Path")
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.ink)
                    Spacer()
                    Text("~/.narada/narada.db")
                        .font(NaradaType.monoSmall)
                        .foregroundStyle(NaradaTheme.body)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .stroke(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )

                    Button("Copy") {
                        NSPasteboard.copyText("~/.narada/narada.db")
                    }
                    .buttonStyle(.plain)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.accentSunset)
                }
            }

            SettingsGroup(title: "Export Directory") {
                Text("Target folder where projected markdown context notes are synchronized.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)

                Text(NaradaPaths.exportDir)
                    .font(NaradaType.monoSmall)
                    .foregroundStyle(NaradaTheme.body)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.canvasSoft)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .stroke(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )

                Text("Source: \(NaradaPaths.vaultSource)")
                    .font(NaradaType.monoSmall)
                    .foregroundStyle(NaradaTheme.muted)

                HStack(spacing: 10) {
                    ActionButton(title: "Choose Folder…", kind: .secondary) {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.allowsMultipleSelection = false
                        panel.prompt = "Select Export Folder"
                        if panel.runModal() == .OK, let url = panel.url {
                            projectStore.updateExportFolder(url.path)
                        }
                    }

                    ActionButton(title: "Reveal in Finder", kind: .secondary) {
                        projectStore.openExportFolder()
                    }
                }
            }

            SettingsGroup(title: "Projection Mode") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach([
                        ("store", "Store Mode (Default)", "Projects markdown notes into your target folder on state changes."),
                        ("off", "Off (Database Only)", "Keeps all state strictly in SQLite without markdown filesystem writes.")
                    ], id: \.0) { mode, title, subtitle in
                        Button {
                            withAnimation(Motion.animation(.state)) {
                                projectionMode = mode
                                projectStore.updateProjectionMode(mode)
                            }
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: projectionMode == mode ? "largecircle.fill.circle" : "circle")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(projectionMode == mode ? NaradaTheme.accentSunset : NaradaTheme.muted)
                                    .offset(y: 1.5)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(title)
                                        .font(NaradaType.body)
                                        .foregroundStyle(NaradaTheme.ink)
                                    Text(subtitle)
                                        .font(NaradaType.meta)
                                        .foregroundStyle(NaradaTheme.muted)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                                    .fill(projectionMode == mode ? Color.white.opacity(0.04) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                                    .stroke(projectionMode == mode ? NaradaTheme.accentSunset.opacity(0.35) : Color.white.opacity(0.06), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(projectionMode == mode ? [.isSelected] : [])
                    }
                }
            }

            if NaradaPaths.isObsidianConfigured {
                SettingsGroup(title: "Markdown Shortcuts") {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(NaradaTheme.success)
                            .frame(width: 7, height: 7)
                        Text("Vault storage configured")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(NaradaTheme.ink)
                        Spacer()
                        ActionButton(title: "Unlink Vault", kind: .secondary) {
                            projectStore.clearObsidianVaultConfig()
                        }
                    }

                    Toggle("Enable integration shortcuts in UI", isOn: Binding(
                        get: { projectStore.enableObsidianIntegration },
                        set: { projectStore.enableObsidianIntegration = $0 }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                }
            }
        }
    }
}

// MARK: - 4. Bridge & Security Section

struct BridgeSecuritySettingsSection: View {
    @ObservedObject var projectStore: ProjectStore
    @State private var tokenRotatedMessage: String? = nil
    @State private var isRunningDoctor: Bool = false
    @State private var doctorOutput: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            SettingsGroup(title: "Local HTTP Bridge") {
                HStack(spacing: 12) {
                    Text("Bridge Endpoint")
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.ink)

                    Text("127.0.0.1:\(NaradaPaths.bridgePort)")
                        .font(NaradaType.monoSmall)
                        .foregroundStyle(NaradaTheme.body)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .stroke(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )

                    Spacer()

                    HStack(spacing: 5) {
                        Circle()
                            .fill(projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.accentSunset)
                            .frame(width: 6, height: 6)
                        Text(projectStore.isBridgeRunning ? "Online" : "Offline")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.body)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.canvasSoft)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .stroke(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )
                }

                HStack(spacing: 12) {
                    ActionButton(title: "Rotate Bearer Token", kind: .secondary) {
                        let res = projectStore.runCLIOutput(["token", "rotate"])
                        tokenRotatedMessage = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
                    }

                    if let msg = tokenRotatedMessage {
                        Text(msg)
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.success)
                            .transition(.opacity)
                    }
                }
            }

            SettingsGroup(title: "Security & Audit Log") {
                HStack {
                    Text("Audit Log Path")
                        .font(NaradaType.body)
                        .foregroundStyle(NaradaTheme.ink)
                    Spacer()
                    Text("~/.narada/audit.jsonl")
                        .font(NaradaType.monoSmall)
                        .foregroundStyle(NaradaTheme.body)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .stroke(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )
                }

                Text("Records security events, tool calls, and authentication attempts with SHA-256 token fingerprints.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
            }

            SettingsGroup(title: "Diagnostics & Doctor") {
                ActionButton(
                    title: isRunningDoctor ? "Running Diagnostics…" : "Run Doctor Diagnostics",
                    systemName: "stethoscope",
                    kind: .primary
                ) {
                    isRunningDoctor = true
                    Task {
                        let out = projectStore.runCLIOutput(["doctor"])
                        doctorOutput = out.output
                        isRunningDoctor = false
                    }
                }
                .disabled(isRunningDoctor)

                if let doctorOutput {
                    ScrollView {
                        Text(doctorOutput)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(NaradaTheme.body)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 180)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(NaradaTheme.canvasSoft)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(NaradaTheme.hairline, lineWidth: 1)
                    )
                }
            }
        }
    }
}
