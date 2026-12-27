import Combine
import Foundation

enum SkillCategory: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case ui = "UI & Frontend"
    case backend = "Backend & Arch"
    case quality = "Code Quality"
    case brand = "Brand & Theming"
    case workflow = "Workflow"
    case other = "Other"

    var id: String { rawValue }
}

struct NaradaSkill: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let description: String
    let category: SkillCategory
    let filePath: String
    let markdown: String
    let byteCount: Int
    let modifiedAt: Date?
    let sourceRoot: String
}

enum SkillLibraryError: LocalizedError, Sendable {
    case invalidName
    case alreadyExists(String)
    case outsideAllowedRoots(String)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidName:
            return "Skill name must contain at least one letter or digit."
        case .alreadyExists(let path):
            return "A skill already exists at \(path)."
        case .outsideAllowedRoots(let path):
            return "Refusing to modify skill outside allowed skill directories: \(path)"
        case .writeFailed(let message):
            return message
        }
    }
}

@MainActor
final class SkillLibraryStore: ObservableObject {
    @Published var skills: [NaradaSkill] = []
    @Published var isLoading = false
    @Published var lastError: String?

    nonisolated private static let maxSkills = 150
    private var scanGeneration = 0

    static var defaultSkillRoots: [String] {
        let home = NaradaPaths.home
        return [
            "\(home)/.agents/skills",
            "\(home)/.gemini/antigravity/skills",
        ]
    }

    private let skillRoots: [String]

    init(skillRoots: [String]? = nil) {
        self.skillRoots = skillRoots ?? Self.defaultSkillRoots
    }

    /// Scans configured skill roots off the main thread for `*/SKILL.md` files (capped at 150).
    func scan() {
        scanGeneration += 1
        let generation = scanGeneration
        let roots = skillRoots
        isLoading = true
        lastError = nil

        Task { [weak self] in
            let discovered = await Task.detached(priority: .utility) {
                Self.performScan(roots: roots, limit: Self.maxSkills)
            }.value

            guard let self, self.scanGeneration == generation else { return }
            self.skills = discovered
            self.isLoading = false
        }
    }

    /// Saves updated markdown atomically back to the skill's existing `SKILL.md` and refreshes.
    func saveSkill(_ skill: NaradaSkill, newMarkdown: String) throws {
        guard isInsideAllowedRoots(filePath: skill.filePath) else {
            throw SkillLibraryError.outsideAllowedRoots(skill.filePath)
        }

        guard let data = newMarkdown.data(using: .utf8) else {
            throw SkillLibraryError.writeFailed("Unable to encode skill markdown as UTF-8.")
        }

        let targetURL = URL(fileURLWithPath: skill.filePath)
        try data.write(to: targetURL, options: .atomic)
        if let idx = skills.firstIndex(where: { $0.id == skill.id }) {
            let frontmatter = Self.parseFrontmatter(newMarkdown)
            let updatedName = Self.nonEmpty(frontmatter["name"]) ?? skill.name
            let updatedDescription = Self.nonEmpty(frontmatter["description"]) ?? skill.description
            let updatedCategory: SkillCategory
            if let explicit = Self.nonEmpty(frontmatter["category"]),
               let matched = SkillCategory(rawValue: explicit),
               matched != .all
            {
                updatedCategory = matched
            } else {
                updatedCategory = Self.inferCategory(name: updatedName, description: updatedDescription)
            }
            skills[idx] = NaradaSkill(
                id: skill.id,
                name: updatedName,
                description: updatedDescription,
                category: updatedCategory,
                filePath: skill.filePath,
                markdown: newMarkdown,
                byteCount: data.count,
                modifiedAt: Date(),
                sourceRoot: skill.sourceRoot
            )
        }
        scan()
    }

    /// Creates a new skill at `~/.agents/skills/<slug>/SKILL.md` (refusing to overwrite existing) and rescans.
    func createSkill(
        name: String,
        description: String,
        category: SkillCategory,
        body: String
    ) throws {
        let slug = Self.sanitizeSlug(name)
        guard !slug.isEmpty else {
            throw SkillLibraryError.invalidName
        }

        guard let primaryRoot = skillRoots.first else {
            throw SkillLibraryError.writeFailed("No skill directory configured.")
        }

        let fm = FileManager.default
        let rootURL = URL(fileURLWithPath: primaryRoot, isDirectory: true)
        let skillDir = rootURL.appendingPathComponent(slug, isDirectory: true)
        let fileURL = skillDir.appendingPathComponent("SKILL.md", isDirectory: false)

        if fm.fileExists(atPath: skillDir.path) || fm.fileExists(atPath: fileURL.path) {
            throw SkillLibraryError.alreadyExists(skillDir.path)
        }

        try fm.createDirectory(at: skillDir, withIntermediateDirectories: true)

        let escapedName = Self.yamlScalar(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? slug : name)
        let escapedDescription = Self.yamlScalar(description)
        var frontmatterLines = [
            "---",
            "name: \(escapedName)",
            "description: \(escapedDescription)",
        ]
        if category != .all && category != .other {
            frontmatterLines.append("category: \(Self.yamlScalar(category.rawValue))")
        }
        frontmatterLines.append("---")

        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let markdown = frontmatterLines.joined(separator: "\n") + "\n\n" + (trimmedBody.isEmpty ? "# \(name.trimmingCharacters(in: .whitespacesAndNewlines))\n" : trimmedBody + "\n")

        guard let data = markdown.data(using: .utf8) else {
            throw SkillLibraryError.writeFailed("Unable to encode new skill markdown as UTF-8.")
        }

        try data.write(to: fileURL, options: .atomic)
        scan()
    }

