import AppKit
import Darwin
import SwiftUI

// MARK: - Local Git Commit Provenance Details (read off-main-thread, never fabricated)

private struct CommitProvenanceDetails: Equatable, Sendable {
    let hash: String
    let fullBody: String
    let agentSessions: [String]
    let coAuthors: [String]
    let askedByTrailer: String?
    let decisionLines: [String]
    let deadEndLines: [String]
    let filesTouched: [String]
    let error: String?

    static func empty(for hash: String, error: String? = nil) -> CommitProvenanceDetails {
        CommitProvenanceDetails(
            hash: hash,
            fullBody: "",
            agentSessions: [],
            coAuthors: [],
            askedByTrailer: nil,
            decisionLines: [],
            deadEndLines: [],
            filesTouched: [],
            error: error
        )
    }
}

private enum StoryProvenanceLoader {
    private static let gitBinaryPath = "/usr/bin/git"

    static func loadCommitDetails(repoPath: String, hash: String) async -> CommitProvenanceDetails {
        await Task.detached(priority: .utility) {
            guard FileManager.default.isExecutableFile(atPath: gitBinaryPath) else {
                return .empty(for: hash, error: "/usr/bin/git is unavailable.")
            }
            guard !hash.isEmpty, hash.allSatisfy({ $0.isHexDigit }) else {
                return .empty(for: hash, error: "Invalid commit hash.")
            }

            let bodyResult = runGit(args: ["-C", repoPath, "show", "--no-patch", "--format=%B", hash], timeout: 5)
            let filesResult = runGit(
                args: ["-C", repoPath, "diff-tree", "--no-commit-id", "--name-only", "-r", hash],
                timeout: 5
            )

            if bodyResult.exitCode != 0 {
                let err = bodyResult.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return .empty(for: hash, error: err.isEmpty ? "Could not inspect commit." : err)
            }

            let body = bodyResult.stdout
            let parsed = parseMessage(body)
            let files = filesResult.exitCode == 0
                ? filesResult.stdout
                    .split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                : []

            return CommitProvenanceDetails(
                hash: hash,
                fullBody: body.trimmingCharacters(in: .whitespacesAndNewlines),
                agentSessions: parsed.agentSessions,
                coAuthors: parsed.coAuthors,
                askedByTrailer: parsed.askedBy,
                decisionLines: parsed.decisions,
                deadEndLines: parsed.deadEnds,
                filesTouched: files,
                error: nil
            )
        }.value
    }

