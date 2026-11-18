import Foundation
import Testing
@testable import Narada

/// Regression: Settings decoded `connect --status --json` as a bare array with
/// snake_case keys, but the CLI emits `{"agents":[{"agent":…,"authStatus":…}]}`.
/// The decode failed silently and every agent showed "CLI Missing".
@Suite struct AgentStatusDecodeTests {
    private let cliOutput = """
    {"agents":[
      {"agent":"claude","installed":true,"auth":"no","authStatus":"no","authenticated":false,"fixCommand":"claude /login","registered":true},
      {"agent":"grok","installed":true,"auth":"unknown","authStatus":"unknown","authenticated":false,"fixCommand":"grok login","registered":false}
    ]}
    """

    @Test func decodesTheCLIWrappedShape() throws {
        let list = try #require(AgentStatusDTO.decodeList(Data(cliOutput.utf8)))
        #expect(list.map(\.id) == ["claude", "grok"])
        #expect(list.filter { !$0.installed }.isEmpty)
        #expect(list[0].authStatus == .no)
        #expect(list[0].registered)
        #expect(list[1].authStatus == .unknown)
    }

    @Test func decodesABareArray() throws {
        let list = try #require(AgentStatusDTO.decodeList(Data(#"[{"id":"codex","installed":true,"registered":false}]"#.utf8)))
        #expect(list.map(\.id) == ["codex"])
    }

    @Test func returnsNilForGarbageOrEmpty() {
        #expect(AgentStatusDTO.decodeList(Data("env: bun: No such file or directory".utf8)) == nil)
        #expect(AgentStatusDTO.decodeList(Data(#"{"agents":[]}"#.utf8)) == nil)
    }
}