    /// Moves a skill directory to the Trash if and only if it is a direct child inside an allowed skill root.
    func deleteSkill(_ skill: NaradaSkill) throws {
        let skillDir = URL(fileURLWithPath: skill.filePath).deletingLastPathComponent()
        guard isDirectChildOfAllowedRoots(directoryURL: skillDir) else {
            throw SkillLibraryError.outsideAllowedRoots(skillDir.path)
        }

        try FileManager.default.trashItem(at: skillDir, resultingItemURL: nil)
        skills.removeAll { $0.id == skill.id }
        scan()
    }

    // MARK: - Path Safety

    private func resolvedAllowedRootURLs() -> [URL] {
        skillRoots.map {
            URL(fileURLWithPath: $0, isDirectory: true)
                .resolvingSymlinksInPath()
                .standardizedFileURL
        }
    }

    private func isInsideAllowedRoots(filePath: String) -> Bool {
        let resolvedFile = URL(fileURLWithPath: filePath)
            .resolvingSymlinksInPath()
            .standardizedFileURL
        let fileDir = resolvedFile.deletingLastPathComponent()
        return isDirectChildOfAllowedRoots(directoryURL: fileDir)
    }

    private func isDirectChildOfAllowedRoots(directoryURL: URL) -> Bool {
        let resolvedDir = directoryURL
            .resolvingSymlinksInPath()
            .standardizedFileURL
        let parent = resolvedDir.deletingLastPathComponent()
        for root in resolvedAllowedRootURLs() {
            if parent == root && resolvedDir != root {
                return true
            }
        }
        return false
    }

    // MARK: - Scanning & Parsing

