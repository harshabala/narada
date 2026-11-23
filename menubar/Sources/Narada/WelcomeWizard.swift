import AppKit
import Foundation
import SwiftUI

// MARK: - Step Model

enum WelcomeWizardStep: Int, CaseIterable, Identifiable {
    case bridge = 0
    case agents = 1
    case project = 2

    var id: Int { rawValue }

    var stepNumber: Int { rawValue + 1 }

    var title: String {
        switch self {
        case .bridge: return "Bridge"
        case .agents: return "Agents"
        case .project: return "First project"
        }
    }

    var shortTitle: String {
        switch self {
        case .bridge: return "Bridge"
        case .agents: return "Agents"
        case .project: return "Project"
        }
    }

    var iconName: String {
        switch self {
        case .bridge: return "network"
        case .agents: return "cpu"
        case .project: return "folder.badge.gearshape"
        }
    }
}

// MARK: - Agent Discovery Models

struct DiscoveredAgent: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let command: String
    let installed: Bool
    let path: String?
}

enum AgentDiscovery {
    static let supportedAgents: [(id: String, name: String, command: String)] = [
        ("claude", "Claude Code", "claude"),
        ("codex", "Codex", "codex"),
        ("grok", "Grok", "grok"),
        ("agy", "Antigravity", "agy")
    ]

    static func detectAgents(searchDirs: [String] = NaradaPaths.defaultSearchDirs) async -> [DiscoveredAgent] {
        await Task.detached(priority: .userInitiated) {
            supportedAgents.map { agent in
                let (installed, path) = checkInstalled(command: agent.command, searchDirs: searchDirs)
                return DiscoveredAgent(
                    id: agent.id,
                    name: agent.name,
                    command: agent.command,
                    installed: installed,
                    path: path
                )
            }
        }.value
    }

    static func checkInstalled(command: String, searchDirs: [String] = NaradaPaths.defaultSearchDirs) -> (installed: Bool, path: String?) {
        for dir in searchDirs {
            let candidate = "\(dir)/\(command)"
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return (true, candidate)
            }
        }
        // Fallback: which <command>
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        proc.arguments = [command]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = searchDirs.joined(separator: ":")
        proc.environment = env
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        if (try? proc.run()) != nil {
            proc.waitUntilExit()
            if proc.terminationStatus == 0 {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                if let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty {
                    return (true, str)
                }
            }
        }
        return (false, nil)
    }
}

// MARK: - Welcome Wizard View Model

@MainActor
final class WelcomeWizardViewModel: ObservableObject {
    @Published var step: WelcomeWizardStep = .bridge
    @Published var detectedAgents: [DiscoveredAgent] = []
    @Published var isCheckingBridge: Bool = false
    @Published var isScanningAgents: Bool = false

    // Project step inputs & state
    @Published var projectNameInput: String = ""
    @Published var projectGoalInput: String = ""
    @Published var adoptedOrCreatedProjectName: String?
    @Published var statusFeedback: String?
    @Published var errorMessage: String?

    var canGoBack: Bool {
        step.rawValue > 0
    }

    var canGoNext: Bool {
        step.rawValue < WelcomeWizardStep.allCases.count - 1
    }

    func nextStep() {
        if let next = WelcomeWizardStep(rawValue: step.rawValue + 1) {
            withAnimation(Motion.animation(.panel)) {
                step = next
            }
        }
    }

    func prevStep() {
        if let prev = WelcomeWizardStep(rawValue: step.rawValue - 1) {
            withAnimation(Motion.animation(.panel)) {
                step = prev
            }
        }
    }

    func scanAgents(searchDirs: [String] = NaradaPaths.defaultSearchDirs) async {
        isScanningAgents = true
        let results = await AgentDiscovery.detectAgents(searchDirs: searchDirs)
        withAnimation(Motion.animation(.state)) {
            detectedAgents = results
            isScanningAgents = false
        }
    }

    func complete(projectStore: ProjectStore, hubStore: HubStore?) {
        UserDefaults.standard.set(true, forKey: "narada.welcomeWizardCompleted")
        projectStore.isShowingWelcomeWizard = false

        if let target = adoptedOrCreatedProjectName {
            if let p = projectStore.projects.first(where: { $0.name.caseInsensitiveCompare(target) == .orderedSame }) {
                projectStore.openHub(focusOn: p)
            } else {
                hubStore?.select(project: target)
            }
        }
    }
}

// MARK: - Welcome Wizard Step Container

