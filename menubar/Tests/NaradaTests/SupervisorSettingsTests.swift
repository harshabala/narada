import Foundation
import Testing
@testable import Narada

@Suite struct SupervisorSettingsTests {
    private func data(_ json: String) -> Data { json.data(using: .utf8)! }

    @Test func defaultInitHasExpectedValues() {
        let defaults = SupervisorConfigDTO(
            autostart: false,
            max_cycles: 20,
            max_minutes: 240,
            claim_ttl_s: 900,
            executor: "codex"
        )
        #expect(defaults.autostart == false)
        #expect(defaults.max_cycles == 20)
        #expect(defaults.max_minutes == 240)
        #expect(defaults.claim_ttl_s == 900)
        #expect(defaults.executor == "codex")

        let empty = SupervisorConfigDTO()
        #expect(empty.autostart == nil)
        #expect(empty.max_cycles == nil)
        #expect(empty.max_minutes == nil)
        #expect(empty.claim_ttl_s == nil)
        #expect(empty.executor == nil)
    }

    @Test func decodesSupervisorConfigDTOFromJSON() throws {
        let json = """
        {
            "autostart": true,
            "max_cycles": 50,
            "max_minutes": 120,
            "claim_ttl_s": 600,
            "executor": "claude"
        }
        """
        let dto = try JSONDecoder().decode(SupervisorConfigDTO.self, from: data(json))
        #expect(dto.autostart == true)
        #expect(dto.max_cycles == 50)
        #expect(dto.max_minutes == 120)
        #expect(dto.claim_ttl_s == 600)
        #expect(dto.executor == "claude")
    }

    @Test func decodesPartialSupervisorConfigDTO() throws {
        let json = """
        {
            "autostart": false,
            "executor": "agy"
        }
        """
        let dto = try JSONDecoder().decode(SupervisorConfigDTO.self, from: data(json))
        #expect(dto.autostart == false)
        #expect(dto.executor == "agy")
        #expect(dto.max_cycles == nil)
        #expect(dto.max_minutes == nil)
        #expect(dto.claim_ttl_s == nil)
    }

    @Test func encodesSupervisorConfigDTOWithSnakeCaseKeys() throws {
        let config = SupervisorConfigDTO(
            autostart: true,
            max_cycles: 30,
            max_minutes: 180,
            claim_ttl_s: 1200,
            executor: "grok"
        )
        let data = try JSONEncoder().encode(config)
        let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(dict?["autostart"] as? Bool == true)
        #expect(dict?["max_cycles"] as? Int == 30)
        #expect(dict?["max_minutes"] as? Int == 180)
        #expect(dict?["claim_ttl_s"] as? Int == 1200)
        #expect(dict?["executor"] as? String == "grok")
    }

    @Test func decodesProjectConfigResponse() throws {
        let json = """
        {
            "ok": true,
            "project": "narada",
            "rootPath": "/Users/test/narada",
            "supervisor": {
                "autostart": false,
                "max_cycles": 20,
                "max_minutes": 240,
                "claim_ttl_s": 900,
                "executor": "codex"
            }
        }
        """
        let res = try JSONDecoder().decode(ProjectConfigResponse.self, from: data(json))
        #expect(res.ok == true)
        #expect(res.project == "narada")
        #expect(res.rootPath == "/Users/test/narada")
        #expect(res.supervisor != nil)
        #expect(res.supervisor?.executor == "codex")
        #expect(res.supervisor?.autostart == false)
        #expect(res.supervisor?.max_cycles == 20)
    }
}
