import Foundation
import ServiceManagement
import SwiftUI

enum NaradaPaths {
    static var home: String { FileManager.default.homeDirectoryForCurrentUser.path }

    static var vault: String {
        ProcessInfo.processInfo.environment["OBSIDIAN_VAULT_PATH"]
            ?? "\(home)/Library/Mobile Documents/iCloud~md~obsidian/Documents"
    }

    static var projects: String { "\(vault)/My Projects" }
    static var bun: String { "\(home)/.bun/bin/bun" }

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
        return 4040
    }

    static var naradaHome: String {
        if let env = ProcessInfo.processInfo.environment["NARADA_HOME"], !env.isEmpty {
            return env
        }
        return "\(home)/.narada"
    }

    static var bridgeTokenPath: String { "\(naradaHome)/token" }
    static var naradaCLIBinary: String { "\(home)/.local/bin/narada" }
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

    var attentionRank: Int {
        if status == .blocked { return 0 }
        if status == .needsReview { return 1 }
        if staleHandoff { return 2 }
        return status.rank + 3
    }

    // The canonical attention predicate used for rails, badges, and notifications
    var needsAttention: Bool {
        status == .blocked || status == .needsReview || staleHandoff
    }

    var railColor: Color {
        if status == .blocked { return NaradaTheme.blocked }
        if status == .needsReview { return NaradaTheme.review }
        if staleHandoff { return NaradaTheme.planning }
        return status.color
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
