import SwiftUI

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
            return "Narada gives all your coding agents one shared memory of each project, so a new session starts from a short brief instead of re-reading everything."
        case .noProjectsMatchFilter:
            return "No projects match the current filter."
        case .noActiveProjects:
            return "No projects are in progress."
        case .noCompletedProjects:
            return "No completed projects yet."
        case .allClear(let lastActivity):
            if let lastActivity, !lastActivity.isEmpty {
                return "All clear — nothing needs your attention. Last activity \(lastActivity)."
            }
            return "All clear — nothing needs your attention right now."
        case .projectNoEvents:
            return "No events recorded for this project yet."
        case .noTasks(let hasGoal):
            if hasGoal {
                return "No tasks yet. The supervisor will create the first task."
            }
            return "No tasks queued for this project yet."
        case .noIssues:
            return "No open issues reported for this project."
        case .noAuditEntries:
            return "No agent tool calls recorded for this project yet."
        case .noGoalCheckSet:
            return "No goal check has run yet. Add a [goal] check command in .narada/project.toml."
        case .bridgeDown:
            return "The local Narada bridge is offline."
        case .bridgeAuthFailed:
            return "The bridge is running, but token authentication failed."
        case .storeIntegrityFailed:
            return "The local SQLite store failed its integrity check. A backup will be kept before rebuilding."
        case .exportDirMissing:
            return "The configured export folder is missing or not writable."
        case .notificationsDenied:
            return "macOS notifications are disabled for Narada."
        case .executorNotReady(let commandHint):
            return "Executor CLI is missing or not signed in. Run `\(commandHint)` in your terminal."
        case .loadingSkeleton:
            return "Loading project state from the local store…"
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

    var body: some View {
        Group {
            if case .loadingSkeleton = state {
                SkeletonRowsView()
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: state.symbol)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(symbolColor)
                        Text(state.sentence)
                            .font(.system(size: 12))
                            .foregroundStyle(NaradaTheme.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !state.checklistSteps.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(state.checklistSteps) { step in
                                HStack(spacing: 8) {
                                    Image(systemName: step.completed ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 12))
                                        .foregroundStyle(step.completed ? NaradaTheme.success : NaradaTheme.muted)
                                    Text(step.title)
                                        .font(.system(size: 12, weight: step.completed ? .regular : .medium))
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
                                                .padding(.vertical, 4)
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
                            systemName: state.symbol,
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
