import Testing
@testable import Narada

@Suite struct HubTabTests {
    @Test func unifiedTabs() {
        let tabs = HubTab.allCases
        #expect(tabs.count == 4)
        #expect(tabs == [.activity, .attention, .overview, .capacity])
        #expect(HubTab.capacity.rawValue == "Capacity")
        #expect(HubTab(rawValue: "capacity") == .capacity)
    }

    @Test func tabRawValuesAndIcons() {
        #expect(HubTab.activity.rawValue == "Activity")
        #expect(HubTab.activity.iconName == "waveform.path.ecg")

        #expect(HubTab.attention.rawValue == "Attention")
        #expect(HubTab.attention.iconName == "exclamationmark.shield")
    }

    @Test func backwardCompatibilityRawValues() {
        // Activity mappings
        #expect(HubTab(rawValue: "Activity") == .activity)
        #expect(HubTab(rawValue: "activity") == .activity)
        #expect(HubTab(rawValue: "Timeline") == .activity)
        #expect(HubTab(rawValue: "timeline") == .activity)
        #expect(HubTab(rawValue: "Claims") == .activity)
        #expect(HubTab(rawValue: "claims") == .activity)
        #expect(HubTab(rawValue: "Goal") == .activity)
        #expect(HubTab(rawValue: "goal") == .activity)

        // Attention mappings
        #expect(HubTab(rawValue: "Attention") == .attention)
        #expect(HubTab(rawValue: "attention") == .attention)
        #expect(HubTab(rawValue: "Approvals") == .attention)
        #expect(HubTab(rawValue: "approvals") == .attention)
        #expect(HubTab(rawValue: "Issues") == .attention)
        #expect(HubTab(rawValue: "issues") == .attention)

        // System mappings fallback to activity
        #expect(HubTab(rawValue: "System") == .activity)
        #expect(HubTab(rawValue: "system") == .activity)
        #expect(HubTab(rawValue: "Settings") == .activity)
        #expect(HubTab(rawValue: "settings") == .activity)
        #expect(HubTab(rawValue: "Agents") == .activity)
        #expect(HubTab(rawValue: "agents") == .activity)
        #expect(HubTab(rawValue: "Audit") == .activity)
        #expect(HubTab(rawValue: "audit") == .activity)

        // Unknown
        #expect(HubTab(rawValue: "unknown") == nil)
        #expect(HubTab(rawValue: "") == nil)
    }

    @Test func backwardCompatibilityAliases() {
        #expect(HubTab.timeline == .activity)
        #expect(HubTab.claims == .activity)
        #expect(HubTab.goal == .activity)
        #expect(HubTab.approvals == .attention)
        #expect(HubTab.issues == .attention)
        #expect(HubTab.system == .activity)
        #expect(HubTab.agents == .activity)
        #expect(HubTab.audit == .activity)
        #expect(HubTab.settings == .activity)
    }

    @Test func keyboardShortcutIndexMapping() {
        let tabs = HubTab.allCases
        #expect(tabs[0] == .activity) // ⌘1
        #expect(tabs[1] == .attention) // ⌘2
    }

    @Test @MainActor func scrollableDefaults() {
        let timeline = TimelineTab(events: [])
        #expect(timeline.scrollable == false)

        let audit = AuditTab(entries: [])
        #expect(audit.scrollable == false)

        let client = BridgeClient()
        let store = HubStore(client: client, polling: false)
        let settings = SettingsTab(hubStore: store)
        #expect(settings.scrollable == false)
    }

    @Test func caseInsensitiveProjectMatching() {
        let selected = "MyProject"
        let eventProject = "myproject"
        #expect(selected.caseInsensitiveCompare(eventProject) == .orderedSame)
    }

    @Test @MainActor func hubSheetModalPresentation() {
        let store = ProjectStore()
        #expect(store.activeSheet == nil)
        #expect(store.isShowingNewProject == false)
        #expect(store.isShowingSettings == false)
        #expect(store.isShowingWelcomeWizard == false)
        #expect(store.pendingArchive == nil)

        // Setting activeSheet directly
        store.activeSheet = HubSheet.newProject
        #expect(store.isShowingNewProject == true)
        #expect(store.activeSheet?.id == "newProject")

        store.activeSheet = HubSheet.settings
        #expect(store.isShowingSettings == true)
        #expect(store.isShowingNewProject == false)
        #expect(store.activeSheet?.id == "settings")

        store.activeSheet = HubSheet.welcomeWizard
        #expect(store.isShowingWelcomeWizard == true)
        #expect(store.isShowingSettings == false)

        let item = ProjectItem(
            id: "proj-1",
            name: "Alpha",
            status: .inProgress,
            lastAgent: "codex",
            lastUpdated: "now",
            activeFocus: "refactor",
            handoffTarget: nil,
            staleHandoff: false
        )
        store.activeSheet = HubSheet.archiveConfirm(item)
        #expect(store.pendingArchive == item)
        #expect(store.activeSheet?.id == "archive-proj-1")

        // Backwards compatible setters
        store.isShowingNewProject = true
        #expect(store.activeSheet == HubSheet.newProject)

        store.isShowingNewProject = false
        #expect(store.activeSheet == nil)

        store.pendingArchive = item
        #expect(store.activeSheet == HubSheet.archiveConfirm(item))

        #expect(store.dismissLayer() == true)
        #expect(store.activeSheet == nil)
        #expect(store.dismissLayer() == false)
    }
}