    nonisolated private static func performScan(roots: [String], limit: Int) -> [NaradaSkill] {
        let fm = FileManager.default
        var seenResolvedPaths = Set<String>()
        var results: [NaradaSkill] = []

        for rootPath in roots {
            if results.count >= limit { break }
            let rootURL = URL(fileURLWithPath: rootPath, isDirectory: true)
            let resolvedRoot = rootURL.resolvingSymlinksInPath().standardizedFileURL

            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: resolvedRoot.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }

            guard let entries = try? fm.contentsOfDirectory(
                at: resolvedRoot,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for entry in entries {
                if results.count >= limit { break }
                guard (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                    continue
                }

                let skillFileURL = entry.appendingPathComponent("SKILL.md", isDirectory: false)
                let resolvedFileURL = skillFileURL.resolvingSymlinksInPath().standardizedFileURL

                guard fm.fileExists(atPath: resolvedFileURL.path),
                      seenResolvedPaths.insert(resolvedFileURL.path).inserted,
                      let data = try? Data(contentsOf: resolvedFileURL),
                      let markdown = String(data: data, encoding: .utf8)
                else {
                    continue
                }

                let modifiedAt = (try? resolvedFileURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                let frontmatter = parseFrontmatter(markdown)
                let fallbackName = entry.lastPathComponent
                let name = nonEmpty(frontmatter["name"]) ?? fallbackName
                let description = nonEmpty(frontmatter["description"]) ?? ""
                let category: SkillCategory
                if let explicit = nonEmpty(frontmatter["category"]),
                   let matched = SkillCategory(rawValue: explicit),
                   matched != .all
                {
                    category = matched
                } else {
                    category = inferCategory(name: name, description: description)
                }

                results.append(
                    NaradaSkill(
                        id: resolvedFileURL.path,
                        name: name,
                        description: description,
                        category: category,
                        filePath: resolvedFileURL.path,
                        markdown: markdown,
                        byteCount: data.count,
                        modifiedAt: modifiedAt,
                        sourceRoot: rootPath
                    )
                )
            }
        }

        results.sort {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        return results
    }

    nonisolated private static func parseFrontmatter(_ markdown: String) -> [String: String] {
        let lines = markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        guard let first = lines.first?.trimmingCharacters(in: .whitespaces), first == "---" else {
            return [:]
        }

        var endIndex: Int?
        for idx in 1..<lines.count {
            if lines[idx].trimmingCharacters(in: .whitespaces) == "---" {
                endIndex = idx
                break
            }
        }
        guard let closeIdx = endIndex, closeIdx > 1 else {
            return [:]
        }

        var values: [String: String] = [:]
        var idx = 1
        while idx < closeIdx {
            let rawLine = lines[idx]
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || rawLine.hasPrefix(" ") || rawLine.hasPrefix("\t") {
                idx += 1
                continue
            }

            guard let colonIndex = rawLine.firstIndex(of: ":") else {
                idx += 1
                continue
            }

            let key = rawLine[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let rawValue = rawLine[rawLine.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)

            if rawValue == ">" || rawValue == ">-" || rawValue == "|" || rawValue == "|-" {
                var blockLines: [String] = []
                idx += 1
                while idx < closeIdx {
                    let nextLine = lines[idx]
                    if nextLine.hasPrefix(" ") || nextLine.hasPrefix("\t") || nextLine.trimmingCharacters(in: .whitespaces).isEmpty {
                        blockLines.append(nextLine.trimmingCharacters(in: .whitespaces))
                        idx += 1
                    } else {
                        break
                    }
                }
                let separator = rawValue.hasPrefix("|") ? "\n" : " "
                values[key] = blockLines
                    .filter { !$0.isEmpty }
                    .joined(separator: separator)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                continue
            } else {
                values[key] = unquoteYAML(String(rawValue))
                idx += 1
            }
        }

        return values
    }

    nonisolated private static func unquoteYAML(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        if trimmed.count >= 2,
           (trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"")) ||
           (trimmed.hasPrefix("'") && trimmed.hasSuffix("'"))
        {
            let inner = String(trimmed.dropFirst().dropLast())
            if trimmed.hasPrefix("\"") {
                return inner
                    .replacingOccurrences(of: "\\\"", with: "\"")
                    .replacingOccurrences(of: "\\n", with: " ")
                    .replacingOccurrences(of: "\\\\", with: "\\")
            }
            return inner.replacingOccurrences(of: "''", with: "'")
        }
        return trimmed
    }

    nonisolated private static func yamlScalar(_ value: String) -> String {
        let collapsed = value
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let escaped = collapsed
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    nonisolated private static func sanitizeSlug(_ name: String) -> String {
        let lower = name.lowercased()
        var slug = ""
        var previousDash = false

        for scalar in lower.unicodeScalars {
            let isAlnum = (scalar.value >= 97 && scalar.value <= 122) || (scalar.value >= 48 && scalar.value <= 57)
            if isAlnum {
                slug.unicodeScalars.append(scalar)
                previousDash = false
            } else if !previousDash && !slug.isEmpty {
                slug.append("-")
                previousDash = true
            }
        }

        while slug.hasSuffix("-") {
            slug.removeLast()
        }
        return slug
    }

    nonisolated private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    nonisolated private static func inferCategory(name: String, description: String) -> SkillCategory {
        let combined = "\(name) \(description)".lowercased()
        let tokens = Set(
            combined.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        )

        func matches(_ keywords: [String], phrases: [String] = []) -> Bool {
            for kw in keywords where tokens.contains(kw) {
                return true
            }
            for phrase in phrases where combined.contains(phrase) {
                return true
            }
            return false
        }

        if matches(
            ["brand", "branding", "theme", "theming", "palette", "color", "colors", "logo", "typography", "font", "fonts"],
            phrases: ["design system", "brand voice", "color palette"]
        ) {
            return .brand
        }

        if matches(
            ["ui", "ux", "frontend", "swiftui", "react", "css", "html", "tailwind", "shadcn", "layout", "component", "components", "animation", "animations", "motion", "accessibility", "a11y", "hover", "canvas", "slide", "slides", "interface", "liquid", "glass"],
            phrases: ["web app", "landing page", "design token"]
        ) {
            return .ui
        }

        if matches(
            ["test", "tests", "testing", "tdd", "debug", "debugging", "review", "audit", "security", "lint", "bug", "bugs", "refactor", "performance", "proofread", "quality", "verification", "eval", "evaluation", "scanner", "scan", "owasp", "threat"],
            phrases: ["code review", "unit test", "supply chain", "bug fix"]
        ) {
            return .quality
        }

        if matches(
            ["backend", "api", "apis", "server", "database", "sql", "cloudflare", "worker", "workers", "fastapi", "rust", "python", "architecture", "system", "auth", "firebase", "firestore", "rag", "llm", "mcp", "schema", "concurrency", "electron", "bun", "typescript", "swift", "cache", "caching"],
            phrases: ["system design", "structured output", "vector database"]
        ) {
            return .backend
        }

        if matches(
            ["workflow", "workflows", "plan", "planning", "brainstorm", "brainstorming", "commit", "git", "pr", "deploy", "launch", "automation", "schedule", "doc", "docs", "documentation", "readme", "adr", "postmortem", "research", "interview", "resume", "cv", "meeting", "notion", "obsidian", "prompt", "agent", "agents", "swarm", "context"],
            phrases: ["codebase audit", "implementation plan", "deep research"]
        ) {
            return .workflow
        }

        return .other
    }
}
