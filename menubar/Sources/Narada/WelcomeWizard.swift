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

private func wizardDisplayLabel(for step: WelcomeWizardStep) -> String {
    switch step {
    case .bridge: return "Local sync"
    case .agents: return "AI tools"
    case .project: return "Project"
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
            step = next
        }
    }

    func prevStep() {
        if let prev = WelcomeWizardStep(rawValue: step.rawValue - 1) {
            step = prev
        }
    }

    func goToStep(_ target: WelcomeWizardStep) {
        guard target != step else { return }
        step = target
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
        .opacity
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            Group {
                switch viewModel.step {
                case .bridge:
                    BridgeStepView(projectStore: projectStore, viewModel: viewModel)
                        .id(WelcomeWizardStep.bridge)
                case .agents:
                    AgentDiscoveryStepView(viewModel: viewModel, hubStore: hubStore)
                        .id(WelcomeWizardStep.agents)
                case .project:
                    FirstProjectStepView(projectStore: projectStore, viewModel: viewModel)
                        .id(WelcomeWizardStep.project)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
}

// MARK: - Main Welcome Wizard Sheet View

struct WelcomeWizardSheet: View {
    @ObservedObject var projectStore: ProjectStore
    var hubStore: HubStore?
    @StateObject private var viewModel = WelcomeWizardViewModel()
    @State private var isSkipHovered = false

    var body: some View {
        VStack(spacing: 0) {
            wizardHeader
            NaradaHairline(subtle: false)

            stepProgressIndicator
                .padding(.horizontal, 32)
                .padding(.top, 24)
                .padding(.bottom, 4)

            WelcomeWizardStepContainer(projectStore: projectStore, viewModel: viewModel, hubStore: hubStore)

            NaradaHairline(subtle: false)
            wizardFooter
        }
        .frame(width: NaradaLayout.welcomeCardWidth, height: 540)
        .background(NaradaTheme.canvasCard)
        .foregroundStyle(NaradaTheme.body)
        .environment(\.naradaHubChrome, true)
        .preferredColorScheme(projectStore.appearanceMode.colorScheme)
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

    // MARK: - Header, Stepper & Footer

    private var wizardHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            KartalAppIcon(size: 28, cornerRadius: NaradaTheme.radiusChrome)

            VStack(alignment: .leading, spacing: 1) {
                Text("Welcome to Narada")
                    .font(NaradaType.windowTitle)
                    .tracking(NaradaType.windowTitleTracking)
                    .foregroundStyle(NaradaTheme.ink)
                Text("Step \(viewModel.step.stepNumber) of 3 · \(wizardDisplayLabel(for: viewModel.step))")
                    .font(.system(size: 11.5, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
            }

            Spacer()

            Button("Skip") {
                NaradaSound.shared.play(.select)
                viewModel.complete(projectStore: projectStore, hubStore: hubStore)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isSkipHovered ? NaradaTheme.ink : NaradaTheme.body)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .naradaSquircle(
                cornerRadius: NaradaTheme.radiusChrome,
                fill: isSkipHovered ? NaradaTheme.canvasHover : NaradaTheme.canvasSoft,
                strokeColor: NaradaTheme.adaptiveHairline,
                litTop: false
            )
            .onHover { isSkipHovered = $0 }
            .animation(Motion.hover, value: isSkipHovered)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(NaradaTheme.chrome)
    }

    private var stepProgressIndicator: some View {
        HStack(spacing: 12) {
            ForEach(WelcomeWizardStep.allCases) { s in
                let isReached = s.rawValue <= viewModel.step.rawValue
                let isCompleted = s.rawValue < viewModel.step.rawValue

                Button {
                    NaradaSound.shared.play(.select)
                    viewModel.goToStep(s)
                } label: {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .fill(isReached ? NaradaTheme.accent : NaradaTheme.canvasSoft)
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            isReached ? Color.clear : NaradaTheme.adaptiveHairline,
                                            lineWidth: 1
                                        )
                                )
                                .accessibilityHidden(true)

                            Text("\(s.stepNumber)")
                                .font(.system(size: 11.5, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(isReached ? NaradaTheme.onAccent : NaradaTheme.muted)
                        }

                        Text(wizardDisplayLabel(for: s))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(isReached ? NaradaTheme.ink : NaradaTheme.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityLabel("Step \(s.stepNumber): \(wizardDisplayLabel(for: s))")
                .accessibilityAddTraits(s == viewModel.step ? [.isSelected] : [])

                if s.rawValue < WelcomeWizardStep.allCases.count - 1 {
                    Rectangle()
                        .fill(isCompleted ? NaradaTheme.accent.opacity(0.45) : NaradaTheme.adaptiveHairlineStrong)
                        .frame(height: 1)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var wizardFooter: some View {
        HStack(spacing: 12) {
            Button {
                NaradaSound.shared.play(.select)
                viewModel.prevStep()
            } label: {
                HStack(spacing: 4) {
                    NaradaIcon(.caretLeft, size: 12)
                    Text("Back")
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(viewModel.canGoBack ? NaradaTheme.body : NaradaTheme.muted.opacity(0.45))
                .padding(.horizontal, 12)
                .frame(height: NaradaTheme.buttonHeight)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .disabled(!viewModel.canGoBack)

            Spacer()

            if viewModel.step == .project {
                wizardPrimaryFooterButton(title: "Open Narada", showForwardChevron: false) {
                    NaradaSound.shared.play(.complete)
                    handleGetStarted()
                }
                .keyboardShortcut(.defaultAction)
            } else {
                wizardPrimaryFooterButton(title: "Next", showForwardChevron: true) {
                    NaradaSound.shared.play(.select)
                    viewModel.nextStep()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(NaradaTheme.chrome)
    }

    private func wizardPrimaryFooterButton(title: String, showForwardChevron: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                if showForwardChevron {
                    NaradaIcon(.caretRight, size: 12, bold: true)
                }
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(NaradaTheme.canvas)
            .padding(.horizontal, 16)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                    .fill(NaradaTheme.ink)
            )
            .contentShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous))
        }
        .buttonStyle(TactileButtonStyle(scale: 0.97))
        .focusEffectDisabled()
    }

    private func handleGetStarted() {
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
            TypewriterText(fullText: fullText, font: font, color: color, charDelay: 0.018)
        }
    }
}

// MARK: - Step 1: Local Sync View

struct BridgeStepView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var viewModel: WelcomeWizardViewModel
    @State private var isRefreshHovered = false
    @State private var verifiedFlash = false
    @Environment(\.colorScheme) private var colorScheme

    private var innerSurfaceFill: Color {
        colorScheme == .dark ? NaradaTheme.canvasCard : NaradaTheme.canvas
    }

    var body: some View {
        VStack(spacing: 20) {
            (
                Text("Named after the wandering sage who clasps his ")
                    .foregroundColor(NaradaTheme.body)
                + Text("kartal")
                    .fontWeight(.medium)
                    .foregroundColor(NaradaTheme.ink)
                + Text(" clappers to carry the right message between worlds, Narada brings your AI tools into harmony — so every new session starts ready.")
                    .foregroundColor(NaradaTheme.body)
            )
            .font(.system(size: 13))
            .lineSpacing(3)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 480)
            .fixedSize(horizontal: false, vertical: true)

            // Kartal Harmonic Convergence Status Card
            VStack(spacing: 16) {
                ZStack {
                    HarmonicWaveStrip(
                        height: 36,
                        tint: projectStore.isBridgeRunning ? NaradaTheme.accent : NaradaTheme.muted
                    )
                    .frame(maxWidth: 280)

                    ZStack {
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                            .fill(innerSurfaceFill)
                            .frame(width: 48, height: 48)
                            .overlay(
                                RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                                    .strokeBorder(NaradaTheme.adaptiveHairlineStrong, lineWidth: 1)
                            )
                            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.06), radius: 3, y: 1)
                        KartalHarmonicEmblem(
                            size: 26,
                            tint: projectStore.isBridgeRunning ? NaradaTheme.accent : NaradaTheme.muted
                        )
                    }
                }
                .padding(.vertical, 2)

                VStack(spacing: 4) {
                    HStack(spacing: 8) {
                        BreathingStatusDot(
                            color: projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.danger,
                            isLive: projectStore.isBridgeRunning
                        )
                        Text(projectStore.isBridgeRunning ? "Sync active" : "Sync offline")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(projectStore.isBridgeRunning ? NaradaTheme.success : NaradaTheme.danger)
                    }

                    Text("127.0.0.1:\(String(NaradaPaths.bridgePort))")
                        .font(.system(size: 12.5, weight: .regular, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(NaradaTheme.muted)
                }

                if projectStore.isBridgeRunning {
                    Button {
                        NaradaSound.shared.play(.toggle)
                        Task {
                            viewModel.isCheckingBridge = true
                            await projectStore.syncBridgeStatus()
                            viewModel.isCheckingBridge = false
                            if projectStore.isBridgeRunning {
                                verifiedFlash = true
                                try? await Task.sleep(nanoseconds: 1_400_000_000)
                                verifiedFlash = false
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            NaradaIcon(.arrowClockwise, size: NaradaIconSize.small)
                            Text(viewModel.isCheckingBridge ? "Checking…" : (verifiedFlash ? "Verified (127.0.0.1:\(String(NaradaPaths.bridgePort)))" : "Refresh connection"))
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundStyle(NaradaTheme.ink)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .naradaSquircle(
                            cornerRadius: NaradaTheme.radiusChrome,
                            fill: isRefreshHovered ? NaradaTheme.canvasHover : innerSurfaceFill,
                            strokeColor: NaradaTheme.adaptiveHairlineStrong,
                            litTop: false
                        )
                    }
                    .buttonStyle(TactileButtonStyle(scale: 0.97))
                    .onHover { isRefreshHovered = $0 }
                    .disabled(viewModel.isCheckingBridge)
                    .animation(Motion.hover, value: isRefreshHovered)
                } else {
                    ActionButton(
                        title: viewModel.isCheckingBridge ? "Starting…" : "Start local sync",
                        icon: .play,
                        kind: .primary
                    ) {
                        NaradaSound.shared.play(.dispatch)
                        Task {
                            viewModel.isCheckingBridge = true
                            await projectStore.startBridge()
                            viewModel.isCheckingBridge = false
                        }
                    }
                    .disabled(viewModel.isCheckingBridge)
                }
            }
            .padding(24)
            .frame(maxWidth: 460)
            .naradaSquircle(
                cornerRadius: NaradaTheme.radiusCard,
                fill: NaradaTheme.canvasSoft,
                strokeColor: NaradaTheme.adaptiveHairline,
                litTop: false
            )

            if let error = projectStore.lastError {
                HStack(spacing: 6) {
                    NaradaIcon(.warning, size: NaradaIconSize.small)
                    Text(error)
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(NaradaTheme.danger)
                .frame(maxWidth: 460)
            }

            Text("No cloud tracking · Runs only on your Mac · All context stays local")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(NaradaTheme.muted)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Step 2: AI Tools Discovery View

struct AgentDiscoveryStepView: View {
    @ObservedObject var viewModel: WelcomeWizardViewModel
    var hubStore: HubStore?

    var body: some View {
        VStack(spacing: 16) {
            Text("Detected local AI tools ready to share project context.")
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(NaradaTheme.body)
                .multilineTextAlignment(.center)

            VStack(spacing: 10) {
                ForEach(viewModel.detectedAgents) { agent in
                    agentRow(for: agent)
                }
            }
            .frame(maxWidth: 460)

            HStack {
                Button {
                    NaradaSound.shared.play(.toggle)
                    Task {
                        await viewModel.scanAgents()
                        if let hubStore {
                            await hubStore.refreshAgents()
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        NaradaIcon(.arrowClockwise, size: NaradaIconSize.small)
                        Text(viewModel.isScanningAgents ? "Scanning…" : "Rescan tools")
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(NaradaTheme.accent)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .naradaSquircle(
                        cornerRadius: NaradaTheme.radiusChrome,
                        fill: NaradaTheme.accentSubtle,
                        strokeColor: NaradaTheme.accentBorder,
                        litTop: false
                    )
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isScanningAgents)

                Spacer()

                let installedCount = viewModel.detectedAgents.filter { $0.installed }.count
                Text("\(installedCount) of \(viewModel.detectedAgents.count) tools detected")
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(NaradaTheme.muted)
            }
            .frame(maxWidth: 460)
        }
        .frame(maxWidth: .infinity)
    }

    private func agentRow(for agent: DiscoveredAgent) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(agent.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(NaradaTheme.ink)
                Text(agent.path ?? "\(agent.command) · Not in PATH")
                    .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                    .foregroundStyle(NaradaTheme.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            Text(agent.installed ? "Detected" : "Not found")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(agent.installed ? NaradaTheme.success : NaradaTheme.muted)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .fill(agent.installed ? NaradaTheme.success.opacity(0.14) : NaradaTheme.canvasCard)
                )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .naradaSquircle(
            cornerRadius: NaradaTheme.radiusMd,
            fill: NaradaTheme.canvasSoft,
            strokeColor: NaradaTheme.adaptiveHairline,
            litTop: false
        )
    }

    private func agentIcon(for id: String) -> NaradaIconName {
        switch id {
        case "claude": return .brain
        case "codex": return .code
        case "grok": return .lightning
        case "agy": return .compass
        default: return .terminal
        }
    }
}

// MARK: - Step 3: First Project View

struct FirstProjectStepView: View {
    @ObservedObject var projectStore: ProjectStore
    @ObservedObject var viewModel: WelcomeWizardViewModel
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(spacing: 16) {
            Text("Adopt an existing Git repository or create a new project in your local Narada store.")
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(NaradaTheme.body)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)

            if let connectedName = viewModel.adoptedOrCreatedProjectName {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(connectedName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(NaradaTheme.ink)
                        Text("Ready in your local Narada workspace")
                            .font(NaradaType.mono)
                            .foregroundStyle(NaradaTheme.muted)
                    }
                    Spacer()
                    Text("Connected")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(NaradaTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                .fill(NaradaTheme.accentSubtle)
                        )
                }
                .padding(16)
                .frame(maxWidth: 460)
                .naradaSquircle(
                    cornerRadius: NaradaTheme.radiusCard,
                    fill: NaradaTheme.canvasSoft,
                    strokeColor: NaradaTheme.accentBorder,
                    litTop: true
                )
            } else {
                HStack(alignment: .top, spacing: 14) {
                    // Option A: Adopt Git Repository
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            NaradaIcon(.folderOpen, size: NaradaIconSize.compact)
                                .foregroundStyle(NaradaTheme.accent)
                            Text("Adopt existing repo")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(NaradaTheme.ink)
                            Spacer(minLength: 4)
                            Text("Recommended")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(NaradaTheme.accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .fill(NaradaTheme.accentSubtle)
                                )
                        }

                        Text("Select a local Git folder. Narada installs session hooks, templates, and tracks handoffs.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(NaradaTheme.body)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 10)

                        ActionButton(
                            title: "Choose folder…",
                            icon: .folder,
                            kind: .secondary
                        ) {
                            selectGitRepository()
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
                    .naradaSquircle(
                        cornerRadius: NaradaTheme.radiusCard,
                        fill: NaradaTheme.canvasSoft,
                        strokeColor: NaradaTheme.adaptiveHairline,
                        litTop: true
                    )

                    // Option B: Create New Project
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            NaradaIcon(.plus, size: NaradaIconSize.compact)
                                .foregroundStyle(NaradaTheme.accent)
                            Text("Create new project")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(NaradaTheme.ink)
                            Spacer(minLength: 4)
                            Text("Blank")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(NaradaTheme.muted)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .fill(NaradaTheme.canvasCard)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                                        .strokeBorder(NaradaTheme.adaptiveHairline, lineWidth: 1)
                                )
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Name")
                                .font(NaradaType.legend)
                                .foregroundStyle(NaradaTheme.muted)
                            TextField("e.g. athena-core", text: $viewModel.projectNameInput)
                                .font(NaradaType.chrome)
                                .focused($isNameFocused)
                                .naradaInputField(focused: isNameFocused, height: 30)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Goal")
                                .font(NaradaType.legend)
                                .foregroundStyle(NaradaTheme.muted)
                            TextField("What should the next AI tool ship?", text: $viewModel.projectGoalInput)
                                .font(NaradaType.chrome)
                                .naradaInputField(height: 30)
                        }

                        HStack {
                            Spacer()
                            ActionButton(
                                title: "Create project",
                                icon: .plus,
                                kind: .secondary
                            ) {
                                handleCreateProject()
                            }
                            .disabled(viewModel.projectNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        .padding(.top, 2)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
                    .naradaSquircle(
                        cornerRadius: NaradaTheme.radiusCard,
                        fill: NaradaTheme.canvasSoft,
                        strokeColor: NaradaTheme.adaptiveHairline,
                        litTop: true
                    )
                }
                .frame(maxWidth: 580)
            }

            // Status / Error Banners
            if let feedback = viewModel.statusFeedback {
                HStack(spacing: 6) {
                    NaradaIcon(.checkCircle, size: NaradaIconSize.small)
                        .foregroundStyle(NaradaTheme.success)
                    Text(feedback)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(NaradaTheme.success)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                        .fill(NaradaTheme.success.opacity(0.12))
                )
            } else if let error = viewModel.errorMessage ?? projectStore.lastError {
                HStack(spacing: 6) {
                    NaradaIcon(.warning, size: NaradaIconSize.small)
                    Text(error)
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(NaradaTheme.danger)
            } else {
                Text("You can add or adopt projects at any time from the Hub.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(NaradaTheme.muted)
            }
        }
        .frame(maxWidth: .infinity)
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
                NaradaSound.shared.play(.complete)
                viewModel.adoptedOrCreatedProjectName = name
                viewModel.statusFeedback = "Adopted repository '\(name)'."
                viewModel.errorMessage = nil
            } else {
                NaradaSound.shared.play(.error)
                viewModel.errorMessage = projectStore.lastError ?? "Failed to adopt repository."
            }
        }
    }

    private func handleCreateProject() {
        let name = viewModel.projectNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let goal = viewModel.projectGoalInput.trimmingCharacters(in: .whitespacesAndNewlines)

        if projectStore.createProject(name: name, goal: goal) {
            NaradaSound.shared.play(.complete)
            viewModel.adoptedOrCreatedProjectName = name
            viewModel.statusFeedback = "Created project '\(name)'."
            viewModel.errorMessage = nil
            viewModel.projectNameInput = ""
            viewModel.projectGoalInput = ""
        } else {
            NaradaSound.shared.play(.error)
            viewModel.errorMessage = projectStore.lastError ?? "Failed to create project '\(name)'."
        }
    }
}
