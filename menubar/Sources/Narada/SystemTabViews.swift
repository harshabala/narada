import AppKit
import SwiftUI

struct SystemTab: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Section 1: Coding agent CLI status & connection
                AgentsTab(hubStore: hubStore, projectStore: projectStore)

                Divider()
                    .padding(.horizontal, 16)

                // Section 2: MCP Audit Log
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("MCP Audit Log")
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 16)

                    AuditTab(entries: hubStore.auditEntries)
                }

                Divider()
                    .padding(.horizontal, 16)

                // Section 3: Supervisor Configuration
                SettingsTab(hubStore: hubStore)
            }
            .padding(.vertical, 12)
        }
    }
}

struct AgentsTab: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Coding agent integrations")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                ActionButton(
                    title: "Connect agents",
                    systemName: "link.badge.plus",
                    kind: .secondary
                ) {
                    projectStore.connectAgents()
                    Task { await hubStore.refreshAgents() }
                }
            }

            if hubStore.agents.isEmpty {
                StateView(state: .loadingSkeleton)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(hubStore.agents) { agent in
                        HStack(spacing: 12) {
                            Text(agent.name)
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: 130, alignment: .leading)
                            MetricChip(
                                label: "CLI",
                                value: agent.installed ? "Installed" : "Missing",
                                tint: agent.installed ? NaradaTheme.success : Color.secondary
                            )

                            let (authLabel, authTint): (String, Color) = {
                                switch agent.authStatus {
                                case .yes: return ("Ready", NaradaTheme.success)
                                case .no: return ("Not logged in", NaradaTheme.warning)
                                case .unknown: return ("Can't verify", NaradaTheme.twilight)
                                }
                            }()
                            MetricChip(label: "Auth", value: authLabel, tint: authTint)

                            MetricChip(
                                label: "MCP",
                                value: agent.registered ? "Connected" : "Unregistered",
                                tint: agent.registered ? NaradaTheme.success : Color.secondary
                            )
                            if let lastSeen = agent.lastSeen, !lastSeen.isEmpty {
                                Text("Last seen \(relativeStamp(lastSeen))")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 4)

                        if agent.installed && agent.authStatus == .no {
                            let fix = agent.fixCommand ?? "\(agent.id) /login"
                            StateView(state: .executorNotReady(commandHint: fix)) {
                                NSPasteboard.copyText(fix)
                            }
                        } else if agent.installed && agent.authStatus == .unknown {
                            HStack(spacing: 6) {
                                Image(systemName: "questionmark.circle")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Text("No auth check exists for this CLI; dispatch to find out.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.leading, 130 + 12)
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .onAppear {
            Task { await hubStore.refreshAgents() }
        }
    }
}

struct AuditTab: View {
    let entries: [AuditEntryDTO]
    /// Offscreen screenshots (StateRenderer) cannot draw lazy stacks or AppKit checkboxes.
    var renderable = false
    var scrollable: Bool = false
    @State private var failuresOnly = false

    private var shown: [AuditEntryDTO] { failuresOnly ? entries.filter { !$0.ok } : entries }
    private var failureCount: Int { entries.filter { !$0.ok }.count }

    var body: some View {
        if entries.isEmpty {
            StateView(state: .noAuditEntries)
        } else {
            VStack(spacing: 0) {
                HStack {
                    Text("\(entries.count) calls · \(failureCount) failed")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if renderable {
                        Label("Failures only", systemImage: "square")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else {
                        Toggle("Failures only", isOn: $failuresOnly)
                            .toggleStyle(NaradaSwitchToggleStyle())
                            .font(.system(size: 11))
                            .disabled(failureCount == 0)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                Divider()
                if renderable {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(shown) { entry in
                            AuditRow(entry: entry)
                        }
                    }
                } else if scrollable {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(shown) { entry in
                                AuditRow(entry: entry)
                            }
                        }
                    }
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(shown) { entry in
                            AuditRow(entry: entry)
                        }
                    }
                }
            }
        }
    }
}

struct AuditRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: AuditEntryDTO

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: entry.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .font(.system(size: 11))
                .foregroundStyle(entry.ok ? NaradaTheme.statusIdle : NaradaTheme.blocked)
                .accessibilityLabel(entry.ok ? "Succeeded" : "Failed")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.tool)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                    if let code = entry.errorCode {
                        Text(code)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk)
                    }
                }
                Text([entry.actor, entry.transport, "\(entry.durationMs) ms"].compactMap { $0 }.joined(separator: " · "))
                    .font(NaradaType.meta)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text(relativeStamp(entry.ts))
                .font(NaradaType.meta.monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
    }
}

