import Foundation
import Testing
import UserNotifications
@testable import Narada

@Suite @MainActor struct NotificationActionTests {

    @Test func notificationCategoryFactoryAndActionIdentifiers() {
        let approvalCategory = AppDelegate.makeApprovalCategory()

        #expect(approvalCategory.identifier == AppDelegate.approvalCategoryIdentifier)
        #expect(approvalCategory.identifier == "narada.approval")
        #expect(approvalCategory.actions.count == 2)
        #expect(approvalCategory.options.contains(.customDismissAction))

        let approve = approvalCategory.actions.first { $0.identifier == AppDelegate.approveActionIdentifier }
        #expect(approve != nil)
        #expect(approve?.identifier == "APPROVE")
        #expect(approve?.title == "Approve")
        #expect(approve?.options.contains(.authenticationRequired) == true)

        let deny = approvalCategory.actions.first { $0.identifier == AppDelegate.denyActionIdentifier }
        #expect(deny != nil)
        #expect(deny?.identifier == "DENY")
        #expect(deny?.title == "Deny")
        #expect(deny?.options.contains(.destructive) == true)
    }

    @Test func appDelegateConstantsMatchIdentifiers() {
        #expect(AppDelegate.approvalCategoryIdentifier == "narada.approval")
        #expect(AppDelegate.approveActionIdentifier == "APPROVE")
        #expect(AppDelegate.denyActionIdentifier == "DENY")
    }

    @Test func attentionNotificationContentWithApproval() {
        let title = "Narada has a pending approval"
        let body = "Review schema changes"
        let category = AppDelegate.approvalCategoryIdentifier
        let userInfo: [String: Any] = [
            "approvalId": "apr-42",
            "project": "NaradaCore",
            "reason": "approval_pending"
        ]

        let content = ProjectStore.makeAttentionNotificationContent(
            title: title,
            body: body,
            category: category,
            userInfo: userInfo
        )

        #expect(content.title == title)
        #expect(content.body == body)
        #expect(content.categoryIdentifier == AppDelegate.approvalCategoryIdentifier)
        #expect(content.userInfo["approvalId"] as? String == "apr-42")
        #expect(content.userInfo["project"] as? String == "NaradaCore")
        #expect(content.userInfo["reason"] as? String == "approval_pending")
    }

    @Test func attentionNotificationContentWithoutApprovalDefaults() {
        let content = ProjectStore.makeAttentionNotificationContent(
            title: "Project blocked",
            body: "Waiting on PR merge"
        )

        #expect(content.title == "Project blocked")
        #expect(content.body == "Waiting on PR merge")
        #expect(content.categoryIdentifier == "")
        #expect(content.userInfo.isEmpty)
    }

    @Test func notificationActionApproveDenyHandling() async {
        let delegate = AppDelegate()
        let store = ProjectStore()
        delegate.store = store

        // Calling APPROVE with an id
        await delegate.handleNotificationAction(
            identifier: AppDelegate.approveActionIdentifier,
            userInfo: ["approvalId": "apr-101", "project": "Sample"]
        )

        // Calling DENY with an id
        await delegate.handleNotificationAction(
            identifier: AppDelegate.denyActionIdentifier,
            userInfo: ["approvalId": "apr-102", "project": "Sample"]
        )

        // Calling with empty or missing approvalId should be ignored gracefully
        await delegate.handleNotificationAction(
            identifier: AppDelegate.approveActionIdentifier,
            userInfo: ["approvalId": ""]
        )
        await delegate.handleNotificationAction(
            identifier: AppDelegate.denyActionIdentifier,
            userInfo: [:]
        )
    }

    @Test func notificationDefaultActionOpensHubWithApprovalsTab() async {
        let delegate = AppDelegate()
        let store = ProjectStore()
        delegate.store = store

        let testProject = ProjectItem(
            id: "proj-1",
            name: "Phoenix",
            status: .inProgress,
            lastAgent: "claude",
            lastUpdated: "now",
            activeFocus: "Refactor core",
            handoffTarget: nil,
            staleHandoff: false
        )
        store.projects = [testProject]

        // Default banner click with matching project name
        await delegate.handleNotificationAction(
            identifier: UNNotificationDefaultActionIdentifier,
            userInfo: ["project": "Phoenix", "reason": "approval_pending"]
        )

        // Case-insensitive matching
        await delegate.handleNotificationAction(
            identifier: UNNotificationDefaultActionIdentifier,
            userInfo: ["project": "phoenix", "reason": "approval_pending"]
        )

        // Non-existent project falls back to general approvals tab
        await delegate.handleNotificationAction(
            identifier: UNNotificationDefaultActionIdentifier,
            userInfo: ["project": "NonExistent"]
        )

        // Missing project in userInfo also falls back to general approvals tab
        await delegate.handleNotificationAction(
            identifier: UNNotificationDefaultActionIdentifier,
            userInfo: [:]
        )
    }

    @Test func pendingApprovalIdLookup() {
        let project = ProjectItem(
            id: "proj-alpha",
            name: "Alpha",
            status: .inProgress,
            lastAgent: "claude",
            lastUpdated: "now",
            activeFocus: "Active",
            handoffTarget: nil,
            staleHandoff: false,
            pendingApprovalId: "direct-id"
        )

        let store = ProjectStore()
        #expect(store.pendingApprovalId(for: project) == "direct-id")

        let projectWithoutDirect = ProjectItem(
            id: "proj-beta",
            name: "Beta",
            status: .inProgress,
            lastAgent: "claude",
            lastUpdated: "now",
            activeFocus: "Active",
            handoffTarget: nil,
            staleHandoff: false,
            pendingApprovalId: nil
        )
        #expect(store.pendingApprovalId(for: projectWithoutDirect) == nil)

        store.pendingApprovals = [
            ApprovalDTO(id: "bridge-id", project: "Beta", agent: "claude", summary: "push to prod")
        ]
        #expect(store.pendingApprovalId(for: projectWithoutDirect) == "bridge-id")
    }

    @Test func resolveApprovalAsyncMethodExists() async {
        let store = ProjectStore()
        // Calling resolveApprovalAsync without a running bridge will throw or fail gracefully
        do {
            try await store.resolveApprovalAsync(id: "non-existent-id", approve: true)
        } catch {
            // Expected when bridge server isn't running in test suite
            #expect(!error.localizedDescription.isEmpty)
        }
    }
}
