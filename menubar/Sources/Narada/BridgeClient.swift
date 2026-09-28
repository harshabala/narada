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

// MARK: - Networking

/// Talks to the local Narada bridge over HTTP + SSE. Base URL is
/// http://127.0.0.1:<NaradaPaths.bridgePort> only; the bearer token is read
/// from NaradaPaths.bridgeTokenPath and re-read once on a 401.
final class BridgeClient {
    let port: Int
    private let tokenPath: String
    private var tokenStore: TokenStore
    private let session: URLSession

    init(port: Int = NaradaPaths.bridgePort, tokenPath: String = NaradaPaths.bridgeTokenPath) {
        self.port = port
        self.tokenPath = tokenPath
        self.tokenStore = TokenStore(path: tokenPath)
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    var baseURL: URL { URL(string: "http://127.0.0.1:\(port)")! }
    var eventsURL: URL { baseURL.appendingPathComponent("/api/events") }

    func currentToken(forceReload: Bool = false) -> String? {
        tokenStore.token(forceReload: forceReload)
    }

    private func makeRequest(path: String, query: [URLQueryItem], token: String) -> URLRequest {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 5
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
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

    func storeEvents(project: String? = nil, since: Int = 0, limit: Int = 200) async throws -> [StoreEvent] {
        var query = [URLQueryItem(name: "since", value: String(since)), URLQueryItem(name: "limit", value: String(limit))]
        if let project { query.append(URLQueryItem(name: "project", value: project)) }
        let data = try await send(path: "/api/store-events", query: query)
        return try JSONDecoder().decode(StoreEventsResponse.self, from: data).events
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
                    for try await line in bytes.lines {
                        continuation.yield(line)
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
