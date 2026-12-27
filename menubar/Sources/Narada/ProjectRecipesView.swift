import AppKit
import SwiftUI

// MARK: - Active Agent Options for Smart Route Preview (Claude Code, Grok, Antigravity — NO Codex)

private enum RecipeAgent: String, CaseIterable, Identifiable, Sendable {
    case claude
    case grok
    case agy

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .grok: return "Grok CLI"
        case .agy: return "Antigravity"
        }
    }

    var roleHint: String {
        switch self {
        case .claude: return "Architecture, security & review"
        case .grok: return "Drafting, synthesis & fast checks"
        case .agy: return "Design polish & UI systems"
        }
    }
}

private struct RecipeDefinition: Identifiable, Equatable, Sendable {
    let id: String
    let slug: String
    let description: String
    let defaultAgent: RecipeAgent
    let sourceLabel: String
    let filePath: String?
    let isInstalledOnDisk: Bool
}

// MARK: - Off-Main-Thread Recipe Markdown Scanner

private enum RecipeLibraryScanner {
    static let seededCatalog: [RecipeDefinition] = [
        RecipeDefinition(
            id: "seed-security-pass",
            slug: "security-pass",
            description: "Audit auth, local ports, and R7 privacy boundaries.",
            defaultAgent: .claude,
            sourceLabel: "template",
            filePath: nil,
            isInstalledOnDisk: false
        ),
        RecipeDefinition(
            id: "seed-design-polish-pass",
            slug: "design-polish-pass",
            description: "Verify 11pt floor, 6px squircles, and contrast parity.",
            defaultAgent: .agy,
            sourceLabel: "template",
            filePath: nil,
            isInstalledOnDisk: false
        ),
        RecipeDefinition(
            id: "seed-ui-library-pass",
            slug: "ui-library-pass",
            description: "Extract repeated SwiftUI controls into shared kit.",
            defaultAgent: .agy,
            sourceLabel: "template",
            filePath: nil,
            isInstalledOnDisk: false
        ),
        RecipeDefinition(
            id: "seed-public-document-case",
            slug: "public-document-case",
            description: "Draft structured release notes from commit trailers.",
            defaultAgent: .grok,
            sourceLabel: "template",
            filePath: nil,
            isInstalledOnDisk: false
        ),
        RecipeDefinition(
            id: "seed-review-and-merge",
            slug: "review-and-merge",
            description: "Run tests, verify git diff scope, and prepare merge.",
            defaultAgent: .claude,
            sourceLabel: "template",
            filePath: nil,
            isInstalledOnDisk: false
        ),
        RecipeDefinition(
            id: "seed-owner-signoff-pack",
            slug: "owner-signoff-pack",
            description: "Compile a concise PM sign-off brief for pending gates.",
            defaultAgent: .claude,
            sourceLabel: "template",
            filePath: nil,
            isInstalledOnDisk: false
        ),
    ]

    static func scan(repoPath: String?) async -> [RecipeDefinition] {
        await Task.detached(priority: .utility) {
            var roots: [(path: String, label: String)] = [
                ("\(NaradaPaths.naradaHome)/recipes", "~/.narada/recipes"),
                ("\(NaradaPaths.repoRoot)/docs/recipes", "docs/recipes"),
            ]
            if let repoPath, !repoPath.isEmpty {
                let candidate = "\(repoPath)/docs/recipes"
                if !roots.contains(where: { $0.path == candidate }) {
                    roots.append((candidate, "docs/recipes"))
                }
            }

            let fm = FileManager.default
            var found: [RecipeDefinition] = []
            var seenSlugs = Set<String>()

            for root in roots {
                guard let entries = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
                for fileName in entries.sorted() where fileName.lowercased().hasSuffix(".md") {
                    let fullPath = "\(root.path)/\(fileName)"
                    var isDir: ObjCBool = false
                    guard fm.fileExists(atPath: fullPath, isDirectory: &isDir), !isDir.boolValue else { continue }
                    guard let content = try? String(contentsOfFile: fullPath, encoding: .utf8) else { continue }

                    let stem = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
                    let parsed = parseRecipeMarkdown(content, fallbackSlug: stem)
                    let key = parsed.slug.lowercased()
                    guard seenSlugs.insert(key).inserted else { continue }

                    found.append(
                        RecipeDefinition(
                            id: fullPath,
                            slug: parsed.slug,
                            description: parsed.description,
                            defaultAgent: parsed.agent,
                            sourceLabel: root.label,
                            filePath: fullPath,
                            isInstalledOnDisk: true
                        )
                    )
                }
            }

            return found
        }.value
    }

