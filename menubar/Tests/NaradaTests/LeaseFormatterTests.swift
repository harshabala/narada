import Foundation
import Testing
@testable import Narada

@Suite struct LeaseFormatterTests {
    @Test func parsesISO8601WithFractionalSeconds() {
        let date = LeaseFormatter.parse("2026-09-29T12:00:00.000Z")
        #expect(date != nil)
    }

    @Test func parsesISO8601WithoutFractionalSeconds() {
        let date = LeaseFormatter.parse("2026-09-29T12:00:00Z")
        #expect(date != nil)
    }

    @Test func unparsableStampReturnsNil() {
        #expect(LeaseFormatter.parse("not-a-date") == nil)
    }

    @Test func countdownShowsMinutesAndSeconds() {
        let now = ISO8601DateFormatter().date(from: "2026-09-29T12:00:00Z")!
        let until = "2026-09-29T12:05:30Z"
        #expect(LeaseFormatter.countdown(claimUntil: until, now: now) == "5m 30s")
    }

    @Test func countdownRollsOverToHours() {
        let now = ISO8601DateFormatter().date(from: "2026-09-29T12:00:00Z")!
        let until = "2026-09-29T14:15:00Z"
        #expect(LeaseFormatter.countdown(claimUntil: until, now: now) == "2h 15m")
    }

    @Test func countdownReportsExpiredOncePassed() {
        let now = ISO8601DateFormatter().date(from: "2026-09-29T12:00:00Z")!
        let until = "2026-09-29T11:59:00Z"
        #expect(LeaseFormatter.countdown(claimUntil: until, now: now) == "expired")
    }

    @Test func countdownForUnparsableStampIsDash() {
        let now = Date()
        #expect(LeaseFormatter.countdown(claimUntil: "garbage", now: now) == "—")
    }

    @Test func isExpiredMatchesCountdown() {
        let now = ISO8601DateFormatter().date(from: "2026-09-29T12:00:00Z")!
        #expect(LeaseFormatter.isExpired(claimUntil: "2026-09-29T11:59:59Z", now: now))
        #expect(!LeaseFormatter.isExpired(claimUntil: "2026-09-29T12:00:01Z", now: now))
    }
}
