import AppKit
import SwiftUI

struct ProjectSettingsTabView: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore

    @State private var repoPathDraft = ""
    @State private var isEditingRepoPath = false
    @State private var expandedCommitHash: String?

    @State private var aboutDraft = ""
    @State private var productTypeDraft: NaradaProductType = .other
    @State private var metaSaveSuccess = false

    @State private var maxCyclesText = ""
    @State private var maxMinutesText = ""
    @State private var claimTTLText = ""
    @State private var selectedExecutor: DispatchExecutor = .claude
    @State private var autostartEnabled = false
    @State private var loadedProjectKey: String?
    @FocusState private var repoPathFocused: Bool
    @FocusState private var aboutFocused: Bool
    @FocusState private var focusedNumericField: String?

    private var projectName: String {
        hubStore.selectedProject ?? "Project"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerRow
                repositoryCard
                syncLedgerCard
                projectProfileCard
                supervisorSettingsCard
            }
            .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
            .padding(.vertical, 20)
            .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(NaradaTheme.canvas)
        .onAppear {
            syncDraftsFromStores()
            Task { await hubStore.refreshGitStatus() }
        }
        .onChange(of: hubStore.selectedProject) { _, _ in
            isEditingRepoPath = false
            expandedCommitHash = nil
            metaSaveSuccess = false
            syncDraftsFromStores()
            Task { await hubStore.refreshGitStatus() }
        }
        .onChange(of: hubStore.supervisorConfig) { _, newConfig in
            applySupervisorConfig(newConfig)
        }
        .onChange(of: aboutDraft) { _, _ in
            if metaSaveSuccess { metaSaveSuccess = false }
        }
        .onChange(of: productTypeDraft) { _, _ in
            if metaSaveSuccess { metaSaveSuccess = false }
        }
    }

    // MARK: - Header

    private var headerRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Project settings")
                    .font(NaradaType.windowTitle)
                    .tracking(NaradaType.windowTitleTracking)
                    .foregroundStyle(NaradaTheme.ink)
                    .accessibilityAddTraits(.isHeader)

                NaradaInfoTip(text: "Local Git connection, sync history, project profile, and local sync limits for this project.")
            }

            Text("Local sync, GitHub repository status, and project profile for \(projectName)")
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.muted)
        }
    }

    // MARK: - Repository Connection Card

    private var repositoryCard: some View {
        let status = hubStore.gitStatus
        let connected = status?.connected ?? false

        return NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard) {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                            .fill(connected ? NaradaTheme.canvasSoft : NaradaTheme.canvasSoft.opacity(0.6))
                            .frame(width: 36, height: 36)
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                                    .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                            )
                        NaradaIcon(.gitBranch, size: 16)
                            .foregroundStyle(connected ? NaradaTheme.accent : NaradaTheme.muted)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            Text(status?.githubSlug ?? status?.remoteURL ?? "Not connected")
                                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                .foregroundStyle(NaradaTheme.ink)
                                .lineLimit(1)
                                .truncationMode(.middle)

                            Text("·")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)

                            HStack(spacing: 5) {
                                Circle()
                                    .fill(connected ? NaradaTheme.success : NaradaTheme.muted)
                                    .frame(width: 6, height: 6)
                                    .accessibilityHidden(true)
                                Text(connected ? "Connected" : "Local only")
                                    .font(NaradaType.legend)
                                    .foregroundStyle(connected ? NaradaTheme.success : NaradaTheme.muted)
                                    .lineLimit(1)
                            }
                            .fixedSize()
                        }

                        if connected, let status {
                            Text(repositorySummaryLine(for: status))
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.body)
                                .lineLimit(2)

                            if let path = status.repoPath, !path.isEmpty {
                                Text(abbreviateHome(path))
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.muted)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        } else if let error = status?.error, !error.isEmpty {
                            Text(error)
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.danger)
                        } else {
                            Text("No local git repository detected automatically. Link a folder below to inspect commits and remote sync.")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: 8) {
                        if let slug = status?.githubSlug,
                           let url = URL(string: "https://github.com/\(slug)") {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                HStack(spacing: 4) {
                                    Text("GitHub")
                                        .font(NaradaType.chrome)
                                    NaradaIcon(.arrowUpRight, size: NaradaIconSize.small)
                                }
                                .padding(.horizontal, 10)
                                .frame(height: NaradaTheme.buttonHeight)
                            }
                            .buttonStyle(NaradaActionStyle(kind: .ghost))
                            .help("Open https://github.com/\(slug)")
                        }

                        Button {
                            NaradaSound.shared.play(.select)
                            isEditingRepoPath.toggle()
                            if isEditingRepoPath {
                                repoPathDraft = currentSavedRepoPath()
                                repoPathFocused = true
                            }
                        } label: {
                            HStack(spacing: 5) {
                                NaradaIcon(.pencilSimple, size: NaradaIconSize.small)
                                Text(connected ? "Path" : "Link path")
                                    .font(NaradaType.chrome)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: NaradaTheme.buttonHeight)
                        }
                        .buttonStyle(NaradaActionStyle(kind: .secondary))

                        Button {
                            NaradaSound.shared.play(.select)
                            Task { await hubStore.syncGitNow() }
                        } label: {
                            HStack(spacing: 5) {
                                NaradaIcon(.arrowsClockwise, size: NaradaIconSize.small)
                                    .rotationEffect(.degrees(hubStore.isSyncingGit && !Motion.reduce ? 360 : 0))
                                    .animation(
                                        hubStore.isSyncingGit && !Motion.reduce
                                            ? .linear(duration: 0.7).repeatForever(autoreverses: false)
                                            : .default,
                                        value: hubStore.isSyncingGit
                                    )
                                Text(hubStore.isSyncingGit ? "Syncing…" : "Sync now")
                                    .font(NaradaType.chrome)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: NaradaTheme.buttonHeight)
                        }
                        .buttonStyle(NaradaActionStyle(kind: .secondary))
                        .disabled(!connected || hubStore.isSyncingGit)
                        .help("Runs git fetch --prune against the linked remote")
                    }
                    .fixedSize()
                }
                .padding(16)

                if connected, let status {
                    NaradaHairline(subtle: false)

                    HStack(spacing: 0) {
                        healthCell(
                            label: "Remote sync state",
                            tip: "Compares local commits on this branch against the tracked upstream Git branch.",
                            value: remoteSyncState(for: status).text,
                            tint: remoteSyncState(for: status).tint
                        )

                        Rectangle()
                            .fill(NaradaTheme.adaptiveHairline)
                            .frame(width: 1)

                        healthCell(
                            label: "Working tree",
                            tip: "Active local branch and count of uncommitted modified or untracked files from git status.",
                            value: workingTreeState(for: status).text,
                            tint: workingTreeState(for: status).tint
                        )

                        Rectangle()
                            .fill(NaradaTheme.adaptiveHairline)
                            .frame(width: 1)

                        healthCell(
                            label: "Last fetched",
                            tip: "Modification timestamp of .git/FETCH_HEAD from the most recent fetch.",
                            value: status.lastSyncedAt.map { NaradaTimeFormat.human($0) } ?? "Never fetched",
                            tint: status.lastSyncedAt == nil ? NaradaTheme.muted : NaradaTheme.body,
                            monospaced: true
                        )
                    }
                    .background(NaradaTheme.canvasSoft.opacity(0.35))
                    .fixedSize(horizontal: false, vertical: true)
                }

                if !connected || isEditingRepoPath {
                    NaradaHairline(subtle: true)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Local repository path")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.muted)

                        HStack(spacing: 8) {
                            TextField("~/Developer/my-repo", text: $repoPathDraft)
                                .font(NaradaType.mono)
                                .focused($repoPathFocused)
                                .naradaInputField(focused: repoPathFocused, height: 30)
                                .onSubmit {
                                    saveRepoPath()
                                }

                            ActionButton(title: "Save path", icon: .check, kind: .secondary) {
                                saveRepoPath()
                            }

                            if isEditingRepoPath && connected {
                                ActionButton(title: "Cancel", kind: .ghost) {
                                    isEditingRepoPath = false
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
        }
    }

    private func healthCell(
        label: String,
        tip: String,
        value: String,
        tint: Color,
        monospaced: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(label)
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)
                NaradaInfoTip(text: tip)
            }
            Text(value)
                .font(monospaced ? NaradaType.monoSmall.monospacedDigit() : NaradaType.bodyEmphasis)
                .foregroundStyle(tint)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func repositorySummaryLine(for status: GitRepoStatus) -> String {
        let branch = status.branch ?? "HEAD"
        var parts = ["Branch \(branch)"]
        if status.ahead > 0 {
            parts.append("\(status.ahead) local commit\(status.ahead == 1 ? "" : "s") ahead")
        }
        if status.behind > 0 {
            parts.append("\(status.behind) behind upstream")
        }
        if status.dirtyCount > 0 {
            parts.append("\(status.dirtyCount) uncommitted change\(status.dirtyCount == 1 ? "" : "s")")
        } else if status.ahead == 0 && status.behind == 0 {
            parts.append("Clean working tree")
        }
        return parts.joined(separator: " · ")
    }

    private func remoteSyncState(for status: GitRepoStatus) -> (text: String, tint: Color) {
        if status.ahead > 0 && status.behind > 0 {
            return ("↑\(status.ahead) ahead · ↓\(status.behind) behind", NaradaTheme.warning)
        }
        if status.ahead > 0 {
            return ("\(status.ahead) commit\(status.ahead == 1 ? "" : "s") ahead · Local", NaradaTheme.warning)
        }
        if status.behind > 0 {
            return ("\(status.behind) commit\(status.behind == 1 ? "" : "s") behind", NaradaTheme.warning)
        }
        return ("Up to date with origin", NaradaTheme.success)
    }

    private func workingTreeState(for status: GitRepoStatus) -> (text: String, tint: Color) {
        let branch = status.branch ?? "HEAD"
        if status.dirtyCount == 0 {
            return ("\(branch) · Clean", NaradaTheme.ink)
        }
        return ("\(branch) · \(status.dirtyCount) dirty", NaradaTheme.warning)
    }

    // MARK: - GitHub Sync Ledger

    private var syncLedgerCard: some View {
        let commits = hubStore.gitStatus?.commits ?? []
        let branchName = hubStore.gitStatus?.branch ?? "HEAD"

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Recent local commits")
                    .font(NaradaType.section)
                    .foregroundStyle(NaradaTheme.ink)
                NaradaInfoTip(text: "Click any row to inspect full commit details and copy the hash.")
                Text("\(commits.count)")
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
                Spacer()
            }
            .padding(.horizontal, 2)

            NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard) {
                if commits.isEmpty {
                    HStack(spacing: 8) {
                        NaradaIcon(.gitBranch, size: NaradaIconSize.compact)
                            .foregroundStyle(NaradaTheme.muted)
                        Text(hubStore.gitStatus?.connected == true
                             ? "No commits found in this repository yet."
                             : "Link a local git repository above to inspect commit sync history.")
                            .font(NaradaType.body)
                            .foregroundStyle(NaradaTheme.muted)
                        Spacer()
                    }
                    .padding(16)
                } else {
                    VStack(spacing: 0) {
                        NaradaMetricColumnHeader(columns: [
                            ("Commit", nil, .leading),
                            ("Author", 104, .leading),
                            ("Branch", 156, .leading),
                            ("Local state", 112, .leading),
                            ("Committed", 84, .trailing),
                        ])

                        ForEach(Array(commits.enumerated()), id: \.element.id) { idx, commit in
                            let isExpanded = expandedCommitHash == commit.hash
                            VStack(spacing: 0) {
                                Button {
                                    NaradaSound.shared.play(.select)
                                    withAnimation(Motion.animation(.state)) {
                                        expandedCommitHash = isExpanded ? nil : commit.hash
                                    }
                                } label: {
                                    HStack(alignment: .center, spacing: 12) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(commit.subject)
                                                .font(NaradaType.bodyEmphasis)
                                                .foregroundStyle(NaradaTheme.ink)
                                                .lineLimit(1)
                                            Text("\(commit.shortHash) · \(commit.pushed ? "Tracked on remote" : "Local commit")")
                                                .font(NaradaType.mono)
                                                .monospacedDigit()
                                                .foregroundStyle(NaradaTheme.muted)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                        Text(commit.author)
                                            .font(NaradaType.chrome)
                                            .foregroundStyle(NaradaTheme.body)
                                            .lineLimit(1)
                                            .frame(width: 104, alignment: .leading)

                                        Text(branchName)
                                            .font(NaradaType.mono)
                                            .foregroundStyle(NaradaTheme.body)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                            .frame(width: 156, alignment: .leading)

                                        HStack(spacing: 5) {
                                            NaradaIcon(
                                                commit.pushed ? .checkCircle : .warningCircle,
                                                size: NaradaIconSize.small
                                            )
                                            .foregroundStyle(commit.pushed ? NaradaTheme.success : NaradaTheme.warning)
                                            Text(commit.pushed ? "On origin" : "Ahead of origin")
                                                .font(NaradaType.legend)
                                                .foregroundStyle(commit.pushed ? NaradaTheme.success : NaradaTheme.warning)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 112, alignment: .leading)

                                        Text(NaradaTimeFormat.human(commit.dateISO))
                                            .font(NaradaType.mono)
                                            .monospacedDigit()
                                            .foregroundStyle(NaradaTheme.muted)
                                            .lineLimit(1)
                                            .frame(width: 84, alignment: .trailing)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(isExpanded ? NaradaTheme.canvasSoft.opacity(0.45) : Color.clear)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityExpanded(isExpanded)

                                if isExpanded {
                                    NaradaHairline(subtle: true)
                                    HStack(spacing: 12) {
                                        Text("SHA \(commit.hash)")
                                            .font(NaradaType.mono)
                                            .foregroundStyle(NaradaTheme.muted)
                                            .lineLimit(1)
                                            .truncationMode(.middle)

                                        Spacer(minLength: 8)

                                        Button {
                                            NSPasteboard.copyText(commit.hash)
                                            NaradaSound.shared.play(.copy)
                                            hubStore.showToast("Copied commit \(commit.shortHash)", tone: .success)
                                        } label: {
                                            HStack(spacing: 4) {
                                                NaradaIcon(.copy, size: 11)
                                                Text("Copy SHA")
                                                    .font(NaradaType.legend)
                                            }
                                            .padding(.horizontal, 8)
                                            .frame(height: 24)
                                        }
                                        .buttonStyle(NaradaActionStyle(kind: .secondary))

                                        Button {
                                            hubStore.select(project: projectName, tab: .activity)
                                        } label: {
                                            HStack(spacing: 4) {
                                                Text("Open Activity")
                                                    .font(NaradaType.legend)
                                                NaradaIcon(.arrowRight, size: 11)
                                            }
                                            .foregroundStyle(NaradaTheme.accent)
                                            .padding(.horizontal, 6)
                                            .frame(height: 24)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(NaradaTheme.canvasSoft.opacity(0.30))
                                    .transition(Motion.transition(.state))
                                }
                            }

                            if idx < commits.count - 1 {
                                NaradaHairline(subtle: true)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Project Profile (ProjectMetaStore)

    private var projectProfileCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Project profile")
                    .font(NaradaType.section)
                    .foregroundStyle(NaradaTheme.ink)
                NaradaInfoTip(text: "Saved locally in ~/.narada/project-meta for this project.")
                Spacer()
            }
            .padding(.horizontal, 2)

            NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard) {
                VStack(spacing: 0) {
                    HStack(alignment: .center, spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Product type")
                                .font(NaradaType.bodyEmphasis)
                                .foregroundStyle(NaradaTheme.ink)
                            Text("Helps categorize this workspace across views.")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }

                        Spacer()

                        NaradaSelectMenu(
                            options: NaradaProductType.allCases.map { (value: $0, label: $0.rawValue) },
                            selection: $productTypeDraft,
                            width: 180,
                            accessibilityLabel: "Product type"
                        )
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    NaradaHairline(subtle: true)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("About")
                            .font(NaradaType.bodyEmphasis)
                            .foregroundStyle(NaradaTheme.ink)
                        TextField("Short description of what this project does", text: $aboutDraft)
                            .font(NaradaType.body)
                            .focused($aboutFocused)
                            .naradaInputField(focused: aboutFocused, height: 30)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    NaradaHairline(subtle: true)

                    HStack(spacing: 10) {
                        ActionButton(
                            title: metaSaveSuccess ? "Saved" : "Save profile",
                            icon: metaSaveSuccess ? .checkCircle : .check,
                            kind: .secondary
                        ) {
                            saveProjectProfile()
                        }
                        .focusEffectDisabled()

                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(NaradaTheme.canvasSoft.opacity(0.25))
                }
            }
        }
    }

    // MARK: - Local Sync & Supervisor Limits

    private var supervisorSettingsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Local sync & limits")
                    .font(NaradaType.section)
                    .foregroundStyle(NaradaTheme.ink)
                NaradaInfoTip(text: "Execution limits and default AI tool saved to the local Narada sync bridge for this project.")
                Spacer()
            }
            .padding(.horizontal, 2)

            NaradaHairlineCard(padding: 0, cornerRadius: NaradaTheme.radiusCard) {
                VStack(spacing: 0) {
                    // Auto-start toggle row styled like Stitch policy-toggle
                    HStack(alignment: .center, spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Auto-start local sync")
                                .font(NaradaType.bodyEmphasis)
                                .foregroundStyle(NaradaTheme.ink)
                            Text("Automatically launch a cycle when open tasks exist for this project.")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }

                        Spacer()

                        Toggle("", isOn: Binding(
                            get: { autostartEnabled },
                            set: { next in
                                NaradaSound.shared.play(.toggle)
                                autostartEnabled = next
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(NaradaSwitchToggleStyle())
                        .accessibilityLabel("Auto-start local sync")
                        .accessibilityValue(autostartEnabled ? "Enabled" : "Disabled")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    NaradaHairline(subtle: true)

                    HStack(alignment: .center, spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Default AI tool")
                                .font(NaradaType.bodyEmphasis)
                                .foregroundStyle(NaradaTheme.ink)
                            Text("Tool invoked for automated supervisor cycles.")
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                        }

                        Spacer()

                        NaradaSelectMenu(
                            options: DispatchExecutor.allCases
                                .filter { $0 != .codex || selectedExecutor == .codex }
                                .map { (value: $0, label: $0 == .codex ? "\($0.label) (historical)" : $0.label) },
                            selection: $selectedExecutor,
                            width: 180,
                            accessibilityLabel: "Default AI tool"
                        )
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    NaradaHairline(subtle: true)

                    HStack(alignment: .top, spacing: 16) {
                        numericField(
                            label: "Max cycles",
                            caption: "Runs per session",
                            text: $maxCyclesText
                        )
                        numericField(
                            label: "Max minutes",
                            caption: "Time limit per run",
                            text: $maxMinutesText
                        )
                        numericField(
                            label: "Task lock (sec)",
                            caption: claimTTLHelper,
                            tip: "How long an AI tool holds a task lock before another tool can claim it.",
                            text: $claimTTLText
                        )
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    NaradaHairline(subtle: true)

                    HStack(spacing: 10) {
                        ActionButton(
                            title: hubStore.settingsSaveSuccess ? "Saved" : "Save settings",
                            icon: hubStore.settingsSaveSuccess ? .checkCircle : .check,
                            kind: .primary
                        ) {
                            saveSupervisorSettings()
                        }
                        .focusEffectDisabled()

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(NaradaTheme.canvasSoft.opacity(0.25))
                }
            }
        }
    }

    private func numericField(
        label: String,
        caption: String,
        tip: String? = nil,
        text: Binding<String>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(label)
                    .font(NaradaType.legend)
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(1)
                if let tip {
                    NaradaInfoTip(text: tip)
                }
            }
            TextField("0", text: text)
                .font(NaradaType.mono.monospacedDigit())
                .focused($focusedNumericField, equals: label)
                .naradaInputField(focused: focusedNumericField == label, height: 30)
            Text(caption)
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.muted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var claimTTLHelper: String {
        guard let seconds = Int(claimTTLText.trimmingCharacters(in: .whitespaces)), seconds > 0 else {
            return "Lock duration"
        }
        if seconds >= 60 {
            return "\(seconds / 60)m lock"
        }
        return "\(seconds)s lock"
    }

    // MARK: - Helpers

    private func currentSavedRepoPath() -> String {
        guard let project = hubStore.selectedProject else { return "" }
        return hubStore.metaStore.load(project: project).repoPath ?? hubStore.gitStatus?.repoPath ?? ""
    }

    private func syncDraftsFromStores() {
        loadedProjectKey = hubStore.selectedProject
        if let project = hubStore.selectedProject {
            let meta = hubStore.metaStore.load(project: project)
            repoPathDraft = meta.repoPath ?? hubStore.gitStatus?.repoPath ?? ""
            aboutDraft = meta.about
            productTypeDraft = meta.productType
        } else {
            repoPathDraft = ""
            aboutDraft = ""
            productTypeDraft = .other
        }
        applySupervisorConfig(hubStore.supervisorConfig)
    }

    private func applySupervisorConfig(_ cfg: SupervisorConfigDTO) {
        autostartEnabled = cfg.autostart ?? false
        maxCyclesText = String(cfg.max_cycles ?? 20)
        maxMinutesText = String(cfg.max_minutes ?? 240)
        claimTTLText = String(cfg.claim_ttl_s ?? 900)
        if let raw = cfg.executor, let exec = DispatchExecutor(rawValue: raw) {
            selectedExecutor = exec
        }
    }

    private func saveRepoPath() {
        guard let project = hubStore.selectedProject else { return }
        let trimmed = repoPathDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        var meta = hubStore.metaStore.load(project: project)
        meta.repoPath = trimmed.isEmpty ? nil : trimmed
        hubStore.metaStore.save(meta)
        isEditingRepoPath = false
        hubStore.showToast(trimmed.isEmpty ? "Cleared custom repository path" : "Saved repository path", tone: .success)
        Task { await hubStore.refreshGitStatus() }
    }

    private func saveProjectProfile() {
        guard let project = hubStore.selectedProject else { return }
        var meta = hubStore.metaStore.load(project: project)
        meta.about = aboutDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        meta.productType = productTypeDraft
        hubStore.metaStore.save(meta)
        NaradaSound.shared.play(.select)
        withAnimation(Motion.animation(.state)) {
            metaSaveSuccess = true
        }
        hubStore.showToast("Saved project profile", tone: .success)
    }

    private func saveSupervisorSettings() {
        let cycles = Int(maxCyclesText.trimmingCharacters(in: .whitespaces)) ?? hubStore.supervisorConfig.max_cycles ?? 20
        let minutes = Int(maxMinutesText.trimmingCharacters(in: .whitespaces)) ?? hubStore.supervisorConfig.max_minutes ?? 240
        let ttl = Int(claimTTLText.trimmingCharacters(in: .whitespaces)) ?? hubStore.supervisorConfig.claim_ttl_s ?? 900

        hubStore.supervisorConfig = SupervisorConfigDTO(
            autostart: autostartEnabled,
            max_cycles: max(1, cycles),
            max_minutes: max(1, minutes),
            claim_ttl_s: max(30, ttl),
            executor: selectedExecutor.rawValue
        )
        Task { await hubStore.saveSupervisorConfig() }
    }

    private func abbreviateHome(_ path: String) -> String {
        let home = NaradaPaths.home
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}

private extension View {
    func accessibilityExpanded(_ expanded: Bool) -> some View {
        accessibilityValue(expanded ? "Expanded" : "Collapsed")
    }
}
