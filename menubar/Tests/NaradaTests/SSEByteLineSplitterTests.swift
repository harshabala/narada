import Testing
@testable import Narada

/// Regression: URLSession.AsyncBytes.lines drops blank lines, and SSE uses a
/// blank line to end each event, so the Hub never saw `connected`/`heartbeat`
/// and sat on "Reconnecting…" forever. The splitter must keep blank lines.
@Suite struct SSEByteLineSplitterTests {
    private func split(_ text: String) -> [String] {
        var splitter = SSEByteLineSplitter()
        return Array(text.utf8).compactMap { splitter.feed($0) }
    }

    @Test func keepsBlankLinesThatEndEvents() {
        #expect(split("event: connected\ndata: {}\n\n") == ["event: connected", "data: {}", ""])
    }

    @Test func handlesCRLFAndLoneCR() {
        #expect(split("a\r\n\r\nb\rc\n") == ["a", "", "b", "c"])
    }

    @Test func holdsPartialLineUntilNewline() {
        #expect(split("data: partial") == [])
    }

    @Test func decodesUTF8() {
        #expect(split("data: नारद\n") == ["data: नारद"])
    }

    @Test func endToEndWithParserDispatchesEvents() {
        var parser = SSELineParser()
        let events = split(": keepalive\n\nevent: connected\ndata: {\"status\":\"listening\"}\n\nevent: heartbeat\ndata: {\"seq\":1}\n\n")
            .compactMap { parser.feed(line: $0) }
        #expect(events.map(\.event) == ["connected", "heartbeat"])
    }
}
