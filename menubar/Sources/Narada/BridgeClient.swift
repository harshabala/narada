import Foundation

// MARK: - Wire models (mirror http-server.ts / lib/store.ts)

struct AttentionEntry: Codable, Equatable {
    let project: String
    let reasons: [String]
}

struct AttentionResponse: Codable {
    let attention: [AttentionEntry]
}

/// A lenient JSON value, used only to pick a few fields out of an event's
/// free-form `payload` (e.g. the goal_check exit code and tail) without
/// having to model every event payload shape.
enum JSONValue: Codable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([JSONValue].self) {
            self = .array(array)
        } else if let object = try? container.decode([String: JSONValue].self) {
            self = .object(object)
        } else {
            self = .null
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let dict) = self { return dict[key] }
        return nil
    }

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var intValue: Int? {
        if case .number(let value) = self { return Int(value) }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }
}

struct StoreEvent: Codable, Identifiable, Equatable {
    let id: Int
    let ts: String
    let project: String
    let actor: String
    let type: String
    let summary: String
    var payload: JSONValue?

    private enum CodingKeys: String, CodingKey {
        case id, ts, project, actor, type, summary, payload
    }

    init(id: Int, ts: String, project: String, actor: String, type: String, summary: String, payload: JSONValue? = nil) {
        self.id = id
        self.ts = ts
        self.project = project
        self.actor = actor
        self.type = type
        self.summary = summary
        self.payload = payload
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        ts = try container.decode(String.self, forKey: .ts)
        project = try container.decode(String.self, forKey: .project)
        actor = try container.decode(String.self, forKey: .actor)
        type = try container.decode(String.self, forKey: .type)
        summary = try container.decode(String.self, forKey: .summary)
        payload = try container.decodeIfPresent(JSONValue.self, forKey: .payload)
    }
}

struct StoreEventsResponse: Codable { let events: [StoreEvent] }

struct TaskDTO: Codable, Identifiable, Equatable {
    let id: String
    let project: String
    let title: String
    let status: String // "open" | "claimed" | "done"
    let claimOwner: String?
    let claimUntil: String?
    let claimId: String?

    init(
        id: String,
        project: String,
        title: String,
        status: String,
        claimOwner: String?,
        claimUntil: String?,
        claimId: String? = nil
    ) {
        self.id = id
        self.project = project
        self.title = title
        self.status = status
        self.claimOwner = claimOwner
        self.claimUntil = claimUntil
        self.claimId = claimId
    }
}

// MARK: - Phase 2 Wire Models (Live HUD, Brief, Learnings, Roster, Assignments, Route, Recipes, Cache)

struct LivePlanItemDTO: Codable, Equatable, Sendable {
    let text: String
    let state: String // "pending" | "in_progress" | "done"
}

struct LivePlanDTO: Codable, Equatable, Sendable {
    let items: [LivePlanItemDTO]
}

struct LiveEventDTO: Codable, Equatable, Sendable {
    let agent: String
    let session_id: String
    let model: String?
    let project: String?
    let ts: String
    let kind: String
    let tool: String?
    let target: String?
    let status: String?
    let duration_ms: Int?
    let plan: LivePlanDTO?
    let text: String?
}

struct LiveSessionSnapshotDTO: Codable, Identifiable, Equatable, Sendable {
    let session_id: String
    let agent: String
    let project: String?
    let model: String?
    let started_ts: String
    let last_ts: String
    let last_kind: String
    let waiting: Bool
    let failed: Bool
    let ended: Bool
    let tool: String?
    let target: String?
    let plan: LivePlanDTO?
    let prompt: String?
    let thinking: String?
    let seen_paths: [String]
    let edited_paths: [String]
    let events: [LiveEventDTO]

    var id: String { session_id }
}

struct LiveSessionsResponse: Codable { let sessions: [LiveSessionSnapshotDTO] }

struct BriefResponseDTO: Codable, Equatable, Sendable {
    let brief: String
    let tokens: Int
    let budget: Int
    let prefixId: String
    let briefId: String
}

struct LearningDTO: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let project: String
    let type: String // "decision" | "dead_end" | "gotcha" | "module_map"
    let text: String
    let files: [String]
    let source: String
}

struct LearningsResponse: Codable { let project: String; let learnings: [LearningDTO] }

struct RosterEntryDTO: Codable, Identifiable, Equatable, Sendable {
    let name: String
    let launch: String
    let tier: String
    let suitedTo: String
    var id: String { name }
}

struct RosterResponse: Codable { let roster: [RosterEntryDTO] }

