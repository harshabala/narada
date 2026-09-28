import Testing
@testable import Narada

@Suite struct AttentionEngineTests {
    @Test func keysAreProjectColonReason() {
        let entries = [
            AttentionEntry(project: "Subsume", reasons: ["blocked", "stale_handoff"]),
            AttentionEntry(project: "Kolam", reasons: ["needs_review"]),
        ]
        let keys = AttentionEngine.keys(from: entries)
        #expect(keys == ["Subsume:blocked", "Subsume:stale_handoff", "Kolam:needs_review"])
    }

    @Test func emptyReasonsProduceNoKeys() {
        let entries = [AttentionEntry(project: "Empty", reasons: [])]
        #expect(AttentionEngine.keys(from: entries).isEmpty)
    }

    @Test func newKeysIsOnlyTheDelta() {
        let previous: Set<String> = ["A:blocked"]
        let current: Set<String> = ["A:blocked", "A:stale_handoff", "B:needs_review"]
        let fresh = AttentionEngine.newKeys(previous: previous, current: current)
        #expect(fresh == ["A:stale_handoff", "B:needs_review"])
    }

    @Test func newKeysIsEmptyWhenNothingChanged() {
        let set: Set<String> = ["A:blocked"]
        #expect(AttentionEngine.newKeys(previous: set, current: set).isEmpty)
    }

    @Test func sameKeyIsNotRefiredAcrossCalls() {
        // Simulates the dedup loop: notified keys accumulate, so a second
        // pass with the same current set yields no fresh keys.
        var notified: Set<String> = []
        let current = AttentionEngine.keys(from: [AttentionEntry(project: "A", reasons: ["blocked"])])
        let first = AttentionEngine.newKeys(previous: notified, current: current)
        #expect(first == ["A:blocked"])
        notified = current
        let second = AttentionEngine.newKeys(previous: notified, current: current)
        #expect(second.isEmpty)
    }

    @Test func projectAndReasonSplitOnFirstColonOnly() {
        // Project names can't contain ':' per PROJECT_NAME_RE, but reasons
        // could in principle — verify we don't over-split.
        let key = "My Project:custom:reason"
        #expect(AttentionEngine.project(fromKey: key) == "My Project")
        #expect(AttentionEngine.reason(fromKey: key) == "custom:reason")
    }

    @Test func notificationTitleUsesKnownReasonPhrasing() {
        #expect(AttentionEngine.notificationTitle(project: "Subsume", reason: "blocked") == "Subsume is blocked")
        #expect(AttentionEngine.notificationTitle(project: "Subsume", reason: "needs_review") == "Subsume needs review")
        #expect(AttentionEngine.notificationTitle(project: "Subsume", reason: "stale_handoff") == "Subsume handoff is stale")
    }

    @Test func notificationTitleFallsBackForUnknownReason() {
        #expect(AttentionEngine.notificationTitle(project: "Subsume", reason: "custom_thing") == "Subsume needs attention (custom_thing)")
    }
}
