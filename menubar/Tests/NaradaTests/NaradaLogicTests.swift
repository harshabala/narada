import Foundation
import Testing
@testable import Narada

/// A stand-in `narada` CLI that just waits, so dispatch tests do not depend on an installed CLI
/// (CI runners have none, and `Process.run()` would throw).
private func makeWaitingCLIStub() -> String {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("narada-cli-stub-\(UUID().uuidString).sh")
    try? "#!/bin/sh\nexec sleep 30\n".write(to: url, atomically: true, encoding: .utf8)
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url.path
}

@Suite(.serialized)
final class NaradaLogicTests {
    deinit {
        Motion.forceReduceMotion = nil
        Motion.forceScale = nil
    }

    // MARK: - 1. CardActionStateMachine (§4 Z-6)

    @Test func testCardActionApproveDenyTakesHighestPriority() {
        let action = CardActionStateMachine.resolve(
            status: .blocked,
            handoffTarget: "claude",
            pendingApprovalId: "appr-123",
            isExecutorRunning: true,
            isSupervisorRunning: false
        )
        XCTAssertEqual(action, .approveDeny(approvalId: "appr-123"))
        XCTAssertEqual(action.primaryTitle, "Approve")
        XCTAssertEqual(action.secondaryTitle, "Open")
    }

    @Test func testCardActionOpenIssueWhenBlockedOrNeedsReview() {
        let blockedAction = CardActionStateMachine.resolve(
            status: .blocked,
            handoffTarget: "claude",
            pendingApprovalId: nil,
            isExecutorRunning: false
        )
        XCTAssertEqual(blockedAction, .openIssue)
        XCTAssertEqual(blockedAction.primaryTitle, "Open")
        XCTAssertEqual(blockedAction.secondaryTitle, "Copy context")

        let reviewAction = CardActionStateMachine.resolve(
            status: .needsReview,
            handoffTarget: nil,
            pendingApprovalId: nil,
            isExecutorRunning: false
        )
        XCTAssertEqual(reviewAction, .openIssue)
        XCTAssertEqual(reviewAction.primaryTitle, "Open")
        XCTAssertEqual(reviewAction.secondaryTitle, "Copy context")
    }

    @Test func testCardActionWatchWhenExecutorRunning() {
        let action = CardActionStateMachine.resolve(
            status: .inProgress,
            handoffTarget: "grok",
            pendingApprovalId: nil,
            isExecutorRunning: true,
            isSupervisorRunning: false
        )
        XCTAssertEqual(action, .watch)
        XCTAssertEqual(action.primaryTitle, "Watch")
        XCTAssertEqual(action.secondaryTitle, "Stop")
    }

    @Test func testCardActionDispatchWhenIdleWithWaitingHandoffAndSupervisorOff() {
        let action = CardActionStateMachine.resolve(
            status: .inProgress,
            handoffTarget: "claude",
            pendingApprovalId: nil,
            isExecutorRunning: false,
            isSupervisorRunning: false
        )
        XCTAssertEqual(action, .dispatch)
        XCTAssertEqual(action.primaryTitle, "Dispatch")
        XCTAssertEqual(action.secondaryTitle, "Copy context")
    }

    @Test func testCardActionOpenWhenAllClearOrCompleted() {
        let clearAction = CardActionStateMachine.resolve(
            status: .inProgress,
            handoffTarget: nil,
            pendingApprovalId: nil,
            isExecutorRunning: false,
            isSupervisorRunning: false
        )
        XCTAssertEqual(clearAction, .open)
        XCTAssertEqual(clearAction.primaryTitle, "Open")
        XCTAssertNil(clearAction.secondaryTitle)

        let completedWithHandoff = CardActionStateMachine.resolve(
            status: .completed,
            handoffTarget: "claude",
            pendingApprovalId: nil,
            isExecutorRunning: false,
            isSupervisorRunning: false
        )
        XCTAssertEqual(completedWithHandoff, .open)
    }

    @Test func testCopyContextIsNeverPrimaryInAnyState() {
        let allActions: [CardPrimaryAction] = [
            .approveDeny(approvalId: "a1"),
            .openIssue,
            .dispatch,
            .watch,
            .open,
        ]
        for action in allActions {
            XCTAssertNotEqual(action.primaryTitle.lowercased(), "copy context")
            XCTAssertFalse(action.primaryTitle.lowercased().contains("copy"))
        }
    }

    // MARK: - 2. NaradaEmptyState (§5.2)