struct AssignmentSpecDTO: Codable, Equatable, Sendable {
    let goal: String
    let scope: String
    let steps: [String]
    let done_when: String
    let constraints: [String]
    let report_back: String
}

struct AssignmentDTO: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let project: String
    let taskId: String
    let from: String
    let to: String
    let spec: AssignmentSpecDTO
    let state: String
    let result: String
    let supersededBy: String?
}

struct AssignmentsResponse: Codable { let assignments: [AssignmentDTO] }

struct RouteRankedItemDTO: Codable, Equatable, Sendable {
    let agent: String
    let score: Double
}

struct RouteSuggestionDTO: Codable, Equatable, Sendable {
    let agent: String?
    let reason: String
    let ranked: [RouteRankedItemDTO]
    let warnings: [String]
}

struct RecipeSummaryDTO: Codable, Identifiable, Equatable, Sendable {
    let name: String
    let title: String
    let description: String
    let path: String
    let source: String
    var id: String { "\(source):\(name)" }
}

struct RecipesResponse: Codable { let recipes: [RecipeSummaryDTO] }

struct CacheDailyBucketDTO: Codable, Equatable, Sendable {
    let day: String
    let sessions: Int
    let cached: Int
    let fresh: Int
    let total: Int
}

struct AgentCacheRowDTO: Codable, Equatable, Sendable {
    let agent: String
    let sessions: Int
    let cached: Int
    let fresh: Int
    let total: Int
    let hitRatio: Double?
}

struct CacheSummaryDTO: Codable, Equatable, Sendable {
    let ready: Bool
    let project: String?
    let windowDays: Int
    let sessions: Int
    let cached: Int
    let fresh: Int
    let total: Int
    let hitRatio: Double?
    let byAgent: [AgentCacheRowDTO]
    let daily: [CacheDailyBucketDTO]
}

// MARK: - Phase 3 Wire Models (OTel & recipe_runs)

struct OtelStatusDTO: Codable, Equatable, Sendable {
    let listening: Bool
    let port: Int
    let error: String?
    let calls: Int
    let snippet: String
}

struct ModelCallDTO: Codable, Identifiable, Equatable, Sendable {
    let id: Int
    let session_id: String
    let agent: String
    let ts: String
    let model: String
    let input: Int
    let output: Int
    let cache_read: Int
    let cache_write: Int
    let cost_usd: Double
    let duration_ms: Int
    let tool: String
    let kind: String
}

struct ModelCallsResponse: Codable { let calls: [ModelCallDTO] }

struct RecipeRunDTO: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let recipe: String
    let project: String
    let agent: String
    let assignment_id: String?
    let started_ts: String
    let ended_ts: String?
    let session_id: String?
    let match: String
    let tokens: Int?
    let outcome: String
    let checks_passed: String?
}

struct RecipeStatsDTO: Codable, Equatable, Sendable {
    let recipe: String
    let total: Int
    let verifiedDone: Int
    let verifiedTotal: Int
    let successRate: Double?
}

struct RecipeRunsResponse: Codable {
    let runs: [RecipeRunDTO]
    let stats: [RecipeStatsDTO]
}

struct TasksResponse: Codable { let tasks: [TaskDTO] }

struct IssueDTO: Codable, Identifiable, Equatable {
    let id: Int
    let project: String
    let severity: String // "info" | "warn" | "error"
    let status: String // "open" | "closed"
    let title: String
    let evidence: String?
    let ts: String
}

struct IssuesResponse: Codable { let issues: [IssueDTO] }

/// One audit row: metadata only (tool, actor, outcome, timing), never arguments or tokens.
struct AuditEntryDTO: Codable, Identifiable, Equatable {
    let id: Int
    let ts: String
    let transport: String
    let tool: String
    let project: String?
    let actor: String?
    let ok: Bool
    let errorCode: String?
    let durationMs: Int
    let bytesIn: Int
    let bytesOut: Int
}

struct AuditResponse: Codable { let entries: [AuditEntryDTO] }

struct ApprovalDTO: Codable, Identifiable, Equatable {
    let id: String
    let project: String
    let agent: String
    let summary: String
    let status: String
    let expiresAt: String?
    let resolvedAt: String?
    let ts: String?
    let diff: String?

