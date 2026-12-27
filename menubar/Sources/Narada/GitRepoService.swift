import Darwin
import Foundation

struct GitCommitEntry: Identifiable, Equatable, Sendable {
    let hash: String
    var id: String { hash }
    let shortHash: String
    let subject: String
    let author: String
    let dateISO: String
    let pushed: Bool
}

struct GitRepoStatus: Equatable, Sendable {
    let connected: Bool
    let repoPath: String?
    let remoteURL: String?
    let githubSlug: String?
    let branch: String?
    let dirtyCount: Int
    let ahead: Int
    let behind: Int
    let lastSyncedAt: Date?
    let commits: [GitCommitEntry]
    let error: String?

    static func disconnected(repoPath: String? = nil, error: String? = nil) -> GitRepoStatus {
        GitRepoStatus(
            connected: false,
            repoPath: repoPath,
            remoteURL: nil,
            githubSlug: nil,
            branch: nil,
            dirtyCount: 0,
            ahead: 0,
            behind: 0,
            lastSyncedAt: nil,
            commits: [],
            error: error
        )
    }
}

enum GitRepoError: LocalizedError, Sendable {
    case invalidRepository(String)
    case gitUnavailable
    case timedOut(String)
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidRepository(let path):
            return "Not a git repository: \(path)"
        case .gitUnavailable:
            return "/usr/bin/git is not available."
        case .timedOut(let action):
            return "Git \(action) timed out."
        case .commandFailed(let message):
            return message.isEmpty ? "Git command failed." : message
        }
    }
}

enum GitRepoService {
    private static let gitBinaryPath = "/usr/bin/git"

    /// Detects a local git repository path for `project` using optional override,
    /// project/global Narada TOML hints, standard developer folders, and Narada's own repo root.
    static func detectRepoPath(project: String, overridePath: String? = nil) -> String? {
        let trimmedProject = project.trimmingCharacters(in: .whitespacesAndNewlines)
        let home = NaradaPaths.home
        var candidates: [String] = []

        if let overridePath, !overridePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            candidates.append(expandPath(overridePath))
        }

        let safeProjectComponent = isSafePathComponent(trimmedProject) ? trimmedProject : nil

        if let name = safeProjectComponent {
            // Check per-project export metadata (.narada/project.toml) if present.
            let projectTomlPath = "\(NaradaPaths.projects)/\(name)/.narada/project.toml"
            if let hinted = readTOMLRepoPath(at: projectTomlPath, keys: ["repo_path", "repo", "path"]) {
                candidates.append(expandPath(hinted))
            }

            candidates.append("\(home)/Developer/\(name)")
            candidates.append("\(home)/Developer/\(name.lowercased())")
            candidates.append("\(home)/Documents/Projects/\(name)")
            candidates.append("\(home)/code/\(name)")
            candidates.append("\(home)/Projects/\(name)")
        }

        if let globalHint = readTOMLRepoPath(
            at: NaradaPaths.configPath,
            keys: ["repo_\(trimmedProject.lowercased())", "repo_path"]
        ), trimmedProject.lowercased() == "narada" || globalHint.lowercased().hasSuffix("/\(trimmedProject.lowercased())") {
            candidates.append(expandPath(globalHint))
        }

        if trimmedProject.lowercased() == "narada" {
            candidates.append(NaradaPaths.repoRoot)
        }