struct WelcomeWizardStepContainer: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var viewModel: WelcomeWizardViewModel
    var hubStore: HubStore?

    var stepTransition: AnyTransition {
        if Motion.reduce {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .move(edge: .trailing)),
            removal: .opacity.combined(with: .move(edge: .leading))
        )
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            ZStack {
                switch viewModel.step {
                case .bridge:
                    BridgeStepView(projectStore: projectStore, viewModel: viewModel)
                        .id(WelcomeWizardStep.bridge)
                        .transition(stepTransition)
                case .agents:
                    AgentDiscoveryStepView(viewModel: viewModel, hubStore: hubStore)
                        .id(WelcomeWizardStep.agents)
                        .transition(stepTransition)
                case .project:
                    FirstProjectStepView(projectStore: projectStore, viewModel: viewModel)
                        .id(WelcomeWizardStep.project)
                        .transition(stepTransition)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Motion.animation(.panel), value: viewModel.step)
    }
}

// MARK: - Main Welcome Wizard Sheet View

struct WelcomeWizardSheet: View {
    @ObservedObject var projectStore: ProjectStore
    var hubStore: HubStore?
    @StateObject private var viewModel = WelcomeWizardViewModel()
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            // Header bar
            wizardHeader
            KolamRule()

            // Step Indicator Dots & Progress
            stepProgressIndicator
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 16)

            // Step Content
            WelcomeWizardStepContainer(projectStore: projectStore, viewModel: viewModel, hubStore: hubStore)

            KolamRule()

            // Footer navigation
            wizardFooter
        }
        .frame(minWidth: 620, idealWidth: 640, minHeight: 500, idealHeight: 540)
        .background(VisualEffect())
        .onAppear {
            Task {
                await viewModel.scanAgents()
                await projectStore.syncBridgeStatus()
                if let hubStore {
                    await hubStore.refreshAgents()
                }
            }
        }
    }

    // MARK: - Header & Footer

    private var wizardHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VeenaMark(size: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text("Welcome to Narada")
                    .font(.system(size: 15, weight: .bold))
                    .tracking(-0.2)
                Text("Step \(viewModel.step.stepNumber) of 3 · \(viewModel.step.title)")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Skip") {
                viewModel.complete(projectStore: projectStore, hubStore: hubStore)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    private var stepProgressIndicator: some View {
        HStack(spacing: 8) {
            ForEach(WelcomeWizardStep.allCases) { s in
                HStack(spacing: 6) {
                    ZStack {
                        Circle()
                            .fill(stepCircleColor(for: s))
                            .frame(width: 20, height: 20)
                            .accessibilityHidden(true)

                        if s.rawValue < viewModel.step.rawValue {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                        } else {
                            Text("\(s.stepNumber)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(s == viewModel.step ? Color.white : Color.secondary)
                        }
                    }

                    Text(s.shortTitle)
                        .font(.system(size: 11, weight: s == viewModel.step ? .semibold : .regular))
                        .foregroundStyle(s == viewModel.step ? Color.primary : Color.secondary)
                }

                if s.rawValue < WelcomeWizardStep.allCases.count - 1 {
                    Rectangle()
                        .fill(s.rawValue < viewModel.step.rawValue ? NaradaTheme.accent : Color.primary.opacity(0.12))
                        .frame(height: 2)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func stepCircleColor(for s: WelcomeWizardStep) -> Color {
        if s.rawValue < viewModel.step.rawValue {
            return NaradaTheme.success
        } else if s == viewModel.step {
            return NaradaTheme.accent
        } else {
            return Color.primary.opacity(0.10)
        }
    }

    private var wizardFooter: some View {
        HStack(spacing: 12) {
            Button {
                viewModel.prevStep()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Back")
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(viewModel.canGoBack ? Color.primary : Color.secondary.opacity(0.4))
            .disabled(!viewModel.canGoBack)
            .padding(.horizontal, 10)
            .frame(height: NaradaTheme.buttonHeight)

            Spacer()

            if viewModel.step == .project {
                ActionButton(
                    title: "Get Started",
                    systemName: "arrow.right",
                    kind: .primary
                ) {
                    handleGetStarted()
                }
                .keyboardShortcut(.defaultAction)
            } else {
                ActionButton(
                    title: "Next",
                    systemName: "chevron.right",
                    kind: .primary
                ) {
                    viewModel.nextStep()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func handleGetStarted() {
        // If a project name was filled in without pressing create, attempt to create it
        if viewModel.adoptedOrCreatedProjectName == nil {
            let name = viewModel.projectNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                let goal = viewModel.projectGoalInput.trimmingCharacters(in: .whitespacesAndNewlines)
                if projectStore.createProject(name: name, goal: goal) {
                    viewModel.adoptedOrCreatedProjectName = name
                } else {
                    viewModel.errorMessage = projectStore.lastError ?? "Failed to create project '\(name)'."
                    return
                }
            }
        }

        viewModel.complete(projectStore: projectStore, hubStore: hubStore)
    }
}

// MARK: - Reduce Motion copy

/// Under Reduce Motion the full sentence is on screen at once. Otherwise it may type out.
private struct ImmediateOrTypedText: View {
    let fullText: String
    let font: Font
    let color: Color
    @ObservedObject private var a11y = MotionAccessibilityObserver.shared

    private var showImmediately: Bool {
        Motion.reduce || a11y.reduceMotion
    }

    var body: some View {
        if showImmediately {
            Text(fullText)
                .font(font)
                .foregroundStyle(color)
        } else {
            TypewriterText(fullText: fullText, font: font, color: color, charDelay: 0.02)
        }
    }
}

// MARK: - Step 1: Daemon & Bridge View

struct BridgeStepView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var viewModel: WelcomeWizardViewModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)

            Text(NaradaProductCopy.sentence)
                .font(NaradaType.body)
                .foregroundStyle(NaradaTheme.body)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
                .fixedSize(horizontal: false, vertical: true)

            // Status Card
            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(projectStore.isBridgeRunning ? NaradaTheme.success.opacity(0.15) : NaradaTheme.blocked.opacity(0.12))
                        .frame(width: 58, height: 58)
                        .accessibilityHidden(true)

                    Image(systemName: projectStore.isBridgeRunning ? "network" : "network.slash")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.blocked)
                }

                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.blocked)
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)

                        Text(projectStore.isBridgeRunning ? "Bridge Online" : "Bridge Offline")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.blocked)
                    }

                    Text("127.0.0.1:\(NaradaPaths.bridgePort)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                ImmediateOrTypedText(
                    fullText: projectStore.isBridgeRunning
                         ? "The Narada bridge is running. It relays agent progress, handoffs, and tool events."
                         : "The local bridge is offline. Start it to stream live events from your agents.",
                    font: .system(size: 12),
                    color: NaradaTheme.body
                )
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    if projectStore.isBridgeRunning {
                        ActionButton(
                            title: "Refresh Connection",
                            systemName: "arrow.clockwise",
                            kind: .secondary
                        ) {
                            Task {
                                viewModel.isCheckingBridge = true
                                await projectStore.syncBridgeStatus()
                                viewModel.isCheckingBridge = false
                            }
                        }
                    } else {
                        ActionButton(
                            title: viewModel.isCheckingBridge ? "Starting…" : "Start Bridge",
                            systemName: "play.fill",
                            kind: .primary
                        ) {
                            Task {
                                viewModel.isCheckingBridge = true
                                await projectStore.startBridge()
                                viewModel.isCheckingBridge = false
                            }
                        }
                        .disabled(viewModel.isCheckingBridge)
                    }
                }
            }
            .padding(.vertical, 20)
            .padding(.horizontal, 24)
            .frame(maxWidth: 480)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )

            if let error = projectStore.lastError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(error)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk)
                .frame(maxWidth: 440)
            }

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 10))
                Text("Zero telemetry · Binds strictly to 127.0.0.1 · All state is local")
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(.secondary.opacity(0.8))
            .padding(.bottom, 6)
        }
        .padding(.horizontal, 20)
    }
}