    init(
        id: String,
        project: String,
        agent: String,
        summary: String,
        status: String = "pending",
        expiresAt: String? = nil,
        resolvedAt: String? = nil,
        ts: String? = nil,
        diff: String? = nil
    ) {
        self.id = id
        self.project = project
        self.agent = agent
        self.summary = summary
        self.status = status
        self.expiresAt = expiresAt
        self.resolvedAt = resolvedAt
        self.ts = ts
        self.diff = diff
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case approvalId = "approval_id"
        case approvalIdCamel = "approvalId"
        case project
        case agent
        case actor
        case summary
        case actionSummary = "action_summary"
        case actionSummaryCamel = "actionSummary"
        case status
        case expiresAt = "expires_at"
        case expiresAtCamel = "expiresAt"
        case resolvedAt = "resolved_at"
        case resolvedAtCamel = "resolvedAt"
        case ts
        case createdAt = "created_at"
        case createdAtCamel = "createdAt"
        case diff
        case patch
        case metadataJson = "metadata_json"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try c.decodeIfPresent(String.self, forKey: .id) {
            id = v
        } else if let v = try c.decodeIfPresent(String.self, forKey: .approvalId) {
            id = v
        } else if let v = try c.decodeIfPresent(String.self, forKey: .approvalIdCamel) {
            id = v
        } else if let intId = try? c.decodeIfPresent(Int.self, forKey: .id) {
            id = String(intId)
        } else {
            id = UUID().uuidString
        }
        project = (try? c.decodeIfPresent(String.self, forKey: .project)) ?? ""
        agent = (try? c.decodeIfPresent(String.self, forKey: .agent))
            ?? (try? c.decodeIfPresent(String.self, forKey: .actor))
            ?? "agent"
        summary = (try? c.decodeIfPresent(String.self, forKey: .summary))
            ?? (try? c.decodeIfPresent(String.self, forKey: .actionSummary))
            ?? (try? c.decodeIfPresent(String.self, forKey: .actionSummaryCamel))
            ?? "Permission requested"
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "pending"
        expiresAt = (try? c.decodeIfPresent(String.self, forKey: .expiresAt))
            ?? (try? c.decodeIfPresent(String.self, forKey: .expiresAtCamel))
        resolvedAt = (try? c.decodeIfPresent(String.self, forKey: .resolvedAt))
            ?? (try? c.decodeIfPresent(String.self, forKey: .resolvedAtCamel))
        ts = (try? c.decodeIfPresent(String.self, forKey: .ts))
            ?? (try? c.decodeIfPresent(String.self, forKey: .createdAt))
            ?? (try? c.decodeIfPresent(String.self, forKey: .createdAtCamel))

        var resolvedDiff = (try? c.decodeIfPresent(String.self, forKey: .diff))
            ?? (try? c.decodeIfPresent(String.self, forKey: .patch))
        if resolvedDiff == nil, let metaStr = try? c.decodeIfPresent(String.self, forKey: .metadataJson),
           let data = metaStr.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            resolvedDiff = obj["diff"] as? String ?? obj["patch"] as? String ?? obj["command"] as? String
        }
        diff = resolvedDiff
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(project, forKey: .project)
        try c.encode(agent, forKey: .agent)
        try c.encode(summary, forKey: .summary)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(expiresAt, forKey: .expiresAt)
        try c.encodeIfPresent(resolvedAt, forKey: .resolvedAt)
        try c.encodeIfPresent(ts, forKey: .ts)
        try c.encodeIfPresent(diff, forKey: .diff)
    }
}

struct ApprovalsResponse: Codable { let approvals: [ApprovalDTO] }

public enum AgentAuthStatus: String, Codable, Equatable, Sendable {
    case yes = "yes"
    case no = "no"
    case unknown = "unknown"

    public var label: String {
        switch self {
        case .yes: return "Ready"
        case .no: return "Not logged in"
        case .unknown: return "Can't verify"
        }
    }
}