    private struct ParsedRecipe {
        let slug: String
        let description: String
        let agent: RecipeAgent
    }

    private static func parseRecipeMarkdown(_ raw: String, fallbackSlug: String) -> ParsedRecipe {
        var frontmatter: [String: String] = [:]
        var body = raw

        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("---") {
            let lines = trimmed.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            if lines.count >= 3 {
                var closingIndex: Int?
                for idx in 1..<lines.count {
                    if lines[idx].trimmingCharacters(in: .whitespacesAndNewlines) == "---" {
                        closingIndex = idx
                        break
                    }
                }
                if let endIdx = closingIndex {
                    for line in lines[1..<endIdx] {
                        let parts = line.split(separator: ":", maxSplits: 1)
                        guard parts.count == 2 else { continue }
                        let key = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
                        var value = parts[1].trimmingCharacters(in: .whitespaces)
                        if (value.hasPrefix("\"") && value.hasSuffix("\"")) || (value.hasPrefix("'") && value.hasSuffix("'")) {
                            if value.count >= 2 {
                                value.removeFirst()
                                value.removeLast()
                            }
                        }
                        if !value.isEmpty { frontmatter[key] = value }
                    }
                    body = lines[(endIdx + 1)...].joined(separator: "\n")
                }
            }
        }

        let slug = frontmatter["name"] ?? frontmatter["slug"] ?? fallbackSlug
        let description: String = {
            if let desc = frontmatter["description"], !desc.isEmpty {
                return desc
            }
            for line in body.split(whereSeparator: \.isNewline) {
                let s = line.trimmingCharacters(in: .whitespaces)
                if !s.isEmpty && !s.hasPrefix("#") && !s.hasPrefix("```") {
                    return s
                }
            }
            return "Repeatable workflow defined in \(fallbackSlug).md."
        }()

        let agent: RecipeAgent = {
            let candidate = (frontmatter["agent"] ?? frontmatter["default_agent"] ?? "").lowercased()
            if candidate.contains("grok") { return .grok }
            if candidate.contains("agy") || candidate.contains("antigravity") { return .agy }
            return .claude
        }()

        return ParsedRecipe(slug: slug, description: description, agent: agent)
    }
}

// MARK: - Project Recipes View

struct ProjectRecipesView: View {
    @ObservedObject var hubStore: HubStore
    @ObservedObject var projectStore: ProjectStore

    @State private var installedRecipes: [RecipeDefinition] = []
    @State private var recipeRuns: [RecipeRunDTO] = []
    @State private var recipeStats: [RecipeStatsDTO] = []
    @State private var isScanning = false
    @State private var activePreviewRecipeID: String?
    @State private var selectedRouteAgent: RecipeAgent = .claude

    private var hasInstalledRecipes: Bool {
        !installedRecipes.isEmpty
    }

    private var displayedRecipes: [RecipeDefinition] {
        hasInstalledRecipes ? installedRecipes : RecipeLibraryScanner.seededCatalog
    }

    private var activeProjectSlug: String {
        if let selected = hubStore.selectedProject, !selected.isEmpty {
            return selected
        }
        return projectStore.projects.first?.name ?? "<project>"
    }

    private var recordedRecipeEvents: [StoreEvent] {
        let slugs = displayedRecipes.map { $0.slug.lowercased() }
        return hubStore.events.filter { event in
            let typeLower = event.type.lowercased()
            let summaryLower = event.summary.lowercased()
            if typeLower.contains("recipe") { return true }
            if summaryLower.contains("recipe run") { return true }
            return slugs.contains(where: { summaryLower.contains($0) })
        }
        .sorted { $0.id > $1.id }
    }

    private func matchedRunCount(for recipe: RecipeDefinition) -> Int {
        let slugLower = recipe.slug.lowercased()
        let dbCount = recipeRuns.filter { $0.recipe.lowercased() == slugLower }.count
        if dbCount > 0 { return dbCount }
        return recordedRecipeEvents.filter { ev in
            ev.summary.lowercased().contains(slugLower)
        }.count
    }