// MARK: - Step 2: Agent Discovery View

struct AgentDiscoveryStepView: View {
    @ObservedObject var viewModel: WelcomeWizardViewModel
    var hubStore: HubStore?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 3) {
                Text("Detected Coding Agents")
                    .font(.system(size: 14, weight: .semibold))
                ImmediateOrTypedText(
                    fullText: "Narada hooks into your CLI agents to track context and coordinate autonomous tasks.",
                    font: .system(size: 11),
                    color: NaradaTheme.body
                )
            }
            .padding(.top, 4)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(viewModel.detectedAgents) { agent in
                    agentCard(for: agent)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)

            Spacer(minLength: 4)

            HStack {
                Button {
                    Task {
                        await viewModel.scanAgents()
                        if let hubStore {
                            await hubStore.refreshAgents()
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .semibold))
                        Text("Rescan Agents")
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(NaradaTheme.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                        .fill(NaradaTheme.accent.opacity(0.10))
                )

                Spacer()

                let installedCount = viewModel.detectedAgents.filter { $0.installed }.count
                Text("\(installedCount) of \(viewModel.detectedAgents.count) agents installed")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
        }
    }

    private func agentCard(for agent: DiscoveredAgent) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: agentIcon(for: agent.id))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(agent.installed ? NaradaTheme.accent : Color.secondary)
                    .frame(width: 22, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(agent.installed ? NaradaTheme.accent.opacity(0.12) : Color.primary.opacity(0.06))
                    )

                VStack(alignment: .leading, spacing: 1) {
                    Text(agent.name)
                        .font(.system(size: 12, weight: .semibold))
                    Text(agent.command)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if agent.installed {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(NaradaTheme.success)
                            .frame(width: 5, height: 5)
                            .accessibilityHidden(true)
                        Text("Found")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(colorScheme == .dark ? NaradaTheme.successInkDark : NaradaTheme.successInk)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(NaradaTheme.success.opacity(0.15))
                    )
                } else {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.secondary.opacity(0.5))
                            .frame(width: 5, height: 5)
                            .accessibilityHidden(true)
                        Text("Not Found")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(Color.primary.opacity(0.06))
                    )
                }
            }

            if let path = agent.path {
                Text(path)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary.opacity(0.8))
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text("CLI not detected in search path")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary.opacity(0.7))
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                .stroke(agent.installed ? NaradaTheme.accent.opacity(0.25) : Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func agentIcon(for id: String) -> String {
        switch id {
        case "claude": return "brain"
        case "codex": return "chevron.left.forwardslash.chevron.right"
        case "grok": return "bolt.fill"
        case "agy": return "sparkles"
        default: return "terminal"
        }
    }
}