struct AgentStatusDTO: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let installed: Bool
    let authenticated: Bool
    let authStatus: AgentAuthStatus
    let fixCommand: String?
    let registered: Bool
    let lastSeen: String?

    init(
        id: String,
        name: String,
        installed: Bool,
        authenticated: Bool,
        authStatus: AgentAuthStatus? = nil,
        fixCommand: String? = nil,
        registered: Bool,
        lastSeen: String? = nil
    ) {
        self.id = id
        self.name = name
        self.installed = installed
        self.authenticated = authenticated
        self.authStatus = authStatus ?? (authenticated ? .yes : .unknown)
        self.fixCommand = fixCommand
        self.registered = registered
        self.lastSeen = lastSeen
    }

    private enum CodingKeys: String, CodingKey {
        case id, agent, name, installed, authenticated, registered
        case authStatus
        case auth
        case fixCommand
        case lastSeen = "last_seen"
        case lastSeenCamel = "lastSeen"
        case lastMcpCall = "last_mcp_call"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawName = (try? c.decodeIfPresent(String.self, forKey: .name))
            ?? (try? c.decodeIfPresent(String.self, forKey: .agent))
            ?? (try? c.decodeIfPresent(String.self, forKey: .id))
            ?? "agent"
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? rawName.lowercased()
        name = rawName
        installed = (try? c.decodeIfPresent(Bool.self, forKey: .installed)) ?? false

        let rawAuthStr = (try? c.decodeIfPresent(String.self, forKey: .authStatus))
            ?? (try? c.decodeIfPresent(String.self, forKey: .auth))
        if let raw = rawAuthStr?.lowercased(), let parsed = AgentAuthStatus(rawValue: raw) {
            authStatus = parsed
            authenticated = (parsed == .yes)
        } else if let authBool = try? c.decodeIfPresent(Bool.self, forKey: .authenticated) {
            authenticated = authBool
            authStatus = authBool ? .yes : .no
        } else {
            authenticated = false
            authStatus = .unknown
        }

        fixCommand = try? c.decodeIfPresent(String.self, forKey: .fixCommand)
        registered = (try? c.decodeIfPresent(Bool.self, forKey: .registered)) ?? false
        lastSeen = (try? c.decodeIfPresent(String.self, forKey: .lastSeen))
            ?? (try? c.decodeIfPresent(String.self, forKey: .lastSeenCamel))
            ?? (try? c.decodeIfPresent(String.self, forKey: .lastMcpCall))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(installed, forKey: .installed)
        try c.encode(authenticated, forKey: .authenticated)
        try c.encode(authStatus.rawValue, forKey: .authStatus)
        try c.encodeIfPresent(fixCommand, forKey: .fixCommand)
        try c.encode(registered, forKey: .registered)
        try c.encodeIfPresent(lastSeen, forKey: .lastSeen)
    }
}

// MARK: - Token loading (pure, testable independent of the filesystem)

/// Loads and caches the bridge bearer token, re-reading from disk on demand
/// (e.g. after a 401) in case the token file rotated.
struct TokenStore {
    private var cached: String?
    let path: String

    init(path: String) {
        self.path = path
    }

    /// - Parameter read: injected so tests can simulate the token file's contents
    ///   without touching disk.
    mutating func token(forceReload: Bool, read: (String) -> String? = TokenStore.readFile) -> String? {
        if !forceReload, let cached { return cached }
        guard let raw = read(path) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        cached = trimmed
        return trimmed
    }

    static func readFile(_ path: String) -> String? {
        try? String(contentsOfFile: path, encoding: .utf8)
    }
}

enum BridgeError: Error, Equatable {
    case noToken
    case invalidResponse
    case http(Int)
    case decoding
}

// MARK: - SSE parsing (pure, testable independent of networking)

struct SSEEvent: Equatable {
    let event: String
    let data: String
}

/// Line-oriented Server-Sent Events parser. Feed it one line at a time (no
/// trailing newline); it returns a fully-assembled event when a blank line
/// terminates one, per the SSE spec. Comment lines (leading `:`, used for
/// keep-alives) and unrecognized fields are ignored.
struct SSELineParser {
    private var eventName = "message"
    private var dataLines: [String] = []

    mutating func feed(line: String) -> SSEEvent? {
        if line.isEmpty {
            defer {
                eventName = "message"
                dataLines = []
            }
            guard !dataLines.isEmpty else { return nil }
            return SSEEvent(event: eventName, data: dataLines.joined(separator: "\n"))
        }
        if line.hasPrefix(":") { return nil }

        guard let colonIndex = line.firstIndex(of: ":") else {
            // A bare field name with no value; nothing we act on.
            return nil
        }
        let field = String(line[line.startIndex..<colonIndex])
        var value = String(line[line.index(after: colonIndex)...])
        if value.hasPrefix(" ") { value.removeFirst() }

        switch field {
        case "event": eventName = value
        case "data": dataLines.append(value)
        default: break
        }
        return nil
    }
}

extension AgentStatusDTO {
    /// Decodes `narada connect --status --json`, which emits
    /// `{"agents":[…]}`; a bare array is also accepted. Nil when unparseable or empty.
    static func decodeList(_ data: Data) -> [AgentStatusDTO]? {
        struct Wrapped: Decodable { let agents: [AgentStatusDTO] }
        let decoder = JSONDecoder()
        let list = (try? decoder.decode(Wrapped.self, from: data).agents)
            ?? (try? decoder.decode([AgentStatusDTO].self, from: data))
        guard let list, !list.isEmpty else { return nil }
        return list
    }
}

