import Foundation
import Testing
@testable import Narada

@Suite(.serialized)
final class WelcomeWizardTests {
    private let originalCompletedValue: Bool

    init() {
        originalCompletedValue = UserDefaults.standard.bool(forKey: "narada.welcomeWizardCompleted")
    }

    deinit {
        UserDefaults.standard.set(originalCompletedValue, forKey: "narada.welcomeWizardCompleted")
    }

    // MARK: - 1. Step Progression & Bounds

    @Test @MainActor func testWelcomeWizardStepProgressionAndBounds() {
        let viewModel = WelcomeWizardViewModel()

        // Initial step: Bridge
        #expect(viewModel.step == .bridge)
        #expect(viewModel.canGoBack == false)
        #expect(viewModel.canGoNext == true)

        // Cannot go back below step 0
        viewModel.prevStep()
        #expect(viewModel.step == .bridge)

        // Advance to step 1: Agents
        viewModel.nextStep()
        #expect(viewModel.step == .agents)
        #expect(viewModel.canGoBack == true)
        #expect(viewModel.canGoNext == true)

        // Advance to step 2: Project
        viewModel.nextStep()
        #expect(viewModel.step == .project)
        #expect(viewModel.canGoBack == true)
        #expect(viewModel.canGoNext == false)

        // Cannot advance past step 2
        viewModel.nextStep()
        #expect(viewModel.step == .project)

        // Go backwards
        viewModel.prevStep()
        #expect(viewModel.step == .agents)

        viewModel.prevStep()
        #expect(viewModel.step == .bridge)
        #expect(viewModel.canGoBack == false)
    }

    @Test func testWelcomeWizardStepMetadata() {
        let steps = WelcomeWizardStep.allCases
        #expect(steps.count == 3)

        #expect(WelcomeWizardStep.bridge.stepNumber == 1)
        #expect(WelcomeWizardStep.bridge.title == "Daemon & Bridge")
        #expect(WelcomeWizardStep.bridge.shortTitle == "Bridge")
        #expect(WelcomeWizardStep.bridge.iconName == "network")

        #expect(WelcomeWizardStep.agents.stepNumber == 2)
        #expect(WelcomeWizardStep.agents.title == "Agent Discovery")
        #expect(WelcomeWizardStep.agents.shortTitle == "Agents")
        #expect(WelcomeWizardStep.agents.iconName == "cpu")

        #expect(WelcomeWizardStep.project.stepNumber == 3)
        #expect(WelcomeWizardStep.project.title == "First Project")
        #expect(WelcomeWizardStep.project.shortTitle == "Project")
        #expect(WelcomeWizardStep.project.iconName == "folder.badge.gearshape")
    }

    // MARK: - 2. Agent Discovery

    @Test func testAgentDiscoveryReturnsExpectedAgents() async {
        let agents = await AgentDiscovery.detectAgents(searchDirs: [])
        #expect(agents.count == 4)

        let ids = agents.map(\.id)
        #expect(ids.contains("claude"))
        #expect(ids.contains("codex"))
        #expect(ids.contains("grok"))
        #expect(ids.contains("agy"))

        let commands = agents.map(\.command)
        #expect(commands.contains("claude"))
        #expect(commands.contains("codex"))
        #expect(commands.contains("grok"))
        #expect(commands.contains("agy"))
    }

    @Test func testAgentDiscoveryFindsExecutableInCustomDirectory() async throws {
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Create a mock "claude" binary and make it executable
        let mockClaude = tempDir.appendingPathComponent("claude")
        try "#!/bin/sh\necho mock claude\n".write(to: mockClaude, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mockClaude.path)

        let agents = await AgentDiscovery.detectAgents(searchDirs: [tempDir.path])
        let claude = agents.first { $0.id == "claude" }
        #expect(claude != nil)
        #expect(claude?.installed == true)
        #expect(claude?.path == mockClaude.path)

        let codex = agents.first { $0.id == "codex" }
        #expect(codex != nil)
        #expect(codex?.installed == false)
    }

    @Test @MainActor func testWelcomeWizardViewModelScanAgentsAsync() async {
        let viewModel = WelcomeWizardViewModel()
        #expect(viewModel.detectedAgents.isEmpty)
        #expect(viewModel.isScanningAgents == false)

        await viewModel.scanAgents(searchDirs: [])
        #expect(viewModel.detectedAgents.count == 4)
        #expect(viewModel.isScanningAgents == false)
    }

    @Test @MainActor func testWelcomeWizardStepContainerReduceMotionCompliance() {
        let store = ProjectStore()
        let vm = WelcomeWizardViewModel()

        Motion.forceReduceMotion = true
        _ = WelcomeWizardStepContainer(projectStore: store, viewModel: vm)
        #expect(Motion.reduce == true)

        Motion.forceReduceMotion = false
        _ = WelcomeWizardStepContainer(projectStore: store, viewModel: vm)
        #expect(Motion.reduce == false)

        Motion.forceReduceMotion = nil
    }

    // MARK: - 3. Wizard Completion & Persistence

    @Test @MainActor func testWizardCompletionPersistence() {
        UserDefaults.standard.set(false, forKey: "narada.welcomeWizardCompleted")
        #expect(UserDefaults.standard.bool(forKey: "narada.welcomeWizardCompleted") == false)

        let store = ProjectStore()
        store.isShowingWelcomeWizard = true
        #expect(store.isShowingWelcomeWizard == true)

        let viewModel = WelcomeWizardViewModel()
        viewModel.complete(projectStore: store, hubStore: nil)

        #expect(UserDefaults.standard.bool(forKey: "narada.welcomeWizardCompleted") == true)
        #expect(store.isShowingWelcomeWizard == false)
    }

    // MARK: - 4. ProjectStore Dismissal & Adoption

    @Test @MainActor func testProjectStoreDismissLayerHandlesWelcomeWizard() {
        let store = ProjectStore()
        store.isShowingWelcomeWizard = true

        let dismissed = store.dismissLayer()
        #expect(dismissed == true)
        #expect(store.isShowingWelcomeWizard == false)

        let secondDismiss = store.dismissLayer()
        #expect(secondDismiss == false)
    }

    @Test @MainActor func testInitRepoProjectValidatesEmptyPath() {
        let store = ProjectStore()
        let result = store.initRepoProject(path: "   ")
        #expect(result == nil)
    }
}