struct SettingsTab: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var hubStore: HubStore
    var scrollable: Bool = false

    private let executorOptions = ["codex", "claude", "grok", "agy"]

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Section Header
            VStack(alignment: .leading, spacing: 4) {
                Text("Supervisor Configuration")
                    .font(.system(size: 14, weight: .semibold))
                Text("Settings saved directly to .narada/project.toml for autonomous supervision.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 4)

            Divider()

            // Autostart Toggle
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Autostart supervisor when Narada launches", isOn: Binding(
                    get: { hubStore.supervisorConfig.autostart ?? false },
                    set: { hubStore.supervisorConfig.autostart = $0 }
                ))
                .toggleStyle(NaradaSwitchToggleStyle(trailingAligned: true))
                Text("Automatically initiates supervisor cycles when Narada bridge is running.")
                    .font(NaradaType.meta)
                    .foregroundStyle(.secondary)
            }

            // Executor Picker
            VStack(alignment: .leading, spacing: 6) {
                Text("Execution agent")
                    .font(NaradaType.legend)
                    .foregroundStyle(NaradaTheme.muted)

                Picker("Executor", selection: Binding(
                    get: { hubStore.supervisorConfig.executor ?? "codex" },
                    set: { hubStore.supervisorConfig.executor = $0 }
                )) {
                    ForEach(executorOptions, id: \.self) { opt in
                        Text(opt).tag(opt)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            // Limits & Timeouts
            VStack(alignment: .leading, spacing: 12) {
                Text("Limits & timeouts")
                    .font(NaradaType.legend)
                    .foregroundStyle(NaradaTheme.muted)

                // Max Cycles
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Max cycles")
                            .font(NaradaType.bodyEmphasis)
                        Text("Max supervisor turns before pausing")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    Spacer()
                    TextField("Cycles", value: Binding(
                        get: { hubStore.supervisorConfig.max_cycles ?? 20 },
                        set: { hubStore.supervisorConfig.max_cycles = $0 }
                    ), format: .number)
                    .font(NaradaType.mono)
                    .naradaInputField(height: 28)
                    .frame(width: 80)
                    Stepper("", value: Binding(
                        get: { hubStore.supervisorConfig.max_cycles ?? 20 },
                        set: { hubStore.supervisorConfig.max_cycles = $0 }
                    ), in: 1...100000)
                    .labelsHidden()
                }

                // Max Minutes
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Max minutes")
                            .font(NaradaType.bodyEmphasis)
                        Text("Time budget across supervisor session")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    Spacer()
                    TextField("Minutes", value: Binding(
                        get: { hubStore.supervisorConfig.max_minutes ?? 240 },
                        set: { hubStore.supervisorConfig.max_minutes = $0 }
                    ), format: .number)
                    .font(NaradaType.mono)
                    .naradaInputField(height: 28)
                    .frame(width: 80)
                    Stepper("", value: Binding(
                        get: { hubStore.supervisorConfig.max_minutes ?? 240 },
                        set: { hubStore.supervisorConfig.max_minutes = $0 }
                    ), in: 1...525600)
                    .labelsHidden()
                }

                // Claim TTL
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Claim TTL (seconds)")
                            .font(NaradaType.bodyEmphasis)
                        Text("Task lease duration before timeout")
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    Spacer()
                    TextField("Seconds", value: Binding(
                        get: { hubStore.supervisorConfig.claim_ttl_s ?? 900 },
                        set: { hubStore.supervisorConfig.claim_ttl_s = $0 }
                    ), format: .number)
                    .font(NaradaType.mono)
                    .naradaInputField(height: 28)
                    .frame(width: 80)
                    Stepper("", value: Binding(
                        get: { hubStore.supervisorConfig.claim_ttl_s ?? 900 },
                        set: { hubStore.supervisorConfig.claim_ttl_s = $0 }
                    ), in: 1...86400, step: 60)
                    .labelsHidden()
                }
            }

            Divider()

            // Save Button and Feedback
            HStack(spacing: 12) {
                Button("Save Settings") {
                    Task {
                        await hubStore.saveSupervisorConfig()
                    }
                }
                .buttonStyle(NaradaActionStyle(kind: .primary))

                if hubStore.settingsSaveSuccess {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(NaradaTheme.success)
                        Text("Saved to project.toml")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(colorScheme == .dark ? NaradaTheme.successInkDark : NaradaTheme.successInk)
                    }
                    .transition(Motion.transition(.state))
                }
            }
        }
        .padding(16)
    }

    var body: some View {
        if scrollable {
            ScrollView {
                content
            }
        } else {
            content
        }
    }
}