/// Splits a byte stream into SSE lines, keeping blank lines.
/// `URLSession.AsyncBytes.lines` drops blank lines, but SSE ends every event
/// with one, so SSELineParser would never dispatch. Accepts LF, CRLF and CR.
struct SSEByteLineSplitter {
    private var buffer: [UInt8] = []
    private var lastWasCR = false

    mutating func feed(_ byte: UInt8) -> String? {
        switch byte {
        case 0x0A: // LF
            if lastWasCR { lastWasCR = false; return nil } // second half of CRLF
            return flush()
        case 0x0D: // CR
            lastWasCR = true
            return flush()
        default:
            lastWasCR = false
            buffer.append(byte)
            return nil
        }
    }

    private mutating func flush() -> String {
        defer { buffer.removeAll(keepingCapacity: true) }
        return String(decoding: buffer, as: UTF8.self)
    }
}

// MARK: - Networking

/// Talks to the local Narada bridge over HTTP + SSE. Base URL is
/// http://127.0.0.1:<NaradaPaths.bridgePort> only; the bearer token is read
/// from NaradaPaths.bridgeTokenPath and re-read once on a 401.
final class BridgeClient {
    let port: Int
    private let tokenPath: String
    private let humanTokenPath: String
    private var tokenStore: TokenStore
    private var humanTokenStore: TokenStore
    private let session: URLSession

