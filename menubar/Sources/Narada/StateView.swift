import SwiftUI

enum NaradaProductCopy {
    static let sentence = "Narada gives all your coding agents one shared memory of each project, so a new session starts from a short brief instead of re-reading everything."
}

struct OnboardingChecklistStep: Equatable, Identifiable {
    let id: String
    let title: String
    let completed: Bool
    let actionTitle: String
}

enum NaradaEmptyState: Equatable {
    case firstRunNoProjects(bridgeUp: Bool, agentConnected: Bool, firstProject: Bool, firstEvent: Bool)
    case noProjectsMatchFilter
    case noActiveProjects
    case noCompletedProjects
    case allClear(lastActivity: String?)
    case projectNoEvents
    case noTasks(hasGoal: Bool)
    case noIssues
    case noAuditEntries
    case noGoalCheckSet
    case bridgeDown
    case bridgeAuthFailed
    case storeIntegrityFailed
    case exportDirMissing
    case notificationsDenied
    case executorNotReady(commandHint: String)
    case loadingSkeleton

    static var allClear: NaradaEmptyState {
        .allClear(lastActivity: nil)
    }

    var symbol: String {
        switch self {
        case .firstRunNoProjects:
            return "checklist"
        case .noProjectsMatchFilter, .noActiveProjects, .noCompletedProjects:
            return "line.3.horizontal.decrease.circle"
        case .allClear:
            return "checkmark.circle"
        case .projectNoEvents:
            return "clock.arrow.circlepath"
        case .noTasks:
            return "tray"
        case .noIssues:
            return "checkmark.shield"
        case .noAuditEntries:
            return "list.bullet.rectangle"
        case .noGoalCheckSet:
            return "flag.checkered"
        case .bridgeDown:
            return "bolt.slash"
        case .bridgeAuthFailed:
            return "key.slash"
        case .storeIntegrityFailed:
            return "externaldrive.badge.exclamationmark"
        case .exportDirMissing:
            return "folder.badge.questionmark"
        case .notificationsDenied:
            return "bell.slash"
        case .executorNotReady:
            return "terminal"
        case .loadingSkeleton:
            return "ellipsis"
        }
    }

    var sentence: String {
        switch self {
        case .firstRunNoProjects:
            return NaradaProductCopy.sentence
        case .noProjectsMatchFilter:
            return "No projects match this filter. Try adjusting your search query."
        case .noActiveProjects:
            return "No projects in progress. Select a project from the sidebar to get started."
        case .noCompletedProjects:
            return "No completed projects yet. Every milestone starts with a first commit."
        case .allClear(let lastActivity):
            if let lastActivity, !lastActivity.isEmpty {
                return "All clear. No open issues or pending approvals. Last activity \(lastActivity)."
            }
            return "All clear. Enjoy the quiet before the next dispatch cycle."
        case .projectNoEvents:
            return "No events recorded yet. When agents start working, their trail will appear here."
        case .noTasks(let hasGoal):
            if hasGoal {
                return "No tasks queued. The supervisor will plan the next task on dispatch."
            }
            return "No tasks queued. Add a task to start tracking work."
        case .noIssues:
            return "No open issues. Everything is quiet — or nobody has run the tests yet."
        case .noAuditEntries:
            return "No tool calls recorded. Agents haven't run any tools on this project yet."
        case .noGoalCheckSet:
            return "No goal check configured. Add a test command in .narada/project.toml to verify builds automatically."
        case .bridgeDown:
            return "Bridge is offline. The local daemon isn't running. Click Start bridge to connect."
        case .bridgeAuthFailed:
            return "Authentication failed. The bridge token is invalid or expired. Click Re-sync token to refresh."
        case .storeIntegrityFailed:
            return "Database error. The SQLite store failed its integrity check. Click Rebuild from events to restore state."
        case .exportDirMissing:
            return "Export folder not found. The target directory is missing or not writable. Select a new folder in Settings."
        case .notificationsDenied:
            return "Notifications blocked. macOS is muting alert banners. Open System Settings to allow Narada notifications."
        case .executorNotReady(let commandHint):
            return "Agent not ready. The CLI is missing or not logged in. Run `\(commandHint)` in your terminal."
        case .loadingSkeleton:
            return "Fetching project state from local store…"
        }
    }

    var primaryActionTitle: String? {
        switch self {
        case .firstRunNoProjects(let bridgeUp, let agentConnected, let firstProject, let firstEvent):
            if !bridgeUp { return "Start bridge" }
            if !agentConnected { return "Connect agents" }
            if !firstProject { return "New project" }
            if !firstEvent { return "Log a test event" }
            return "New project"
        case .noProjectsMatchFilter, .noActiveProjects, .noCompletedProjects:
            return "Show all"
        case .allClear:
            return "Show all"
        case .projectNoEvents:
            return "Log a test event"
        case .noTasks(let hasGoal):
            return hasGoal ? nil : "Add task"
        case .noIssues:
            return nil
        case .noAuditEntries:
            return nil
        case .noGoalCheckSet:
            return "Set a goal check"
        case .bridgeDown:
            return "Start bridge"
        case .bridgeAuthFailed:
            return "Re-sync token"
        case .storeIntegrityFailed:
            return "Rebuild from events"
        case .exportDirMissing:
            return "Choose folder"
        case .notificationsDenied:
            return "Open System Settings"
        case .executorNotReady(let commandHint):
            return commandHint
        case .loadingSkeleton:
            return nil
        }
    }