    private func matchedStats(for recipe: RecipeDefinition) -> RecipeStatsDTO? {
        let slugLower = recipe.slug.lowercased()
        return recipeStats.first { $0.recipe.lowercased() == slugLower }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            recipesSubHeader
            NaradaHairline(subtle: false)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !hasInstalledRecipes && !isScanning {
                        honestCatalogNotice
                    }

                    recipesGrid
                    recentRunsSection
                }
                .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
                .padding(.vertical, 24)
                .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(NaradaTheme.canvas)
        .onAppear {
            scanRecipes()
        }
        .onChange(of: hubStore.selectedProject) { _, _ in
            scanRecipes()
        }
        .onChange(of: hubStore.gitStatus?.repoPath) { _, _ in
            scanRecipes()
        }
    }

    // MARK: - Pinned Sub-Header

    private var recipesSubHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            HStack(spacing: 8) {
                Text("Recipes")
                    .font(NaradaType.sectionLarge)
                    .foregroundStyle(NaradaTheme.ink)
                    .lineLimit(1)
                Text("· \(displayedRecipes.count) workflows")
                    .font(NaradaType.meta)
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)
                if !hasInstalledRecipes && !isScanning {
                    Text("catalog preview")
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(NaradaTheme.canvasSoft, in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 8)

            HStack(spacing: 5) {
                Text("Verified matches only")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                NaradaInfoTip(
                    text: "Success rate counts exact marker or report matches only. Scans Markdown recipes from ~/.narada/recipes/*.md (read-only fallback: docs/recipes/*.md). Narada never fabricates run counts, costs, or success rates."
                )
            }

            Button {
                NaradaSound.shared.play(.select)
                scanRecipes()
            } label: {
                HStack(spacing: 5) {
                    NaradaIcon(.arrowClockwise, size: 12)
                    Text("Rescan")
                        .font(NaradaType.chrome)
                }
                .padding(.horizontal, 10)
                .frame(height: NaradaTheme.buttonHeight)
            }
            .buttonStyle(NaradaActionStyle(kind: .secondary))
            .environment(\.naradaHubChrome, true)
            .disabled(isScanning)
        }
        .padding(.horizontal, NaradaLayout.contentHorizontalPadding)
        .padding(.vertical, 12)
        .frame(maxWidth: NaradaLayout.contentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NaradaTheme.canvas)
    }

    // MARK: - Honest Empty-Disk Banner

    private var honestCatalogNotice: some View {
        HStack(alignment: .center, spacing: 14) {
            KartalHarmonicEmblem(size: 32, tint: NaradaTheme.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text("No recipe Markdown files found in ~/.narada/recipes/ or docs/recipes/")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(NaradaTheme.ink)
                Text("Showing the 6 standard workflow slots below with zero fabricated run metrics. Add *.md recipes to ~/.narada/recipes/ or run via CLI.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button {
                let cmd = "mkdir -p ~/.narada/recipes"
                NSPasteboard.copyText(cmd)
                NaradaSound.shared.play(.copy)
                hubStore.showToast("Copied folder command", tone: .success)
            } label: {
                HStack(spacing: 5) {
                    NaradaIcon(.copy, size: 12)
                    Text("Copy mkdir")
                        .font(NaradaType.chrome)
                }
                .padding(.horizontal, 10)
                .frame(height: NaradaTheme.buttonHeight)
            }
            .buttonStyle(NaradaActionStyle(kind: .secondary))
            .environment(\.naradaHubChrome, true)
        }
        .padding(14)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.canvasCard,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: true
        )
    }

    // MARK: - 3-Column Recipes Grid (matching ProjectRecipes.html)

    private var recipesGrid: some View {
        let columns = [
            GridItem(.adaptive(minimum: 260, maximum: 340), spacing: 14, alignment: .top)
        ]
        return LazyVGrid(columns: columns, spacing: 14) {
            ForEach(displayedRecipes) { recipe in
                RecipeCard(
                    recipe: recipe,
                    runCount: matchedRunCount(for: recipe),
                    stats: matchedStats(for: recipe),
                    projectSlug: activeProjectSlug,
                    isPreviewOpen: Binding(
                        get: { activePreviewRecipeID == recipe.id },
                        set: { isOpen in
                            if isOpen {
                                selectedRouteAgent = recipe.defaultAgent
                                activePreviewRecipeID = recipe.id
                            } else if activePreviewRecipeID == recipe.id {
                                activePreviewRecipeID = nil
                            }
                        }
                    ),
                    selectedAgent: $selectedRouteAgent,
                    availableAgents: hubStore.agents,
                    onCopyCommand: { cmd in
                        NSPasteboard.copyText(cmd)
                        NaradaSound.shared.play(.copy)
                        hubStore.showToast("Copied CLI command", tone: .success)
                        activePreviewRecipeID = nil
                    }
                )
            }
        }
    }

    // MARK: - Recent Recipe Runs & Settlement States

    private var recentRunsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text("Recent Recipe Runs & Settlement States")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NaradaTheme.ink)
                Spacer()
                Text("Exact marker/report matches feed success rate")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            NaradaHairline(subtle: false)

            if !recipeRuns.isEmpty {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        ForEach(Array(recipeRuns.prefix(20).enumerated()), id: \.element.id) { index, run in
                            HStack(spacing: 12) {
                                Text(run.recipe)
                                    .font(NaradaType.monoSmall)
                                    .foregroundStyle(NaradaTheme.ink)
                                    .frame(width: 165, alignment: .leading)
                                    .lineLimit(1)
                                Text(run.tokens.map { "\(run.agent) · \($0.formatted()) tok" } ?? "\(run.agent) · \(run.id)")
                                    .font(.system(size: 12))
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.body)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(Self.settlementLabel(for: run))
                                    .font(NaradaType.mono)
                                    .foregroundStyle(Self.settlementColor(for: run))
                                    .frame(width: 170, alignment: .trailing)
                                    .lineLimit(1)
                                Text(NaradaTimeFormat.human(run.started_ts))
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                                    .frame(width: 110, alignment: .trailing)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            if index < min(recipeRuns.count, 20) - 1 {
                                NaradaHairline(subtle: true)
                            }
                        }
                    } header: {
                        NaradaMetricColumnHeader(
                            columns: [
                                (title: "Recipe", width: 165, alignment: .leading),
                                (title: "Agent & run ID", width: nil, alignment: .leading),
                                (title: "Match / outcome", width: 170, alignment: .trailing),
                                (title: "When", width: 110, alignment: .trailing),
                            ]
                        )
                    }
                }
            } else if recordedRecipeEvents.isEmpty {
                VStack(spacing: 10) {
                    Text("No recipe runs recorded yet — copy recipe Markdown files to ~/.narada/recipes/ or run via CLI:")
                        .font(.system(size: 12))
                        .foregroundStyle(NaradaTheme.muted)
                        .multilineTextAlignment(.center)
                    let sampleCmd = "narada recipe run security-pass --project \(Self.shellQuote(activeProjectSlug))"
                    HStack(spacing: 8) {
                        Text(sampleCmd)
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.body)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button {
                            NSPasteboard.copyText(sampleCmd)
                            NaradaSound.shared.play(.copy)
                            hubStore.showToast("Copied CLI command", tone: .success)
                        } label: {
                            NaradaIcon(.copy, size: 12)
                                .foregroundStyle(NaradaTheme.muted)
                        }
                        .buttonStyle(.plain)
                        .help("Copy command")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(NaradaTheme.canvasSoft, in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .padding(.horizontal, 20)
            } else {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        ForEach(Array(recordedRecipeEvents.prefix(20).enumerated()), id: \.element.id) { index, event in
                            HStack(spacing: 12) {
                                Text(matchedRecipeSlug(for: event) ?? "recipe")
                                    .font(NaradaType.monoSmall)
                                    .foregroundStyle(NaradaTheme.ink)
                                    .frame(width: 165, alignment: .leading)
                                    .lineLimit(1)
                                Text("\(event.actor) · \(event.summary)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(NaradaTheme.body)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(event.type)
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.muted)
                                    .frame(width: 140, alignment: .trailing)
                                    .lineLimit(1)
                                Text(NaradaTimeFormat.human(event.ts))
                                    .font(NaradaType.mono)
                                    .monospacedDigit()
                                    .foregroundStyle(NaradaTheme.muted)
                                    .frame(width: 110, alignment: .trailing)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            if index < min(recordedRecipeEvents.count, 20) - 1 {
                                NaradaHairline(subtle: true)
                            }
                        }
                    } header: {
                        NaradaMetricColumnHeader(
                            columns: [
                                (title: "Recipe", width: 165, alignment: .leading),
                                (title: "Agent & summary", width: nil, alignment: .leading),
                                (title: "Event type", width: 140, alignment: .trailing),
                                (title: "When", width: 110, alignment: .trailing),
                            ]
                        )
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
    }

    // MARK: - Helpers

    private func scanRecipes() {
        isScanning = true
        let repoPath = hubStore.gitStatus?.repoPath
        let project = hubStore.selectedProject
        Task {
            async let discovered = RecipeLibraryScanner.scan(repoPath: repoPath)
            async let runsResp = try? hubStore.client.recipeRuns(project: project)
            let (recipes, runs) = await (discovered, runsResp)
            installedRecipes = recipes
            recipeRuns = runs?.runs ?? []
            recipeStats = runs?.stats ?? []
            isScanning = false
        }
    }

    private static func settlementLabel(for run: RecipeRunDTO) -> String {
        let outcome = run.outcome.lowercased()
        let match = run.match.lowercased()
        if outcome == "done" {
            return match.isEmpty ? "done" : "done (\(match))"
        }
        if outcome == "unknown" && !match.isEmpty {
            return "\(match) (unknown)"
        }
        return match.isEmpty ? run.outcome : "\(run.outcome) (\(run.match))"
    }

    private static func settlementColor(for run: RecipeRunDTO) -> Color {
        switch run.outcome.lowercased() {
        case "done": return NaradaTheme.success
        case "unfinished", "failed": return NaradaTheme.warning
        default: return NaradaTheme.muted
        }
    }

    private func matchedRecipeSlug(for event: StoreEvent) -> String? {
        let lower = event.summary.lowercased()
        return displayedRecipes.first(where: { lower.contains($0.slug.lowercased()) })?.slug
    }

    static func shellQuote(_ value: String) -> String {
        let safe = value.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil
        if safe { return value }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

// MARK: - Recipe Card + Smart Route Preview Popover

private struct RecipeCard: View {
    let recipe: RecipeDefinition
    let runCount: Int
    let stats: RecipeStatsDTO?
    let projectSlug: String
    @Binding var isPreviewOpen: Bool
    @Binding var selectedAgent: RecipeAgent
    let availableAgents: [AgentStatusDTO]
    let onCopyCommand: (String) -> Void
    @State private var isHovered = false

    private var badgeText: String {
        if let stats, stats.verifiedTotal > 0, let rate = stats.successRate {
            return "\(Int((rate * 100).rounded()))%"
        }
        if let stats, stats.total > 0 {
            return "\(stats.total) run\(stats.total == 1 ? "" : "s")"
        }
        return runCount == 0 ? "no runs" : "\(runCount) matched"
    }

    private var badgeColor: Color {
        if let stats, stats.verifiedTotal > 0, let rate = stats.successRate {
            return rate >= 0.8 ? NaradaTheme.success : NaradaTheme.warning
        }
        return runCount == 0 && (stats?.total ?? 0) == 0 ? NaradaTheme.muted : NaradaTheme.accent
    }

    private var runCommand: String {
        "narada recipe run \(recipe.slug) --project \(ProjectRecipesView.shellQuote(projectSlug)) --agent \(selectedAgent.rawValue)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    Text(recipe.slug)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(NaradaTheme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 6)
                    Text(badgeText)
                        .font(NaradaType.mono)
                        .monospacedDigit()
                        .foregroundStyle(badgeColor)
                        .fixedSize()
                }

                Text(recipe.description)
                    .font(.system(size: 11.5))
                    .foregroundStyle(NaradaTheme.body)
                    .lineSpacing(1.5)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            NaradaHairline(subtle: true)

            HStack(alignment: .center, spacing: 8) {
                Text("\(recipe.defaultAgent.displayName) · \(recipe.sourceLabel)")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 6)

                Button {
                    NaradaSound.shared.play(.select)
                    isPreviewOpen = true
                } label: {
                    Text("Run")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(NaradaTheme.ink)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(
                            isHovered ? NaradaTheme.canvasHover : NaradaTheme.canvasSoft,
                            in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                        )
                }
                .buttonStyle(TactileButtonStyle(scale: 0.96))
                .popover(isPresented: $isPreviewOpen, arrowEdge: .bottom) {
                    SmartRoutePreviewPopover(
                        recipe: recipe,
                        selectedAgent: $selectedAgent,
                        availableAgents: availableAgents,
                        command: runCommand,
                        onCopy: { onCopyCommand(runCommand) },
                        onClose: { isPreviewOpen = false }
                    )
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.canvasCard,
            strokeColor: isHovered ? NaradaTheme.adaptiveHairlineStrong : NaradaTheme.adaptiveHairline,
            litTop: true
        )
        .onHover { isHovered = $0 }
        .animation(Motion.hover, value: isHovered)
    }
}

private struct SmartRoutePreviewPopover: View {
    let recipe: RecipeDefinition
    @Binding var selectedAgent: RecipeAgent
    let availableAgents: [AgentStatusDTO]
    let command: String
    let onCopy: () -> Void
    let onClose: () -> Void

    private func isAgentInstalled(_ agent: RecipeAgent) -> Bool? {
        guard !availableAgents.isEmpty else { return nil }
        return availableAgents.first(where: {
            let n = $0.name.lowercased()
            switch agent {
            case .claude: return n.contains("claude")
            case .grok: return n.contains("grok")
            case .agy: return n.contains("antigravity") || n.contains("agy")
            }
        })?.installed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Smart Route Preview")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NaradaTheme.ink)
                    Text(recipe.slug)
                        .font(NaradaType.mono)
                        .foregroundStyle(NaradaTheme.muted)
                }
                Spacer()
                Button {
                    onClose()
                } label: {
                    NaradaIcon(.x, size: 12)
                        .foregroundStyle(NaradaTheme.muted)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Select active agent")
                    .font(NaradaType.legend)
                    .foregroundStyle(NaradaTheme.muted)

                ForEach(RecipeAgent.allCases) { agent in
                    let isSelected = selectedAgent == agent
                    let installed = isAgentInstalled(agent)
                    Button {
                        NaradaSound.shared.play(.select)
                        selectedAgent = agent
                    } label: {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(isSelected ? NaradaTheme.accent : NaradaTheme.muted.opacity(0.4))
                                .frame(width: 7, height: 7)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(agent.displayName)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(NaradaTheme.ink)
                                Text(agent.roleHint)
                                    .font(NaradaType.meta)
                                    .foregroundStyle(NaradaTheme.muted)
                            }
                            Spacer(minLength: 6)
                            if let installed {
                                Text(installed ? "ready" : "not found")
                                    .font(NaradaType.mono)
                                    .foregroundStyle(installed ? NaradaTheme.success : NaradaTheme.muted)
                            } else if recipe.defaultAgent == agent {
                                Text("default")
                                    .font(NaradaType.mono)
                                    .foregroundStyle(NaradaTheme.accent)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            isSelected ? NaradaTheme.accentSubtle : NaradaTheme.canvasSoft,
                            in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .strokeBorder(isSelected ? NaradaTheme.accentBorder : NaradaTheme.adaptiveHairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("CLI command")
                    .font(NaradaType.legend)
                    .foregroundStyle(NaradaTheme.muted)
                Text(command)
                    .font(NaradaType.mono)
                    .foregroundStyle(NaradaTheme.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(NaradaTheme.canvasSoft, in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                    )
            }

            HStack(spacing: 8) {
                Text("Marker/report matches settle runs.")
                    .font(NaradaType.meta)
                    .foregroundStyle(NaradaTheme.muted)
                Spacer()
                Button {
                    onCopy()
                } label: {
                    HStack(spacing: 5) {
                        NaradaIcon(.copy, size: 12)
                        Text("Copy command")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(NaradaTheme.onAccent)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(NaradaTheme.accent, in: RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
                }
                .buttonStyle(TactileButtonStyle(scale: 0.96))
            }
        }
        .padding(16)
        .frame(width: 340)
        .background(NaradaTheme.canvasCard)
    }
}