    static func checkAgentsViewReachable() async -> Bool {
        guard let url = URL(string: "http://127.0.0.1:8080/") else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        req.timeoutInterval = 0.8
        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse {
                return (200..<500).contains(http.statusCode)
            }
            return false
        } catch {
            return false
        }
    }

    private struct ParsedMessage {
        var agentSessions: [String] = []
        var coAuthors: [String] = []
        var askedBy: String?
        var decisions: [String] = []
        var deadEnds: [String] = []
    }

    private static func parseMessage(_ message: String) -> ParsedMessage {
        var result = ParsedMessage()
        let lines = message.split(whereSeparator: \.isNewline).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        for line in lines {
            let lower = line.lowercased()
            if lower.hasPrefix("agent-session:") {
                let value = String(line.dropFirst("agent-session:".count)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { result.agentSessions.append(value) }
            } else if lower.hasPrefix("co-authored-by:") {
                let value = String(line.dropFirst("co-authored-by:".count)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { result.coAuthors.append(value) }
            } else if lower.hasPrefix("asked-by:") {
                let value = String(line.dropFirst("asked-by:".count)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty && result.askedBy == nil { result.askedBy = value }
            } else if lower.hasPrefix("requested-by:") {
                let value = String(line.dropFirst("requested-by:".count)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty && result.askedBy == nil { result.askedBy = value }
            } else if lower.hasPrefix("decision:") {
                let value = String(line.dropFirst("decision:".count)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { result.decisions.append(value) }
            } else if lower.hasPrefix("dead end:") || lower.hasPrefix("dead-end:") {
                let prefixLen = lower.hasPrefix("dead end:") ? "dead end:".count : "dead-end:".count
                let value = String(line.dropFirst(prefixLen)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { result.deadEnds.append(value) }
            }
        }
        // Git trailers are commonly appended newest-last; preserve trailer order oldest-first.
        return result
    }

    private struct GitOutput: Sendable {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    private final class DataBox: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func set(_ value: Data) { lock.lock(); data = value; lock.unlock() }
        func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
    }

    private static func runGit(args: [String], timeout: TimeInterval) -> GitOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: gitBinaryPath)
        process.arguments = args

        var env = ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["LC_ALL"] = "C"
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = FileHandle.nullDevice

        let outBox = DataBox()
        let errBox = DataBox()
        let group = DispatchGroup()
        let exited = DispatchSemaphore(value: 0)

        process.terminationHandler = { _ in exited.signal() }

        do {
            try process.run()
        } catch {
            return GitOutput(exitCode: -1, stdout: "", stderr: error.localizedDescription)
        }

        group.enter()
        DispatchQueue.global(qos: .utility).async {
            outBox.set(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            errBox.set(stderrPipe.fileHandleForReading.readDataToEndOfFile())
            group.leave()
        }

        var timedOut = false
        if exited.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            _ = exited.wait(timeout: .now() + 1.5)
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
                _ = exited.wait(timeout: .now() + 0.5)
            }
        }
        _ = group.wait(timeout: .now() + 1.5)

        return GitOutput(
            exitCode: timedOut ? -1 : process.terminationStatus,
            stdout: String(data: outBox.get(), encoding: .utf8) ?? "",
            stderr: String(data: errBox.get(), encoding: .utf8) ?? ""
        )
    }
}

// MARK: - Project Story & Provenance View (`narada why`)

struct ProjectStoryView: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore

    @State private var selectedCommitHash: String?
    @State private var detailsByHash: [String: CommitProvenanceDetails] = [:]
    @State private var loadingHash: String?
    @State private var isAgentsViewReachable = false
    @State private var isRefreshing = false

    // Progressive disclosure drawer state (mirrors ProjectStory.html)
    @State private var expandPromptSource = false
    @State private var expandExecution = true
    @State private var expandFiles = false
    @State private var expandDecisions = false
    @State private var expandCorrelated = false

    private var commits: [GitCommitEntry] {
        hubStore.gitStatus?.commits ?? []
    }

    private var selectedCommit: GitCommitEntry? {
        if let hash = selectedCommitHash,
           let match = commits.first(where: { $0.hash == hash }) {
            return match
        }
        return commits.first
    }

    private var selectedDetails: CommitProvenanceDetails? {
        guard let commit = selectedCommit else { return nil }
        return detailsByHash[commit.hash]
    }

    private var projectDisplayName: String {
        if let name = hubStore.selectedProject, !name.isEmpty {
            return name
        }
        return projectStore.projects.first?.name ?? "Project"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            storySubHeader
            NaradaHairline(subtle: false)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let status = hubStore.gitStatus, status.connected {
                        if commits.isEmpty {
                            noCommitsState(repoPath: status.repoPath)
                        } else {
                            connectedProvenanceBody(status: status)
                        }
                    } else if hubStore.gitStatus == nil && isRefreshing {
                        loadingState
                    } else {
                        disconnectedRepoState
                    }
                }
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                .padding(.vertical, 24)
                .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(NaradaTheme.canvas)
        .onAppear {
            if hubStore.gitStatus == nil {
                refreshStatus()
            } else {
                ensureInitialSelection()
            }
            Task {
                isAgentsViewReachable = await StoryProvenanceLoader.checkAgentsViewReachable()
            }
        }
        .onChange(of: hubStore.selectedProject) { _, _ in
            selectedCommitHash = nil
            detailsByHash = [:]
            if hubStore.gitStatus == nil {
                refreshStatus()
            } else {
                ensureInitialSelection()
            }
        }
        .onChange(of: hubStore.gitStatus?.commits.map(\.hash) ?? []) { _, _ in
            ensureInitialSelection()
        }
    }

    // MARK: - Pinned Sub-Header

    private var storySubHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            HStack(spacing: 8) {
                Text("Story & Provenance")
                    .font(NaradaType.windowTitle)
                    .tracking(NaradaType.windowTitleTracking)
                    .foregroundStyle(NaradaTheme.ink)
                Text("narada why")
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.muted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(NaradaTheme.canvasSoft, in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )
                NaradaInfoTip(
                    text: "Pairs local git commits with real Agent-Session trailers, Decision lines, and correlated Narada events and approvals by date window or keyword."
                )
            }

            Spacer(minLength: 8)

            if let status = hubStore.gitStatus, status.connected {
                if let branch = status.branch, !branch.isEmpty {
                    HStack(spacing: 5) {
                        NaradaIcon(.gitBranch, size: 12)
                            .foregroundStyle(NaradaTheme.muted)
                        Text(branch)
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.body)
                            .lineLimit(1)
                    }
                }
                Text("Last \(commits.count) commit\(commits.count == 1 ? "" : "s")")
                    .font(NaradaType.mono)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
            }

            Button {
                NaradaSound.shared.play(.select)
                refreshStatus()
                Task {
                    isAgentsViewReachable = await StoryProvenanceLoader.checkAgentsViewReachable()
                }
            } label: {
                HStack(spacing: 5) {
                    NaradaIcon(.arrowClockwise, size: 12)
                    Text("Refresh")
                        .font(NaradaType.chrome)
                }
                .padding(.horizontal, 10)
                .frame(height: NaradaTheme.buttonHeight)
            }
            .buttonStyle(NaradaActionStyle(kind: .secondary))
            .environment(\.naradaHubChrome, true)
            .disabled(isRefreshing)
        }
        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        .padding(.vertical, 12)
        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NaradaTheme.canvas)
    }

    // MARK: - Main Connected Layout (6 / 6 Split matching ProjectStory.html)

    private func connectedProvenanceBody(status: GitRepoStatus) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 20) {
                commitTimelinePanel(status: status)
                    .frame(minWidth: 320, maxWidth: .infinity, alignment: .topLeading)
                storyInspectorPanel(status: status)
                    .frame(minWidth: 340, maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)

            VStack(alignment: .leading, spacing: 20) {
                commitTimelinePanel(status: status)
                storyInspectorPanel(status: status)
            }
        }
    }

    // MARK: - Left: Commit Provenance Timeline

    private func commitTimelinePanel(status: GitRepoStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                Text("Commit Provenance Timeline")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NaradaTheme.ink)
                Spacer()
                Text("Click commit to inspect story")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
            }

            LazyVStack(spacing: 8, pinnedViews: [.sectionHeaders]) {
                Section {
                    ForEach(commits) { commit in
                        let isSelected = selectedCommit?.hash == commit.hash
                        let cached = detailsByHash[commit.hash]
                        let linkedEvents = correlatedEvents(for: commit)
                        CommitTimelineRow(
                            commit: commit,
                            details: cached,
                            linkedEventCount: linkedEvents.count,
                            isSelected: isSelected
                        ) {
                            NaradaSound.shared.play(.select)
                            withAnimation(Motion.animation(.state)) {
                                selectedCommitHash = commit.hash
                            }
                            loadDetailsIfNeeded(for: commit, repoPath: status.repoPath)
                        }
                    }
                } header: {
                    NaradaMetricColumnHeader(
                        columns: [
                            (title: "Commit & attribution", width: nil, alignment: .leading),
                            (title: "Hash", width: 64, alignment: .trailing),
                        ]
                    )
                    .clipShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )
                }
            }
        }
    }

    // MARK: - Right: Story Detail Inspector Drawer

    @ViewBuilder
    private func storyInspectorPanel(status: GitRepoStatus) -> some View {
        if let commit = selectedCommit {
            let details = detailsByHash[commit.hash]
            let events = correlatedEvents(for: commit)
            let approvals = correlatedApprovals(for: commit)
            let matchedAssignment = matchedAssignmentEvent(from: events)
            let sessionSummary = doneBySummary(commit: commit, details: details)
            let askedByText = askedBySummary(details: details, assignmentEvent: matchedAssignment)
            let isLoadingCurrent = loadingHash == commit.hash && details == nil

            VStack(alignment: .leading, spacing: 0) {
                // Inspector header
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("Story Detail")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(NaradaTheme.ink)
                            Text("·")
                                .foregroundStyle(NaradaTheme.muted)
                            Text(commit.shortHash)
                                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.ink)
                        }
                        Text(trailerSubtitle(details: details, isLoading: isLoadingCurrent))
                            .font(NaradaType.meta)
                            .foregroundStyle(NaradaTheme.muted)
                    }

                    Spacer(minLength: 8)

                    agentsViewButton
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                NaradaHairline(subtle: false)

                // Always-visible 2-line Executive Summary (Who / Outcome)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Who:")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.muted)
                        Text(sessionSummary)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(NaradaTheme.ink)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Asked by:")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.muted)
                        Text(askedByText)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(matchedAssignment != nil || details?.askedByTrailer != nil ? NaradaTheme.body : NaradaTheme.muted)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Changed:")
                            .font(NaradaType.legend)
                            .foregroundStyle(NaradaTheme.muted)
                        HStack(spacing: 6) {
                            Text(commit.pushed ? "pushed" : "local only")
                                .font(NaradaType.monoSmall)
                                .foregroundStyle(commit.pushed ? NaradaTheme.success : NaradaTheme.warning)
                            if let branch = status.branch, !branch.isEmpty {
                                Text("· \(branch)")
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                            if let files = details?.filesTouched, !files.isEmpty {
                                Text("· \(files.count) file\(files.count == 1 ? "" : "s")")
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.ink)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(NaradaTheme.canvasSoft.opacity(0.45))

                NaradaHairline(subtle: false)

                // Progressive Disclosure Sections
                VStack(spacing: 0) {
                    StoryDisclosureRow(
                        title: "Prompt & Handoff Source",
                        trailing: matchedAssignment != nil ? matchedAssignment!.type : (details?.askedByTrailer != nil ? "trailer" : "none"),
                        isExpanded: $expandPromptSource
                    ) {
                        VStack(alignment: .leading, spacing: 6) {
                            if let event = matchedAssignment {
                                Text(event.summary)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(NaradaTheme.body)
                                    .fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 6) {
                                    Text("Actor: \(event.actor)")
                                    Text("·")
                                    Text(NaradaTimeFormat.human(event.ts))
                                        .monospacedDigit()
                                }
                                .font(NaradaType.meta)
                                .foregroundStyle(NaradaTheme.muted)
                            } else if let askedBy = details?.askedByTrailer {
                                Text("Requested by \(askedBy) (from commit trailer).")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(NaradaTheme.body)
                            } else {
                                Text("No assignment linked.")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                        }
                    }

                    NaradaHairline(subtle: true)

                    StoryDisclosureRow(
                        title: "Done by & Agent Execution",
                        trailing: (details?.agentSessions.isEmpty == false)
                            ? "\(details!.agentSessions.count) session\(details!.agentSessions.count == 1 ? "" : "s")"
                            : "author only",
                        isExpanded: $expandExecution
                    ) {
                        VStack(alignment: .leading, spacing: 6) {
                            if isLoadingCurrent {
                                Text("Inspecting local commit trailers…")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(NaradaTheme.muted)
                            } else if let sessions = details?.agentSessions, !sessions.isEmpty {
                                ForEach(Array(sessions.enumerated()), id: \.offset) { index, session in
                                    HStack(spacing: 8) {
                                        Text("\(index + 1).")
                                            .font(NaradaType.mono)
                                            .monospacedDigit()
                                            .foregroundStyle(NaradaTheme.muted)
                                        Text(session)
                                            .font(NaradaType.monoSmall)
                                            .foregroundStyle(NaradaTheme.ink)
                                        Spacer()
                                        Text("Agent-Session")
                                            .font(NaradaType.meta)
                                            .foregroundStyle(NaradaTheme.muted)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(NaradaTheme.canvasSoft, in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                                    )
                                }
                            } else {
                                Text("No agent session found; last commit by \(commit.author)")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(NaradaTheme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            if let coAuthors = details?.coAuthors, !coAuthors.isEmpty {
                                ForEach(coAuthors, id: \.self) { coAuthor in
                                    Text("Co-Authored-By: \(coAuthor)")
                                        .font(NaradaType.mono)
                                        .foregroundStyle(NaradaTheme.body)
                                        .lineLimit(1)
                                }
                            }

                            Text("Committed by \(commit.author) · \(NaradaTimeFormat.human(commit.dateISO))")
                                .font(NaradaType.meta)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.muted)
                        }
                    }

                    NaradaHairline(subtle: true)

                    StoryDisclosureRow(
                        title: "What Changed & Files Touched",
                        trailing: (details?.filesTouched.isEmpty == false)
                            ? "\(details!.filesTouched.count) file\(details!.filesTouched.count == 1 ? "" : "s")"
                            : commit.shortHash,
                        isExpanded: $expandFiles
                    ) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(commit.subject)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(NaradaTheme.ink)
                                .fixedSize(horizontal: false, vertical: true)

                            HStack(spacing: 6) {
                                Text(commit.hash)
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.muted)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                Button {
                                    NSPasteboard.copyText(commit.hash)
                                    NaradaSound.shared.play(.copy)
                                    hubStore.showToast("Copied commit hash", tone: .success)
                                } label: {
                                    NaradaIcon(.copy, size: 12)
                                        .foregroundStyle(NaradaTheme.muted)
                                }
                                .buttonStyle(.plain)
                                .help("Copy full commit hash")
                            }

                            if let files = details?.filesTouched, !files.isEmpty {
                                VStack(alignment: .leading, spacing: 3) {
                                    ForEach(files.prefix(20), id: \.self) { file in
                                        Text(file)
                                            .font(NaradaType.mono)
                                            .foregroundStyle(NaradaTheme.body)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    if files.count > 20 {
                                        Text("…and \(files.count - 20) more files")
                                            .font(NaradaType.meta)
                                            .foregroundStyle(NaradaTheme.muted)
                                    }
                                }
                                .padding(.top, 2)
                            } else if let error = details?.error {
                                Text(error)
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.warning)
                            } else if !isLoadingCurrent {
                                Text("No changed file paths reported for this commit.")
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                        }
                    }

                    NaradaHairline(subtle: true)

                    let decisionCount = (details?.decisionLines.count ?? 0) + (details?.deadEndLines.count ?? 0)
                    StoryDisclosureRow(
                        title: "Why & Decision Notes",
                        trailing: decisionCount > 0 ? "\(decisionCount) note\(decisionCount == 1 ? "" : "s")" : (events.isEmpty ? "none" : "\(events.count) event\(events.count == 1 ? "" : "s")"),
                        isExpanded: $expandDecisions
                    ) {
                        VStack(alignment: .leading, spacing: 6) {
                            if let decisions = details?.decisionLines, !decisions.isEmpty {
                                ForEach(decisions, id: \.self) { line in
                                    HStack(alignment: .top, spacing: 6) {
                                        Text("Decision:")
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(NaradaTheme.success)
                                        Text(line)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(NaradaTheme.body)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            if let deadEnds = details?.deadEndLines, !deadEnds.isEmpty {
                                ForEach(deadEnds, id: \.self) { line in
                                    HStack(alignment: .top, spacing: 6) {
                                        Text("Dead end:")
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(NaradaTheme.warning)
                                        Text(line)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(NaradaTheme.body)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            if decisionCount == 0 {
                                if let firstEvent = events.first {
                                    Text("No Decision: line in commit message. Closest event: \"\(firstEvent.summary)\"")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(NaradaTheme.body)
                                        .fixedSize(horizontal: false, vertical: true)
                                } else {
                                    Text("No Decision: lines in this commit message and no correlated Narada events found.")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(NaradaTheme.muted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }

                    NaradaHairline(subtle: true)

                    let totalCorr = events.count + approvals.count
                    StoryDisclosureRow(
                        title: "Correlated Events & Approvals",
                        trailing: "\(totalCorr) linked",
                        isExpanded: $expandCorrelated
                    ) {
                        if totalCorr == 0 {
                            Text("No Narada events or approvals matched this commit's date window (±48h) or keywords.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(NaradaTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(approvals.prefix(5)) { approval in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("approval")
                                            .font(NaradaType.mono)
                                            .foregroundStyle(NaradaTheme.warning)
                                        Text(approval.summary)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(NaradaTheme.body)
                                            .lineLimit(2)
                                        Spacer(minLength: 4)
                                        Text(approval.status)
                                            .font(NaradaType.mono)
                                            .foregroundStyle(NaradaTheme.muted)
                                    }
                                }
                                ForEach(events.prefix(6)) { event in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text(event.type)
                                            .font(NaradaType.mono)
                                            .foregroundStyle(NaradaTheme.accent)
                                        Text(event.summary)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(NaradaTheme.body)
                                            .lineLimit(2)
                                        Spacer(minLength: 4)
                                        Text(NaradaTimeFormat.human(event.ts))
                                            .font(NaradaType.mono)
                                            .monospacedDigit()
                                            .foregroundStyle(NaradaTheme.muted)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .naradaSquircle(
                cornerRadius: NaradaTheme.radiusMd,
                fill: NaradaTheme.canvasCard,
                strokeColor: NaradaTheme.adaptiveHairline,
                litTop: true
            )
            .onAppear {
                loadDetailsIfNeeded(for: commit, repoPath: status.repoPath)
            }
        }
    }

    @ViewBuilder
    private var agentsViewButton: some View {
        Button {
            guard isAgentsViewReachable, let url = URL(string: "http://127.0.0.1:8080") else { return }
            NSWorkspace.shared.open(url)
        } label: {
            HStack(spacing: 5) {
                Text("Open in AgentsView")
                    .font(.system(size: 11.5, weight: .medium))
                NaradaIcon(.arrowUpRight, size: 12)
            }
            .foregroundStyle(isAgentsViewReachable ? NaradaTheme.ink : NaradaTheme.muted)
            .padding(.horizontal, 10)
            .frame(height: NaradaTheme.buttonHeight)
            .background(
                NaradaTheme.canvasSoft,
                in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .strokeBorder(
                        isAgentsViewReachable ? NaradaTheme.adaptiveHairlineStrong : NaradaTheme.adaptiveHairline,
                        lineWidth: 1
                    )
            )
            .opacity(isAgentsViewReachable ? 1.0 : 0.65)
        }
        .buttonStyle(TactileButtonStyle(scale: 0.96))
        .disabled(!isAgentsViewReachable)
        .help(
            isAgentsViewReachable
                ? "Open local AgentsView session inspector (127.0.0.1:8080)"
                : "AgentsView (127.0.0.1:8080) is not running."
        )
    }

    // MARK: - Empty & Loading States

    private var disconnectedRepoState: some View {
        VStack(spacing: 16) {
            KartalHarmonicEmblem(size: 48, tint: NaradaTheme.accent)
            VStack(spacing: 6) {
                Text("No local repository connected")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(NaradaTheme.ink)
                Text("Connect a local repository in Project Settings to build provenance stories.")
                    .font(NaradaType.body)
                    .foregroundStyle(NaradaTheme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            Button {
                NaradaSound.shared.play(.select)
                hubStore.selectWorkspaceTab(.settings)
            } label: {
                HStack(spacing: 6) {
                    NaradaIcon(.gearSix, size: 12)
                    Text("Open Project Settings")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(NaradaTheme.onAccent)
                .padding(.horizontal, 14)
                .frame(height: NaradaTheme.buttonHeight)
                .background(NaradaTheme.accent, in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
            }
            .buttonStyle(TactileButtonStyle(scale: 0.97))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .padding(.horizontal, 24)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }

    private func noCommitsState(repoPath: String?) -> some View {
        VStack(spacing: 12) {
            KartalHarmonicEmblem(size: 42, tint: NaradaTheme.muted)
            Text("No commits found yet")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(NaradaTheme.ink)
            Text("Repository \(repoPath ?? projectDisplayName) is connected, but has no commits in local git history.")
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }

    private var loadingState: some View {
        VStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text("Inspecting local git history…")
                .font(NaradaType.meta)
                .foregroundStyle(NaradaTheme.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }

    // MARK: - Data Actions & Correlation Helpers

    private func refreshStatus() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task {
            await hubStore.refreshGitStatus()
            isRefreshing = false
            ensureInitialSelection()
        }
    }

    private func ensureInitialSelection() {
        guard let first = commits.first else { return }
        if selectedCommitHash == nil || !commits.contains(where: { $0.hash == selectedCommitHash }) {
            selectedCommitHash = first.hash
        }
        if let selected = selectedCommit, let repoPath = hubStore.gitStatus?.repoPath {
            loadDetailsIfNeeded(for: selected, repoPath: repoPath)
        }
    }

    private func loadDetailsIfNeeded(for commit: GitCommitEntry, repoPath: String?) {
        guard let repoPath, detailsByHash[commit.hash] == nil, loadingHash != commit.hash else { return }
        loadingHash = commit.hash
        Task {
            let loaded = await StoryProvenanceLoader.loadCommitDetails(repoPath: repoPath, hash: commit.hash)
            detailsByHash[commit.hash] = loaded
            if loadingHash == commit.hash {
                loadingHash = nil
            }
        }
    }

    private func correlatedEvents(for commit: GitCommitEntry) -> [StoreEvent] {
        let commitDate = LeaseFormatter.parse(commit.dateISO)
        let keywords = significantKeywords(from: commit.subject)
        let shortLower = commit.shortHash.lowercased()

        return hubStore.events.filter { event in
            let text = "\(event.summary) \(event.actor) \(event.type)".lowercased()
            if text.contains(shortLower) { return true }
            if !keywords.isEmpty && keywords.contains(where: { text.contains($0) }) { return true }
            if let commitDate, let eventDate = LeaseFormatter.parse(event.ts) {
                return abs(eventDate.timeIntervalSince(commitDate)) <= 48 * 3600
            }
            return false
        }
        .sorted { $0.id > $1.id }
    }

    private func correlatedApprovals(for commit: GitCommitEntry) -> [ApprovalDTO] {
        let commitDate = LeaseFormatter.parse(commit.dateISO)
        let keywords = significantKeywords(from: commit.subject)
        let shortLower = commit.shortHash.lowercased()

        return hubStore.approvals.filter { approval in
            let text = "\(approval.summary) \(approval.agent)".lowercased()
            if text.contains(shortLower) { return true }
            if !keywords.isEmpty && keywords.contains(where: { text.contains($0) }) { return true }
            if let commitDate, let stamp = approval.ts ?? approval.resolvedAt, let approvalDate = LeaseFormatter.parse(stamp) {
                return abs(approvalDate.timeIntervalSince(commitDate)) <= 48 * 3600
            }
            return false
        }
    }

    private func matchedAssignmentEvent(from events: [StoreEvent]) -> StoreEvent? {
        events.first { ev in
            let t = ev.type.lowercased()
            return t.contains("handoff") || t.contains("assign") || t.contains("task") || t.contains("approval")
        }
    }

    private func significantKeywords(from subject: String) -> [String] {
        let stopWords: Set<String> = [
            "feat", "fix", "docs", "chore", "refactor", "test", "polish", "update",
            "with", "from", "into", "that", "this", "when", "where", "your", "over",
        ]
        return subject
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 4 && !stopWords.contains($0) }
    }

    private func trailerSubtitle(details: CommitProvenanceDetails?, isLoading: Bool) -> String {
        if isLoading { return "Reading commit trailers…" }
        if let sessions = details?.agentSessions, !sessions.isEmpty {
            return "\(sessions.count) Agent-Session trailer\(sessions.count == 1 ? "" : "s") · oldest first"
        }
        return "No Agent-Session trailer recorded"
    }

    private func doneBySummary(commit: GitCommitEntry, details: CommitProvenanceDetails?) -> String {
        if let sessions = details?.agentSessions, !sessions.isEmpty {
            return sessions.joined(separator: " → ")
        }
        return "No agent session found; last commit by \(commit.author)"
    }

    private func askedBySummary(details: CommitProvenanceDetails?, assignmentEvent: StoreEvent?) -> String {
        if let trailer = details?.askedByTrailer, !trailer.isEmpty {
            return trailer
        }
        if let event = assignmentEvent {
            return "\(event.actor) · \(event.type)"
        }
        return "No assignment linked"
    }
}

// MARK: - Subviews

private struct CommitTimelineRow: View {
    let commit: GitCommitEntry
    let details: CommitProvenanceDetails?
    let linkedEventCount: Int
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    private var hasSessionTrailer: Bool {
        if let sessions = details?.agentSessions {
            return !sessions.isEmpty
        }
        return false
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    Text(commit.subject)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(isSelected || hasSessionTrailer ? NaradaTheme.ink : NaradaTheme.body)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    Text(commit.shortHash)
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                        .fixedSize()
                }

                if let sessions = details?.agentSessions, !sessions.isEmpty {
                    HStack(spacing: 8) {
                        Text(sessions.joined(separator: " → "))
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.body)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text(NaradaTimeFormat.human(commit.dateISO))
                            .font(NaradaType.meta)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.muted)
                            .fixedSize()
                    }
                } else {
                    HStack(spacing: 8) {
                        Text("No agent session found; last commit by \(commit.author)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(NaradaTheme.muted)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text(NaradaTimeFormat.human(commit.dateISO))
                            .font(NaradaType.meta)
                            .monospacedDigit()
                            .foregroundStyle(NaradaTheme.muted)
                            .fixedSize()
                    }
                }

                if linkedEventCount > 0 || !commit.pushed {
                    HStack(spacing: 8) {
                        if !commit.pushed {
                            Text("local only")
                                .font(NaradaType.mono)
                                .foregroundStyle(NaradaTheme.warning)
                        }
                        if linkedEventCount > 0 {
                            Text("\(linkedEventCount) event\(linkedEventCount == 1 ? "" : "s") matched")
                                .font(NaradaType.meta)
                                .monospacedDigit()
                                .foregroundStyle(NaradaTheme.accent)
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(isSelected ? NaradaTheme.canvasSoft : (isHovered ? NaradaTheme.canvasHover.opacity(0.6) : NaradaTheme.canvasCard))
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .strokeBorder(
                        isSelected ? NaradaTheme.accentBorder : NaradaTheme.adaptiveHairline,
                        style: StrokeStyle(lineWidth: 1, dash: (details != nil && !hasSessionTrailer && !isSelected) ? [4, 3] : [])
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(Motion.hover, value: isHovered)
    }
}

private struct StoryDisclosureRow<Content: View>: View {
    let title: String
    let trailing: String
    @Binding var isExpanded: Bool
    @ViewBuilder let content: () -> Content
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                NaradaSound.shared.play(.toggle)
                withAnimation(Motion.animation(.state)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    NaradaIcon(isExpanded ? .caretDown : .caretRight, size: 12)
                        .foregroundStyle(NaradaTheme.muted)
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(NaradaTheme.ink)
                    Spacer(minLength: 8)
                    Text(trailing)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(isHovered ? NaradaTheme.canvasHover.opacity(0.5) : Color.clear)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }

            if isExpanded {
                content()
                    .padding(.leading, 36)
                    .padding(.trailing, 16)
                    .padding(.bottom, 12)
                    .padding(.top, 2)
                    .transition(.opacity)
            }
        }
    }
}