    var checklistSteps: [OnboardingChecklistStep] {
        guard case let .firstRunNoProjects(bridgeUp, agentConnected, firstProject, firstEvent) = self else {
            return []
        }
        return [
            OnboardingChecklistStep(
                id: "bridge",
                title: "Bridge running",
                completed: bridgeUp,
                actionTitle: "Start bridge"
            ),
            OnboardingChecklistStep(
                id: "agent",
                title: "Agent connected",
                completed: agentConnected,
                actionTitle: "Connect agents"
            ),
            OnboardingChecklistStep(
                id: "project",
                title: "First project created",
                completed: firstProject,
                actionTitle: "New project"
            ),
            OnboardingChecklistStep(
                id: "event",
                title: "First event logged",
                completed: firstEvent,
                actionTitle: "Log a test event"
            ),
        ]
    }

    static let goalConfigSnippet = """
    [goal]
    check = "bun test"
    """
}

struct StateView: View {
    @Environment(\.colorScheme) private var colorScheme
    let state: NaradaEmptyState
    var actionTitle: String? = nil
    var onPrimaryAction: (() -> Void)? = nil
    var onStepAction: ((String) -> Void)? = nil

    private var symbolColor: Color {
        switch state {
        case .allClear:
            return colorScheme == .dark ? NaradaTheme.successInkDark : NaradaTheme.successInk
        default:
            return NaradaTheme.accent
        }
    }

    private var phosphorSymbol: NaradaIconName {
        switch state {
        case .firstRunNoProjects: return .listChecks
        case .noProjectsMatchFilter, .noActiveProjects, .noCompletedProjects: return .slidersHorizontal
        case .allClear: return .checkCircle
        case .projectNoEvents: return .clockCounterClockwise
        case .noTasks: return .tray
        case .noIssues: return .shieldCheck
        case .noAuditEntries: return .listBullets
        case .noGoalCheckSet: return .flagCheckered
        case .bridgeDown: return .wifiSlash
        case .bridgeAuthFailed: return .key
        case .storeIntegrityFailed: return .hardDrive
        case .exportDirMissing: return .folderOpen
        case .notificationsDenied: return .bellSlash
        case .executorNotReady: return .terminal
        case .loadingSkeleton: return .hourglass
        }
    }

    var body: some View {
        Group {
            if case .loadingSkeleton = state {
                SkeletonRowsView()
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 9) {
                        NaradaIcon(phosphorSymbol, size: NaradaIconSize.regular)
                            .foregroundStyle(symbolColor)
                            .padding(.top, 1)
                        Text(state.sentence)
                            .font(NaradaType.chrome)
                            .foregroundStyle(NaradaTheme.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !state.checklistSteps.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(state.checklistSteps) { step in
                                HStack(spacing: 8) {
                                    NaradaIcon(step.completed ? .checkCircle : .circle, size: NaradaIconSize.compact)
                                        .foregroundStyle(step.completed ? NaradaTheme.success : NaradaTheme.faint)
                                    Text(step.title)
                                        .font(step.completed ? NaradaType.chrome : NaradaType.bodyEmphasis)
                                        .foregroundStyle(step.completed ? NaradaTheme.muted : NaradaTheme.ink)
                                    Spacer(minLength: 8)
                                    if !step.completed {
                                        Button(action: {
                                            if let onStepAction {
                                                onStepAction(step.id)
                                            } else {
                                                onPrimaryAction?()
                                            }
                                        }) {
                                            Text(step.actionTitle)
                                                .font(NaradaType.chrome)
                                                .padding(.horizontal, 10)
                                                .frame(height: 26)
                                        }
                                        .buttonStyle(NaradaActionStyle(kind: .secondary))
                                    }
                                }
                            }
                        }
                        .padding(.top, 4)
                    } else if let title = actionTitle ?? state.primaryActionTitle, let onPrimaryAction {
                        ActionButton(
                            title: title,
                            icon: phosphorSymbol,
                            kind: .secondary,
                            action: onPrimaryAction
                        )
                        .padding(.top, 2)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .transition(Motion.transition(.state))
    }
}

struct SkeletonRowsView: View {
    var rowCount: Int = 3

    var body: some View {
        VStack(spacing: 8) {
            ForEach(0..<rowCount, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    // Eyebrow bone
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                        .fill(NaradaTheme.canvasSoft)
                        .frame(width: 80, height: 8)
                        .shimmer()
                    // Title bone
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                        .fill(NaradaTheme.canvasSoft)
                        .frame(maxWidth: .infinity)
                        .frame(height: 14)
                        .shimmer()
                    // Subtitle bone
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusSm, style: .continuous)
                        .fill(NaradaTheme.canvasSoft)
                        .frame(width: 200, height: 11)
                        .shimmer()
                    // Button row bones
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.canvasSoft)
                            .frame(width: 90, height: NaradaTheme.buttonHeight)
                            .shimmer()
                        RoundedRectangle(cornerRadius: NaradaTheme.radiusChrome, style: .continuous)
                            .fill(NaradaTheme.canvasSoft)
                            .frame(width: 110, height: NaradaTheme.buttonHeight)
                            .shimmer()
                    }
                }
                .padding(12)
                .background(NaradaTheme.canvasCard)
                .clipShape(RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: NaradaTheme.radiusCard, style: .continuous)
                        .stroke(NaradaTheme.hairline, lineWidth: 1)
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityLabel("Loading")
    }
}
