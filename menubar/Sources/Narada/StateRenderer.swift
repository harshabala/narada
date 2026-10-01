import SwiftUI
import AppKit

struct ConnectionPillPreview: View {
    let status: HubConnectionStatus

    var body: some View {
        HStack {
            Text("Connection Status:")
                .font(.system(size: 13, weight: .medium))
            Spacer()
            ConnectionPill(status: status, onStartBridge: {})
        }
        .padding()
    }
}

struct DispatchIdlePreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Dispatch: Beta-2")
                .font(.system(size: 14, weight: .semibold))
            HStack(spacing: 8) {
                Text("Claude Code")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06))
                    .cornerRadius(4)
                Text("Policy: Ask")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Text("Nothing to do: no open task and no goal check.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("Add Task") {}
                    .buttonStyle(NaradaActionStyle(kind: .primary))
                Button("Set Goal Check") {}
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
            }
        }
    }
}

struct DispatchRunningPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Dispatching: Fix Bridge Keepalive")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button("Stop") {}
                    .buttonStyle(NaradaActionStyle(kind: .destructive))
            }
            HStack(spacing: 6) {
                Image(systemName: "waveform.path.ecg")
                    .foregroundStyle(NaradaTheme.accent)
                Text("Elapsed: 14s · Reading http-server.ts for Bun.serve idleTimeout")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct DispatchFailedPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Dispatch Failed: Claude Code")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("needs_login")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(NaradaTheme.planning)
            }
            Text("Claude Code is not logged in. Complete authentication in your terminal to enable autonomous dispatch.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Text("claude /login")
                    .font(.system(size: 12, design: .monospaced))
                    .padding(6)
                    .background(Color.primary.opacity(0.05))
                    .cornerRadius(4)
                Button("Copy Command") {}
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
            }
        }
    }
}

struct ApprovalCardPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Pending Human Approval")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NaradaTheme.accent)
                Spacer()
                Text("appr_4f9a12")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Text("Claude Code requested execution of: `git push origin feat/clean-api`")
                .font(.system(size: 12))
            HStack(spacing: 8) {
                Button("Approve") {}
                    .buttonStyle(NaradaActionStyle(kind: .primary))
                Button("Deny") {}
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                Button("Allow for Project") {}
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.04))
        .cornerRadius(6)
    }
}

struct AgentsStatusPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connected Agents")
                .font(.system(size: 14, weight: .semibold))
            VStack(spacing: 8) {
                agentRow(name: "Claude Code", auth: "Not Logged In", mcp: true)
                agentRow(name: "Codex", auth: "Logged In", mcp: true)
                agentRow(name: "Grok", auth: "Unknown", mcp: false)
                agentRow(name: "Antigravity", auth: "Ready", mcp: true)
            }
        }
    }

    private func agentRow(name: String, auth: String, mcp: Bool) -> some View {
        HStack {
            Text(name)
                .font(.system(size: 12, weight: .medium))
            Spacer()
            Text(auth)
                .font(.system(size: 11))
                .foregroundStyle(auth == "Logged In" || auth == "Ready" ? NaradaTheme.success : NaradaTheme.planning)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.04))
                .cornerRadius(4)
            Text(mcp ? "MCP Active" : "Unregistered")
                .font(.system(size: 11))
                .foregroundStyle(mcp ? NaradaTheme.success : .secondary)
        }
    }
}

