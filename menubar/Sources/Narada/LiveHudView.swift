import AppKit
import SwiftUI

// MARK: - Live Game HUD & Fog of War Project Map (Google Stitch v2)
// Strictly read-only, in-memory presentation derived exclusively from real
// HubStore / ProjectStore / local repo data. Zero fabricated sessions or text.

struct LiveHudView: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore

    @State private var showHookStates = false
    @State private var expandedSessionIds: Set<String> = []
    @State private var hasSeededExpanded = false
    @State private var repoEntries: [RepoMapEntry] = []
    @State private var scannedRepoPath: String? = nil
    @State private var agentsViewOnline = false
    @State private var copiedGrokTrust = false

    private enum HudTab: String, CaseIterable {
        case live = "Live HUD"
        case hooks = "Hook states"
    }

    private var currentProject: ProjectItem? {
        guard let name = hubStore.selectedProject else { return nil }
        return projectStore.projects.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    private var activeSessions: [LiveHudSession] {
        buildSessions()
    }

    private var activeRepoPath: String? {
        if let gitPath = hubStore.gitStatus?.repoPath, !gitPath.isEmpty {
            return gitPath
        }
        return scannedRepoPath
    }

    private var headerSubtitle: String {
        let count = activeSessions.count
        if count == 0 {
            return "Live Game HUD · Not live"
        }
        return count == 1 ? "Live Game HUD · 1 session" : "Live Game HUD · \(count) sessions"
    }

    private var waitingCount: Int {
        activeSessions.filter { $0.isWaitingOnYou }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            hudHeaderRow
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                .padding(.vertical, 14)
                .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(NaradaTheme.canvas)

            NaradaHairline(subtle: false)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 20) {
                    if showHookStates {
                        hookStatesPanel
                    } else {
                        privacyBanner

                        if activeSessions.isEmpty {
                            notLiveEmptyState
                            hookStatesGrid
                        } else {
                            ForEach(activeSessions) { session in
                                LiveHudSessionCard(
                                    session: session,
                                    repoEntries: mergedRepoEntries(for: session),
                                    repoPath: activeRepoPath,
                                    hideLiveText: hubStore.hideLiveText,
                                    isExpanded: isSessionExpanded(session),
                                    onToggleExpand: { toggleExpanded(session.id) },
                                    onReviewGate: {
                                        NaradaSound.shared.play(.select)
                                        hubStore.selectWorkspaceTab(.attention)
                                    },
                                    onOpenTerminal: {
                                        openTerminal(repoPath: activeRepoPath)
                                    }
                                )
                            }
                        }

                        recentSessionFooter
                    }
                }
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                .padding(.vertical, 22)
                .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(NaradaTheme.canvas)
        .onAppear {
            syncDefaultExpansion()
            refreshRepoEntriesIfNeeded()
            probeAgentsView()
        }
        .onChange(of: hubStore.selectedProject) { _, _ in
            hasSeededExpanded = false
            expandedSessionIds.removeAll()
            scannedRepoPath = nil
            repoEntries = []
            syncDefaultExpansion()
            refreshRepoEntriesIfNeeded()
        }
        .onChange(of: hubStore.gitStatus?.repoPath) { _, _ in
            refreshRepoEntriesIfNeeded()
        }
        .onChange(of: hubStore.events.count) { _, _ in
            refreshRepoEntriesIfNeeded()
        }
        .onChange(of: hubStore.liveSessions.map(\.session_id)) { _, _ in
            syncDefaultExpansion()
        }
        .onChange(of: activeSessions.map(\.id)) { _, _ in
            syncDefaultExpansion()
        }
    }

    // MARK: - Header Row

    private var hudHeaderRow: some View {
        HStack(alignment: .center, spacing: 14) {
            HStack(spacing: 10) {
                BreathingStatusDot(
                    color: waitingCount > 0 ? NaradaTheme.warning : (activeSessions.isEmpty ? NaradaTheme.muted : NaradaTheme.success),
                    isLive: !activeSessions.isEmpty
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("Live")
                            .font(NaradaType.windowTitle)
                            .tracking(NaradaType.windowTitleTracking)
                            .foregroundStyle(NaradaTheme.ink)

                        if waitingCount > 0 {
                            Text("\(waitingCount) waiting")
                                .font(NaradaType.monoSmall)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.warning)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .fill(NaradaTheme.warning.opacity(0.12))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .strokeBorder(NaradaTheme.warning.opacity(0.32), lineWidth: 1)
                                )
                        } else if !activeSessions.isEmpty {
                            Text("\(activeSessions.count) active")
                                .font(NaradaType.monoSmall)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.success)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .fill(NaradaTheme.success.opacity(0.12))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .strokeBorder(NaradaTheme.success.opacity(0.30), lineWidth: 1)
                                )
                        } else {
                            Text("Not live")
                                .font(NaradaType.monoSmall)
                                .foregroundStyle(NaradaTheme.muted)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .fill(NaradaTheme.canvasSoft)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                                )
                        }
                    }

                    Text(headerSubtitle)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 12)

            // 1-click Hide text pill switch for screen sharing
            Toggle(isOn: $hubStore.hideLiveText) {
                HStack(spacing: 5) {
                    NaradaIcon(hubStore.hideLiveText ? .eyeSlash : .eye, size: NaradaIconSize.small)
                        .foregroundStyle(hubStore.hideLiveText ? NaradaTheme.accent : NaradaTheme.muted)
                    Text("Hide text")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(hubStore.hideLiveText ? NaradaTheme.ink : NaradaTheme.body)
                }
            }
            .toggleStyle(NaradaSwitchToggleStyle())
            .help("Blur in-memory prompt & thinking text for screen sharing")
            .onChange(of: hubStore.hideLiveText) { _, newValue in
                NaradaSound.shared.play(.toggle)
                UserDefaults.standard.set(newValue, forKey: "narada.hideLiveText")
            }

            // View state switcher (Live HUD / Hook states) matching LiveHud.html
            HStack(spacing: 2) {
                hudModeButton(title: HudTab.live.rawValue, selected: !showHookStates) {
                    withAnimation(Motion.glide) { showHookStates = false }
                }
                hudModeButton(title: HudTab.hooks.rawValue, selected: showHookStates) {
                    withAnimation(Motion.glide) { showHookStates = true }
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(NaradaTheme.canvasCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
            )
        }
    }

    private func hudModeButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            NaradaSound.shared.play(.select)
            action()
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(selected ? NaradaTheme.ink : NaradaTheme.muted)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                        .fill(selected ? NaradaTheme.canvasSoft : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                        .strokeBorder(selected ? NaradaTheme.accentBorder : Color.clear, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - R7 Privacy Banner

    private var privacyBanner: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.muted)
                    .frame(width: 6, height: 6)
                Text("In memory only · never stored in SQLite, logs, or backups (last 500 events/session, 30m TTL)")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(NaradaTheme.body)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(hubStore.hideLiveText ? "Text hidden · Read-only HUD" : "R7 · Read-only HUD")
                .font(NaradaType.mono)
                .monospacedDigit()
                .foregroundStyle(hubStore.hideLiveText ? NaradaTheme.accent : NaradaTheme.muted)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusChrome,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: false
        )
    }

    // MARK: - Calm "Not Live" Empty State

    private var notLiveEmptyState: some View {
        VStack(spacing: 14) {
            KartalHarmonicEmblem(size: 46, tint: NaradaTheme.accent)

            HarmonicWaveStrip(height: 22, tint: NaradaTheme.accent)
                .frame(maxWidth: 260)

            VStack(spacing: 5) {
                Text("Not live")
                    .font(.system(size: 15, weight: .semibold))
                    .tracking(-0.2)
                    .foregroundStyle(NaradaTheme.ink)

                Text(notLiveDescription)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(NaradaTheme.body)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                Button {
                    NaradaSound.shared.play(.select)
                    hubStore.selectWorkspaceTab(.activity)
                } label: {
                    HStack(spacing: 6) {
                        NaradaIcon(.pulse, size: NaradaIconSize.small)
                        Text("Open Activity")
                            .font(NaradaType.chrome)
                        NaradaKeycap(label: "⌘3")
                    }
                    .padding(.horizontal, 12)
                    .frame(height: NaradaTheme.buttonHeight)
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))
                .environment(\.naradaHubChrome, true)

                Button {
                    NaradaSound.shared.play(.select)
                    hubStore.showSettings(tab: .security)
                } label: {
                    HStack(spacing: 6) {
                        NaradaIcon(.shieldCheck, size: NaradaIconSize.small)
                        Text("Local sync & Security")
                            .font(NaradaType.chrome)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: NaradaTheme.buttonHeight)
                }
                .buttonStyle(NaradaActionStyle(kind: .ghost))
                .environment(\.naradaHubChrome, true)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 30)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }

    private var notLiveDescription: String {
        if let project = hubStore.selectedProject {
            return "No agent is currently running, holding a lease, or waiting on your approval for \(project). Hook events appear here in memory the moment a tool runs."
        }
        return "Select a project to inspect live agent activity, plans, and directory coverage."
    }

    // MARK: - Hook States & Honest Gap Cards

    private var hookStatesPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            grokTrustCard
            hookStatesGrid
        }
    }

    private var grokTrustCard: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(NaradaTheme.warning)
                        .frame(width: 7, height: 7)
                    Text("Grok CLI · Folder trust required")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(NaradaTheme.ink)
                    Text("not live")
                        .font(NaradaType.monoSmall)
                        .foregroundStyle(NaradaTheme.warning)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.warning.opacity(0.12))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.warning.opacity(0.32), lineWidth: 1)
                        )
                }

                Text("Grok hooks only execute inside trusted folders. Run `/hooks-trust` or launch with `--trust` in this repository.")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(NaradaTheme.body)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            Button {
                NSPasteboard.copyText("/hooks-trust")
                NaradaSound.shared.play(.copy)
                withAnimation(Motion.micro) { copiedGrokTrust = true }
                hubStore.showToast("Copied /hooks-trust", tone: .success)
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_600_000_000)
                    withAnimation(Motion.micro) { copiedGrokTrust = false }
                }
            } label: {
                HStack(spacing: 5) {
                    NaradaIcon(copiedGrokTrust ? .check : .copy, size: NaradaIconSize.small)
                    Text(copiedGrokTrust ? "Copied" : "Copy command")
                        .font(NaradaType.chrome)
                }
                .padding(.horizontal, 12)
                .frame(height: NaradaTheme.buttonHeight)
            }
            .buttonStyle(NaradaActionStyle(kind: .secondary))
            .environment(\.naradaHubChrome, true)
        }
        .padding(16)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.warning.opacity(0.32),
            litTop: true
        )
    }

    private var hookStatesGrid: some View {
        let claudeStatus = hubStore.agents.first { $0.id.lowercased().contains("claude") }
        let bridgePort = NaradaPaths.bridgePort
        return HStack(alignment: .top, spacing: 12) {
            // Card 1: Claude Code / Agent Hooks
            hookInfoCard(
                eyebrow: "Claude Code",
                title: claudeStatus?.registered == true ? "Hooks connected" : "Hooks not installed",
                detail: claudeStatus?.registered == true
                    ? "MCP & lifecycle hooks registered for local live telemetry."
                    : "Register hooks in ~/.claude/settings.json to stream PreToolUse & Stop events.",
                accentText: "Open Bridge & Doctor →",
                statusColor: claudeStatus?.registered == true ? NaradaTheme.success : NaradaTheme.muted,
                action: {
                    hubStore.showSettings(tab: .security)
                }
            )

            // Card 2: Local Bridge
            hookInfoCard(
                eyebrow: "Local Bridge",
                title: projectStore.isBridgeRunning
                    ? "Bridge online (127.0.0.1:\(bridgePort))"
                    : "Bridge offline (127.0.0.1:\(bridgePort))",
                detail: projectStore.isBridgeRunning
                    ? "Loopback HTTP + SSE stream active. Events stay local to this Mac."
                    : "Hooks drop silently within 200ms with exit 0 so your terminal never blocks.",
                monoNote: "Zero-token hook rule",
                statusColor: projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.warning,
                action: nil
            )

            // Card 3: Grok CLI Trust Reminder (compact in empty state)
            hookInfoCard(
                eyebrow: "Grok CLI",
                title: "Trusted folder check",
                detail: "Grok only runs hooks inside trusted repositories. Run /hooks-trust once per repo.",
                accentText: "Copy /hooks-trust",
                statusColor: NaradaTheme.warning,
                action: {
                    NSPasteboard.copyText("/hooks-trust")
                    NaradaSound.shared.play(.copy)
                    hubStore.showToast("Copied /hooks-trust", tone: .success)
                }
            )
        }
    }

    private func hookInfoCard(
        eyebrow: String,
        title: String,
        detail: String,
        monoNote: String? = nil,
        accentText: String? = nil,
        statusColor: Color,
        action: (() -> Void)?
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
                Text(eyebrow)
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)
            }

            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(NaradaTheme.ink)
                .lineLimit(2)

            Text(detail)
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(NaradaTheme.body)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if let action, let accentText {
                Button {
                    NaradaSound.shared.play(.select)
                    action()
                } label: {
                    Text(accentText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(NaradaTheme.accent)
                }
                .buttonStyle(.plain)
            } else if let monoNote {
                Text(monoNote)
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.muted)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }

    // MARK: - Recent / Done Session Footer

    @ViewBuilder
    private var recentSessionFooter: some View {
        let lastEvent = hubStore.events.first
        let editedCount = repoEntries.filter { $0.state == .edited }.count
        let statusLabel: String = {
            if let lastEvent, lastEvent.type == "done" { return "Done" }
            if let proj = currentProject { return proj.status.label }
            return "Idle"
        }()
        let lastActor: String = lastEvent?.actor ?? currentProject?.lastAgent ?? "—"
        let lastStamp: String = lastEvent.map { NaradaTimeFormat.human($0.ts) } ?? (currentProject.map { NaradaTimeFormat.human($0.lastUpdated) } ?? "—")
        let hasPlan = hubStore.events.contains { !extractPlanItems(from: $0.payload).isEmpty }

        HStack(spacing: 14) {
            HStack(spacing: 10) {
                Circle()
                    .fill(statusLabel == "Done" ? NaradaTheme.success : NaradaTheme.muted)
                    .frame(width: 7, height: 7)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(lastActor)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(1)
                        Text("·")
                            .foregroundStyle(NaradaTheme.muted)
                        Text(statusLabel)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(statusLabel == "Done" ? NaradaTheme.success : NaradaTheme.body)
                            .lineLimit(1)
                        Text("·")
                            .foregroundStyle(NaradaTheme.muted)
                        Text(editedCount > 0 ? "\(editedCount) dirs edited · \(lastStamp)" : lastStamp)
                            .font(NaradaType.mono)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.body)
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)

                    HStack(spacing: 6) {
                        if let summary = lastEvent?.summary, !summary.isEmpty {
                            Text(summary)
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(NaradaTheme.body)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        } else {
                            Text("No recent events recorded yet for this project.")
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(NaradaTheme.muted)
                                .lineLimit(1)
                        }
                        if !hasPlan {
                            Text("· plan not reported")
                                .font(NaradaType.mono)
                                .foregroundStyle(NaradaTheme.muted)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
                .layoutPriority(1)
            }

            Spacer(minLength: 10)

            HStack(spacing: 10) {
                if agentsViewOnline, let url = URL(string: "http://127.0.0.1:8080") {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        HStack(spacing: 4) {
                            Text("AgentsView (8080)")
                                .font(NaradaType.mono)
                            NaradaIcon(.arrowUpRight, size: 11)
                        }
                        .foregroundStyle(NaradaTheme.muted)
                    }
                    .buttonStyle(.plain)
                    .help("Open local AgentsView in browser")
                } else {
                    Text("AgentsView offline (8080)")
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .help("AgentsView not running: showing Narada's records only")
                }

                Button {
                    NaradaSound.shared.play(.select)
                    hubStore.selectWorkspaceTab(.story)
                } label: {
                    HStack(spacing: 5) {
                        NaradaIcon(.clockCounterClockwise, size: NaradaIconSize.small)
                        Text("View Story")
                            .font(NaradaType.chrome)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: NaradaTheme.buttonHeight)
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))
                .environment(\.naradaHubChrome, true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }

    // MARK: - Data Derivation (100% Honest, Zero Fabrication)

    private func buildSessions() -> [LiveHudSession] {
        guard let projectName = hubStore.selectedProject else { return [] }
        let now = Date()
        var sessionsByAgent: [String: LiveHudSession] = [:]

        // 0. Real in-memory Live View sessions from GET /api/live (R1, R7)
        for live in hubStore.liveSessions {
            let key = live.agent.lowercased()
            let started = LeaseFormatter.parse(live.started_ts) ?? parseTimestamp(live.started_ts)
            let steps: [PlanStepItem] = (live.plan?.items ?? []).enumerated().map { idx, item in
                let st: PlanStepItem.Status = {
                    if item.state == "done" { return .done }
                    if item.state == "in_progress" { return .active }
                    return .pending
                }()
                return PlanStepItem(id: "live-\(live.session_id)-\(idx)", title: item.text, status: st, model: live.model)
            }
            let summary: String = {
                if live.waiting {
                    return "Waiting\(live.tool.map { " · \($0)" } ?? "")"
                }
                if live.failed {
                    return "Failed\(live.tool.map { " · \($0)" } ?? "")"
                }
                if let tool = live.tool, let target = live.target {
                    return "\(tool) · \(target)"
                }
                if let tool = live.tool { return tool }
                if live.ended { return "Session ended" }
                return live.last_kind.replacingOccurrences(of: "_", with: " ")
            }()
            sessionsByAgent[key] = LiveHudSession(
                id: "live-\(live.session_id)",
                agentName: live.agent,
                projectName: live.project ?? projectName,
                model: live.model,
                startedAt: started,
                isWaitingOnYou: live.waiting,
                isFailed: live.failed,
                isEnded: live.ended,
                nowSummary: summary,
                planItems: steps,
                askedText: live.prompt,
                thinkingText: live.thinking,
                seenPaths: live.seen_paths,
                editedPaths: live.edited_paths,
                approvalId: nil
            )
        }

        // 1. Pending approvals for this project (highest urgency: WAITING ON YOU)
        let pendingApprovals = hubStore.approvals.filter {
            $0.status == "pending" && ($0.project.isEmpty || $0.project.caseInsensitiveCompare(projectName) == .orderedSame)
        }
        for approval in pendingApprovals {
            let key = approval.agent.lowercased()
            let started = approval.ts.flatMap { LeaseFormatter.parse($0) ?? parseTimestamp($0) }
            let existing = sessionsByAgent[key]
            sessionsByAgent[key] = LiveHudSession(
                id: "approval-\(approval.id)",
                agentName: approval.agent,
                projectName: projectName,
                model: existing?.model,
                startedAt: started ?? existing?.startedAt,
                isWaitingOnYou: true,
                isFailed: existing?.isFailed ?? false,
                isEnded: false,
                nowSummary: "Gate · \(approval.summary)",
                planItems: existing?.planItems ?? [],
                askedText: existing?.askedText,
                thinkingText: existing?.thinkingText,
                seenPaths: existing?.seenPaths ?? [],
                editedPaths: existing?.editedPaths ?? [],
                approvalId: approval.id
            )
        }

        // 2. Active (non-expired) claimed tasks
        let claimedTasks = hubStore.tasks.filter { task in
            guard task.status == "claimed" else { return false }
            if let until = task.claimUntil, LeaseFormatter.isExpired(claimUntil: until, now: now) {
                return false
            }
            return true
        }
        for task in claimedTasks {
            let owner = (task.claimOwner?.isEmpty == false ? task.claimOwner! : (currentProject?.lastAgent ?? "agent"))
            let key = owner.lowercased()
            if var existing = sessionsByAgent[key] {
                if existing.nowSummary.isEmpty {
                    existing.nowSummary = task.title
                }
                sessionsByAgent[key] = existing
            } else {
                sessionsByAgent[key] = LiveHudSession(
                    id: "task-\(task.id)",
                    agentName: owner,
                    projectName: projectName,
                    model: nil,
                    startedAt: nil,
                    isWaitingOnYou: false,
                    isFailed: false,
                    isEnded: false,
                    nowSummary: task.title,
                    planItems: [],
                    askedText: nil,
                    thinkingText: nil,
                    seenPaths: [],
                    editedPaths: [],
                    approvalId: nil
                )
            }
        }

        // 3. Running executor in ProjectStore or active HubStore dispatch
        let isRunning = currentProject.map { projectStore.isExecutorRunning(for: $0) } ?? hubStore.isDispatching
        if isRunning {
            let execName = hubStore.selectedExecutor.label
            let key = execName.lowercased()
            let start = projectStore.executorStartTimes[projectName] ?? hubStore.dispatchStartTime
            let activity = projectStore.executorActivities[projectName]
                ?? hubStore.dispatchCurrentActivity
                ?? "Running next step…"

            if var existing = sessionsByAgent[key] {
                existing.startedAt = existing.startedAt ?? start
                if !existing.isWaitingOnYou {
                    existing.nowSummary = activity
                }
                sessionsByAgent[key] = existing
            } else if sessionsByAgent.isEmpty || sessionsByAgent.values.allSatisfy({ $0.isWaitingOnYou }) {
                sessionsByAgent[key] = LiveHudSession(
                    id: "exec-\(projectName)",
                    agentName: execName,
                    projectName: projectName,
                    model: nil,
                    startedAt: start,
                    isWaitingOnYou: false,
                    isFailed: false,
                    isEnded: false,
                    nowSummary: activity,
                    planItems: [],
                    askedText: nil,
                    thinkingText: nil,
                    seenPaths: [],
                    editedPaths: [],
                    approvalId: nil
                )
            }
        }

        // 4. Enrich every active session ONLY with real facts present in hubStore.events payloads
        var enriched: [LiveHudSession] = []
        for var session in sessionsByAgent.values {
            let matchingEvents = hubStore.events.filter { ev in
                let a = ev.actor.lowercased()
                let s = session.agentName.lowercased()
                return a == s || a.contains(s) || s.contains(a)
            }
            let candidates = matchingEvents.isEmpty ? hubStore.events : matchingEvents

            if session.startedAt == nil, let oldestRecent = candidates.last?.ts {
                session.startedAt = LeaseFormatter.parse(oldestRecent) ?? parseTimestamp(oldestRecent)
            }
            var foundTool = false
            for ev in candidates {
                if session.model == nil {
                    session.model = extractStringField(from: ev.payload, keys: ["model", "model_name", "modelName"])
                }
                if session.planItems.isEmpty {
                    let parsed = extractPlanItems(from: ev.payload)
                    if !parsed.isEmpty {
                        session.planItems = parsed
                    }
                }
                if session.askedText == nil {
                    session.askedText = extractStringField(from: ev.payload, keys: ["prompt", "asked", "user_prompt", "userPrompt"])
                }
                if session.thinkingText == nil {
                    session.thinkingText = extractStringField(from: ev.payload, keys: ["thinking", "reasoning", "thought"])
                }
                if !foundTool, !session.isWaitingOnYou, let tool = extractToolTarget(from: ev) {
                    session.nowSummary = tool
                    foundTool = true
                }
            }
            enriched.append(session)
        }

        // Sort waiting on you first, then newest/alphabetical
        return enriched.sorted { lhs, rhs in
            if lhs.isWaitingOnYou != rhs.isWaitingOnYou { return lhs.isWaitingOnYou }
            return lhs.agentName.localizedCaseInsensitiveCompare(rhs.agentName) == .orderedAscending
        }
    }

    private func mergedRepoEntries(for session: LiveHudSession) -> [RepoMapEntry] {
        let seen = session.seenPaths.map { $0.lowercased() }
        let edited = session.editedPaths.map { $0.lowercased() }
        guard !seen.isEmpty || !edited.isEmpty else { return repoEntries }

        if repoEntries.isEmpty {
            var map: [String: (reads: Int, writes: Int, isDir: Bool)] = [:]
            for path in seen {
                let top = path.split(separator: "/").first.map(String.init) ?? path
                let key = top.isEmpty ? path : top
                var cur = map[key] ?? (0, 0, path.contains("/"))
                cur.reads += 1
                map[key] = cur
            }
            for path in edited {
                let top = path.split(separator: "/").first.map(String.init) ?? path
                let key = top.isEmpty ? path : top
                var cur = map[key] ?? (0, 0, path.contains("/"))
                cur.writes += 1
                map[key] = cur
            }
            return map.keys.sorted().prefix(9).map { key in
                let info = map[key]!
                let state: FogState = info.writes > 0 ? .edited : .seen
                return RepoMapEntry(
                    name: info.isDir ? "\(key)/" : key,
                    isDirectory: info.isDir,
                    state: state,
                    reads: info.reads,
                    writes: info.writes
                )
            }
        }

        return repoEntries.map { entry in
            let needle = entry.name.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
            let extraWrites = edited.filter {
                $0 == needle || $0.hasPrefix(needle + "/") || $0.contains("/" + needle + "/") || $0.hasSuffix("/" + needle)
            }.count
            let extraReads = seen.filter {
                $0 == needle || $0.hasPrefix(needle + "/") || $0.contains("/" + needle + "/") || $0.hasSuffix("/" + needle)
            }.count
            let writes = max(entry.writes, extraWrites)
            let reads = max(entry.reads, extraReads)
            let state: FogState = writes > 0 ? .edited : (reads > 0 ? .seen : .unseen)
            return RepoMapEntry(name: entry.name, isDirectory: entry.isDirectory, state: state, reads: reads, writes: writes)
        }
    }

    private func isSessionExpanded(_ session: LiveHudSession) -> Bool {
        expandedSessionIds.contains(session.id)
    }

    private func toggleExpanded(_ id: String) {
        withAnimation(Motion.animation(.state)) {
            if expandedSessionIds.contains(id) {
                expandedSessionIds.remove(id)
            } else {
                expandedSessionIds.insert(id)
            }
        }
    }

    private func syncDefaultExpansion() {
        let sessions = activeSessions
        guard !sessions.isEmpty else { return }
        if !hasSeededExpanded {
            hasSeededExpanded = true
            expandedSessionIds.insert(sessions[0].id)
        }
    }

    private func refreshRepoEntriesIfNeeded() {
        guard let project = hubStore.selectedProject else {
            repoEntries = []
            scannedRepoPath = nil
            return
        }
        let knownPath = hubStore.gitStatus?.repoPath
        let overridePath = hubStore.metaStore.load(project: project).repoPath
        let signals: [EventPathSignal] = hubStore.events.map { ev in
            EventPathSignal(
                typeLower: ev.type.lowercased(),
                summaryLower: ev.summary.lowercased(),
                pathsLower: Self.extractEventPaths(ev).map { $0.lowercased() }
            )
        }

        Task.detached(priority: .utility) {
            let resolvedPath = knownPath ?? GitRepoService.detectRepoPath(project: project, overridePath: overridePath)
            guard let path = resolvedPath else {
                await MainActor.run {
                    if hubStore.selectedProject == project {
                        scannedRepoPath = nil
                        repoEntries = []
                    }
                }
                return
            }
            let entries = Self.scanTopLevelEntries(repoPath: path, signals: signals)
            await MainActor.run {
                if hubStore.selectedProject == project {
                    scannedRepoPath = path
                    repoEntries = entries
                }
            }
        }
    }

    private struct EventPathSignal: Sendable {
        let typeLower: String
        let summaryLower: String
        let pathsLower: [String]
    }

    private nonisolated static func scanTopLevelEntries(repoPath: String, signals: [EventPathSignal]) -> [RepoMapEntry] {
        let fm = FileManager.default
        guard let rawNames = try? fm.contentsOfDirectory(atPath: repoPath) else { return [] }
        let skip: Set<String> = [".git", "node_modules", ".build", ".DS_Store", ".swiftpm", "dist", "DerivedData"]

        var entries: [(name: String, isDir: Bool)] = []
        for name in rawNames {
            if name.hasPrefix(".") || skip.contains(name) { continue }
            var isDir: ObjCBool = false
            let full = "\(repoPath)/\(name)"
            guard fm.fileExists(atPath: full, isDirectory: &isDir) else { continue }
            entries.append((name: name, isDir: isDir.boolValue))
        }
        entries.sort { lhs, rhs in
            if lhs.isDir != rhs.isDir { return lhs.isDir }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        let capped = Array(entries.prefix(9))

        return capped.map { entry in
            var reads = 0
            var writes = 0
            let needle = entry.name.lowercased()
            for signal in signals {
                let matches = signal.pathsLower.contains { pl in
                    pl == needle || pl.hasPrefix(needle + "/") || pl.contains("/" + needle + "/") || pl.hasSuffix("/" + needle)
                } || signal.summaryLower.contains(needle + "/") || signal.summaryLower.contains(" " + needle)
                guard matches else { continue }
                let t = signal.typeLower
                if t.contains("write") || t.contains("edit") || t.contains("artifact") || t.contains("patch") || t.contains("commit") || t == "done" {
                    writes += 1
                } else {
                    reads += 1
                }
            }
            let state: FogState = writes > 0 ? .edited : (reads > 0 ? .seen : .unseen)
            return RepoMapEntry(
                name: entry.isDir ? "\(entry.name)/" : entry.name,
                isDirectory: entry.isDir,
                state: state,
                reads: reads,
                writes: writes
            )
        }
    }

    private static func extractEventPaths(_ event: StoreEvent) -> [String] {
        var found: [String] = []
        if let payload = event.payload {
            for key in ["path", "file_path", "filePath", "target", "file"] {
                if let s = payload[key]?.stringValue, !s.isEmpty {
                    found.append(s)
                }
            }
            if case .array(let arr) = payload["files"] {
                for item in arr {
                    if let s = item.stringValue, !s.isEmpty { found.append(s) }
                }
            }
        }
        return found
    }

    private func probeAgentsView() {
        guard let url = URL(string: "http://127.0.0.1:8080") else { return }
        Task.detached(priority: .utility) {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 0.4
            let session = URLSession(configuration: config)
            var req = URLRequest(url: url)
            req.httpMethod = "HEAD"
            req.timeoutInterval = 0.4
            let reachable: Bool
            if let (_, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200..<500).contains(http.statusCode) {
                reachable = true
            } else {
                reachable = false
            }
            await MainActor.run {
                agentsViewOnline = reachable
            }
        }
    }

    private func openTerminal(repoPath: String?) {
        NaradaSound.shared.play(.select)
        if let repoPath, !repoPath.isEmpty {
            let cmd = "cd \"\(repoPath)\""
            NSPasteboard.copyText(cmd)
            hubStore.showToast("Copied \(cmd)", tone: .neutral)
        }
        let terminalBundles = ["com.googlecode.iterm2", "com.apple.Terminal"]
        for bundleId in terminalBundles {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first {
                app.activate(options: [.activateAllWindows])
                return
            }
        }
        if let repoPath, !repoPath.isEmpty, let termURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
            let cfg = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open([URL(fileURLWithPath: repoPath)], withApplicationAt: termURL, configuration: cfg) { _, _ in }
        }
    }
}