    init(
        port: Int = NaradaPaths.bridgePort,
        tokenPath: String = NaradaPaths.bridgeTokenPath,
        humanTokenPath: String = NaradaPaths.humanTokenPath
    ) {
        self.port = port
        self.tokenPath = tokenPath
        self.humanTokenPath = humanTokenPath
        self.tokenStore = TokenStore(path: tokenPath)
        self.humanTokenStore = TokenStore(path: humanTokenPath)
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    var baseURL: URL { URL(string: "http://127.0.0.1:\(port)")! }
    var eventsURL: URL { baseURL.appendingPathComponent("/api/events") }

    func currentToken(forceReload: Bool = false) -> String? {
        tokenStore.token(forceReload: forceReload)
    }

    func currentHumanToken(forceReload: Bool = false) -> String? {
        humanTokenStore.token(forceReload: forceReload)
    }

    private func makeRequest(
        path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        body: Data? = nil,
        token: String
    ) -> URLRequest {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.timeoutInterval = 5
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func send(path: String, query: [URLQueryItem] = []) async throws -> Data {
        guard let token = currentToken() else { throw BridgeError.noToken }
        let (data, response) = try await session.data(for: makeRequest(path: path, query: query, token: token))
        guard var http = response as? HTTPURLResponse else { throw BridgeError.invalidResponse }

        if http.statusCode == 401, let reloaded = currentToken(forceReload: true) {
            let (retryData, retryResponse) = try await session.data(for: makeRequest(path: path, query: query, token: reloaded))
            guard let retryHTTP = retryResponse as? HTTPURLResponse else { throw BridgeError.invalidResponse }
            http = retryHTTP
            guard http.statusCode == 200 else { throw BridgeError.http(http.statusCode) }
            return retryData
        }

        guard http.statusCode == 200 else { throw BridgeError.http(http.statusCode) }
        return data
    }

    func attention() async throws -> [AttentionEntry] {
        let data = try await send(path: "/api/attention")
        return try JSONDecoder().decode(AttentionResponse.self, from: data).attention
    }

    func tasks(project: String) async throws -> [TaskDTO] {
        let data = try await send(path: "/api/tasks", query: [URLQueryItem(name: "project", value: project)])
        return try JSONDecoder().decode(TasksResponse.self, from: data).tasks
    }

    func issues(project: String? = nil, status: String? = nil) async throws -> [IssueDTO] {
        var query: [URLQueryItem] = []
        if let project { query.append(URLQueryItem(name: "project", value: project)) }
        if let status { query.append(URLQueryItem(name: "status", value: status)) }
        let data = try await send(path: "/api/issues", query: query)
        return try JSONDecoder().decode(IssuesResponse.self, from: data).issues
    }

    func audit(project: String, limit: Int = 200) async throws -> [AuditEntryDTO] {
        let query = [URLQueryItem(name: "project", value: project), URLQueryItem(name: "limit", value: String(limit))]
        let data = try await send(path: "/api/audit", query: query)
        return try JSONDecoder().decode(AuditResponse.self, from: data).entries
    }

    func capacity() async throws -> CapacityPayload {
        let data = try await send(path: "/api/capacity")
        return try JSONDecoder().decode(CapacityPayload.self, from: data)
    }

    func ownerView(project: String) async throws -> OwnerViewDTO {
        let data = try await send(path: "/api/owner-view", query: [URLQueryItem(name: "project", value: project)])
        return try JSONDecoder().decode(OwnerViewDTO.self, from: data)
    }

    func storeEvents(project: String? = nil, since: Int = 0, limit: Int = 200) async throws -> [StoreEvent] {
        var query = [URLQueryItem(name: "since", value: String(since)), URLQueryItem(name: "limit", value: String(limit))]
        if let project { query.append(URLQueryItem(name: "project", value: project)) }
        let data = try await send(path: "/api/store-events", query: query)
        return try JSONDecoder().decode(StoreEventsResponse.self, from: data).events
    }

    func approvals(project: String? = nil, status: String? = "pending") async throws -> [ApprovalDTO] {
        var query: [URLQueryItem] = []
        if let project { query.append(URLQueryItem(name: "project", value: project)) }
        if let status { query.append(URLQueryItem(name: "status", value: status)) }
        let data = try await send(path: "/api/approvals", query: query)
        if let wrapped = try? JSONDecoder().decode(ApprovalsResponse.self, from: data) {
            return wrapped.approvals
        }
        return (try? JSONDecoder().decode([ApprovalDTO].self, from: data)) ?? []
    }

    /// Resolves a pending approval using the human-only bearer token (`~/.narada/human.token`).
    func resolveApproval(id: String, approve: Bool) async throws {
        guard let humanToken = currentHumanToken() ?? currentHumanToken(forceReload: true) else {
            throw BridgeError.noToken
        }
        let payload: [String: Any] = [
            "id": id,
            "approval_id": id,
            "decision": approve ? "approved" : "denied",
            "approved": approve,
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let req = makeRequest(
            path: "/api/approvals/resolve",
            method: "POST",
            body: body,
            token: humanToken
        )
        let (_, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw BridgeError.invalidResponse }
        if http.statusCode == 401, let reloaded = currentHumanToken(forceReload: true) {
            let retryReq = makeRequest(
                path: "/api/approvals/resolve",
                method: "POST",
                body: body,
                token: reloaded
            )
            let (_, retryResp) = try await session.data(for: retryReq)
            guard let retryHTTP = retryResp as? HTTPURLResponse, (200..<300).contains(retryHTTP.statusCode) else {
                throw BridgeError.http((retryResp as? HTTPURLResponse)?.statusCode ?? -1)
            }
            return
        }
        guard (200..<300).contains(http.statusCode) else {
            throw BridgeError.http(http.statusCode)
        }
    }

    func createTask(project: String, title: String) async throws -> String {
        guard let token = currentToken() else { throw BridgeError.noToken }
        let payload: [String: Any] = ["project": project, "title": title]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let req = makeRequest(path: "/api/tasks", method: "POST", body: body, token: token)
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BridgeError.http((response as? HTTPURLResponse)?.statusCode ?? 500)
        }
        struct TaskCreateRes: Codable { let taskId: String }
        return try JSONDecoder().decode(TaskCreateRes.self, from: data).taskId
    }

    func completeTask(project: String, taskId: String) async throws {
        guard let token = currentToken() else { throw BridgeError.noToken }
        let payload: [String: Any] = ["project": project, "taskId": taskId]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let req = makeRequest(path: "/api/tasks/complete", method: "POST", body: body, token: token)
        let (_, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BridgeError.http((response as? HTTPURLResponse)?.statusCode ?? 500)
        }
    }

    func unclaimTask(project: String, taskId: String, claimId: String? = nil, done: Bool = false) async throws {
        guard let token = currentToken() else { throw BridgeError.noToken }
        var payload: [String: Any] = ["project": project, "taskId": taskId, "done": done, "actor": "human"]
        if let claimId, !claimId.isEmpty { payload["claimId"] = claimId }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let req = makeRequest(path: "/api/tasks/unclaim", method: "POST", body: body, token: token)
        let (_, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BridgeError.http((response as? HTTPURLResponse)?.statusCode ?? 500)
        }
    }

    func heartbeatTask(project: String, taskId: String, claimId: String? = nil, ttlSeconds: Int = 900) async throws -> String {
        guard let token = currentToken() else { throw BridgeError.noToken }
        var payload: [String: Any] = ["project": project, "taskId": taskId, "ttlSeconds": ttlSeconds]
        if let claimId, !claimId.isEmpty { payload["claimId"] = claimId }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let req = makeRequest(path: "/api/tasks/heartbeat", method: "POST", body: body, token: token)
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BridgeError.http((response as? HTTPURLResponse)?.statusCode ?? 500)
        }
        struct HeartbeatRes: Codable { let expiresAt: String }
        return try JSONDecoder().decode(HeartbeatRes.self, from: data).expiresAt
    }

    func liveSessions(project: String? = nil) async throws -> [LiveSessionSnapshotDTO] {
        var query: [URLQueryItem] = []
        if let project, !project.isEmpty { query.append(URLQueryItem(name: "project", value: project)) }
        let data = try await send(path: "/api/live", query: query)
        return try JSONDecoder().decode(LiveSessionsResponse.self, from: data).sessions
    }

    func brief(project: String) async throws -> BriefResponseDTO {
        let data = try await send(path: "/api/brief", query: [URLQueryItem(name: "project", value: project)])
        return try JSONDecoder().decode(BriefResponseDTO.self, from: data)
    }

    func learnings(project: String) async throws -> [LearningDTO] {
        let data = try await send(path: "/api/learnings", query: [URLQueryItem(name: "project", value: project)])
        return try JSONDecoder().decode(LearningsResponse.self, from: data).learnings
    }

    func roster() async throws -> [RosterEntryDTO] {
        let data = try await send(path: "/api/roster")
        return try JSONDecoder().decode(RosterResponse.self, from: data).roster
    }

    func assignments(project: String) async throws -> [AssignmentDTO] {
        let data = try await send(path: "/api/assignments", query: [URLQueryItem(name: "project", value: project)])
        return try JSONDecoder().decode(AssignmentsResponse.self, from: data).assignments
    }

    func routeSuggestion(weight: String = "standard", paths: [String] = []) async throws -> RouteSuggestionDTO {
        var query = [URLQueryItem(name: "weight", value: weight)]
        if !paths.isEmpty { query.append(URLQueryItem(name: "paths", value: paths.joined(separator: ","))) }
        let data = try await send(path: "/api/route", query: query)
        return try JSONDecoder().decode(RouteSuggestionDTO.self, from: data)
    }

    func recipes(project: String? = nil) async throws -> [RecipeSummaryDTO] {
        var query: [URLQueryItem] = []
        if let project, !project.isEmpty { query.append(URLQueryItem(name: "project", value: project)) }
        let data = try await send(path: "/api/recipes", query: query)
        return try JSONDecoder().decode(RecipesResponse.self, from: data).recipes
    }

    func cacheSummary(project: String? = nil, days: Int = 7) async throws -> CacheSummaryDTO {
        var query = [URLQueryItem(name: "days", value: String(days))]
        if let project, !project.isEmpty { query.append(URLQueryItem(name: "project", value: project)) }
        let data = try await send(path: "/api/usage/cache", query: query)
        return try JSONDecoder().decode(CacheSummaryDTO.self, from: data)
    }

    func otelStatus() async throws -> OtelStatusDTO {
        let data = try await send(path: "/api/otel/status")
        return try JSONDecoder().decode(OtelStatusDTO.self, from: data)
    }

    func otelCalls(sessionId: String? = nil, limit: Int = 50) async throws -> [ModelCallDTO] {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let sessionId, !sessionId.isEmpty { query.append(URLQueryItem(name: "session_id", value: sessionId)) }
        let data = try await send(path: "/api/otel/calls", query: query)
        return try JSONDecoder().decode(ModelCallsResponse.self, from: data).calls
    }

    func recipeRuns(project: String? = nil) async throws -> RecipeRunsResponse {
        var query: [URLQueryItem] = []
        if let project, !project.isEmpty { query.append(URLQueryItem(name: "project", value: project)) }
        let data = try await send(path: "/api/recipes/runs", query: query)
        return try JSONDecoder().decode(RecipeRunsResponse.self, from: data)
    }

    func startRecipeRun(recipe: String, project: String, agent: String? = nil) async throws -> RecipeRunDTO {
        guard let token = currentToken() else { throw BridgeError.noToken }
        var payload: [String: Any] = ["recipe": recipe, "project": project]
        if let agent, !agent.isEmpty { payload["agent"] = agent }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let req = makeRequest(path: "/api/recipes/runs", method: "POST", body: body, token: token)
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BridgeError.http((response as? HTTPURLResponse)?.statusCode ?? 500)
        }
        struct CreateRes: Codable { let run: RecipeRunDTO }
        return try JSONDecoder().decode(CreateRes.self, from: data).run
    }

