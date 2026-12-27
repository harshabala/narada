import Combine
import Darwin
import Foundation

enum NaradaProductType: String, CaseIterable, Codable, Identifiable, Sendable {
    case macOSApp = "macOS App"
    case chromeExtension = "Chrome Extension"
    case webApp = "Web App"
    case cli = "CLI Tool"
    case library = "Library"
    case service = "Backend / Service"
    case other = "Other"

    var id: String { rawValue }
}

struct NaradaProjectGoal: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var title: String
    var done: Bool

    init(id: String = UUID().uuidString, title: String, done: Bool = false) {
        self.id = id
        self.title = title
        self.done = done
    }
}

struct NaradaProjectMeta: Codable, Equatable, Sendable {
    var project: String
    var about: String
    var productType: NaradaProductType
    var goals: [NaradaProjectGoal]
    var prdMarkdown: String
    var repoPath: String?
    var updatedAt: Date

    init(
        project: String,
        about: String = "",
        productType: NaradaProductType = .other,
        goals: [NaradaProjectGoal] = [],
        prdMarkdown: String = "",
        repoPath: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.project = project
        self.about = about
        self.productType = productType
        self.goals = goals
        self.prdMarkdown = prdMarkdown
        self.repoPath = repoPath
        self.updatedAt = updatedAt
    }
}

@MainActor
final class ProjectMetaStore: ObservableObject {
    @Published private(set) var entries: [String: NaradaProjectMeta] = [:]
    @Published private(set) var lastError: String?

    private let baseDirectoryURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(baseDirectoryURL: URL? = nil) {
        if let baseDirectoryURL {
            self.baseDirectoryURL = baseDirectoryURL
        } else {
            self.baseDirectoryURL = URL(
                fileURLWithPath: "\(NaradaPaths.naradaHome)/project-meta",
                isDirectory: true
            )
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    /// Sanitizes a project name into a safe single-component filename slug containing only `[a-zA-Z0-9._-]`.
    nonisolated static func sanitizeSlug(_ project: String) -> String {
        let allowed = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"
        )
        var result = ""
        result.reserveCapacity(project.count)
        for scalar in project.unicodeScalars {
            if allowed.contains(scalar) {
                result.unicodeScalars.append(scalar)
            } else {
                result.append("-")
            }
        }

        while result.hasPrefix(".") || result.hasPrefix("-") {
            result.removeFirst()
        }
        while result.hasSuffix(".") || result.hasSuffix("-") {
            result.removeLast()
        }

        if result.isEmpty || result == "." || result == ".." {
            return "default"
        }
        return result
    }

    func fileURL(for project: String) -> URL {
        let slug = Self.sanitizeSlug(project)
        return baseDirectoryURL
            .appendingPathComponent("\(slug).json", isDirectory: false)
            .standardizedFileURL
    }

    /// Returns cached or disk-backed metadata for `project`, falling back to a clean default
    /// with an auto-detected local `repoPath` if no file exists yet.
    /// Does not mutate `@Published` state so it is safe to call from SwiftUI view bodies.
    func load(project: String) -> NaradaProjectMeta {
        if let cached = entries[project] {
            return cached
        }

        let url = fileURL(for: project)
        if let data = try? Data(contentsOf: url),
           let decoded = try? decoder.decode(NaradaProjectMeta.self, from: data)
        {
            return decoded
        }

        return NaradaProjectMeta(
            project: project,
            about: "",
            productType: .other,
            goals: [],
            prdMarkdown: "",
            repoPath: GitRepoService.detectRepoPath(project: project),
            updatedAt: Date()
        )
    }

    /// Atomically persists metadata to disk with `0600` permissions and updates the published cache.
    func save(_ meta: NaradaProjectMeta) {
        var updated = meta
        updated.updatedAt = Date()

        do {
            let fm = FileManager.default
            try fm.createDirectory(
                at: baseDirectoryURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: NSNumber(value: Int16(0o700))]
            )

            let destination = fileURL(for: updated.project)
            let parent = destination.deletingLastPathComponent()
            guard parent.standardizedFileURL == baseDirectoryURL.standardizedFileURL else {
                lastError = "Refusing to write project metadata outside \(baseDirectoryURL.path)."
                return
            }

            let data = try encoder.encode(updated)
            let tempURL = baseDirectoryURL
                .appendingPathComponent(".\(Self.sanitizeSlug(updated.project)).\(UUID().uuidString).tmp")

            let fd = Darwin.open(tempURL.path, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
            guard fd >= 0 else {
                throw NSError(
                    domain: NSPOSIXErrorDomain,
                    code: Int(errno),
                    userInfo: [NSLocalizedDescriptionKey: "Failed to create temporary metadata file."]
                )
            }

            var closed = false
            defer {
                if !closed {
                    _ = Darwin.close(fd)
                }
            }

            try data.withUnsafeBytes { rawBuffer in
                guard let baseAddress = rawBuffer.baseAddress else { return }
                var bytesRemaining = rawBuffer.count
                var offset = 0
                while bytesRemaining > 0 {
                    let written = Darwin.write(fd, baseAddress.advanced(by: offset), bytesRemaining)
                    if written < 0 {
                        if errno == EINTR { continue }
                        throw NSError(
                            domain: NSPOSIXErrorDomain,
                            code: Int(errno),
                            userInfo: [NSLocalizedDescriptionKey: "Failed writing project metadata."]
                        )
                    }
                    bytesRemaining -= written
                    offset += written
                }
            }

            _ = Darwin.fchmod(fd, S_IRUSR | S_IWUSR)
            _ = Darwin.fsync(fd)
            _ = Darwin.close(fd)
            closed = true

            if Darwin.rename(tempURL.path, destination.path) != 0 {
                let code = errno
                try? fm.removeItem(at: tempURL)
                throw NSError(
                    domain: NSPOSIXErrorDomain,
                    code: Int(code),
                    userInfo: [NSLocalizedDescriptionKey: "Failed moving project metadata into place."]
                )
            }

            entries[updated.project] = updated
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }
}
