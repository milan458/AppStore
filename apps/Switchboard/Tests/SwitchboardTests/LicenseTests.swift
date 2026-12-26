import XCTest
@testable import Switchboard

@MainActor
final class LicenseTests: XCTestCase {
    private final class Memory: LicenseStore {
        var record: LicenseRecord?
        func load() -> LicenseRecord? { record }
        func save(_ r: LicenseRecord) -> Bool { record = r; return true }
        func remove() { record = nil }
    }

    private final class Server: LicenseServer {
        /// nil = offline
        var valid: Bool? = true
        var freed: [String] = []
        func activate(key: String, device: String) async throws -> LicenseActivation {
            if key == "full" { return try DodoLicenseServer.activation(Data(), status: 422) }
            let product = key == "dock" ? "LagoonDock · 2 Macs" : "LagoonBar · 2 Macs"
            return try DodoLicenseServer.activation(Data("{\"id\":\"lki_1\",\"product\":{\"name\":\"\(product)\"}}".utf8), status: 201)
        }
        func validate(key: String, instance: String) async throws -> Bool {
            guard let v = valid else { throw LicenseError(text: "offline") }
            return v
        }
        func deactivate(key: String, instance: String) async throws {
            if valid == nil { throw LicenseError(text: "offline") }
            freed.append(key)
        }
    }

    private let server = Server(), store = Memory()
    private var today = Date()
    private func center(test: Bool = false) -> LicenseCenter { LicenseCenter(server: server, store: store, testBuild: test, now: { self.today }) }

    func testKeys() async {
        let c = center()
        XCTAssertFalse(c.isUnlocked)
        await c.activate("dock")
        XCTAssertFalse(c.isUnlocked, "a LagoonDock key doesn't open LagoonBar")
        XCTAssertEqual(server.freed, ["dock"])
        await c.activate("full")
        XCTAssertTrue(c.message?.contains("all of its Macs") == true)
        await c.activate("  good-key-1234\n")
        XCTAssertEqual(c.state, .licensed(maskedKey: "••••1234"))
        XCTAssertTrue(center().isUnlocked, "still there after a restart")
        await c.deactivate()
        XCTAssertFalse(c.isUnlocked)
        XCTAssertEqual(server.freed.last, "good-key-1234")
    }

    func testOfflineAndRefunds() async {
        let c = center()
        await c.activate("key-12345")
        server.valid = nil
        today += 59 * 86_400
        await c.refreshIfDue()
        XCTAssertTrue(c.isUnlocked, "30 days offline after a check is due")
        await c.deactivate()
        XCTAssertTrue(c.isUnlocked, "deactivating offline keeps the licence")
        today += 2 * 86_400
        await c.refreshIfDue()
        XCTAssertFalse(c.isUnlocked)
        server.valid = true
        await c.refreshIfDue()
        XCTAssertTrue(c.isUnlocked)
        today += 31 * 86_400
        server.valid = false
        await c.refreshIfDue()
        XCTAssertFalse(c.isUnlocked, "a refunded key locks")
        XCTAssertNil(store.record)
    }

    func testPlansAndTestBuilds() {
        XCTAssertTrue(center(test: true).isUnlocked)
        XCTAssertEqual(LicensePlan.all.map { $0.macs }, [2, 4, 6])
        XCTAssertEqual(LicensePlan.all.map { $0.launch }, ["$9.99", "$19.99", "$24.99"])
        XCTAssertEqual(LicensePlan.all.map { $0.regular }, ["$14.99", "$24.99", "$29.99"])
        XCTAssertTrue(LicensePlan.all.allSatisfy { !$0.testProduct.isEmpty })
    }

    func testNothingRunsWithoutALicence() {
        var c = Config()
        c.bars = Templates.defaultBars()
        c.settings.meetings.enabled = true
        c.settings.clipboard.enabled = true
        c.settings.assistant.enabled = true
        c.settings.sync.enabled = true
        XCTAssertEqual(LicenseCenter.gate(c, unlocked: true), c)
        let g = LicenseCenter.gate(c, unlocked: false)
        XCTAssertTrue(g.bars.isEmpty && g.settings.launcherHotkey == nil && g.settings.focusBarHotkey == nil)
        XCTAssertFalse(g.settings.meetings.enabled || g.settings.clipboard.enabled || g.settings.assistant.enabled || g.settings.sync.enabled)
    }

    func testFilesFromSwitchboardAreCopiedOnce() throws {
        let fm = FileManager.default, base = fm.temporaryDirectory.appendingPathComponent("rename-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: base) }
        let old = base.appendingPathComponent(ConfigStore.formerFolderName), new = base.appendingPathComponent(ConfigStore.folderName)
        try fm.createDirectory(at: old.appendingPathComponent("Icons"), withIntermediateDirectories: true)
        XCTAssertFalse(ConfigStore.copyFormerData(in: base), "nothing to copy yet")
        try Data("a".utf8).write(to: old.appendingPathComponent("config.json"))
        try Data("i".utf8).write(to: old.appendingPathComponent("Icons/x.png"))
        XCTAssertTrue(ConfigStore.copyFormerData(in: base))
        XCTAssertEqual(try Data(contentsOf: new.appendingPathComponent("Icons/x.png")), Data("i".utf8))
        try Data("b".utf8).write(to: old.appendingPathComponent("config.json"))
        XCTAssertFalse(ConfigStore.copyFormerData(in: base), "never overwrites")
        XCTAssertEqual(try Data(contentsOf: new.appendingPathComponent("config.json")), Data("a".utf8))
    }
}
