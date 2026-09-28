import Testing
@testable import Narada

@Suite struct SSEParserTests {
    @Test func parsesBasicEventWithData() {
        var parser = SSELineParser()
        #expect(parser.feed(line: "event: attention") == nil)
        #expect(parser.feed(line: "data: {\"attention\":[]}") == nil)
        let result = parser.feed(line: "")
        #expect(result == SSEEvent(event: "attention", data: "{\"attention\":[]}"))
    }

    @Test func defaultsToMessageWhenNoEventField() {
        var parser = SSELineParser()
        _ = parser.feed(line: "data: hello")
        let result = parser.feed(line: "")
        #expect(result == SSEEvent(event: "message", data: "hello"))
    }

    @Test func ignoresCommentLines() {
        var parser = SSELineParser()
        #expect(parser.feed(line: ":keep-alive") == nil)
        #expect(parser.feed(line: "event: ping") == nil)
        let result = parser.feed(line: "")
        // No data lines were ever appended, so nothing should dispatch.
        #expect(result == nil)
    }

    @Test func joinsMultilineData() {
        var parser = SSELineParser()
        _ = parser.feed(line: "event: store_event")
        _ = parser.feed(line: "data: line one")
        _ = parser.feed(line: "data: line two")
        let result = parser.feed(line: "")
        #expect(result == SSEEvent(event: "store_event", data: "line one\nline two"))
    }

    @Test func resetsStateAfterDispatch() {
        var parser = SSELineParser()
        _ = parser.feed(line: "event: attention")
        _ = parser.feed(line: "data: first")
        _ = parser.feed(line: "")
        _ = parser.feed(line: "data: second")
        let second = parser.feed(line: "")
        #expect(second == SSEEvent(event: "message", data: "second"))
    }

    @Test func blankLineWithNoDataDoesNotDispatch() {
        var parser = SSELineParser()
        #expect(parser.feed(line: "") == nil)
    }

    @Test func handlesFullStreamOfLines() {
        var parser = SSELineParser()
        let lines = [
            "event: connected",
            "data: {\"status\":\"listening\"}",
            "",
            ": ping",
            "event: store_event",
            "data: {\"id\":1,\"type\":\"handoff\"}",
            "",
        ]
        var events: [SSEEvent] = []
        for line in lines {
            if let e = parser.feed(line: line) { events.append(e) }
        }
        #expect(events.count == 2)
        #expect(events[0].event == "connected")
        #expect(events[1].event == "store_event")
    }
}