        var seen = Set<String>()
        for rawCandidate in candidates {
            let candidate = URL(fileURLWithPath: rawCandidate).standardizedFileURL.path
            guard seen.insert(candidate).inserted else { continue }
            if isGitRepository(candidate) {
                return candidate
            }
        }
        return nil
    }

    /// Parses `owner/repo` from HTTPS, HTTP, or SSH GitHub remote URLs.
    static func parseGitHubSlug(from remoteURL: String) -> String? {
        let trimmed = remoteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lower = trimmed.lowercased()
        var pathPart: String?

        if lower.hasPrefix("git@github.com:") {
            pathPart = String(trimmed.dropFirst("git@github.com:".count))
        } else if let url = URL(string: trimmed),
                  let host = url.host?.lowercased(),
                  host == "github.com" || host == "www.github.com"
        {
            pathPart = url.path
        }

        guard var rawPath = pathPart else { return nil }
        while rawPath.hasPrefix("/") { rawPath.removeFirst() }
        while rawPath.hasSuffix("/") { rawPath.removeLast() }
        if rawPath.lowercased().hasSuffix(".git") {
            rawPath.removeLast(4)
        }

        let parts = rawPath.split(separator: "/").map(String.init)
        guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return "\(parts[0])/\(parts[1])"
    }

    /// Inspects local git state and recent commit history off the main thread.
    static func inspect(project: String, overridePath: String? = nil) async -> GitRepoStatus {
        await Task.detached(priority: .utility) {
            guard let repoPath = detectRepoPath(project: project, overridePath: overridePath) else {
                return .disconnected()
            }
            guard FileManager.default.isExecutableFile(atPath: gitBinaryPath) else {
                return .disconnected(repoPath: repoPath, error: GitRepoError.gitUnavailable.localizedDescription)
            }

            let remoteResult = runGit(args: ["-C", repoPath, "remote", "get-url", "origin"], timeout: 5)
            let remoteURL: String? = remoteResult.exitCode == 0
                ? nonEmptyTrimmed(remoteResult.stdout)
                : nil
            let githubSlug = remoteURL.flatMap { parseGitHubSlug(from: $0) }

            let branchResult = runGit(args: ["-C", repoPath, "rev-parse", "--abbrev-ref", "HEAD"], timeout: 5)
            guard branchResult.exitCode == 0 else {
                let message = nonEmptyTrimmed(branchResult.stderr) ?? "Unable to read git branch."
                return .disconnected(repoPath: repoPath, error: message)
            }
            let branch = nonEmptyTrimmed(branchResult.stdout)

            let statusResult = runGit(args: ["-C", repoPath, "status", "--porcelain"], timeout: 8)
            let dirtyCount = statusResult.exitCode == 0
                ? statusResult.stdout.split(whereSeparator: \.isNewline).filter { !$0.isEmpty }.count
                : 0

            var hasUpstream = false
            var ahead = 0
            var behind = 0
            let revListResult = runGit(
                args: ["-C", repoPath, "rev-list", "--left-right", "--count", "@{u}...HEAD"],
                timeout: 5
            )
            if revListResult.exitCode == 0,
               let line = nonEmptyTrimmed(revListResult.stdout)
            {
                let counts = line.split(whereSeparator: { $0 == "\t" || $0 == " " })
                if counts.count == 2,
                   let behindVal = Int(counts[0]),
                   let aheadVal = Int(counts[1])
                {
                    hasUpstream = true
                    behind = behindVal
                    ahead = aheadVal
                }
            }

            let logResult = runGit(
                args: ["-C", repoPath, "log", "-n", "12", "--format=%H%x1f%h%x1f%s%x1f%an%x1f%aI"],
                timeout: 8
            )
            var commits: [GitCommitEntry] = []
            if logResult.exitCode == 0 {
                let lines = logResult.stdout.split(whereSeparator: \.isNewline)
                for (index, rawLine) in lines.enumerated() {
                    let fields = rawLine.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
                    guard fields.count >= 5, !fields[0].isEmpty else { continue }
                    let isPushed = hasUpstream ? (index >= ahead) : false
                    commits.append(
                        GitCommitEntry(
                            hash: fields[0],
                            shortHash: fields[1],
                            subject: fields[2],
                            author: fields[3],
                            dateISO: fields[4],
                            pushed: isPushed
                        )
                    )
                }
            }

            let lastSyncedAt = readFetchHeadDate(repoPath: repoPath)

            return GitRepoStatus(
                connected: true,
                repoPath: repoPath,
                remoteURL: remoteURL,
                githubSlug: githubSlug,
                branch: branch,
                dirtyCount: dirtyCount,
                ahead: ahead,
                behind: behind,
                lastSyncedAt: lastSyncedAt,
                commits: commits,
                error: nil
            )
        }.value
    }

    /// Runs `git fetch --prune --quiet` for the given repository path with a bounded timeout.
    static func syncFetch(repoPath: String) async -> Result<Void, Error> {
        await Task.detached(priority: .utility) {
            let expanded = URL(fileURLWithPath: expandPath(repoPath)).standardizedFileURL.path
            guard isGitRepository(expanded) else {
                return .failure(GitRepoError.invalidRepository(expanded))
            }
            guard FileManager.default.isExecutableFile(atPath: gitBinaryPath) else {
                return .failure(GitRepoError.gitUnavailable)
            }

            let result = runGit(
                args: ["-C", expanded, "fetch", "--prune", "--quiet"],
                timeout: 20
            )
            if result.timedOut {
                return .failure(GitRepoError.timedOut("fetch"))
            }
            if result.exitCode != 0 {
                let msg = nonEmptyTrimmed(result.stderr) ?? nonEmptyTrimmed(result.stdout) ?? "git fetch exited with code \(result.exitCode)."
                return .failure(GitRepoError.commandFailed(msg))
            }
            return .success(())
        }.value
    }

    // MARK: - Helpers

    private static func isGitRepository(_ path: String) -> Bool {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
            return false
        }
        return fm.fileExists(atPath: "\(path)/.git")
    }

    private static func isSafePathComponent(_ value: String) -> Bool {
        !value.isEmpty
            && value != "."
            && value != ".."
            && !value.contains("/")
            && !value.contains("\\")
    }

    private static func expandPath(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed as NSString).expandingTildeInPath
    }

    private static func nonEmptyTrimmed(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func readTOMLRepoPath(at path: String, keys: [String]) -> String? {
        guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
            return nil
        }
        for key in keys {
            if let value = NaradaPaths.configValue(key, configContent: content), !value.isEmpty {
                return value
            }
        }
        return nil
    }

    private static func readFetchHeadDate(repoPath: String) -> Date? {
        let gitDirResult = runGit(args: ["-C", repoPath, "rev-parse", "--git-dir"], timeout: 3)
        let gitDirPath: String
        if gitDirResult.exitCode == 0, let rawDir = nonEmptyTrimmed(gitDirResult.stdout) {
            if rawDir.hasPrefix("/") {
                gitDirPath = rawDir
            } else {
                gitDirPath = URL(fileURLWithPath: repoPath)
                    .appendingPathComponent(rawDir)
                    .standardizedFileURL.path
            }
        } else {
            gitDirPath = "\(repoPath)/.git"
        }

        let fetchHeadPath = "\(gitDirPath)/FETCH_HEAD"
        let attrs = try? FileManager.default.attributesOfItem(atPath: fetchHeadPath)
        return attrs?[.modificationDate] as? Date
    }

    private struct GitCommandOutput: Sendable {
        let exitCode: Int32
        let stdout: String
        let stderr: String
        let timedOut: Bool
    }

    private final class LockedData: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func set(_ newData: Data) {
            lock.lock()
            data = newData
            lock.unlock()
        }

        func get() -> Data {
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }

    private static func runGit(args: [String], timeout: TimeInterval) -> GitCommandOutput {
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

        let stdoutBox = LockedData()
        let stderrBox = LockedData()
        let readGroup = DispatchGroup()
        let exited = DispatchSemaphore(value: 0)

        process.terminationHandler = { _ in
            exited.signal()
        }

        do {
            try process.run()
        } catch {
            return GitCommandOutput(
                exitCode: -1,
                stdout: "",
                stderr: error.localizedDescription,
                timedOut: false
            )
        }

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            stdoutBox.set(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
            readGroup.leave()
        }

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            stderrBox.set(stderrPipe.fileHandleForReading.readDataToEndOfFile())
            readGroup.leave()
        }

        let waitResult = exited.wait(timeout: .now() + timeout)
        var didTimeOut = false
        if waitResult == .timedOut {
            didTimeOut = true
            process.terminate()
            _ = exited.wait(timeout: .now() + 2)
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
                _ = exited.wait(timeout: .now() + 1)
            }
        }

        _ = readGroup.wait(timeout: .now() + 2)

        let stdout = String(data: stdoutBox.get(), encoding: .utf8) ?? ""
        let stderr = String(data: stderrBox.get(), encoding: .utf8) ?? ""
        let code: Int32 = didTimeOut ? -1 : process.terminationStatus

        return GitCommandOutput(
            exitCode: code,
            stdout: stdout,
            stderr: stderr,
            timedOut: didTimeOut
        )
    }
}