    @Test func testAllEmptyStatesHaveSymbolSentenceAndExpectedAction() {
        let states: [(NaradaEmptyState, String?)] = [
            (.firstRunNoProjects(bridgeUp: false, agentConnected: false, firstProject: false, firstEvent: false), "Start bridge"),
            (.noProjectsMatchFilter, "Show all"),
            (.noActiveProjects, "Show all"),
            (.noCompletedProjects, "Show all"),
            (.allClear(lastActivity: "10:28"), "Show all"),
            (.projectNoEvents, "Log a test event"),
            (.noTasks(hasGoal: false), "Add task"),
            (.noTasks(hasGoal: true), nil),
            (.noIssues, nil),
            (.noAuditEntries, nil),
            (.noGoalCheckSet, "Set a goal check"),
            (.bridgeDown, "Start bridge"),
            (.bridgeAuthFailed, "Re-sync token"),
            (.storeIntegrityFailed, "Rebuild from events"),
            (.exportDirMissing, "Choose folder"),
            (.notificationsDenied, "Open System Settings"),
            (.executorNotReady(commandHint: "claude /login"), "claude /login"),
            (.loadingSkeleton, nil),
        ]

        XCTAssertEqual(states.count, 18)
        for (state, expectedAction) in states {
            XCTAssertFalse(state.symbol.isEmpty, "Symbol should not be empty for \(state)")
            XCTAssertFalse(state.sentence.isEmpty, "Sentence should not be empty for \(state)")
            XCTAssertEqual(state.primaryActionTitle, expectedAction, "Mismatch for \(state)")
        }
    }

    @Test func testFirstRunChecklistProgressesThroughFourSteps() {
        let s1 = NaradaEmptyState.firstRunNoProjects(bridgeUp: false, agentConnected: false, firstProject: false, firstEvent: false)
        XCTAssertEqual(s1.primaryActionTitle, "Start bridge")
        XCTAssertEqual(s1.checklistSteps.count, 4)
        XCTAssertEqual(s1.checklistSteps.filter(\.completed).count, 0)

        let s2 = NaradaEmptyState.firstRunNoProjects(bridgeUp: true, agentConnected: false, firstProject: false, firstEvent: false)
        XCTAssertEqual(s2.primaryActionTitle, "Connect agents")

        let s3 = NaradaEmptyState.firstRunNoProjects(bridgeUp: true, agentConnected: true, firstProject: false, firstEvent: false)
        XCTAssertEqual(s3.primaryActionTitle, "New project")

        let s4 = NaradaEmptyState.firstRunNoProjects(bridgeUp: true, agentConnected: true, firstProject: true, firstEvent: false)
        XCTAssertEqual(s4.primaryActionTitle, "Log a test event")
    }

    // MARK: - 3. Motion System (§5.1)

    @Test func testMotionTokensUnder250msExceptAmbient() {
        for token in MotionToken.allCases {
            if token == .ambient {
                XCTAssertFalse(token.isLayoutAffecting)
                XCTAssertEqual(token.baseDurationSeconds, 0.75, accuracy: 0.001)
            } else {
                XCTAssertTrue(token.isLayoutAffecting)
                XCTAssertLessThanOrEqual(token.baseDurationSeconds, 0.25)
            }
        }
        XCTAssertEqual(MotionToken.micro.baseDurationSeconds, 0.10, accuracy: 0.001)
        XCTAssertEqual(MotionToken.state.baseDurationSeconds, 0.18, accuracy: 0.001)
        XCTAssertEqual(MotionToken.panel.baseDurationSeconds, 0.24, accuracy: 0.001)
    }

    @Test func testMotionScaleAndReduceMotionMapping() {
        XCTAssertEqual(Motion.parseScale(from: [:]), 1.0, accuracy: 0.001)
        XCTAssertEqual(Motion.parseScale(from: ["NARADA_MOTION_SCALE": "5"]), 5.0, accuracy: 0.001)
        XCTAssertEqual(Motion.parseScale(from: ["NARADA_MOTION_SCALE": "-2"]), 1.0, accuracy: 0.001)
        XCTAssertEqual(Motion.parseScale(from: ["NARADA_MOTION_SCALE": "invalid"]), 1.0, accuracy: 0.001)

        Motion.forceReduceMotion = true
        Motion.forceScale = 1.0
        for token in MotionToken.allCases {
            let d = Motion.effectiveDuration(token)
            XCTAssertEqual(d, 0.05, accuracy: 0.001)
            XCTAssertLessThanOrEqual(d, 0.08)
        }

        Motion.forceScale = 5.0
        XCTAssertEqual(Motion.effectiveDuration(.micro), 0.25, accuracy: 0.001)

        Motion.forceReduceMotion = false
        XCTAssertEqual(Motion.effectiveDuration(.state), 0.18 * 5.0, accuracy: 0.001)
    }