// MARK: - Step 3: First Project View

struct FirstProjectStepView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var viewModel: WelcomeWizardViewModel
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 3) {
                Text("Set Up Your First Project")
                    .font(.system(size: 14, weight: .semibold))
                ImmediateOrTypedText(
                    fullText: "Adopt an existing Git repository or create a new project in your local Narada store.",
                    font: .system(size: 11),
                    color: NaradaTheme.body
                )
            }
            .padding(.top, 4)

            HStack(alignment: .top, spacing: 14) {
                // Option A: Adopt Git Repository
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "folder.badge.gearshape")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(NaradaTheme.accent)
                        Text("Adopt Existing Repository")
                            .font(.system(size: 12, weight: .semibold))
                    }

                    Text("Select a local Git folder. Narada will install git session hooks, PRD templates, and track handoffs.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 8)

                    ActionButton(
                        title: "Adopt Git Repository…",
                        systemName: "folder",
                        kind: .secondary
                    ) {
                        selectGitRepository()
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .fill(Color.primary.opacity(0.03))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )

                // Option B: Create New Project
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.rectangle.on.rectangle")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(NaradaTheme.accent)
                        Text("Create New Project")
                            .font(.system(size: 12, weight: .semibold))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Name")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        TextField("e.g. athena-core", text: $viewModel.projectNameInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                            .focused($isNameFocused)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Goal")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        TextField("What should the next agent ship?", text: $viewModel.projectGoalInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11))
                    }

                    HStack {
                        Spacer()
                        ActionButton(
                            title: "Create Project",
                            systemName: "plus",
                            kind: .secondary
                        ) {
                            handleCreateProject()
                        }
                        .disabled(viewModel.projectNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .fill(Color.primary.opacity(0.03))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusMd, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )
            }
            .padding(.horizontal, 20)

            // Status / Error Banners
            if let feedback = viewModel.statusFeedback {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(NaradaTheme.success)
                    Text(feedback)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(colorScheme == .dark ? NaradaTheme.successInkDark : NaradaTheme.successInk)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill(NaradaTheme.success.opacity(0.12))
                )
                .padding(.bottom, 2)
            } else if let error = viewModel.errorMessage ?? projectStore.lastError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(error)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(colorScheme == .dark ? NaradaTheme.blockedInkDark : NaradaTheme.blockedInk)
                .padding(.bottom, 2)
            } else {
                Text("You can also add or adopt projects at any time from the Hub.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary.opacity(0.7))
                    .padding(.bottom, 2)
            }
        }
    }

    private func selectGitRepository() {
        let panel = NSOpenPanel()
        panel.title = "Adopt Git Repository"
        panel.prompt = "Adopt"
        panel.message = "Choose a Git repository to adopt into Narada"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false

        if panel.runModal() == .OK, let url = panel.url {
            if let name = projectStore.initRepoProject(path: url.path, projectName: nil) {
                viewModel.adoptedOrCreatedProjectName = name
                viewModel.statusFeedback = "Adopted repository '\(name)'!"
                viewModel.errorMessage = nil
            } else {
                viewModel.errorMessage = projectStore.lastError ?? "Failed to adopt repository."
            }
        }
    }

    private func handleCreateProject() {
        let name = viewModel.projectNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let goal = viewModel.projectGoalInput.trimmingCharacters(in: .whitespacesAndNewlines)

        if projectStore.createProject(name: name, goal: goal) {
            viewModel.adoptedOrCreatedProjectName = name
            viewModel.statusFeedback = "Created project '\(name)'!"
            viewModel.errorMessage = nil
            viewModel.projectNameInput = ""
            viewModel.projectGoalInput = ""
        } else {
            viewModel.errorMessage = projectStore.lastError ?? "Failed to create project '\(name)'."
        }
    }
}