struct SettingsStoragePreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Storage & Persistence")
                .font(.system(size: 14, weight: .semibold))
            VStack(alignment: .leading, spacing: 4) {
                Text("Export Directory")
                    .font(.system(size: 12, weight: .medium))
                Text("~/.narada/export (Default)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button("Choose Folder…") {}
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                Button("Reveal in Finder") {}
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
            }
            Text("Narada stores canonical state in a local SQLite database. Markdown documents are an optional projection.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}

public enum StateRenderer {
    @MainActor
    public static func renderView<V: View>(
        _ view: V,
        name: String,
        to dir: URL,
        scale: CGFloat,
        colorScheme: ColorScheme,
        size: CGSize = CGSize(width: 540, height: 360),
        isWindow: Bool = false
    ) -> URL? {
        let themedView: AnyView
        if isWindow {
            themedView = AnyView(
                view
                    .environment(\.colorScheme, colorScheme)
                    .frame(width: size.width, height: size.height)
            )
        } else {
            themedView = AnyView(
                view
                    .environment(\.colorScheme, colorScheme)
                    .background(colorScheme == .dark ? Color(hex: 0x1E1E1E) : Color(hex: 0xFFFFFF))
                    .frame(width: size.width)
                    .padding(16)
            )
        }
        
        let renderer = ImageRenderer(content: themedView)
        renderer.scale = scale
        
        guard let nsImage = renderer.nsImage,
              let tiffData = nsImage.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            return nil
        }
        
        let schemeSuffix = colorScheme == .dark ? "dark" : "light"
        let scaleSuffix = scale == 2.0 ? "@2x" : ""
        let filename = "\(name)-\(schemeSuffix)\(scaleSuffix).png"
        let fileURL = dir.appendingPathComponent(filename)
        
        do {
            try pngData.write(to: fileURL)
            return fileURL
        } catch {
            print("Failed to write \(fileURL.path): \(error)")
            return nil
        }
    }

    @MainActor
    private static func makeMockProjectStore(empty: Bool = false) -> ProjectStore {
        let store = ProjectStore()
        if !empty {
            store.projects = [
                ProjectItem(
                    id: "narada",
                    name: "narada",
                    status: .inProgress,
                    lastAgent: "claude",
                    lastUpdated: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-120)),
                    activeFocus: "Implementing full-window screenshots and visual craft fixes",
                    handoffTarget: "codex",
                    staleHandoff: false
                ),
                ProjectItem(
                    id: "agent-bus",
                    name: "agent-bus",
                    status: .needsReview,
                    lastAgent: "codex",
                    lastUpdated: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-720)),
                    activeFocus: "Bridge keepalive verification and timeout testing",
                    handoffTarget: nil,
                    staleHandoff: false,
                    pendingApprovalId: "appr-001"
                ),
                ProjectItem(
                    id: "design-system",
                    name: "design-system",
                    status: .completed,
                    lastAgent: "agy",
                    lastUpdated: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3600)),
                    activeFocus: "Tokens and motion curves finalized",
                    handoffTarget: nil,
                    staleHandoff: false
                )
            ]
            store.isBridgeRunning = true
            store.isStreamConnected = true
        } else {
            store.projects = []
            store.isBridgeRunning = false
            store.isStreamConnected = false
        }
        return store
    }

    @MainActor
    private static func makeMockHubStore(client: BridgeClient, project: String, tab: HubTab, empty: Bool = false) -> HubStore {
        let hub = HubStore(client: client)
        hub.selectedProject = project
        hub.selectedTab = tab
        if !empty {
            hub.tasks = [
                TaskDTO(id: "T-101", project: project, title: "Add status tints to MetricChips in AgentsTab", status: "completed", claimOwner: "claude", claimUntil: nil),
                TaskDTO(id: "T-102", project: project, title: "Render full-window states for Hub, Popover, Settings", status: "claimed", claimOwner: "claude", claimUntil: ISO8601DateFormatter().string(from: Date().addingTimeInterval(300))),
                TaskDTO(id: "T-103", project: project, title: "Re-run honest audit of flows FLOW-01 through FLOW-13", status: "open", claimOwner: nil, claimUntil: nil)
            ]
            hub.issues = [
                IssueDTO(id: 401, project: project, severity: "medium", status: "open", title: "Screen recording permission prompt handling", evidence: nil, ts: "2026-10-01T08:30:00Z")
            ]
            hub.events = [
                StoreEvent(id: 201, ts: "2026-10-01T08:50:00Z", project: project, actor: "claude", type: "progress", summary: "Rendered full-window Hub screenshots in light and dark mode"),
                StoreEvent(id: 200, ts: "2026-10-01T08:45:00Z", project: project, actor: "claude", type: "artifact", summary: "Updated StateRenderer.swift with 920x600 canvas"),
                StoreEvent(id: 199, ts: "2026-10-01T08:40:00Z", project: project, actor: "claude", type: "task", summary: "Claimed task T-102: Render full-window states"),
                StoreEvent(id: 198, ts: "2026-10-01T08:35:00Z", project: project, actor: "claude", type: "goal_check", summary: "Goal check passed: swift test green"),
                StoreEvent(id: 197, ts: "2026-10-01T08:30:00Z", project: project, actor: "codex", type: "handoff", summary: "Handoff to claude for visual polish and audit")
            ]
            hub.approvals = [
                ApprovalDTO(
                    id: "appr-001",
                    project: project,
                    agent: "codex",
                    summary: "Modify network routing configuration in /etc/hosts",
                    status: "pending",
                    expiresAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(600))
                )
            ]
            hub.agents = [
                AgentStatusDTO(id: "claude", name: "Claude Code", installed: true, authenticated: false, authStatus: .no, fixCommand: "claude /login", registered: true, lastSeen: "2m ago"),
                AgentStatusDTO(id: "codex", name: "Codex CLI", installed: true, authenticated: true, authStatus: .yes, fixCommand: nil, registered: true, lastSeen: "12m ago"),
                AgentStatusDTO(id: "grok", name: "Grok CLI", installed: true, authenticated: false, authStatus: .unknown, fixCommand: nil, registered: false, lastSeen: nil),
                AgentStatusDTO(id: "agy", name: "Antigravity", installed: true, authenticated: false, authStatus: .unknown, fixCommand: nil, registered: true, lastSeen: "1h ago")
            ]
        } else {
            hub.tasks = []
            hub.issues = []
            hub.events = []
            hub.approvals = []
            hub.agents = [
                AgentStatusDTO(id: "claude", name: "Claude Code", installed: true, authenticated: false, authStatus: .no, fixCommand: "claude /login", registered: true, lastSeen: nil),
                AgentStatusDTO(id: "codex", name: "Codex CLI", installed: true, authenticated: true, authStatus: .yes, fixCommand: nil, registered: true, lastSeen: nil),
                AgentStatusDTO(id: "grok", name: "Grok CLI", installed: false, authenticated: false, authStatus: .unknown, fixCommand: nil, registered: false, lastSeen: nil),
                AgentStatusDTO(id: "agy", name: "Antigravity", installed: false, authenticated: false, authStatus: .unknown, fixCommand: nil, registered: false, lastSeen: nil)
            ]
        }
        return hub
    }

    @MainActor
    public static func renderFullWindows(to fullDir: URL) -> [URL] {
        try? FileManager.default.createDirectory(at: fullDir, withIntermediateDirectories: true)
        var fullGenerated: [URL] = []
        
        let client = BridgeClient()
        let populatedProjectStore = makeMockProjectStore(empty: false)
        let emptyProjectStore = makeMockProjectStore(empty: true)
        
        let liveStream = HubStreamBridge()
        liveStream.isConnected = true
        liveStream.lastHeartbeat = Date()

        let reconnectingStream = HubStreamBridge()
        reconnectingStream.isConnected = false
        reconnectingStream.lastHeartbeat = Date().addingTimeInterval(-15)

        let offlineStream = HubStreamBridge()
        offlineStream.isConnected = false
        offlineStream.lastHeartbeat = nil
        
        let fullWindowItems: [(String, AnyView, CGSize)] = [
            // Hub Tabs (Populated)
            ("01-hub-timeline-populated", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .timeline), eventStream: liveStream)), CGSize(width: 920, height: 600)),
            ("02-hub-timeline-empty", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .timeline, empty: true), eventStream: liveStream)), CGSize(width: 920, height: 600)),
            ("03-hub-claims-tab-populated", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .claims), eventStream: liveStream)), CGSize(width: 920, height: 600)),
            ("04-hub-claims-tab-empty", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .claims, empty: true), eventStream: liveStream)), CGSize(width: 920, height: 600)),
            ("05-hub-issues-tab-populated", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .issues), eventStream: liveStream)), CGSize(width: 920, height: 600)),
            ("06-hub-issues-tab-empty", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .issues, empty: true), eventStream: liveStream)), CGSize(width: 920, height: 600)),
            ("07-hub-approvals-tab-populated", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .approvals), eventStream: liveStream)), CGSize(width: 920, height: 600)),
            ("08-hub-approvals-tab-empty", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .approvals, empty: true), eventStream: liveStream)), CGSize(width: 920, height: 600)),
            ("09-hub-agents-tab", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .agents), eventStream: liveStream)), CGSize(width: 920, height: 600)),
            ("10-hub-goal-tab-populated", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .goal), eventStream: liveStream)), CGSize(width: 920, height: 600)),
            ("11-hub-goal-tab-empty", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .goal, empty: true), eventStream: liveStream)), CGSize(width: 920, height: 600)),
            
            // Connection States
            ("12-hub-connection-live", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .timeline), eventStream: liveStream)), CGSize(width: 920, height: 600)),
            ("13-hub-connection-reconnecting", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .timeline), eventStream: reconnectingStream)), CGSize(width: 920, height: 600)),
            ("14-hub-connection-offline", AnyView(HubRootView(projectStore: populatedProjectStore, hubStore: makeMockHubStore(client: client, project: "narada", tab: .timeline), eventStream: offlineStream)), CGSize(width: 920, height: 600)),
            
            // Popover Full
            ("15-popover-populated", AnyView(HubView(store: populatedProjectStore)), CGSize(width: 440, height: 580)),
            ("16-popover-empty", AnyView(HubView(store: emptyProjectStore)), CGSize(width: 440, height: 580)),
            
            // Settings Tabs
            ("17-settings-general", AnyView(SettingsRootView(projectStore: populatedProjectStore, tabState: {
                let s = SettingsTabState()
                s.current = .general
                return s
            }())), CGSize(width: 620, height: 500)),
            ("18-settings-storage", AnyView(SettingsRootView(projectStore: populatedProjectStore, tabState: {
                let s = SettingsTabState()
                s.current = .storage
                return s
            }())), CGSize(width: 620, height: 500)),
            ("19-settings-integrations", AnyView(SettingsRootView(projectStore: populatedProjectStore, tabState: {
                let s = SettingsTabState()
                s.current = .integrations
                return s
            }())), CGSize(width: 620, height: 500)),
            ("20-settings-agents", AnyView(SettingsRootView(projectStore: populatedProjectStore, tabState: {
                let s = SettingsTabState()
                s.current = .agents
                return s
            }())), CGSize(width: 620, height: 500)),
            ("21-settings-security", AnyView(SettingsRootView(projectStore: populatedProjectStore, tabState: {
                let s = SettingsTabState()
                s.current = .security
                return s
            }())), CGSize(width: 620, height: 500)),
            
            // First-run checklist full view
            ("22-first-run-checklist", AnyView(HubView(store: emptyProjectStore)), CGSize(width: 920, height: 600))
        ]
        
        for (name, view, size) in fullWindowItems {
            for scheme in [ColorScheme.light, ColorScheme.dark] {
                for scale in [CGFloat(1.0), CGFloat(2.0)] {
                    if let url = renderView(view, name: name, to: fullDir, scale: scale, colorScheme: scheme, size: size, isWindow: true) {
                        fullGenerated.append(url)
                    }
                }
            }
        }
        
        print("StateRenderer generated \(fullGenerated.count) full-window screenshot PNGs in \(fullDir.path)")
        return fullGenerated
    }

    @MainActor
    public static func renderAll(to directoryPath: String) -> [URL] {
        let fileManager = FileManager.default
        let dirURL = URL(fileURLWithPath: directoryPath)
        try? fileManager.createDirectory(at: dirURL, withIntermediateDirectories: true)
        
        var generated: [URL] = []
        
        let emptyStates: [(String, NaradaEmptyState)] = [
            ("01-first-run-checklist", .firstRunNoProjects(bridgeUp: false, agentConnected: false, firstProject: false, firstEvent: false)),
            ("02-no-projects-filter", .noProjectsMatchFilter),
            ("03-all-clear", .allClear(lastActivity: "2m ago")),
            ("04-project-no-events", .projectNoEvents),
            ("05-no-tasks", .noTasks(hasGoal: true)),
            ("06-no-issues", .noIssues),
            ("07-no-goal-check", .noGoalCheckSet),
            ("08-bridge-down", .bridgeDown),
            ("09-bridge-auth-failed", .bridgeAuthFailed),
            ("10-store-integrity-failed", .storeIntegrityFailed),
            ("11-export-dir-missing", .exportDirMissing),
            ("12-notifications-denied", .notificationsDenied),
            ("13-executor-not-ready", .executorNotReady(commandHint: "claude /login")),
            ("14-loading-skeleton", .loadingSkeleton)
        ]
        
        for (name, state) in emptyStates {
            let view = StateView(state: state, onPrimaryAction: {}, onStepAction: { _ in })
            for scheme in [ColorScheme.light, ColorScheme.dark] {
                for scale in [CGFloat(1.0), CGFloat(2.0)] {
                    if let url = renderView(view, name: name, to: dirURL, scale: scale, colorScheme: scheme) {
                        generated.append(url)
                    }
                }
            }
        }
        
        let connectionStates: [(String, HubConnectionStatus)] = [
            ("flow-connection-pill-live", .live(heartbeatAge: 2)),
            ("flow-connection-pill-reconnecting", .reconnecting),
            ("flow-connection-pill-down", .down)
        ]
        for (name, status) in connectionStates {
            let view = ConnectionPillPreview(status: status)
            for scheme in [ColorScheme.light, ColorScheme.dark] {
                for scale in [CGFloat(1.0), CGFloat(2.0)] {
                    if let url = renderView(view, name: name, to: dirURL, scale: scale, colorScheme: scheme) {
                        generated.append(url)
                    }
                }
            }
        }
        
        let flowViews: [(String, AnyView)] = [
            ("flow-dispatch-idle", AnyView(DispatchIdlePreview())),
            ("flow-dispatch-running", AnyView(DispatchRunningPreview())),
            ("flow-dispatch-failed", AnyView(DispatchFailedPreview())),
            ("flow-approval-card", AnyView(ApprovalCardPreview())),
            ("flow-agents-matrix", AnyView(AgentsStatusPreview())),
            ("flow-settings-storage", AnyView(SettingsStoragePreview()))
        ]
        
        for (name, view) in flowViews {
            for scheme in [ColorScheme.light, ColorScheme.dark] {
                for scale in [CGFloat(1.0), CGFloat(2.0)] {
                    if let url = renderView(view, name: name, to: dirURL, scale: scale, colorScheme: scheme) {
                        generated.append(url)
                    }
                }
            }
        }

        // Render full window screenshots into <directoryPath>/full
        let fullDir = dirURL.appendingPathComponent("full")
        let fullScreenshots = renderFullWindows(to: fullDir)
        generated.append(contentsOf: fullScreenshots)
        
        print("StateRenderer generated \(generated.count) total screenshot PNGs in \(dirURL.path)")
        return generated
    }
}