    func setGoalCheck(project: String, check: String, description: String? = nil, runNow: Bool = false) async throws {
        guard let token = currentToken() else { throw BridgeError.noToken }
        var dict: [String: Any] = ["project": project, "check": check, "runNow": runNow]
        if let description { dict["description"] = description }
        let body = try JSONSerialization.data(withJSONObject: dict)
        let req = makeRequest(path: "/api/goal", method: "POST", body: body, token: token)
        let (_, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BridgeError.http((response as? HTTPURLResponse)?.statusCode ?? 500)
        }
    }

    func projectConfig(project: String) async throws -> ProjectConfigResponse {
        let data = try await send(path: "/api/project/config", query: [URLQueryItem(name: "project", value: project)])
        return try JSONDecoder().decode(ProjectConfigResponse.self, from: data)
    }

    func updateSupervisorConfig(project: String, config: SupervisorConfigDTO) async throws {
        guard let token = currentToken() else { throw BridgeError.noToken }
        var dict: [String: Any] = ["project": project]
        if let autostart = config.autostart { dict["autostart"] = autostart }
        if let max_cycles = config.max_cycles { dict["max_cycles"] = max_cycles }
        if let max_minutes = config.max_minutes { dict["max_minutes"] = max_minutes }
        if let claim_ttl_s = config.claim_ttl_s { dict["claim_ttl_s"] = claim_ttl_s }
        if let executor = config.executor { dict["executor"] = executor }
        let body = try JSONSerialization.data(withJSONObject: dict)
        let req = makeRequest(path: "/api/project/supervisor", method: "POST", body: body, token: token)
        let (_, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BridgeError.http((response as? HTTPURLResponse)?.statusCode ?? 500)
        }
    }

