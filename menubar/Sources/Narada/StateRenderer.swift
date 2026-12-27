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
                Text("Not logged in")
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

struct DispatchDisabledPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Dispatch: Claude Code")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("Not logged in")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(NaradaTheme.blocked)
            }
            Text("Claude Code is not logged in. Complete authentication in your terminal to enable autonomous dispatch.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("Dispatch") {}
                    .buttonStyle(NaradaActionStyle(kind: .primary))
                    .disabled(true)
                Button("Login: claude /login") {}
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

struct RenderableHubSidebar: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore

    private var filteredProjects: [ProjectItem] {
        projectStore.projects.sorted { p1, p2 in
            let a1 = projectStore.needsAttentionEffective(p1)
            let a2 = projectStore.needsAttentionEffective(p2)
            if a1 != a2 { return a1 && !a2 }
            return p1.name.localizedCaseInsensitiveCompare(p2.name) == .orderedAscending
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Text("PROJECTS (\(projectStore.projects.count))")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                let attentionCount = projectStore.projects.filter { projectStore.needsAttentionEffective($0) }.count
                if attentionCount > 0 {
                    AttentionBadge(count: attentionCount)
                }
                Spacer()
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NaradaTheme.accent)
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 8)

            // Search filter bar
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text("Filter projects…")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary.opacity(0.7))
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(Color.primary.opacity(0.04)))
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            // Projects List
            if filteredProjects.isEmpty {
                VStack(spacing: 8) {
                    Text("No projects tracked")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(filteredProjects) { project in
                        let isSelected = hubStore.selectedProject == project.name
                        let needsAttn = projectStore.needsAttentionEffective(project)
                        HStack(spacing: 8) {
                            Circle()
                                .fill(needsAttn ? project.railColor : Color.clear)
                                .frame(width: 7, height: 7)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(project.name)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                    .lineLimit(1)
                                if needsAttn {
                                    Text("Needs attention")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(NaradaTheme.body)
                                        .lineLimit(1)
                                }
                                if !project.activeFocus.isEmpty {
                                    Text(project.activeFocus)
                                        .font(NaradaType.meta)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                                .fill(isSelected ? NaradaTheme.accent.opacity(0.12) : Color.clear)
                        )
                    }
                }
                .padding(.horizontal, 6)
                Spacer()
            }

            Divider()

            // Footer
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11))
                    Text("Settings")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.secondary)

                Spacer()

                Image(systemName: "folder")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .background(Color.primary.opacity(0.02))
    }
}

struct RenderableTimelineTab: View {
    let events: [StoreEvent]
    var highlightedEventId: Int? = nil

    var body: some View {
        if events.isEmpty {
            StateView(state: .projectNoEvents, onPrimaryAction: {})
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(events) { event in
                    HStack(alignment: .top, spacing: 10) {
                        Circle()
                            .fill(colorFor(type: event.type))
                            .frame(width: 6, height: 6)
                            .padding(.top, 5)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.summary)
                                .font(.system(size: 12))
                                .lineLimit(3)
                            HStack(spacing: 6) {
                                Text(event.actor)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Text("·")
                                    .foregroundStyle(.secondary)
                                Text(relativeStamp(event.ts))
                                    .font(NaradaType.meta)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(
                        highlightedEventId == event.id
                            ? NaradaTheme.accent.opacity(0.10)
                            : Color.clear
                    )
                }
            }
        }
    }

    private func colorFor(type: String) -> Color {
        switch type {
        case "issue_opened": return NaradaTheme.blocked
        case "issue_closed": return NaradaTheme.success
        case "claim", "claimed": return NaradaTheme.accent
        case "goal_check": return NaradaTheme.review
        default: return NaradaTheme.statusIdle
        }
    }
}

struct RenderableClaimsTab: View {
    @ObservedObject var hubStore: HubStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tasks (\(hubStore.tasks.count))")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                    Text("Add Task")
                }
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(Color.primary.opacity(0.06)))
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if hubStore.tasks.isEmpty {
                StateView(state: .noTasks(hasGoal: hubStore.lastGoalCheck != nil)) {}
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(hubStore.tasks) { task in
                        HStack(alignment: .center, spacing: 10) {
                            Image(systemName: task.status == "done" ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 14))
                                .foregroundStyle(task.status == "done" ? NaradaTheme.success : .secondary)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(task.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .strikethrough(task.status == "done", color: .secondary)
                                    .foregroundStyle(task.status == "done" ? .secondary : Color.primary)
                                    .lineLimit(2)
                                HStack(spacing: 6) {
                                    Text(task.status.capitalized)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    if let owner = task.claimOwner {
                                        Text("· \(owner)")
                                            .font(NaradaType.meta)
                                            .foregroundStyle(.secondary)
                                    }
                                    if let until = task.claimUntil {
                                        LeaseCountdownText(claimUntil: until, prefix: "· ")
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                    }
                }
            }
        }
    }

    private func urgencyColor(_ tier: LeaseCountdownFormatter.UrgencyTier) -> Color {
        switch tier {
        case .expired: return NaradaTheme.blocked
        case .warning: return NaradaTheme.planning
        case .normal: return .secondary
        }
    }
}

