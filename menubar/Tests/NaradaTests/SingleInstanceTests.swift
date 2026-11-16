import Foundation
import Testing
@testable import Narada

@Suite struct SingleInstanceTests {
    private let t0 = Date(timeIntervalSince1970: 1_000)
    private func i(_ pid: pid_t, _ offset: TimeInterval) -> SingleInstance.Instance {
        .init(pid: pid, launched: t0.addingTimeInterval(offset))
    }

    @Test func aloneKeepsRunning() {
        #expect(SingleInstance.instanceToDeferTo(me: i(10, 0), others: []) == nil)
    }

    @Test func newerLaunchDefersToOldest() {
        #expect(SingleInstance.instanceToDeferTo(me: i(30, 60), others: [i(20, 30), i(10, 0)]) == 10)
    }

    @Test func oldestKeepsRunning() {
        #expect(SingleInstance.instanceToDeferTo(me: i(10, 0), others: [i(20, 30)]) == nil)
    }

    @Test func simultaneousLaunchExactlyOneSurvives() {
        let a = i(10, 0), b = i(20, 0)
        #expect(SingleInstance.instanceToDeferTo(me: a, others: [b]) == nil)
        #expect(SingleInstance.instanceToDeferTo(me: b, others: [a]) == 10)
    }
}