    /// Opens the SSE stream, one attempt. The caller (BridgeEventStream) owns
    /// reconnect/backoff; this just parses lines as they arrive.
    func streamLines() async throws -> AsyncThrowingStream<String, Error> {
        guard let token = currentToken() else { throw BridgeError.noToken }
        var request = URLRequest(url: eventsURL)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 3600
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw BridgeError.http((response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    // Not `bytes.lines`: it drops the blank lines SSE events end with.
                    var splitter = SSEByteLineSplitter()
                    for try await byte in bytes {
                        if let line = splitter.feed(byte) {
                            continuation.yield(line)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Consumes the bridge's SSE stream and republishes typed events, with a
/// capped exponential backoff reconnect loop.
@MainActor
final class BridgeEventStream {
    private let client: BridgeClient
    private var runLoop: Task<Void, Never>?
    private(set) var isConnected = false

    var onStoreEvent: ((StoreEvent) -> Void)?
    var onAttention: (([AttentionEntry]) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?
    var onHeartbeat: ((Date) -> Void)?

    private let minBackoff: TimeInterval
    private let maxBackoff: TimeInterval

    init(client: BridgeClient, minBackoff: TimeInterval = 1, maxBackoff: TimeInterval = 16) {
        self.client = client
        self.minBackoff = minBackoff
        self.maxBackoff = maxBackoff
    }

    func start() {
        guard runLoop == nil else { return }
        runLoop = Task { [weak self] in
            guard let self else { return }
            var backoff = self.minBackoff
            while !Task.isCancelled {
                do {
                    try await self.connectOnce()
                    backoff = self.minBackoff
                } catch {
                    // fall through to backoff + retry
                }
                await self.setConnected(false)
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: UInt64(backoff * 1_000_000_000))
                backoff = min(backoff * 2, self.maxBackoff)
            }
        }
    }

    func stop() {
        runLoop?.cancel()
        runLoop = nil
        setConnectedSync(false)
    }

    private func setConnected(_ value: Bool) async {
        setConnectedSync(value)
    }

    private func setConnectedSync(_ value: Bool) {
        guard isConnected != value else { return }
        isConnected = value
        onConnectionChange?(value)
    }

    private func connectOnce() async throws {
        var parser = SSELineParser()
        let stream = try await client.streamLines()
        for try await line in stream {
            if let event = parser.feed(line: line) {
                handle(event)
            }
        }
    }

    private func handle(_ event: SSEEvent) {
        switch event.event {
        case "connected":
            setConnectedSync(true)
        case "heartbeat":
            setConnectedSync(true)
            onHeartbeat?(Date())
        case "store_event":
            guard let data = event.data.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode(StoreEvent.self, from: data) else { return }
            setConnectedSync(true)
            onStoreEvent?(decoded)
        case "attention":
            guard let data = event.data.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode(AttentionResponse.self, from: data) else { return }
            setConnectedSync(true)
            onAttention?(decoded.attention)
        default:
            break
        }
    }
}
