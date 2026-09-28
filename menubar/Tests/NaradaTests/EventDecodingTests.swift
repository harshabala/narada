import Foundation
import Testing
@testable import Narada

@Suite struct EventDecodingTests {
    private func data(_ json: String) -> Data { json.data(using: .utf8)! }

    @Test func decodesFullStoreEventWithPayload() throws {
        let json = """
        {"id":42,"ts":"2026-09-29T12:00:00.000Z","project":"Subsume","actor":"Grok",
         "type":"goal_check","summary":"goal check ran","payload":{"passed":false,"exitCode":1,"tail":"boom"}}
        """
        let event = try JSONDecoder().decode(StoreEvent.self, from: data(json))
        #expect(event.id == 42)
        #expect(event.project == "Subsume")
        #expect(event.type == "goal_check")
        #expect(event.payload?["passed"]?.boolValue == false)
        #expect(event.payload?["exitCode"]?.intValue == 1)
        #expect(event.payload?["tail"]?.stringValue == "boom")
    }

    @Test func decodesBriefSSEStoreEventWithoutPayload() throws {
        // The SSE `store_event` frame omits `payload` (server strips it).
        let json = """
        {"id":7,"ts":"2026-09-29T12:00:00.000Z","project":"Kolam","actor":"PM","type":"handoff","summary":"handed off"}
        """
        let event = try JSONDecoder().decode(StoreEvent.self, from: data(json))
        #expect(event.id == 7)
        #expect(event.payload == nil)
    }

    @Test func decodesTasksResponse() throws {
        let json = """
        {"tasks":[{"id":"t1","project":"Subsume","title":"first task","status":"claimed","claimOwner":"Grok","claimUntil":"2026-09-29T12:05:00.000Z"}]}
        """
        let tasks = try JSONDecoder().decode(TasksResponse.self, from: data(json)).tasks
        #expect(tasks.count == 1)
        #expect(tasks[0].status == "claimed")
        #expect(tasks[0].claimOwner == "Grok")
    }

    @Test func decodesTaskWithNullClaimFields() throws {
        let json = """
        {"tasks":[{"id":"t2","project":"Subsume","title":"open task","status":"open","claimOwner":null,"claimUntil":null}]}
        """
        let tasks = try JSONDecoder().decode(TasksResponse.self, from: data(json)).tasks
        #expect(tasks[0].claimOwner == nil)
        #expect(tasks[0].claimUntil == nil)
    }

    @Test func decodesIssuesResponse() throws {
        let json = """
        {"issues":[{"id":1,"project":"Subsume","severity":"error","status":"open","title":"flaky","evidence":null,"ts":"2026-09-29T12:00:00.000Z"}]}
        """
        let issues = try JSONDecoder().decode(IssuesResponse.self, from: data(json)).issues
        #expect(issues[0].severity == "error")
        #expect(issues[0].evidence == nil)
    }

    @Test func decodesAttentionResponse() throws {
        let json = """
        {"attention":[{"project":"Subsume","reasons":["blocked","stale_handoff"]},{"project":"Kolam","reasons":[]}]}
        """
        let attention = try JSONDecoder().decode(AttentionResponse.self, from: data(json)).attention
        #expect(attention.count == 2)
        #expect(attention[0].reasons == ["blocked", "stale_handoff"])
        #expect(attention[1].reasons.isEmpty)
    }

    @Test func jsonValueDecodesEachPrimitiveKind() throws {
        let json = """
        {"a":"x","b":1.5,"c":true,"d":null,"e":[1,2],"f":{"g":"h"}}
        """
        struct Wrapper: Codable { let a, b, c, d, e, f: JSONValue }
        let wrapper = try JSONDecoder().decode(Wrapper.self, from: data(json))
        #expect(wrapper.a.stringValue == "x")
        #expect(wrapper.b.intValue == 1)
        #expect(wrapper.c.boolValue == true)
        #expect(wrapper.d == .null)
        if case .array(let arr) = wrapper.e { #expect(arr.count == 2) } else { Issue.record("expected array") }
        #expect(wrapper.f["g"]?.stringValue == "h")
    }
}
