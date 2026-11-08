import Foundation

enum CardPrimaryAction: Equatable {
    case approveDeny(approvalId: String)
    case openIssue
    case dispatch
    case watch
    case open

    var primaryTitle: String {
        switch self {
        case .approveDeny:
            return "Approve"
        case .openIssue:
            return "Open"
        case .dispatch:
            return "Dispatch"
        case .watch:
            return "Watch"
        case .open:
            return "Open"
        }
    }

    var primarySystemImage: String {
        switch self {
        case .approveDeny:
            return "checkmark.shield"
        case .openIssue:
            return "exclamationmark.bubble"
        case .dispatch:
            return "play.fill"
        case .watch:
            return "waveform.path.ecg"
        case .open:
            return "macwindow"
        }
    }

    var secondaryTitle: String? {
        switch self {
        case .approveDeny:
            return "Open"
        case .openIssue:
            return "Copy context"
        case .dispatch:
            return "Copy context"
        case .watch:
            return "Stop"
        case .open:
            return nil
        }
    }
}

enum CardActionStateMachine {
    static func resolve(
        status: ProjectStatus,
        handoffTarget: String?,
        pendingApprovalId: String? = nil,
        isExecutorRunning: Bool = false,
        isSupervisorRunning: Bool = false
    ) -> CardPrimaryAction {
        if let approvalId = pendingApprovalId?.trimmingCharacters(in: .whitespacesAndNewlines),
           !approvalId.isEmpty {
            return .approveDeny(approvalId: approvalId)
        }
        if status == .blocked || status == .needsReview {
            return .openIssue
        }
        if isExecutorRunning {
            return .watch
        }
        if status != .completed,
           let target = handoffTarget?.trimmingCharacters(in: .whitespacesAndNewlines),
           !target.isEmpty,
           !isSupervisorRunning {
            return .dispatch
        }
        return .open
    }

    static func resolve(
        project: ProjectItem,
        pendingApprovalId: String? = nil,
        isExecutorRunning: Bool = false,
        isSupervisorRunning: Bool = false
    ) -> CardPrimaryAction {
        resolve(
            status: project.status,
            handoffTarget: project.handoffTarget,
            pendingApprovalId: pendingApprovalId,
            isExecutorRunning: isExecutorRunning,
            isSupervisorRunning: isSupervisorRunning
        )
    }
}
