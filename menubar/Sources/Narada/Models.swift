import Foundation
import ServiceManagement
import SwiftUI

enum NaradaPaths {
    static var home: String { FileManager.default.homeDirectoryForCurrentUser.path }

    static var naradaHome: String {
        if let env = ProcessInfo.processInfo.environment["NARADA_HOME"], !env.isEmpty {
            return env
        }
        return "\(home)/.narada"
    }

    static var configPath: String { "\(naradaHome)/config.toml" }
    static var bridgeTokenPath: String { "\(naradaHome)/token" }
    static var humanTokenPath: String { "\(naradaHome)/human.token" }

    /// Simple line-oriented reader for top-level `key = "value"` pairs in `~/.narada/config.toml`.
    static func configValue(_ key: String, configContent: String? = nil) -> String? {
        let raw = configContent ?? (try? String(contentsOfFile: configPath, encoding: .utf8)) ?? ""
        for line in raw.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("[") { continue }
            let parts = trimmed.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let candidateKey = parts[0].trimmingCharacters(in: .whitespaces)
            guard candidateKey == key else { continue }
            var value = parts[1].trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2 {
                value.removeFirst()
                value.removeLast()
            }
            if !value.isEmpty { return value }
        }
        return nil
    }

    static var isObsidianConfigured: Bool {
        if let env = ProcessInfo.processInfo.environment["OBSIDIAN_VAULT_PATH"], !env.isEmpty {
            return true
        }
        if let configured = configValue("obsidian_vault"), !configured.isEmpty {
            return true
        }
        return false
    }

    /// Mirrors `resolveVault` in lib/paths.ts so the app and CLI always pick the same export folder.
    /// `obsidian_vault` is an integration setting, never an export location. The legacy iCloud folder
    /// is only used where the CLI would pin it: no config.toml yet, a legacy `My Projects` folder, and
    /// nothing under the default export folder (the CLI then writes it to config.toml on first use).
    static func resolveExportDir(
        env: [String: String],
        home: String,
        configContent: String?,
        isDirectory: (String) -> Bool,
        hasProjects: (String) -> Bool
    ) -> (path: String, source: String) {
        if let dir = env["NARADA_EXPORT_DIR"], !dir.isEmpty {
            return (dir, "NARADA_EXPORT_DIR environment variable")
        }
        if let dir = env["OBSIDIAN_VAULT_PATH"], !dir.isEmpty {
            return (dir, "OBSIDIAN_VAULT_PATH (deprecated environment alias)")
        }
        let defaultDir = "\(home)/.narada/export"
        guard let config = configContent else {
            let legacy = "\(home)/Library/Mobile Documents/iCloud~md~obsidian/Documents"
            if isDirectory("\(legacy)/My Projects") && !hasProjects("\(defaultDir)/My Projects") {
                return (legacy, "Legacy iCloud export folder (pinned to config.toml on first CLI use)")
            }
            return (defaultDir, "Default location (~/.narada/export)")
        }
        if let dir = configValue("export_dir", configContent: config), !dir.isEmpty {
            return (dir, "~/.narada/config.toml (export_dir)")
        }
        return (defaultDir, "Default location (~/.narada/export)")
    }

    private static var resolvedExport: (path: String, source: String) {
        let fm = FileManager.default
        return resolveExportDir(
            env: ProcessInfo.processInfo.environment,
            home: home,
            configContent: try? String(contentsOfFile: configPath, encoding: .utf8),
            isDirectory: { path in
                var isDir: ObjCBool = false
                return fm.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
            },
            hasProjects: { path in
                ((try? fm.contentsOfDirectory(atPath: path)) ?? []).contains { name in
                    var isDir: ObjCBool = false
                    return !name.hasPrefix(".") && fm.fileExists(atPath: "\(path)/\(name)", isDirectory: &isDir) && isDir.boolValue
                }
            }
        )
    }

    static var vault: String { resolvedExport.path }

    static var exportDir: String { vault }

    static var vaultSource: String { resolvedExport.source }

    static var projectionMode: String {
        let env = ProcessInfo.processInfo.environment
        if let mode = env["NARADA_PROJECTION"], !mode.isEmpty {
            return mode
        }
        if let mode = configValue("projection"), !mode.isEmpty {
            return mode
        }
        return "store"
    }

    static var projects: String {
        let myProjects = "\(vault)/My Projects"
        if FileManager.default.fileExists(atPath: myProjects) || isObsidianConfigured {
            return myProjects
        }
        return vault
    }


    static var defaultSearchDirs: [String] {
        var dirs: [String] = []
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            dirs.append(contentsOf: pathEnv.split(separator: ":").map(String.init).filter { !$0.isEmpty })
        }
        let fallbacks = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.bun/bin",
            "\(home)/.local/bin",
        ]
        for dir in fallbacks where !dirs.contains(dir) {
            dirs.append(dir)
        }
        return dirs
    }

    static func resolveExecutable(
        named name: String,
        envKey: String? = nil,
        configKey: String? = nil,
        searchDirs: [String]? = nil,
        fallbackDir: String,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        configContent: String? = nil,
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> String {
        if let envKey, let override = environment[envKey], !override.isEmpty, isExecutable(override) {
            return override
        }
        if let configKey, let cfg = configValue(configKey, configContent: configContent), isExecutable(cfg) {
            return cfg
        }
        let dirs = searchDirs ?? defaultSearchDirs
        for dir in dirs {
            let candidate = "\(dir)/\(name)"
            if isExecutable(candidate) {
                return candidate
            }
        }
        return "\(fallbackDir)/\(name)"
    }

    static var bun: String {
        resolveExecutable(
            named: "bun",
            envKey: "NARADA_BUN_BIN",
            configKey: "bun_path",
            fallbackDir: "\(home)/.bun/bin"
        )
    }

    static var naradaCLIBinary: String {
        resolveExecutable(
            named: "narada",
            envKey: "NARADA_BIN",
            configKey: "narada_path",
            fallbackDir: "\(home)/.local/bin"
        )
    }

    static var repoRoot: String {
        if let env = ProcessInfo.processInfo.environment["NARADA_ROOT"], !env.isEmpty {
            return env
        }
        return "\(home)/.config/narada"
    }

    static var httpServer: String { "\(repoRoot)/http-server.ts" }
    static var cli: String { "\(repoRoot)/cli.ts" }
    static var vaultName: String { URL(fileURLWithPath: vault).lastPathComponent }

    /// Bridge HTTP port. Defaults to 4040 (the real app's bridge); overridable via
    /// NARADA_PORT so a test instance can attach to an isolated bridge.
    static var bridgePort: Int {
        if let raw = ProcessInfo.processInfo.environment["NARADA_PORT"], let port = Int(raw), port > 0 {
            return port
        }
        if let cfgPort = configValue("port"), let port = Int(cfgPort), port > 0 {
            return port
        }
        return 4040
    }
}

