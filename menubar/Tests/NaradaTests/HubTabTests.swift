import Testing
@testable import Narada

@Suite struct HubTabTests {
    @Test func threeUnifiedTabs() {
        let tabs = HubTab.allCases
        #expect(tabs.count == 3)
        #expect(tabs == [.activity, .attention, .system])
    }

    @Test func tabRawValuesAndIcons() {
        #expect(HubTab.activity.rawValue == "Activity")
        #expect(HubTab.activity.iconName == "waveform.path.ecg")

        #expect(HubTab.attention.rawValue == "Attention")
        #expect(HubTab.attention.iconName == "exclamationmark.shield")

        #expect(HubTab.system.rawValue == "System")
        #expect(HubTab.system.iconName == "gearshape.2")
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

        // System mappings
        #expect(HubTab(rawValue: "System") == .system)
        #expect(HubTab(rawValue: "system") == .system)
        #expect(HubTab(rawValue: "Settings") == .system)
        #expect(HubTab(rawValue: "settings") == .system)
        #expect(HubTab(rawValue: "Agents") == .system)
        #expect(HubTab(rawValue: "agents") == .system)
        #expect(HubTab(rawValue: "Audit") == .system)
        #expect(HubTab(rawValue: "audit") == .system)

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
        #expect(HubTab.agents == .system)
        #expect(HubTab.audit == .system)
        #expect(HubTab.settings == .system)
    }

    @Test func keyboardShortcutIndexMapping() {
        let tabs = HubTab.allCases
        #expect(tabs[0] == .activity) // ⌘1
        #expect(tabs[1] == .attention) // ⌘2
        #expect(tabs[2] == .system) // ⌘3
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
}