// MARK: - Live Session Card

private struct LiveHudSessionCard: View {
    let session: LiveHudSession
    let repoEntries: [RepoMapEntry]
    let repoPath: String?
    let hideLiveText: Bool
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onReviewGate: () -> Void
    let onOpenTerminal: () -> Void

    private var editedCount: Int {
        repoEntries.filter { $0.state == .edited }.count
    }

    private var seenCount: Int {
        repoEntries.filter { $0.state == .seen }.count
    }

    private var planProgressLabel: String {
        guard !session.planItems.isEmpty else { return "plan not reported" }
        let done = session.planItems.filter { $0.status == .done }.count
        return "\(done) of \(session.planItems.count)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Card Header
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    BreathingStatusDot(
                        color: session.isWaitingOnYou ? NaradaTheme.warning : (session.isFailed ? NaradaTheme.danger : (session.isEnded ? NaradaTheme.muted : NaradaTheme.success)),
                        isLive: !session.isEnded
                    )
                    Text(session.agentName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(NaradaTheme.ink)
                        .lineLimit(1)

                    Text("·")
                        .foregroundStyle(NaradaTheme.muted)

                    Text(session.projectName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(NaradaTheme.body)
                        .lineLimit(1)

                    Text("·")
                        .foregroundStyle(NaradaTheme.muted)

                    Text(session.model ?? "model not reported")
                        .font(NaradaType.mono)
                        .foregroundStyle(session.model == nil ? NaradaTheme.muted : NaradaTheme.accent)
                        .lineLimit(1)

                    Text("·")
                        .foregroundStyle(NaradaTheme.muted)

                    TimelineView(.periodic(from: .now, by: 1.0)) { timeline in
                        Text(elapsedLabel(since: session.startedAt, now: timeline.date))
                            .font(NaradaType.mono)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.muted)
                    }
                }

                Spacer(minLength: 8)

                if session.isWaitingOnYou {
                    Text("WAITING ON YOU")
                        .font(NaradaType.monoSmall)
                        .foregroundStyle(NaradaTheme.warning)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.canvasSoft)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.warning.opacity(0.35), lineWidth: 1)
                        )

                    Button {
                        onReviewGate()
                    } label: {
                        HStack(spacing: 4) {
                            Text("Review gate")
                                .font(.system(size: 11.5, weight: .medium))
                            NaradaIcon(.arrowRight, size: 11)
                        }
                        .foregroundStyle(NaradaTheme.onAccent)
                        .padding(.horizontal, 10)
                        .frame(height: NaradaTheme.buttonHeight)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.accent)
                        )
                    }
                    .buttonStyle(TactileButtonStyle(scale: 0.97))
                } else if session.isFailed {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(NaradaTheme.danger)
                            .frame(width: 6, height: 6)
                        Text("Failed")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(NaradaTheme.danger)
                    }
                } else if session.isEnded {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(NaradaTheme.muted)
                            .frame(width: 6, height: 6)
                        Text("Ended")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(NaradaTheme.muted)
                    }
                } else {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(NaradaTheme.success)
                            .frame(width: 6, height: 6)
                        Text("Working")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(NaradaTheme.success)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(session.isWaitingOnYou ? NaradaTheme.warning.opacity(0.08) : Color.clear)

            NaradaHairline(subtle: false)

            // Concise Always-Visible Pulse Row ("Now:")
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("Now:")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(NaradaTheme.muted)
                        Text(session.nowSummary)
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    HStack(spacing: 8) {
                        Text("Plan: \(planProgressLabel)")
                            .font(.system(size: 11.5, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(session.planItems.isEmpty ? NaradaTheme.muted : NaradaTheme.body)
                        Text("·")
                            .foregroundStyle(NaradaTheme.muted)
                        Text("Scope: \(editedCount) edited · \(seenCount) seen")
                            .font(.system(size: 11.5, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.body)
                    }
                }

                Spacer(minLength: 10)

                Button(action: onOpenTerminal) {
                    HStack(spacing: 6) {
                        NaradaIcon(.terminal, size: NaradaIconSize.small)
                        Text("Open terminal")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: NaradaTheme.buttonHeight)
                }
                .buttonStyle(NaradaActionStyle(kind: .secondary))
                .environment(\.naradaHubChrome, true)
                .help(repoPath.map { "Focus terminal & copy cd \"\($0)\"" } ?? "Focus Terminal")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            NaradaHairline(subtle: false)

            // Disclosure Toggle Strip
            Button(action: onToggleExpand) {
                HStack(spacing: 8) {
                    NaradaIcon(isExpanded ? .caretDown : .caretRight, size: NaradaIconSize.small)
                        .foregroundStyle(NaradaTheme.muted)
                    Text("Inspect Live Plan, Fog of War & Reasoning")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(NaradaTheme.body)
                    Spacer(minLength: 8)
                    Text(isExpanded ? "Collapse" : "\(session.planItems.count) steps · \(repoEntries.count) entries")
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(isExpanded ? NaradaTheme.accent : NaradaTheme.muted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(NaradaTheme.canvasSoft.opacity(0.45))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                NaradaHairline(subtle: false)

                // 2-Column Game HUD Body: Plan (left) + Fog of War Project Map (right)
                HStack(alignment: .top, spacing: 20) {
                    // Left column: Plan
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Live Plan")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(NaradaTheme.body)
                            Spacer()
                            Text(planProgressLabel)
                                .font(NaradaType.mono)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.muted)
                        }

                        if session.planItems.isEmpty {
                            HStack(spacing: 8) {
                                NaradaIcon(.listChecks, size: NaradaIconSize.compact)
                                    .foregroundStyle(NaradaTheme.muted)
                                Text("plan not reported")
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .naradaSquircle(
                                cornerRadius: NaradaTheme.radiusChrome,
                                fill: NaradaTheme.canvasSoft.opacity(0.5),
                                strokeColor: NaradaTheme.adaptiveHairline,
                                litTop: false
                            )
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(session.planItems) { item in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text(item.glyph)
                                            .font(NaradaType.mono)
                                            .foregroundStyle(item.glyphColor)
                                        Text(item.title)
                                            .font(.system(size: 12, weight: item.status == .active ? .medium : .regular))
                                            .foregroundStyle(item.status == .done ? NaradaTheme.muted : (item.status == .active ? NaradaTheme.ink : NaradaTheme.body))
                                            .fixedSize(horizontal: false, vertical: true)
                                        Spacer(minLength: 4)
                                        if let stepModel = item.model {
                                            Text(stepModel)
                                                .font(NaradaType.mono)
                                                .foregroundStyle(item.status == .active ? NaradaTheme.accent : NaradaTheme.muted)
                                        }
                                    }
                                    .padding(.horizontal, item.status == .active ? 8 : 2)
                                    .padding(.vertical, item.status == .active ? 5 : 2)
                                    .background {
                                        if item.status == .active {
                                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                                .fill(NaradaTheme.canvasSoft)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                                        .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                                                )
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    // Right column: Fog of War Project Map
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Text("Fog of War · Project Map")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(NaradaTheme.body)
                            Spacer(minLength: 4)
                            legendDot(label: "not seen", color: NaradaTheme.adaptiveHairlineStrong, dashed: true)
                            legendDot(label: "seen", color: NaradaTheme.canvasSoft, dashed: false)
                            legendDot(label: "edited", color: NaradaTheme.accentSubtle, border: NaradaTheme.accentBorder, dashed: false)
                        }

                        if repoEntries.isEmpty {
                            HStack(spacing: 8) {
                                NaradaIcon(.folderOpen, size: NaradaIconSize.compact)
                                    .foregroundStyle(NaradaTheme.muted)
                                Text("Repo path not linked — link a folder in Settings to map top-level directories.")
                                    .font(.system(size: 11.5, weight: .regular))
                                    .foregroundStyle(NaradaTheme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .naradaSquircle(
                                cornerRadius: NaradaTheme.radiusChrome,
                                fill: NaradaTheme.canvasSoft.opacity(0.4),
                                strokeColor: NaradaTheme.adaptiveHairline,
                                litTop: false
                            )
                        } else {
                            LazyVGrid(columns: [
                                GridItem(.flexible(), spacing: 8),
                                GridItem(.flexible(), spacing: 8),
                                GridItem(.flexible(), spacing: 8),
                            ], spacing: 8) {
                                ForEach(repoEntries) { entry in
                                    fogTile(entry)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .padding(16)

                NaradaHairline(subtle: false)

                // In-memory text strip (masked cleanly when Hide text is ON)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text("Asked:")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(NaradaTheme.muted)
                            .frame(width: 60, alignment: .leading)
                        Text(session.askedText ?? "prompt not reported")
                            .font(.system(size: 11.5, weight: .regular))
                            .italic(session.askedText == nil)
                            .foregroundStyle(session.askedText == nil ? NaradaTheme.muted : NaradaTheme.ink)
                            .lineLimit(2)
                            .blur(radius: hideLiveText ? 5 : 0)
                            .opacity(hideLiveText ? 0.5 : 1)
                        Spacer(minLength: 4)
                        if hideLiveText {
                            HStack(spacing: 4) {
                                NaradaIcon(.lockSimple, size: 11)
                                Text("Hidden")
                                    .font(NaradaType.mono)
                            }
                            .foregroundStyle(NaradaTheme.accent)
                        }
                    }

                    HStack(spacing: 8) {
                        Text("Thinking:")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(NaradaTheme.muted)
                            .frame(width: 60, alignment: .leading)
                        Text(session.thinkingText ?? "thinking not reported")
                            .font(.system(size: 11.5, weight: .regular))
                            .italic(session.thinkingText == nil)
                            .foregroundStyle(session.thinkingText == nil ? NaradaTheme.muted : NaradaTheme.body)
                            .lineLimit(2)
                            .blur(radius: hideLiveText ? 5 : 0)
                            .opacity(hideLiveText ? 0.5 : 1)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(NaradaTheme.canvasSoft.opacity(0.45))
                .animation(Motion.animation(.micro), value: hideLiveText)
            }
        }
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.canvasCard,
            strokeColor: session.isWaitingOnYou ? NaradaTheme.warning.opacity(0.35) : NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }

    private func legendDot(label: String, color: Color, border: Color? = nil, dashed: Bool) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(dashed ? Color.clear : color)
                .frame(width: 8, height: 8)
                .overlay(
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .strokeBorder(
                            border ?? NaradaTheme.adaptiveHairlineStrong,
                            style: StrokeStyle(lineWidth: 1, dash: dashed ? [2, 1.5] : [])
                        )
                )
            Text(label)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(NaradaTheme.muted)
                .lineLimit(1)
        }
    }

    private func fogTile(_ entry: RepoMapEntry) -> some View {
        let isEdited = entry.state == .edited
        let isSeen = entry.state == .seen
        let fill: Color = isEdited ? NaradaTheme.accentSubtle : (isSeen ? NaradaTheme.canvasSoft : NaradaTheme.canvas)
        let strokeColor: Color = isEdited ? NaradaTheme.accentBorder : NaradaTheme.adaptiveHairlineStrong
        let statusText: String = isEdited ? "edited" : (isSeen ? "seen" : "not seen")
        let statusColor: Color = isEdited ? NaradaTheme.accent : NaradaTheme.muted
        let detailText: String = isEdited || isSeen
            ? "\(entry.writes) writes · \(entry.reads) reads"
            : "Untouched"

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(entry.name)
                    .font(NaradaType.mono)
                    .foregroundStyle(isEdited || isSeen ? NaradaTheme.ink : NaradaTheme.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 2)
                Text(statusText)
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }
            Text(detailText)
                .font(.system(size: 11, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(isEdited ? NaradaTheme.body : NaradaTheme.muted)
                .lineLimit(1)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .fill(fill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                .strokeBorder(
                    strokeColor,
                    style: StrokeStyle(lineWidth: 1, dash: (isEdited || isSeen) ? [] : [3, 2])
                )
        )
    }

    private func elapsedLabel(since start: Date?, now: Date) -> String {
        guard let start else { return "—" }
        let secs = max(0, Int(now.timeIntervalSince(start)))
        if secs < 60 { return "\(secs)s" }
        let mins = secs / 60
        let rem = secs % 60
        if mins < 60 { return "\(mins)m \(String(format: "%02d", rem))s" }
        return "\(mins / 60)h \(String(format: "%02d", mins % 60))m"
    }
}

// MARK: - Internal Read-Only HUD Models & Payload Parsers

private enum FogState {
    case unseen, seen, edited
}

private struct RepoMapEntry: Identifiable {
    var id: String { name }
    let name: String
    let isDirectory: Bool
    let state: FogState
    let reads: Int
    let writes: Int
}

private struct PlanStepItem: Identifiable {
    enum Status { case done, active, pending }
    let id: String
    let title: String
    let status: Status
    let model: String?

    var glyph: String {
        switch status {
        case .done: return "✓"
        case .active: return "◐"
        case .pending: return "○"
        }
    }

    var glyphColor: Color {
        switch status {
        case .done: return NaradaTheme.success
        case .active: return NaradaTheme.warning
        case .pending: return NaradaTheme.muted
        }
    }
}

private struct LiveHudSession: Identifiable {
    let id: String
    let agentName: String
    let projectName: String
    var model: String?
    var startedAt: Date?
    let isWaitingOnYou: Bool
    var isFailed: Bool = false
    var isEnded: Bool = false
    var nowSummary: String
    var planItems: [PlanStepItem]
    var askedText: String?
    var thinkingText: String?
    var seenPaths: [String] = []
    var editedPaths: [String] = []
    let approvalId: String?
}

private func extractStringField(from payload: JSONValue?, keys: [String]) -> String? {
    guard let payload else { return nil }
    for key in keys {
        if let val = payload[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !val.isEmpty {
            return val
        }
    }
    return nil
}

private func extractToolTarget(from event: StoreEvent) -> String? {
    if let tool = extractStringField(from: event.payload, keys: ["tool", "tool_name", "toolName"]) {
        if let target = extractStringField(from: event.payload, keys: ["path", "file_path", "filePath", "target", "command"]) {
            return "\(tool) · \(target)"
        }
        return tool
    }
    return nil
}

private func extractPlanItems(from payload: JSONValue?) -> [PlanStepItem] {
    guard let payload else { return [] }
    let rawArray: [JSONValue]? = {
        if case .array(let arr) = payload["todos"] { return arr }
        if case .array(let arr) = payload["plan"] { return arr }
        return nil
    }()
    guard let rawArray, !rawArray.isEmpty else { return [] }

    var items: [PlanStepItem] = []
    for (idx, item) in rawArray.enumerated() {
        let title = item["content"]?.stringValue
            ?? item["title"]?.stringValue
            ?? item["text"]?.stringValue
            ?? ""
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { continue }
        let rawStatus = (item["status"]?.stringValue ?? "pending").lowercased()
        let status: PlanStepItem.Status = {
            if rawStatus == "completed" || rawStatus == "done" { return .done }
            if rawStatus == "in_progress" || rawStatus == "active" { return .active }
            return .pending
        }()
        let model = item["model"]?.stringValue
        items.append(PlanStepItem(id: "plan-\(idx)-\(trimmed.prefix(16))", title: trimmed, status: status, model: model))
    }
    return items
}