enum ProjectStatus: String, CaseIterable {
    case inProgress = "in_progress"
    case completed
    case blocked
    case needsReview = "needs_review"
    case planning
    case unknown

    var label: String {
        switch self {
        case .inProgress: return "In progress"
        case .completed: return "Done"
        case .blocked: return "Blocked"
        case .needsReview: return "Needs review"
        case .planning: return "Planning"
        case .unknown: return "Idle"
        }
    }

    var color: Color {
        switch self {
        case .inProgress: return NaradaTheme.statusActive
        case .completed: return NaradaTheme.statusSuccess
        case .blocked: return NaradaTheme.statusBlocked
        case .needsReview: return NaradaTheme.statusReview
        case .planning: return NaradaTheme.statusPlanning
        case .unknown: return NaradaTheme.statusIdle
        }
    }

    var rank: Int {
        switch self {
        case .blocked: return 0
        case .needsReview: return 1
        case .inProgress: return 2
        case .planning: return 3
        case .unknown: return 4
        case .completed: return 5
        }
    }
}

typealias Status = ProjectStatus

struct ProjectItem: Identifiable, Equatable {
    let id: String
    let name: String
    let status: ProjectStatus
    let lastAgent: String
    let lastUpdated: String
    let activeFocus: String
    let handoffTarget: String?
    let staleHandoff: Bool
    var pendingApprovalId: String?
    var isExecutorRunning: Bool

