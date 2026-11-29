import Foundation
import SwiftUI
import Testing
@testable import Narada

@Suite struct CapacityTabTests {
    @Test func fixtureRendersThreeCards() throws {
        let json = """
        {"rows":[
          {"agent":"claude-code","window":"5h","usedPct":42,"source":"live","stale":false,"note":"","plan":"pro","resetsAt":"2026-11-24T14:10:00Z","ageMinutes":2},
          {"agent":"grok","window":"plan","usedPct":null,"source":"estimated","stale":true,"note":"Reading is stale","plan":"basic","ageMinutes":42},
          {"agent":"antigravity","window":"plan","usedPct":null,"source":"unknown","stale":true,"note":"No reading yet","plan":"free"}
        ],"heavy":"claude-code","standard":"antigravity"}
        """
        let payload = try JSONDecoder().decode(CapacityPayload.self, from: Data(json.utf8))
        let now = ISO8601DateFormatter().date(from: "2026-11-24T12:00:00Z")!
        let cards = CapacityCopy.cards(from: payload)
        let text = CapacityCopy.renderText(payload, now: now)

        #expect(cards.count == 3)
        #expect(cards.contains { $0.contains("unknown") })
        #expect(text.contains("stale, 42 min old"))
        #expect(text.contains("resets in 2 h 10 m"))
        #expect(text.contains("Best for heavy work now: claude-code"))
        #expect(text.contains("Best for standard work now: antigravity"))
        #expect(text.contains("live"))
        #expect(text.contains("estimated"))
        #expect(CapacityCopy.animatesBars(reduceMotion: true) == false)
    }

    @Test @MainActor func offscreenRenderProducesAnImage() throws {
        let payload = CapacityPayload(
            rows: [
                .init(agent: "claude-code", window: "5h", usedPct: 42, source: "live", stale: false, note: "", plan: "pro", resetsAt: "2026-11-24T14:10:00Z", ageMinutes: 2),
                .init(agent: "grok", window: "plan", usedPct: nil, source: "estimated", stale: true, note: "Reading is stale", plan: "basic", resetsAt: nil, ageMinutes: 42),
                .init(agent: "antigravity", window: "plan", usedPct: nil, source: "unknown", stale: true, note: "No reading yet", plan: "free", resetsAt: nil, ageMinutes: nil),
            ],
            heavy: "claude-code",
            standard: "antigravity"
        )
        let view = CapacityTabView(preset: payload, scrollable: false)
            .frame(width: 700, height: 520)
            .background(NaradaTheme.canvas)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        #expect(renderer.nsImage != nil)
    }
}
