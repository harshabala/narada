import Foundation
import XCTest
@testable import Narada

final class NaradaLogicTests: XCTestCase {
    override func tearDown() {
        Motion.forceReduceMotion = nil
        Motion.forceScale = nil
        super.tearDown()
    }

    // MARK: - 1. CardActionStateMachine (§4 Z-6)

    func testCardActionApproveDenyTakesHighestPriority() {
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

    func testCardActionOpenIssueWhenBlockedOrNeedsReview() {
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

    func testCardActionWatchWhenExecutorRunning() {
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

    func testCardActionDispatchWhenIdleWithWaitingHandoffAndSupervisorOff() {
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

    func testCardActionOpenWhenAllClearOrCompleted() {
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

    func testCopyContextIsNeverPrimaryInAnyState() {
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

    func testAllFourteenEmptyStatesHaveSymbolSentenceAndExpectedAction() {
        let states: [(NaradaEmptyState, String?)] = [
            (.firstRunNoProjects(bridgeUp: false, agentConnected: false, firstProject: false, firstEvent: false), "Start daemon"),
            (.noProjectsMatchFilter, "Clear filter"),
            (.allClear(lastActivity: "10:28"), nil),
            (.projectNoEvents, "Log a test event"),
            (.noTasks(hasGoal: false), "Add task"),
            (.noTasks(hasGoal: true), nil),
            (.noIssues, nil),
            (.noGoalCheckSet, "Set a goal check"),
            (.bridgeDown, "Start bridge"),
            (.bridgeAuthFailed, "Re-sync token"),
            (.storeIntegrityFailed, "Rebuild from events"),
            (.exportDirMissing, "Choose folder"),
            (.notificationsDenied, "Open System Settings"),
            (.executorNotReady(commandHint: "claude /login"), "claude /login"),
            (.loadingSkeleton, nil),
        ]

        XCTAssertEqual(states.count, 15) // 14 enum cases with both hasGoal=false and hasGoal=true tested
        for (state, expectedAction) in states {
            XCTAssertFalse(state.symbol.isEmpty, "Symbol should not be empty for \(state)")
            XCTAssertFalse(state.sentence.isEmpty, "Sentence should not be empty for \(state)")
            XCTAssertEqual(state.primaryActionTitle, expectedAction, "Mismatch for \(state)")
        }
    }

    func testFirstRunChecklistProgressesThroughFourSteps() {
        let s1 = NaradaEmptyState.firstRunNoProjects(bridgeUp: false, agentConnected: false, firstProject: false, firstEvent: false)
        XCTAssertEqual(s1.primaryActionTitle, "Start daemon")
        XCTAssertEqual(s1.checklistSteps.count, 4)
        XCTAssertEqual(s1.checklistSteps.filter(\.completed).count, 0)

        let s2 = NaradaEmptyState.firstRunNoProjects(bridgeUp: true, agentConnected: false, firstProject: false, firstEvent: false)
        XCTAssertEqual(s2.primaryActionTitle, "Connect agents")

        let s3 = NaradaEmptyState.firstRunNoProjects(bridgeUp: true, agentConnected: true, firstProject: false, firstEvent: false)
        XCTAssertEqual(s3.primaryActionTitle, "Init a folder")

        let s4 = NaradaEmptyState.firstRunNoProjects(bridgeUp: true, agentConnected: true, firstProject: true, firstEvent: false)
        XCTAssertEqual(s4.primaryActionTitle, "Send a test event")
    }

    // MARK: - 3. Motion System (§5.1)

    func testMotionTokensUnder250msExceptAmbient() {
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

    func testMotionScaleAndReduceMotionMapping() {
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

    func testEventAnimationBatcherEnforces250msWindow() {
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

    func testLeaseCountdownFormatterUrgencyTiers() {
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

    func testAttentionEngineExtendedReasonTitles() {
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

    func testNaradaPathsConfigParsingAndExecutableResolution() {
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

    func testDispatchExecutorsAndLabels() {
        let cases = DispatchExecutor.allCases
        XCTAssertEqual(cases.count, 4)
        XCTAssertEqual(DispatchExecutor.claude.label, "Claude Code")
        XCTAssertEqual(DispatchExecutor.codex.label, "Codex")
        XCTAssertEqual(DispatchExecutor.grok.label, "Grok")
        XCTAssertEqual(DispatchExecutor.agy.label, "Antigravity")
    }

    func testHubConnectionStatusLabelsAndColors() {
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

    func testRelativeStampWithDate() {
        let now = Date()
        XCTAssertEqual(relativeStamp(now), "Just now")
        let tenMinsAgo = now.addingTimeInterval(-600)
        XCTAssertEqual(relativeStamp(tenMinsAgo), "10m ago")
    }

    // MARK: - 8. G1 & G2 Auth Truth, Fallback & Dispatch Gating

    func testAgentStatusDTODecodesAllThreeAuthStates() throws {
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

    func testFallbackAgentStatusesNeverYieldsYes() {
        let fallbacks = HubStore.fallbackAgentStatuses()
        XCTAssertEqual(fallbacks.count, 4)
        for agent in fallbacks {
            XCTAssertEqual(agent.authStatus, .unknown, "Agent \(agent.id) must be .unknown in fallback")
            XCTAssertNotEqual(agent.authStatus, .yes, "Agent \(agent.id) must never be .yes in fallback")
            XCTAssertFalse(agent.authenticated, "Agent \(agent.id) must never have authenticated == true in fallback")
        }
    }

    func testDispatchReadinessGating() {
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
    func testDispatchReceivesEventsInOrder() {
        let client = BridgeClient()
        let windowController = HubWindowController(projectStore: ProjectStore(), client: client)
        let store = windowController.hubStore
        store.selectedProject = "Demo"
        store.isDispatching = true

        let ev1 = StoreEvent(id: 101, ts: "2026-09-30T10:00:00Z", project: "Demo", actor: "claude", type: "progress", summary: "Reading codebase")
        let ev2 = StoreEvent(id: 102, ts: "2026-09-30T10:00:01Z", project: "Demo", actor: "claude", type: "artifact", summary: "Wrote fix in HubWindow.swift")
        let ev3 = StoreEvent(id: 103, ts: "2026-09-30T10:00:02Z", project: "Demo", actor: "claude", type: "needs_review", summary: "Ready for user verification")

        windowController.ingest(storeEvent: ev1)
        XCTAssertEqual(store.dispatchCurrentActivity, "Reading codebase")

        windowController.ingest(storeEvent: ev2)
        XCTAssertEqual(store.dispatchCurrentActivity, "Wrote fix in HubWindow.swift")

        windowController.ingest(storeEvent: ev3)
        XCTAssertEqual(store.dispatchCurrentActivity, "Ready for user verification")

        XCTAssertEqual(store.events.count, 3)
        XCTAssertEqual(store.events.map(\.id), [103, 102, 101])
    }
}