    init(
        id: String,
        name: String,
        status: ProjectStatus,
        lastAgent: String,
        lastUpdated: String,
        activeFocus: String,
        handoffTarget: String?,
        staleHandoff: Bool,
        pendingApprovalId: String? = nil,
        isExecutorRunning: Bool = false
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.lastAgent = lastAgent
        self.lastUpdated = lastUpdated
        self.activeFocus = activeFocus
        self.handoffTarget = handoffTarget
        self.staleHandoff = staleHandoff
        self.pendingApprovalId = pendingApprovalId
        self.isExecutorRunning = isExecutorRunning
    }

    var attentionRank: Int {
        if pendingApprovalId != nil { return -1 }
        if status == .blocked { return 0 }
        if status == .needsReview { return 1 }
        if staleHandoff { return 2 }
        return status.rank + 3
    }

    // The canonical attention predicate used for rails, badges, and notifications
    var needsAttention: Bool {
        pendingApprovalId != nil || status == .blocked || status == .needsReview || staleHandoff
    }

    var railColor: Color {
        if pendingApprovalId != nil { return NaradaTheme.accent }
        if status == .blocked { return NaradaTheme.blocked }
        if status == .needsReview { return NaradaTheme.review }
        if staleHandoff { return NaradaTheme.planning }
        return status.color
    }
}

enum HubSheet: Identifiable, Equatable {
    case newProject
    case settings
    case welcomeWizard
    case archiveConfirm(ProjectItem)

    var id: String {
        switch self {
        case .newProject: return "newProject"
        case .settings: return "settings"
        case .welcomeWizard: return "welcomeWizard"
        case .archiveConfirm(let item): return "archive-\(item.id)"
        }
    }
}

typealias Project = ProjectItem

enum ProjectFilter: String, CaseIterable, Identifiable {
    case attention = "Attention"
    case active = "Active"
    case all = "All"
    case done = "Done"
    var id: String { rawValue }
}

enum LoginLaunch {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ on: Bool) throws {
        if on {
            try SMAppService.mainApp.register()
        } else if SMAppService.mainApp.status == .enabled {
            try SMAppService.mainApp.unregister()
        }
    }
}

// Supporting agent & summary models
enum AgentRole: String, Codable, CaseIterable {
    case pm
    case architect
    case coder
    case reviewer
    case test
}

struct Agent: Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    let role: AgentRole?

    init(id: String, name: String, role: AgentRole? = nil) {
        self.id = id
        self.name = name
        self.role = role
    }
}

struct RunSummary: Identifiable, Equatable {
    let id: String
    let timestamp: Date
    let agent: String
    let summary: String

    init(id: String, timestamp: Date, agent: String, summary: String) {
        self.id = id
        self.timestamp = timestamp
        self.agent = agent
        self.summary = summary
    }
}

struct ReviewItem: Identifiable, Equatable {
    let id: String
    let title: String
    let author: String
    let date: Date

    init(id: String, title: String, author: String, date: Date) {
        self.id = id
        self.title = title
        self.author = author
        self.date = date
    }
}

struct SupervisorConfigDTO: Codable, Equatable {
    var autostart: Bool?
    var max_cycles: Int?
    var max_minutes: Int?
    var claim_ttl_s: Int?
    var executor: String?

    enum CodingKeys: String, CodingKey {
        case autostart
        case max_cycles
        case max_minutes
        case claim_ttl_s
        case executor
    }

    init(
        autostart: Bool? = nil,
        max_cycles: Int? = nil,
        max_minutes: Int? = nil,
        claim_ttl_s: Int? = nil,
        executor: String? = nil
    ) {
        self.autostart = autostart
        self.max_cycles = max_cycles
        self.max_minutes = max_minutes
        self.claim_ttl_s = claim_ttl_s
        self.executor = executor
    }
}

struct ProjectConfigResponse: Codable {
    let ok: Bool
    let project: String
    let rootPath: String?
    let supervisor: SupervisorConfigDTO?
}