    @Test func testPanelEntranceScaleIsPointNineSeven() {
        #expect(abs(Motion.panelEntranceScale - 0.97) < 0.0001)
    }

    @Test func testPanelTransitionSourceUsesScaleWhenMotionOn() throws {
        let src = try motionSwiftSource()
        #expect(src.contains(".opacity.combined(with: .scale("))
        #expect(src.contains("panelEntranceScale"))
    }

    private func motionSwiftSource() throws -> String {
        let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let menubar = testsDir.deletingLastPathComponent().deletingLastPathComponent()
        let url = menubar.appendingPathComponent("Sources/Narada/Motion.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test func testTriggerFeedbackAnimatesCopiedFeedbackId() throws {
        let src = try projectStoreSwiftSource()
        #expect(src.contains("withAnimation(Motion.animation(.state))"))
        #expect(src.contains("copiedFeedbackId = id"))
    }

    @Test func testActionButtonGroupAnimatesCopiedFeedbackId() throws {
        let src = try projectCardSwiftSource()
        #expect(src.contains("value: store.copiedFeedbackId") || src.contains("value: copiedFeedbackId"))
        #expect(src.contains(".contentTransition(.opacity)"))
    }

    private func projectStoreSwiftSource() throws -> String {
        let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let menubar = testsDir.deletingLastPathComponent().deletingLastPathComponent()
        let url = menubar.appendingPathComponent("Sources/Narada/ProjectStore.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func projectCardSwiftSource() throws -> String {
        let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let menubar = testsDir.deletingLastPathComponent().deletingLastPathComponent()
        let url = menubar.appendingPathComponent("Sources/Narada/ProjectCard.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test func testHubViewErrorBannerUsesTopEdgeTransition() throws {
        let src = try hubViewSwiftSource()
        #expect(src.contains(".move(edge: .top)"))
        #expect(src.contains("Motion.animation(.state)"))
    }

    @Test func testHubDetailProjectionBannerUsesTopEdgeTransition() throws {
        let src = try hubDetailSwiftSource()
        #expect(src.contains(".move(edge: .top)"))
        #expect(src.contains("Motion.animation(.state)"))
    }

    private func hubViewSwiftSource() throws -> String {
        let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let menubar = testsDir.deletingLastPathComponent().deletingLastPathComponent()
        let url = menubar.appendingPathComponent("Sources/Narada/HubView.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func hubDetailSwiftSource() throws -> String {
        let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let menubar = testsDir.deletingLastPathComponent().deletingLastPathComponent()
        let url = menubar.appendingPathComponent("Sources/Narada/HubDetailView.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test func testSettingsPaneUsesStateOpacityTransition() throws {
        let src = try settingsWindowSwiftSource()
        #expect(src.contains(".id(tabState.current)"))
        #expect(src.contains("Motion.transition(.state)"))
        #expect(src.contains("Motion.animation(.state)"))
        #expect(!src.contains("Motion.transition(.panel)"))
    }

    private func settingsWindowSwiftSource() throws -> String {
        let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let menubar = testsDir.deletingLastPathComponent().deletingLastPathComponent()
        let url = menubar.appendingPathComponent("Sources/Narada/SettingsWindow.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test func testEventAnimationBatcherEnforces250msWindow() {
        var batcher = EventAnimationBatcher(windowSeconds: 0.25)
        let t0 = Date(timeIntervalSince1970: 1_000_000)

        XCTAssertTrue(batcher.shouldAnimate(at: t0))
        // Burst of 200 events within 240ms must not re-animate
        for i in 1...200 {
            let ti = t0.addingTimeInterval(Double(i) * 0.001)
            XCTAssertFalse(batcher.shouldAnimate(at: ti))
        }
        // At 250ms, animation is allowed again
        let tNext = t0.addingTimeInterval(0.25)
        XCTAssertTrue(batcher.shouldAnimate(at: tNext))
    }

    // MARK: - 4. LeaseCountdownFormatter Urgency Tiers

    @Test func testLeaseCountdownFormatterUrgencyTiers() {
        let normal = LeaseCountdownFormatter.format(remainingSeconds: 125)
        XCTAssertEqual(normal.urgency, .normal)
        XCTAssertEqual(normal.text, "2m 05s")

        let warning = LeaseCountdownFormatter.format(remainingSeconds: 59)
        XCTAssertEqual(warning.urgency, .warning)
        XCTAssertEqual(warning.text, "0m 59s")

        let expiredZero = LeaseCountdownFormatter.format(remainingSeconds: 0)
        XCTAssertEqual(expiredZero.urgency, .expired)
        XCTAssertEqual(expiredZero.text, "expired")

        let expiredNegative = LeaseCountdownFormatter.format(remainingSeconds: -30)
        XCTAssertEqual(expiredNegative.urgency, .expired)
        XCTAssertEqual(expiredNegative.text, "expired")
    }

    // MARK: - 5. AttentionEngine Extended Reasons (Q-6)

    @Test func testAttentionEngineExtendedReasonTitles() {
        XCTAssertEqual(AttentionEngine.title(for: "approval_pending"), "has a pending approval")
        XCTAssertEqual(AttentionEngine.title(for: "lease_expired"), "task lease expired")
        XCTAssertEqual(AttentionEngine.title(for: "goal_failed"), "goal check failed")
        XCTAssertEqual(AttentionEngine.title(for: "executor_failed"), "executor run failed")

        XCTAssertEqual(
            AttentionEngine.notificationTitle(project: "Subsume", reason: "approval_pending"),
            "Subsume has a pending approval"
        )
        XCTAssertEqual(
            AttentionEngine.notificationTitle(project: "Subsume", reason: "lease_expired"),
            "Subsume task lease expired"
        )
        XCTAssertEqual(
            AttentionEngine.notificationTitle(project: "Subsume", reason: "goal_failed"),
            "Subsume goal check failed"
        )
        XCTAssertEqual(
            AttentionEngine.notificationTitle(project: "Subsume", reason: "executor_failed"),
            "Subsume executor run failed"
        )
    }

    // MARK: - 6. NaradaPaths Executable & Config Resolution (D-3)

    @Test func testNaradaPathsConfigParsingAndExecutableResolution() {
        let toml = """
        # Narada config
        export_dir = "/tmp/narada-export"
        bun_path = "/opt/homebrew/bin/bun"
        """
        XCTAssertEqual(NaradaPaths.configValue("export_dir", configContent: toml), "/tmp/narada-export")
        XCTAssertEqual(NaradaPaths.configValue("bun_path", configContent: toml), "/opt/homebrew/bin/bun")
        XCTAssertNil(NaradaPaths.configValue("obsidian_vault", configContent: toml))

        let resolved = NaradaPaths.resolveExecutable(
            named: "narada",
            envKey: "NARADA_BIN",
            configKey: "narada_path",
            searchDirs: ["/opt/homebrew/bin", "/usr/local/bin"],
            fallbackDir: "/Users/test/.local/bin",
            environment: [:],
            configContent: "",
            isExecutable: { $0 == "/usr/local/bin/narada" }
        )
        XCTAssertEqual(resolved, "/usr/local/bin/narada")
    }

    // MARK: - 7. H5 Hub Screens & Dispatch Flow

    @Test func testDispatchExecutorsAndLabels() {
        let cases = DispatchExecutor.allCases
        XCTAssertEqual(cases.count, 4)
        XCTAssertEqual(DispatchExecutor.claude.label, "Claude Code")
        XCTAssertEqual(DispatchExecutor.codex.label, "Codex")
        XCTAssertEqual(DispatchExecutor.grok.label, "Grok")
        XCTAssertEqual(DispatchExecutor.agy.label, "Antigravity")
    }

    @Test func testHubConnectionStatusLabelsAndColors() {
        let liveZero = HubConnectionStatus.live(heartbeatAge: 0)
        XCTAssertEqual(liveZero.label, "Live")
        XCTAssertEqual(liveZero.color, NaradaTheme.success)

        let liveAge = HubConnectionStatus.live(heartbeatAge: 4)
        XCTAssertEqual(liveAge.label, "Live · 4s ago")

        let reconnecting = HubConnectionStatus.reconnecting
        XCTAssertEqual(reconnecting.label, "Reconnecting…")
        XCTAssertEqual(reconnecting.color, NaradaTheme.planning)

        let down = HubConnectionStatus.down
        XCTAssertEqual(down.label, "Bridge Down")
        XCTAssertEqual(down.color, NaradaTheme.blocked)
    }

    @Test func testRelativeStampWithDate() {
        let now = Date()
        XCTAssertEqual(relativeStamp(now), "Just now")
        let tenMinsAgo = now.addingTimeInterval(-600)
        XCTAssertEqual(relativeStamp(tenMinsAgo), "10m ago")
    }

    // MARK: - 8. G1 & G2 Auth Truth, Fallback & Dispatch Gating

    @Test func testAgentStatusDTODecodesAllThreeAuthStates() throws {
        let json = """
        [
            {
                "id": "codex",
                "name": "Codex",
                "installed": true,
                "authenticated": true,
                "authStatus": "yes",
                "registered": true
            },
            {
                "id": "claude",
                "name": "Claude Code",
                "installed": true,
                "authenticated": false,
                "authStatus": "no",
                "fixCommand": "claude /login",
                "registered": true
            },
            {
                "id": "grok",
                "name": "Grok",
                "installed": true,
                "authenticated": false,
                "authStatus": "unknown",
                "registered": false
            }
        ]
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode([AgentStatusDTO].self, from: json)
        XCTAssertEqual(decoded.count, 3)

        XCTAssertEqual(decoded[0].id, "codex")
        XCTAssertEqual(decoded[0].authStatus, .yes)
        XCTAssertTrue(decoded[0].authenticated)
        XCTAssertNil(decoded[0].fixCommand)

        XCTAssertEqual(decoded[1].id, "claude")
        XCTAssertEqual(decoded[1].authStatus, .no)
        XCTAssertFalse(decoded[1].authenticated)
        XCTAssertEqual(decoded[1].fixCommand, "claude /login")

        XCTAssertEqual(decoded[2].id, "grok")
        XCTAssertEqual(decoded[2].authStatus, .unknown)
        XCTAssertFalse(decoded[2].authenticated)
        XCTAssertNil(decoded[2].fixCommand)
    }

    @Test func testFallbackAgentStatusesNeverYieldsYes() {
        let fallbacks = HubStore.fallbackAgentStatuses()
        XCTAssertEqual(fallbacks.count, 4)
        for agent in fallbacks {
            XCTAssertEqual(agent.authStatus, .unknown, "Agent \(agent.id) must be .unknown in fallback")
            XCTAssertNotEqual(agent.authStatus, .yes, "Agent \(agent.id) must never be .yes in fallback")
            XCTAssertFalse(agent.authenticated, "Agent \(agent.id) must never have authenticated == true in fallback")
        }
    }

    @Test func testDispatchReadinessGating() {
        let codexReady = AgentStatusDTO(id: "codex", name: "Codex", installed: true, authenticated: true, authStatus: .yes, registered: true)
        let claudeUnauthed = AgentStatusDTO(id: "claude", name: "Claude Code", installed: true, authenticated: false, authStatus: .no, fixCommand: "claude /login", registered: true)
        let grokUnknown = AgentStatusDTO(id: "grok", name: "Grok", installed: true, authenticated: false, authStatus: .unknown, registered: true)
        let missingAgent = AgentStatusDTO(id: "agy", name: "Antigravity", installed: false, authenticated: false, authStatus: .unknown, registered: false)

        // 1. No project selected -> not allowed
        let noProject = DispatchSection.evaluateReadiness(selectedProject: nil, hasLiveClaim: false, executorStatus: codexReady)
        XCTAssertFalse(noProject.isAllowed)

        // 2. Active claim live -> not allowed
        let liveClaim = DispatchSection.evaluateReadiness(selectedProject: "Proj", hasLiveClaim: true, executorStatus: codexReady)
        XCTAssertFalse(liveClaim.isAllowed)

        // 3. Agent not installed -> not allowed with fixCommand
        let uninstalled = DispatchSection.evaluateReadiness(selectedProject: "Proj", hasLiveClaim: false, executorStatus: missingAgent)
        XCTAssertFalse(uninstalled.isAllowed)

        // 4. Agent not logged in (.no) -> not allowed with fix command
        let notLoggedIn = DispatchSection.evaluateReadiness(selectedProject: "Proj", hasLiveClaim: false, executorStatus: claudeUnauthed)
        XCTAssertFalse(notLoggedIn.isAllowed)
        if case .notReady(let reason, let fixCmd) = notLoggedIn {
            XCTAssertTrue(reason.contains("not logged in"))
            XCTAssertEqual(fixCmd, "claude /login")
        } else {
            XCTFail("Expected .notReady for unauthed agent")
        }

        // 5. Agent auth unknown (.unknown) -> allowed with note
        let unknown = DispatchSection.evaluateReadiness(selectedProject: "Proj", hasLiveClaim: false, executorStatus: grokUnknown)
        XCTAssertTrue(unknown.isAllowed)
        if case .unknown(let note) = unknown {
            XCTAssertTrue(note.contains("Auth status unknown"))
        } else {
            XCTFail("Expected .unknown for unknown agent")
        }

        // 6. Agent ready (.yes) -> allowed
        let ready = DispatchSection.evaluateReadiness(selectedProject: "Proj", hasLiveClaim: false, executorStatus: codexReady)
        XCTAssertTrue(ready.isAllowed)
        XCTAssertEqual(ready, .ready)
    }

    @MainActor
    @Test func testDispatchReceivesEventsInOrder() {
        let client = BridgeClient()
        let store = HubStore(client: client)
        store.selectedProject = "Demo"
        store.isDispatching = true

        let ev1 = StoreEvent(id: 101, ts: "2026-09-30T10:00:00Z", project: "Demo", actor: "claude", type: "progress", summary: "Reading codebase")
        let ev2 = StoreEvent(id: 102, ts: "2026-09-30T10:00:01Z", project: "Demo", actor: "claude", type: "artifact", summary: "Wrote fix in HubWindow.swift")
        let ev3 = StoreEvent(id: 103, ts: "2026-09-30T10:00:02Z", project: "Demo", actor: "claude", type: "needs_review", summary: "Ready for user verification")

        store.ingest(storeEvent: ev1)
        XCTAssertEqual(store.dispatchCurrentActivity, "Reading codebase")

        store.ingest(storeEvent: ev2)
        XCTAssertEqual(store.dispatchCurrentActivity, "Wrote fix in HubWindow.swift")

        store.ingest(storeEvent: ev3)
        XCTAssertEqual(store.dispatchCurrentActivity, "Ready for user verification")

        XCTAssertEqual(store.events.count, 3)
        XCTAssertEqual(store.events.map(\.id), [103, 102, 101])
    }

    // MARK: - 9. B-06 Menubar Popover State Parity & Executor Activities

    @MainActor
    @Test func testProjectStoreExecutorActivityTrackingAndCleanup() {
        let store = ProjectStore()
        let project = ProjectItem(
            id: "proj-parity",
            name: "ParityDemo",
            status: .inProgress,
            lastAgent: "claude",
            lastUpdated: "now",
            activeFocus: "Parity test",
            handoffTarget: "codex",
            staleHandoff: false
        )

        // Initially no activity or start time
        XCTAssertNil(store.executorActivities[project.name])
        XCTAssertNil(store.executorStartTimes[project.name])
        XCTAssertFalse(store.isExecutorRunning(for: project))

        // When activity is registered
        let t0 = Date()
        store.executorStartTimes[project.name] = t0
        store.executorActivities[project.name] = "Initializing supervisor cycle…"

        XCTAssertEqual(store.executorActivities[project.name], "Initializing supervisor cycle…")
        XCTAssertEqual(store.executorStartTimes[project.name], t0)

        // Simulating activity update from agent progress
        store.executorActivities[project.name] = "cycle task=1 ok: Built project"
        XCTAssertEqual(store.executorActivities[project.name], "cycle task=1 ok: Built project")

        // CardActionStateMachine resolves to .watch when running
        let runningAction = CardActionStateMachine.resolve(
            project: project,
            isExecutorRunning: true
        )
        XCTAssertEqual(runningAction, .watch)
        XCTAssertEqual(runningAction.primaryTitle, "Watch")
        XCTAssertEqual(runningAction.secondaryTitle, "Stop")

        // Stop executor cleans up activity and start times
        store.stopExecutor(for: project)
        XCTAssertNil(store.executorActivities[project.name])
        XCTAssertNil(store.executorStartTimes[project.name])
        XCTAssertFalse(store.isExecutorRunning(for: project))

        // When stopped and has handoff target, resolves to .dispatch
        let stoppedAction = CardActionStateMachine.resolve(
            project: project,
            isExecutorRunning: false
        )
        XCTAssertEqual(stoppedAction, .dispatch)
        XCTAssertEqual(stoppedAction.primaryTitle, "Dispatch")
        XCTAssertEqual(stoppedAction.secondaryTitle, "Copy context")
    }

    @MainActor
    @Test func testCardActionStateMachineAllStatesResponsive() {
        let baseProject = ProjectItem(
            id: "proj-all-states",
            name: "StateTest",
            status: .inProgress,
            lastAgent: "claude",
            lastUpdated: "1m ago",
            activeFocus: "Testing state machine",
            handoffTarget: "claude",
            staleHandoff: false
        )

        // 1. Pending approval takes highest precedence -> .approveDeny
        let approvalAction = CardActionStateMachine.resolve(
            project: baseProject,
            pendingApprovalId: "appr-999",
            isExecutorRunning: true
        )
        XCTAssertEqual(approvalAction, .approveDeny(approvalId: "appr-999"))
        XCTAssertEqual(approvalAction.primaryTitle, "Approve")
        XCTAssertEqual(approvalAction.secondaryTitle, "Open")

        // 2. Blocked status -> .openIssue
        let blockedProj = ProjectItem(
            id: "p2",
            name: "Blocked",
            status: .blocked,
            lastAgent: "claude",
            lastUpdated: "now",
            activeFocus: "Blocked item",
            handoffTarget: "claude",
            staleHandoff: false
        )
        let blockedAction = CardActionStateMachine.resolve(
            project: blockedProj,
            pendingApprovalId: nil,
            isExecutorRunning: false
        )
        XCTAssertEqual(blockedAction, .openIssue)
        XCTAssertEqual(blockedAction.primaryTitle, "Open")
        XCTAssertEqual(blockedAction.secondaryTitle, "Copy context")

        // 3. Needs review status -> .openIssue
        let reviewProj = ProjectItem(
            id: "p3",
            name: "NeedsReview",
            status: .needsReview,
            lastAgent: "claude",
            lastUpdated: "now",
            activeFocus: "Review item",
            handoffTarget: "claude",
            staleHandoff: false
        )
        let reviewAction = CardActionStateMachine.resolve(
            project: reviewProj,
            pendingApprovalId: nil,
            isExecutorRunning: false
        )
        XCTAssertEqual(reviewAction, .openIssue)

        // 4. Running executor -> .watch
        let watchAction = CardActionStateMachine.resolve(
            project: baseProject,
            pendingApprovalId: nil,
            isExecutorRunning: true
        )
        XCTAssertEqual(watchAction, .watch)
        XCTAssertEqual(watchAction.primaryTitle, "Watch")
        XCTAssertEqual(watchAction.secondaryTitle, "Stop")

        // 5. Idle with handoffTarget -> .dispatch
        let dispatchAction = CardActionStateMachine.resolve(
            project: baseProject,
            pendingApprovalId: nil,
            isExecutorRunning: false
        )
        XCTAssertEqual(dispatchAction, .dispatch)
        XCTAssertEqual(dispatchAction.primaryTitle, "Dispatch")

        // 6. Idle with no handoffTarget -> .open
        let idleProj = ProjectItem(
            id: "p4",
            name: "IdleClear",
            status: .inProgress,
            lastAgent: "claude",
            lastUpdated: "now",
            activeFocus: "Clear item",
            handoffTarget: nil,
            staleHandoff: false
        )
        let openAction = CardActionStateMachine.resolve(
            project: idleProj,
            pendingApprovalId: nil,
            isExecutorRunning: false
        )
        XCTAssertEqual(openAction, .open)
        XCTAssertEqual(openAction.primaryTitle, "Open")
        XCTAssertNil(openAction.secondaryTitle)
    }

    @Test func testSupervisorLineCleaningPattern() {
        let rawLine = "[2026-11-08T16:10:00.000Z] MyProject: cycle task=42 ok: Updated supervisor loop"
        let project = "MyProject"
        let clean = rawLine.replacingOccurrences(of: "^\\[.*?\\]\\s*\(project):\\s*", with: "", options: .regularExpression)
        XCTAssertEqual(clean, "cycle task=42 ok: Updated supervisor loop")

        let rawNoTimestamp = "Supervisor running…"
        let cleanNoTimestamp = rawNoTimestamp.replacingOccurrences(of: "^\\[.*?\\]\\s*\(project):\\s*", with: "", options: .regularExpression)
        XCTAssertEqual(cleanNoTimestamp, "Supervisor running…")
    }

    @Test func testDispatchExecutorChoicesAndLabels() {
        let cases = DispatchExecutor.allCases
        XCTAssertEqual(cases.map(\.rawValue), ["claude", "codex", "grok", "agy"])
        XCTAssertEqual(cases.map(\.label), ["Claude Code", "Codex", "Grok", "Antigravity"])
    }

    @MainActor
    @Test func testStoreDispatchWithExecutor() {
        let store = ProjectStore()
        let stub = makeWaitingCLIStub()
        defer { try? FileManager.default.removeItem(atPath: stub) }
        store.cliBinaryPath = { stub }
        let project = ProjectItem(
            id: "handoff-test-proj",
            name: "HandoffTestProj",
            status: .inProgress,
            lastAgent: "PM",
            lastUpdated: "Just now",
            activeFocus: "Dispatch testing",
            handoffTarget: "codex",
            staleHandoff: false
        )
        XCTAssertFalse(store.isExecutorRunning(for: project))
        store.dispatch(project: project, executor: "codex")
        XCTAssertTrue(store.isExecutorRunning(for: project))
        XCTAssertEqual(store.executorActivities[project.name], "Initializing supervisor cycle…")
        store.stopExecutor(for: project)
        XCTAssertFalse(store.isExecutorRunning(for: project))
    }

    @MainActor
    @Test func testStoreDispatchFallsBackToHandoffTargetWhenExecutorIsNil() {
        let store = ProjectStore()
        let stub = makeWaitingCLIStub()
        defer { try? FileManager.default.removeItem(atPath: stub) }
        store.cliBinaryPath = { stub }
        let project = ProjectItem(
            id: "fallback-test-proj",
            name: "FallbackTestProj",
            status: .inProgress,
            lastAgent: "PM",
            lastUpdated: "Just now",
            activeFocus: "Dispatch testing",
            handoffTarget: "codex",
            staleHandoff: false
        )
        XCTAssertFalse(store.isExecutorRunning(for: project))
        store.dispatch(project: project)
        XCTAssertTrue(store.isExecutorRunning(for: project))
        let proc = store.executorProcesses[project.name]
        XCTAssertNotNil(proc)
        XCTAssertEqual(proc?.arguments, ["supervise", "FallbackTestProj", "--executor", "codex", "--once"])
        store.stopExecutor(for: project)
        XCTAssertFalse(store.isExecutorRunning(for: project))
    }

    @MainActor
    @Test func testStoreDispatchWithoutExecutorOrHandoffTarget() {
        let store = ProjectStore()
        let stub = makeWaitingCLIStub()
        defer { try? FileManager.default.removeItem(atPath: stub) }
        store.cliBinaryPath = { stub }
        let project = ProjectItem(
            id: "no-target-test-proj",
            name: "NoTargetProj",
            status: .inProgress,
            lastAgent: "PM",
            lastUpdated: "Just now",
            activeFocus: "Dispatch testing",
            handoffTarget: nil,
            staleHandoff: false
        )
        store.dispatch(project: project)
        let proc = store.executorProcesses[project.name]
        XCTAssertNotNil(proc)
        XCTAssertEqual(proc?.arguments, ["supervise", "NoTargetProj", "--once"])
        store.stopExecutor(for: project)
        XCTAssertFalse(store.isExecutorRunning(for: project))
    }

    @Test func testWindowTitleTrackingIsRelativeToSize() {
        #expect(NaradaType.windowTitleSize == 15)
        #expect(abs(NaradaType.trackingEm - (-1.0 / 75.0)) < 0.0001)
        #expect(abs(NaradaType.windowTitleTracking - NaradaType.windowTitleSize * NaradaType.trackingEm) < 0.0001)
    }

    @Test func testChromeRadiusPopoverIsPill() {
        #expect(NaradaChrome.shapeRadius(hubChrome: false) == NaradaTheme.radiusPill)
    }

    @Test func testChromeRadiusHubIsSix() {
        #expect(NaradaChrome.shapeRadius(hubChrome: true) == 6)
    }

    @Test func testActionChromeFocusRingsUseShapeRadius() throws {
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Narada/Components.swift")
        let contents = try String(contentsOf: source, encoding: .utf8)
        #expect(!contents.contains("naradaFocusRing(isFocused: isFocused, cornerRadius: 14)"))
        #expect(contents.contains("naradaFocusRing(isFocused: isFocused, cornerRadius: NaradaChrome.shapeRadius(hubChrome: hubChrome))"))
        #expect(NaradaChrome.shapeRadius(hubChrome: true) == NaradaTheme.radiusChrome)
        #expect(NaradaChrome.shapeRadius(hubChrome: false) == NaradaTheme.radiusPill)
    }

    @Test func testActivityTabViewsHasNoOffScalePointSizes() throws {
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Narada/ActivityTabViews.swift")
        let contents = try String(contentsOf: source, encoding: .utf8)
        #expect(!contents.contains(".system(size: 8"))
        #expect(!contents.contains(".system(size: 9"))
        #expect(!contents.contains(".system(size: 10"))
        #expect(!contents.contains(".system(size: 14"))
    }

    @Test func testHubDetailViewWiresWindowTitleTokens() throws {
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Narada/HubDetailView.swift")
        let contents = try String(contentsOf: source, encoding: .utf8)
        #expect(contents.contains("NaradaType.windowTitle"))
        #expect(contents.contains("NaradaType.windowTitleTracking"))
        #expect(!contents.contains("size: 18"))
    }

    @Test @MainActor func testNeedsAttentionEffectiveCaseInsensitiveMatch() {
        let store = ProjectStore()
        let project = ProjectItem(
            id: "proj-narada",
            name: "Narada",
            status: .inProgress,
            lastAgent: "claude",
            lastUpdated: "2026-11-15T00:00:00Z",
            activeFocus: "Core testing",
            handoffTarget: nil,
            staleHandoff: false
        )
        // Bridge reports lowercase "narada"
        store.applyBridgeAttentionForTesting([
            AttentionEntry(project: "narada", reasons: ["1 open error issue"])
        ])
        #expect(store.needsAttentionEffective(project) == true)

        let otherProject = ProjectItem(
            id: "proj-other",
            name: "OtherProject",
            status: .inProgress,
            lastAgent: "claude",
            lastUpdated: "2026-11-15T00:00:00Z",
            activeFocus: "Idle",
            handoffTarget: nil,
            staleHandoff: false
        )
        #expect(store.needsAttentionEffective(otherProject) == false)
    }
}
