import Foundation
import Testing
@testable import Narada

@Suite struct OwnerOverviewTests {
    @Test func plainLanguageStates() {
        #expect(OwnerOverviewText.state("pending") == "Waiting to be picked up")
        #expect(OwnerOverviewText.state("picked_up") == "In progress")
        #expect(OwnerOverviewText.state("superseded") == "Replaced or withdrawn")
    }

    @Test func tokenLinesAreNumbersNotJargon() {
        let exact = OwnerViewDTO.TokenRow(agent: "Codex", sessions: 3, withEdit: 2, fresh: 61586, total: 682386, exact: true)
        #expect(OwnerOverviewText.tokenLine(exact) == "61,586 new tokens, 682,386 counting everything re-read")
        let bound = OwnerViewDTO.TokenRow(agent: "Grok", sessions: 1, withEdit: 1, fresh: 10, total: 20, exact: false)
        #expect(OwnerOverviewText.tokenLine(bound).contains("upper bound"))
        let none = OwnerViewDTO.TokenRow(agent: "X", sessions: 1, withEdit: 0, fresh: nil, total: nil, exact: true)
        #expect(OwnerOverviewText.tokenLine(none) == "No measurement yet")
    }

    @Test func briefLine() {
        #expect(OwnerOverviewText.briefLine(.init(tokens: 342, budget: 2000)).contains("about 342 tokens"))
    }

    @Test func decodesTheBridgeResponse() throws {
        let json = #"{"project":"p","tokens":{"ready":true,"rows":[{"agent":"Codex","sessions":2,"withEdit":1,"fresh":5,"total":9,"exact":true}]},"brief":{"tokens":3,"budget":2000},"assignments":[],"lastReported":[]}"#
        let v = try JSONDecoder().decode(OwnerViewDTO.self, from: Data(json.utf8))
        #expect(v.tokens.rows.first?.agent == "Codex")
        #expect(v.brief?.budget == 2000)
    }
}