struct RenderableIssuesTab: View {
    let issues: [IssueDTO]

    var body: some View {
        if issues.isEmpty {
            StateView(state: .noIssues)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(issues) { issue in
                    HStack(alignment: .top, spacing: 10) {
                        Circle()
                            .fill(color(for: issue.severity))
                            .frame(width: 6, height: 6)
                            .padding(.top, 5)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(issue.title)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(2)
                            Text("\(issue.severity.capitalized) · \(issue.status.capitalized)")
                                .font(NaradaType.meta)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                }
            }
        }
    }

    private func color(for severity: String) -> Color {
        switch severity {
        case "error": return NaradaTheme.blocked
        case "warn": return NaradaTheme.planning
        default: return NaradaTheme.statusIdle
        }
    }
}

struct RenderableApprovalsTab: View {
    @ObservedObject var hubStore: HubStore

    var body: some View {
        if hubStore.approvals.isEmpty {
            StateView(state: .allClear(lastActivity: nil))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(hubStore.approvals) { approval in
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(approval.summary)
                                .font(.system(size: 12, weight: .semibold))
                            HStack(spacing: 6) {
                                Text(approval.agent)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                if let expires = approval.expiresAt {
                                    TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                                        Text("· expires \(LeaseFormatter.countdown(claimUntil: expires, now: timeline.date))")
                                            .font(NaradaType.meta)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        Spacer(minLength: 8)
                        ActionButton(
                            title: "Approve",
                            systemName: "checkmark.shield",
                            kind: .primary
                        ) {}
                        ActionButton(
                            title: "Deny",
                            systemName: "xmark.shield",
                            kind: .secondary
                        ) {}
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
            }
            .padding(.vertical, 8)
        }
    }
}

struct RenderableDispatchSection: View {
    @ObservedObject var hubStore: HubStore

    var nextTaskTitle: String {
        if let openTask = hubStore.tasks.first(where: { $0.status == "open" || $0.status == "claimed" }) {
            return openTask.title
        }
        return "No open task (supervisor will plan next task)"
    }

    var executorStatus: AgentStatusDTO? {
        hubStore.agents.first { $0.id == hubStore.selectedExecutor.rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Text(hubStore.selectedExecutor.label)
                        .font(.system(size: 11, weight: .medium))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(Color.primary.opacity(0.06)))

                if let status = executorStatus {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(status.authStatus == .yes ? NaradaTheme.success : (status.authStatus == .no ? NaradaTheme.blocked : NaradaTheme.planning))
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                        Text(status.authStatus == .yes ? "Auth Ready" : (status.authStatus == .no ? "Not logged in" : "Auth Unknown"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(status.authStatus == .no ? NaradaTheme.blocked : Color.secondary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(Color.primary.opacity(0.04)))
                }

                Text(nextTaskTitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                let isDispatchEnabled = (executorStatus?.authStatus == .yes)
                HStack(spacing: 5) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11))
                    Text("Dispatch")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isDispatchEnabled ? Color.white : Color.primary.opacity(0.35))
                .padding(.horizontal, 12)
                .frame(height: NaradaTheme.buttonHeight)
                .background(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm).fill(isDispatchEnabled ? NaradaTheme.accent : Color.primary.opacity(0.06)))
            }

            if let status = executorStatus, status.authStatus == .no {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(NaradaTheme.blocked)
                    Text("\(status.name) is not logged in: run \(status.fixCommand ?? "\(status.id) /login")")
                        .font(.system(size: 11))
                        .foregroundStyle(NaradaTheme.blocked)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

struct RenderableActivityTab: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    GoalTab(hubStore: hubStore, event: hubStore.lastGoalCheck)
                    RenderableClaimsTab(hubStore: hubStore)
                    RenderableTimelineTab(
                        events: hubStore.events,
                        highlightedEventId: hubStore.highlightedEventId
                    )
                }
                .padding(.vertical, 6)
            }
            Divider()
            RenderableDispatchSection(hubStore: hubStore)
        }
    }
}

struct RenderableAttentionTab: View {
    @ObservedObject var hubStore: HubStore

