import Testing
@testable import Narada

/// The app must resolve the export folder exactly like `resolveVault` in lib/paths.ts.
@Suite(.serialized)
final class ExportDirResolutionTests {
    private let home = "/Users/test"
    private var legacy: String { "\(home)/Library/Mobile Documents/iCloud~md~obsidian/Documents" }

    private func resolve(
        env: [String: String] = [:],
        config: String?,
        legacyExists: Bool = true,
        defaultHasProjects: Bool = false
    ) -> (path: String, source: String) {
        NaradaPaths.resolveExportDir(
            env: env,
            home: home,
            configContent: config,
            isDirectory: { $0 == "\(self.legacy)/My Projects" && legacyExists },
            hasProjects: { _ in defaultHasProjects }
        )
    }

    @Test func testEnvironmentWins() {
        XCTAssertEqual(resolve(env: ["NARADA_EXPORT_DIR": "/x"], config: "export_dir = \"/y\"").path, "/x")
        XCTAssertEqual(resolve(env: ["OBSIDIAN_VAULT_PATH": "/o"], config: "export_dir = \"/y\"").path, "/o")
    }

    @Test func testConfigExportDir() {
        XCTAssertEqual(resolve(config: "export_dir = \"/Users/test/NaradaExport\"").path, "/Users/test/NaradaExport")
    }

    @Test func testObsidianVaultSettingIsNeverTheExportFolder() {
        let r = resolve(config: "obsidian_vault = \"\(legacy)\"")
        XCTAssertEqual(r.path, "\(home)/.narada/export")
    }

    @Test func testExistingConfigNeverFallsBackToICloud() {
        XCTAssertEqual(resolve(config: "projection = \"store\"").path, "\(home)/.narada/export")
    }

    @Test func testLegacyICloudOnlyWhereTheCLIWouldPinIt() {
        XCTAssertEqual(resolve(config: nil).path, legacy)
        XCTAssertEqual(resolve(config: nil, defaultHasProjects: true).path, "\(home)/.narada/export")
        XCTAssertEqual(resolve(config: nil, legacyExists: false).path, "\(home)/.narada/export")
    }
}
