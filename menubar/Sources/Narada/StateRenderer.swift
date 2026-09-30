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
                Button("Reveal in Finder") {}
                    .buttonStyle(NaradaActionStyle(kind: .secondary))
            }
            Text("Narada stores canonical state in a local SQLite database. Markdown documents are an optional projection.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}

public enum StateRenderer {
    @MainActor
    public static func renderView<V: View>(_ view: V, name: String, to dir: URL, scale: CGFloat, colorScheme: ColorScheme) -> URL? {
        let themedView = view
            .environment(\.colorScheme, colorScheme)
            .background(colorScheme == .dark ? Color(hex: 0x1E1E1E) : Color(hex: 0xFFFFFF))
            .frame(width: 540)
            .padding(16)
        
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
        
        print("StateRenderer generated \(generated.count) screenshot PNGs in \(dirURL.path)")
        return generated
    }
}