    var body: some View {
        let pending = hubStore.approvals.filter { $0.status == "pending" || $0.status.isEmpty }
        let open = hubStore.issues.filter { $0.status == "open" }

        if pending.isEmpty && open.isEmpty {
            StateView(state: .allClear)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                if !pending.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(NaradaTheme.accent)
                            Text("Pending Approvals (\(pending.count))")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                        }
                        .padding(.horizontal, 16)

                        RenderableApprovalsTab(hubStore: hubStore)
                    }
                }
                if !open.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(NaradaTheme.planning)
                            Text("Open Issues (\(open.count))")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                        }
                        .padding(.horizontal, 16)

                        RenderableIssuesTab(issues: hubStore.issues)
                    }
                }
            }
            .padding(.vertical, 12)
        }
    }
}

struct RenderableSystemTab: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            AgentsTab(hubStore: hubStore, projectStore: projectStore)
            Divider().padding(.horizontal, 16)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("MCP Audit Log")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                }
                .padding(.horizontal, 16)
                AuditTab(entries: hubStore.auditEntries, renderable: true)
            }
            Divider().padding(.horizontal, 16)
            SettingsTab(hubStore: hubStore)
        }
        .padding(.vertical, 12)
    }
}

struct RenderableHubDetail: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @ObservedObject var eventStream: HubStreamBridge

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(alignment: .center, spacing: 10) {
                Text(hubStore.selectedProject ?? "No project selected")
                    .font(.system(size: 15, weight: .semibold))
                    .tracking(-0.2)

                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)

                Spacer()

                ConnectionPill(status: eventStream.status)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 6)

            // Elevated Tab Bar
            HubTabBar(selectedTab: $hubStore.selectedTab, hubStore: hubStore)

            Divider()

            // Tab Content
            Group {
                switch hubStore.selectedTab {
                case .activity:
                    RenderableActivityTab(hubStore: hubStore, projectStore: projectStore)
                case .attention:
                    RenderableAttentionTab(hubStore: hubStore)
                case .overview:
                    OwnerOverviewTab(hubStore: hubStore, preset: .loading, scrollable: false)
                case .capacity:
                    CapacityTabView(preset: CapacityCopy.screenshotFixture, scrollable: false, now: CapacityCopy.screenshotNow, reduceMotion: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct RenderableHubRootView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var hubStore: HubStore
    @ObservedObject var eventStream: HubStreamBridge

    var body: some View {
        HStack(spacing: 0) {
            RenderableHubSidebar(projectStore: projectStore, hubStore: hubStore)
                .frame(width: 250)
            
            Divider()
            
            RenderableHubDetail(projectStore: projectStore, hubStore: hubStore, eventStream: eventStream)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 920, height: 600)
    }
}

public enum StateRenderer {
    @MainActor
    public static func renderCapacityTab(to path: String) -> URL? {
        let view = CapacityTabView(
            preset: CapacityCopy.screenshotFixture,
            scrollable: false,
            now: CapacityCopy.screenshotNow,
            reduceMotion: true
        )
        .environment(\.colorScheme, .dark)
        .frame(width: 700, height: 560, alignment: .topLeading)
        .background(NaradaTheme.canvas)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let nsImage = renderer.nsImage,
              let tiffData = nsImage.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            return nil
        }
        let fileURL = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try pngData.write(to: fileURL)
            print("StateRenderer wrote \(fileURL.path)")
            return fileURL
        } catch {
            print("Failed to write \(fileURL.path): \(error)")
            return nil
        }
    }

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
                    .background(colorScheme == .dark ? Color(hex: 0x1E1E1E) : Color(hex: 0xFDFDFD))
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
        let hub = HubStore(client: client, polling: false)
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
            let now = Date()
            func ago(_ s: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(-s)) }
            hub.auditEntries = [
                AuditEntryDTO(id: 6, ts: ago(40), transport: "stdio", tool: "narada_post_event", project: project, actor: "codex", ok: true, errorCode: nil, durationMs: 4, bytesIn: 310, bytesOut: 38),
                AuditEntryDTO(id: 5, ts: ago(95), transport: "stdio", tool: "narada_unclaim", project: project, actor: "codex", ok: false, errorCode: "tool_error", durationMs: 2, bytesIn: 140, bytesOut: 96),
                AuditEntryDTO(id: 4, ts: ago(160), transport: "stdio", tool: "narada_heartbeat", project: project, actor: "codex", ok: true, errorCode: nil, durationMs: 3, bytesIn: 120, bytesOut: 74),
                AuditEntryDTO(id: 3, ts: ago(900), transport: "http", tool: "narada_get_handoff", project: project, actor: "claude", ok: true, errorCode: nil, durationMs: 9, bytesIn: 60, bytesOut: 2210),
                AuditEntryDTO(id: 2, ts: ago(1800), transport: "http", tool: "POST /api/progress", project: project, actor: nil, ok: true, errorCode: nil, durationMs: 12, bytesIn: 420, bytesOut: 30),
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
            hub.auditEntries = []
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
        
        let liveStream = HubStreamBridge(polling: false)
        liveStream.overrideStatus = .live(heartbeatAge: 2)

        let reconnectingStream = HubStreamBridge(polling: false)
        reconnectingStream.overrideStatus = .reconnecting

        let offlineStream = HubStreamBridge(polling: false)
        offlineStream.overrideStatus = .down
        
        typealias ViewFactory = () -> AnyView
        
        let fullWindowItems: [(String, ViewFactory, CGSize)] = [
            // Hub Tabs (Populated)
            ("01-hub-timeline-populated", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .timeline)
                hub.highlightedEventId = 201
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),
            
            ("02-hub-timeline-empty", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .timeline, empty: true)
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),
            
            ("03-hub-claims-tab-populated", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .claims)
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),
            
            ("04-hub-claims-tab-empty", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .claims, empty: true)
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),
            
            ("05-hub-issues-tab-populated", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .issues)
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),
            
            ("06-hub-issues-tab-empty", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .issues, empty: true)
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),
            
            ("07-hub-approvals-tab-populated", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .approvals)
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),
            
            ("08-hub-approvals-tab-empty", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .approvals, empty: true)
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),
            
            ("09-hub-agents-tab", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .agents)
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),
            
            ("10-hub-goal-tab-populated", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .goal)
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),
            
            ("11-hub-goal-tab-empty", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .goal, empty: true)
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),

            ("11a-hub-audit-tab-populated", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .audit)
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),

            ("11b-hub-audit-tab-empty", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .audit, empty: true)
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),

            ("11c-hub-settings-tab", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .settings)
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),
            
            // Connection States
            ("12-hub-connection-live", {
                let hub = makeMockHubStore(client: client, project: "agent-bus", tab: .timeline)
                hub.highlightedEventId = nil
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: liveStream))
            }, CGSize(width: 920, height: 600)),
            
            ("13-hub-connection-reconnecting", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .timeline)
                hub.highlightedEventId = nil
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: reconnectingStream))
            }, CGSize(width: 920, height: 600)),
            
            ("14-hub-connection-offline", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .timeline)
                hub.highlightedEventId = nil
                return AnyView(RenderableHubRootView(projectStore: populatedProjectStore, hubStore: hub, eventStream: offlineStream))
            }, CGSize(width: 920, height: 600)),
            
            // Popover Full
            ("15-popover-populated", { AnyView(HubView(store: populatedProjectStore)) }, CGSize(width: 440, height: 580)),
            ("16-popover-empty", { AnyView(HubView(store: emptyProjectStore)) }, CGSize(width: 440, height: 580)),
            
            // Settings Tabs
            ("17-settings-general", { AnyView(SettingsRootView(projectStore: populatedProjectStore, tabState: {
                let s = SettingsTabState()
                s.current = .general
                return s
            }())) }, CGSize(width: 620, height: 500)),
            
            ("18-settings-storage", { AnyView(SettingsRootView(projectStore: populatedProjectStore, tabState: {
                let s = SettingsTabState()
                s.current = .storage
                return s
            }())) }, CGSize(width: 620, height: 500)),
            
            ("19-settings-integrations", { AnyView(SettingsRootView(projectStore: populatedProjectStore, tabState: {
                let s = SettingsTabState()
                s.current = .integrations
                return s
            }())) }, CGSize(width: 620, height: 500)),
            
            ("20-settings-agents", { AnyView(SettingsRootView(projectStore: populatedProjectStore, tabState: {
                let s = SettingsTabState()
                s.current = .agents
                return s
            }())) }, CGSize(width: 620, height: 500)),
            
            ("21-settings-security", { AnyView(SettingsRootView(projectStore: populatedProjectStore, tabState: {
                let s = SettingsTabState()
                s.current = .security
                return s
            }())) }, CGSize(width: 620, height: 500)),
            
            ("23-hub-overview-loaded", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .overview)
                return AnyView(OwnerOverviewTab(hubStore: hub, preset: .loaded(OwnerViewDTO(
                project: "narada",
                tokens: .init(ready: true, rows: [
                    .init(agent: "Claude Code", sessions: 2, withEdit: 1, fresh: 77_478, total: 1_149_167, exact: true),
                    .init(agent: "Codex", sessions: 12, withEdit: 10, fresh: 61_586, total: 682_386, exact: true),
                    .init(agent: "Grok", sessions: 1, withEdit: 1, fresh: 1_321_797, total: 15_471_429, exact: false),
                ]),
                brief: .init(tokens: 342, budget: 2000),
                assignments: [
                    .init(id: "a_1", from: "Claude Code", to: "Codex", goal: "Add the export button to the project page", state: "pending", result: ""),
                    .init(id: "a_2", from: "Claude Code", to: "Grok", goal: "Write the install guide", state: "done", result: "Guide written and checked against the installer."),
                    .init(id: "a_3", from: "Claude Code", to: "Codex", goal: "Rename the settings screen", state: "declined", result: "Conflicts with the owner's brand rules."),
                ],
                lastReported: [
                    .init(agent: "Codex", summary: "Finished the export button and ran the tests.", ts: "2026-11-16T09:00:00Z"),
                    .init(agent: "Grok", summary: "Install guide is done.", ts: "2026-11-16T08:30:00Z"),
                ]
            )), scrollable: false).background(NaradaTheme.canvas))
            }, CGSize(width: 700, height: 760)),
            ("24-hub-overview-empty", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .overview)
                return AnyView(OwnerOverviewTab(hubStore: hub, preset: .loaded(OwnerViewDTO(project: "narada", tokens: .init(ready: true, rows: []), brief: nil, assignments: [], lastReported: [])), scrollable: false).background(NaradaTheme.canvas))
            }, CGSize(width: 700, height: 560)),
            ("25-hub-overview-loading", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .overview)
                return AnyView(OwnerOverviewTab(hubStore: hub, preset: .loading, scrollable: false).background(NaradaTheme.canvas))
            }, CGSize(width: 700, height: 200)),
            ("26-hub-overview-error", {
                let hub = makeMockHubStore(client: client, project: "narada", tab: .overview)
                return AnyView(OwnerOverviewTab(hubStore: hub, preset: .failed, scrollable: false).background(NaradaTheme.canvas))
            }, CGSize(width: 700, height: 200)),

            // First-run checklist full view
            ("22-first-run-checklist", { AnyView(HubView(store: emptyProjectStore)) }, CGSize(width: 920, height: 600))
        ]
        
        for (name, factory, size) in fullWindowItems {
            for scheme in [ColorScheme.light, ColorScheme.dark] {
                for scale in [CGFloat(1.0), CGFloat(2.0)] {
                    let view = factory()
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
            ("02b-no-active-projects", .noActiveProjects),
            ("02c-no-completed-projects", .noCompletedProjects),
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
            ("flow-dispatch-disabled", AnyView(DispatchDisabledPreview())),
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

    @MainActor
    public static func renderPolish(to directoryPath: String) -> [URL] {
        let dirURL = URL(fileURLWithPath: directoryPath)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        var out: [URL] = []

        let client = BridgeClient()
        let projects = makeMockProjectStore(empty: false)
        projects.projects = [
            ProjectItem(
                id: "maya",
                name: "Maya",
                status: .inProgress,
                lastAgent: "Antigravity",
                lastUpdated: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-300)),
                activeFocus: "Reworked interface on one design system",
                handoffTarget: "Claude Code",
                staleHandoff: false
            ),
            ProjectItem(
                id: "narada",
                name: "Narada",
                status: .needsReview,
                lastAgent: "Claude Code",
                lastUpdated: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-120)),
                activeFocus: "Refining Hub window chrome, command palette, and cues",
                handoffTarget: "Codex",
                staleHandoff: true,
                pendingApprovalId: "appr-001"
            ),
            ProjectItem(
                id: "subsume",
                name: "Subsume",
                status: .inProgress,
                lastAgent: "Codex",
                lastUpdated: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-2400)),
                activeFocus: "Bookshelf jump index and Phosphor icon pass",
                handoffTarget: nil,
                staleHandoff: false
            ),
        ]
        let stream = HubStreamBridge(polling: false)
        stream.overrideStatus = .live(heartbeatAge: 2)

        func save<V: View>(_ name: String, width: CGFloat, height: CGFloat, _ view: V) {
            let rendered = view
                .environment(\.colorScheme, .dark)
                .environment(\.naradaHubChrome, name != "popover")
                .frame(width: width, height: height)
                .background(NaradaTheme.canvas)
            let renderer = ImageRenderer(content: rendered)
            renderer.scale = 2
            guard let img = renderer.nsImage,
                  let tiff = img.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let data = rep.representation(using: .png, properties: [:]) else {
                return
            }
            let url = dirURL.appendingPathComponent("\(name).png")
            if (try? data.write(to: url)) != nil {
                out.append(url)
                print("renderPolish wrote \(url.path)")
            }
        }

        // 1. Popover
        save("popover", width: NaradaTheme.popoverWidth, height: NaradaTheme.popoverHeight, HubView(store: projects))

        // 2. Hub - Activity tab (with unconfigured goal check + active claim + floating dock)
        let hubAct = makeMockHubStore(client: client, project: "Narada", tab: .activity)
        save("hub-activity", width: 1040, height: 680, HubRootView(projectStore: projects, hubStore: hubAct, eventStream: stream))

        // 3. Hub - Attention tab (approval with risky diff cue)
        let hubAttn = makeMockHubStore(client: client, project: "Narada", tab: .attention)
        hubAttn.approvals = [
            ApprovalDTO(
                id: "appr-001",
                project: "Narada",
                agent: "Codex",
                summary: "Run cleanup script and force-push feature branch",
                status: "pending",
                expiresAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(420)),
                diff: """
                @@ -14,3 +14,4 @@
                 git status -s
                -git push origin feat/ui-polish
                +git push --force origin feat/ui-polish
                +# triggers remote CI rebuild
                """
            )
        ]
        save("hub-attention", width: 1040, height: 680, HubRootView(projectStore: projects, hubStore: hubAttn, eventStream: stream))

        // 4. Hub - Overview tab (hero readout + quiet sections)
        let hubOv = makeMockHubStore(client: client, project: "Narada", tab: .overview)
        let ovDTO = OwnerViewDTO(
            project: "Narada",
            tokens: .init(ready: true, rows: [
                .init(agent: "Claude Code", sessions: 4, withEdit: 3, fresh: 48_210, total: 642_100, exact: true),
                .init(agent: "Codex", sessions: 12, withEdit: 10, fresh: 61_586, total: 682_386, exact: true),
                .init(agent: "Grok", sessions: 2, withEdit: 2, fresh: 92_400, total: 1_240_000, exact: false),
            ]),
            brief: .init(tokens: 342, budget: 2000),
            assignments: [
                .init(id: "a_1", from: "Claude Code", to: "Codex", goal: "Wire floating toast dismiss timer", state: "picked_up", result: ""),
                .init(id: "a_2", from: "Codex", to: "Antigravity", goal: "Audit dark-surface contrast ratios", state: "done", result: "All text tokens clear 5.0:1."),
            ],
            lastReported: [
                .init(agent: "Claude Code", summary: "Built continuous squircle tokens and Phosphor vector icons.", ts: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-900))),
                .init(agent: "Codex", summary: "Verified Swift unit suite green.", ts: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3600))),
            ]
        )
        save("hub-overview", width: 790, height: 640, OwnerOverviewTab(hubStore: hubOv, preset: .loaded(ovDTO), scrollable: false))

        // 5. Hub - Capacity tab (recommended routing + gauge bars + neat annotations)
        save("hub-capacity", width: 790, height: 620, CapacityTabView(preset: CapacityCopy.screenshotFixture, scrollable: false, now: CapacityCopy.screenshotNow, reduceMotion: true))

        // 6. Hub - Command Palette overlay
        let hubCmd = makeMockHubStore(client: client, project: "Narada", tab: .activity)
        hubCmd.isCommandPaletteOpen = true
        save("hub-command-palette", width: 1040, height: 680, HubRootView(projectStore: projects, hubStore: hubCmd, eventStream: stream))

        // 7. Settings General (including Interface Sound section)
        let sTab = SettingsTabState()
        sTab.current = .general
        save("settings-general", width: 640, height: 520, SettingsRootView(projectStore: projects, tabState: sTab))

        return out
    }

    /// Captures real AppKit-hosted screenshots (ScrollView, TextField, Menu, Glass all render natively)
    /// across every Narada surface in Dark (and key Light) mode for direct upload to Google Stitch.
    @MainActor
    public static func renderStitchExport(to directoryPath: String) -> [URL] {
        let dirURL = URL(fileURLWithPath: directoryPath)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        var out: [URL] = []

        let client = BridgeClient()
        let projects = makeMockProjectStore(empty: false)
        projects.isBridgeRunning = true
        projects.projects = [
            ProjectItem(
                id: "narada",
                name: "Narada",
                status: .needsReview,
                lastAgent: "Claude Code",
                lastUpdated: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-120)),
                activeFocus: "Force-push gate pending on feat/hub-polish",
                handoffTarget: "Codex",
                staleHandoff: false,
                pendingApprovalId: "appr-001"
            ),
            ProjectItem(
                id: "maya",
                name: "Maya",
                status: .inProgress,
                lastAgent: "Antigravity",
                lastUpdated: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-420)),
                activeFocus: "White 2018 Octavia liftback model complete",
                handoffTarget: "Claude Code",
                staleHandoff: false
            ),
            ProjectItem(
                id: "subsume",
                name: "Subsume",
                status: .completed,
                lastAgent: "Codex",
                lastUpdated: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-2400)),
                activeFocus: "0.8.0: title-only recognition shipped",
                handoffTarget: nil,
                staleHandoff: false
            ),
            ProjectItem(
                id: "kshetranetra",
                name: "KshetraNetra",
                status: .blocked,
                lastAgent: "Grok",
                lastUpdated: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-10800)),
                activeFocus: "Handoff waiting 3h without pickup",
                handoffTarget: "Codex",
                staleHandoff: true
            ),
        ]

        let stream = HubStreamBridge(polling: false)
        stream.overrideStatus = .live(heartbeatAge: 2)

        func capture<V: View>(_ name: String, width: CGFloat, height: CGFloat, dark: Bool, _ view: V) {
            projects.appearanceMode = dark ? .dark : .light
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let wrapped = view
                .environment(\.colorScheme, dark ? .dark : .light)
                .environment(\.naradaHubChrome, !name.hasPrefix("popover"))
                .frame(width: width, height: height)
                .background(NaradaTheme.canvas)

            let hosting = NSHostingView(rootView: wrapped)
            hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
            hosting.appearance = appearance

            let win = NSWindow(
                contentRect: NSRect(x: -10000, y: -10000, width: width, height: height),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.appearance = appearance
            win.backgroundColor = NaradaTheme.nsCanvas
            win.contentView = hosting
            win.displayIfNeeded()
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            win.displayIfNeeded()
            hosting.layoutSubtreeIfNeeded()

            let bounds = hosting.bounds
            guard let rep = hosting.bitmapImageRepForCachingDisplay(in: bounds) else {
                win.close()
                return
            }
            hosting.cacheDisplay(in: bounds, to: rep)
            win.close()

            guard let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.86]) else { return }
            let url = dirURL.appendingPathComponent("\(name).jpg")
            if (try? jpg.write(to: url)) != nil {
                out.append(url)
                print("renderStitchExport wrote \(url.path) (\(jpg.count) bytes)")
            }
        }

        let now = Date()
        let iso = ISO8601DateFormatter()
        let richEvents: [StoreEvent] = [
            StoreEvent(id: 101, ts: iso.string(from: now.addingTimeInterval(-120)), project: "Narada", actor: "codex", type: "approval_requested", summary: "Requested approval: git push --force origin feat/hub-polish", payload: nil),
            StoreEvent(id: 102, ts: iso.string(from: now.addingTimeInterval(-660)), project: "Narada", actor: "claude-code", type: "goal_check", summary: "132/132 Swift tests passed and check_design.py green", payload: .object(["passed": .bool(true), "exitCode": .number(0)])),
            StoreEvent(id: 103, ts: iso.string(from: now.addingTimeInterval(-1400)), project: "Narada", actor: "claude-code", type: "claimed", summary: "Claimed t_8a4f2c (TTL 900s)", payload: nil),
            StoreEvent(id: 104, ts: iso.string(from: now.addingTimeInterval(-2400)), project: "Maya", actor: "antigravity", type: "progress", summary: "Painted 3D Octavia liftback white to match owner vehicle", payload: nil),
            StoreEvent(id: 105, ts: iso.string(from: now.addingTimeInterval(-4200)), project: "Subsume", actor: "codex", type: "progress", summary: "Shipped 0.8.0: title-only recognition", payload: nil),
            StoreEvent(id: 106, ts: iso.string(from: now.addingTimeInterval(-10800)), project: "KshetraNetra", actor: "grok", type: "handoff", summary: "Handed off turn resolution polish to codex", payload: .object(["to": .string("codex")])),
        ]
        let sampleApproval = ApprovalDTO(
            id: "appr-001",
            project: "Narada",
            agent: "codex",
            summary: "Force-push feat/hub-polish to origin",
            status: "pending",
            expiresAt: iso.string(from: now.addingTimeInterval(412)),
            diff: "@@ -12,4 +12,5 @@ scripts/publish.sh\n swift test --package-path menubar\n-git push origin feat/hub-polish\n+git push --force origin feat/hub-polish\n+echo \"CI rebuild triggered\""
        )
        let sampleTasks: [TaskDTO] = [
            TaskDTO(id: "t_8a4f2c", project: "Narada", title: "Render final Hub Retina screenshots", status: "claimed", claimOwner: "claude-code", claimUntil: iso.string(from: now.addingTimeInterval(272))),
            TaskDTO(id: "t_3d9e1b", project: "Narada", title: "Audit Light Mode contrast across washes", status: "open", claimOwner: nil, claimUntil: nil),
        ]

        func makeHub(section: HubNavSection = .projects, tab: HubWorkspaceTab = .activity, settings: Bool = false, settingsTab: AppSettingsTab = .general) -> HubStore {
            let h = HubStore(client: client, polling: false)
            h.selectedProject = "Narada"
            h.navSection = section
            h.selectedWorkspaceTab = tab
            switch tab {
            case .activity: h.selectedTab = .activity
            case .attention: h.selectedTab = .attention
            case .story, .memory: h.selectedTab = .overview
            case .capacity: h.selectedTab = .capacity
            case .live, .recipes, .usage, .settings: break
            }
            h.isShowingSettings = settings
            h.selectedSettingsTab = settingsTab
            h.events = richEvents.filter { $0.project == "Narada" }
            h.globalEvents = richEvents
            h.tasks = sampleTasks
            h.approvals = [sampleApproval]
            h.gitStatus = GitRepoStatus(
                connected: true,
                repoPath: NaradaPaths.repoRoot,
                remoteURL: "https://github.com/harshabalakrishnan/narada.git",
                githubSlug: "harshabalakrishnan/narada",
                branch: "chore/context-audit-ablation",
                dirtyCount: 3,
                ahead: 2,
                behind: 0,
                lastSyncedAt: now.addingTimeInterval(-300),
                commits: [
                    GitCommitEntry(hash: "f60a5f4abc", shortHash: "f60a5f4", subject: "Apply Stitch Obsidian/Ice Blue & Cobalt Light redesign", author: "Harsha", dateISO: iso.string(from: now.addingTimeInterval(-1800)), pushed: false),
                    GitCommitEntry(hash: "8ec14b4def", shortHash: "8ec14b4", subject: "Add local ProjectMetaStore and GitRepoService", author: "Harsha", dateISO: iso.string(from: now.addingTimeInterval(-5400)), pushed: false),
                    GitCommitEntry(hash: "67f2ccfab1", shortHash: "67f2ccf", subject: "Phosphor icons and check_design.py verification", author: "Harsha", dateISO: iso.string(from: now.addingTimeInterval(-14400)), pushed: true),
                ],
                error: nil
            )
            return h
        }

        // Capture full Dark suite (Stitch v2) + key Light mirrors
        capture("popover-dark", width: NaradaTheme.popoverWidth, height: NaradaTheme.popoverHeight, dark: true, HubView(store: projects))
        capture("hub-live-dark", width: 1280, height: 800, dark: true, HubRootView(projectStore: projects, hubStore: makeHub(tab: .live), eventStream: stream))
        capture("hub-attention-dark", width: 1280, height: 800, dark: true, HubRootView(projectStore: projects, hubStore: makeHub(tab: .attention), eventStream: stream))
        capture("hub-activity-dark", width: 1280, height: 800, dark: true, HubRootView(projectStore: projects, hubStore: makeHub(tab: .activity), eventStream: stream))
        capture("hub-story-dark", width: 1280, height: 800, dark: true, HubRootView(projectStore: projects, hubStore: makeHub(tab: .story), eventStream: stream))
        capture("hub-recipes-dark", width: 1280, height: 800, dark: true, HubRootView(projectStore: projects, hubStore: makeHub(tab: .recipes), eventStream: stream))
        capture("hub-memory-dark", width: 1280, height: 800, dark: true, HubRootView(projectStore: projects, hubStore: makeHub(tab: .memory), eventStream: stream))
        capture("hub-usage-dark", width: 1280, height: 800, dark: true, HubRootView(projectStore: projects, hubStore: makeHub(tab: .usage), eventStream: stream))
        capture("hub-capacity-dark", width: 1280, height: 800, dark: true, HubRootView(projectStore: projects, hubStore: makeHub(tab: .capacity), eventStream: stream))
        capture("hub-settings-github-dark", width: 1280, height: 800, dark: true, HubRootView(projectStore: projects, hubStore: makeHub(tab: .settings), eventStream: stream))
        capture("digest-dark", width: 1280, height: 800, dark: true, HubRootView(projectStore: projects, hubStore: makeHub(section: .digest), eventStream: stream))
        capture("resonance-map-dark", width: 1280, height: 800, dark: true, ResonanceMapView(projectStore: projects, hubStore: makeHub(section: .digest)))
        capture("app-settings-shortcuts-dark", width: 1280, height: 800, dark: true, HubRootView(projectStore: projects, hubStore: makeHub(settings: true, settingsTab: .shortcuts), eventStream: stream))
        capture("app-settings-bridge-dark", width: 1280, height: 800, dark: true, HubRootView(projectStore: projects, hubStore: makeHub(settings: true, settingsTab: .security), eventStream: stream))
        capture("welcome-wizard-dark", width: 680, height: 540, dark: true, WelcomeWizardSheet(projectStore: projects, hubStore: makeHub()))

        // Key Light mirrors (verify parchment Kartal icon + Crisp Cobalt!)
        capture("popover-light", width: NaradaTheme.popoverWidth, height: NaradaTheme.popoverHeight, dark: false, HubView(store: projects))
        capture("hub-live-light", width: 1280, height: 800, dark: false, HubRootView(projectStore: projects, hubStore: makeHub(tab: .live), eventStream: stream))
        capture("digest-light", width: 1280, height: 800, dark: false, HubRootView(projectStore: projects, hubStore: makeHub(section: .digest), eventStream: stream))
        capture("app-settings-bridge-light", width: 1280, height: 800, dark: false, HubRootView(projectStore: projects, hubStore: makeHub(settings: true, settingsTab: .security), eventStream: stream))

        return out
    }
}
