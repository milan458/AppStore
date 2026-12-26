// Mac only
import XCTest
@testable import Dogear

private final class FakeServer: LicenseServer {
    var product: String? = "Savelark · 2 Macs"
    var valid: Result<Bool, Error> = .success(true)
    var fails: LicenseError?
    var deactivated: [String] = []
    func activate(key: String, device: String) async throws -> LicenseActivation {
        if let f = fails { throw f }
        return LicenseActivation(instance: "mac-1", product: product)
    }
    func validate(key: String, instance: String) async throws -> Bool { try valid.get() }
    func deactivate(key: String, instance: String) async throws {
        if let f = fails { throw f }
        deactivated.append(instance)
    }
}

private final class FakeStore: LicenseStore {
    var record: LicenseRecord?
    var works = true
    func load() -> LicenseRecord? { record }
    func save(_ r: LicenseRecord) -> Bool { if works { record = r }; return works }
    func remove() { record = nil }
}

@MainActor
final class LicenseTests: XCTestCase {
    private let server = FakeServer(), store = FakeStore()
    private var today = Date(timeIntervalSince1970: 1_800_000_000)
    private func center() -> LicenseCenter { LicenseCenter(server: server, store: store, testBuild: false, now: { self.today }) }

    func testActivateAndDeactivate() async {
        let c = center()
        XCTAssertFalse(c.isUnlocked)
        var unlocked = 0
        c.onUnlock = { unlocked += 1 }
        await c.activate("  KEY-1234 \n")
        XCTAssertTrue(c.isUnlocked)
        XCTAssertEqual(unlocked, 1)
        XCTAssertEqual(c.state, .licensed(maskedKey: "••••1234"))
        XCTAssertTrue(center().isUnlocked, "still licensed after a restart")
        server.fails = LicenseError(text: "offline")
        await c.deactivate()
        XCTAssertTrue(c.isUnlocked, "a failed deactivation keeps the licence")
        server.fails = nil
        await c.deactivate()
        XCTAssertFalse(c.isUnlocked)
        XCTAssertEqual(server.deactivated, ["mac-1"])
    }

    func testKeysOfOtherAppsAndABrokenKeychainFreeTheirPlace() async {
        let c = center()
        server.product = "LagoonDock · 2 Macs"
        await c.activate("K")
        XCTAssertFalse(c.isUnlocked)
        XCTAssertNotNil(c.message)
        server.product = "Savelark · 4 Macs"
        store.works = false
        await c.activate("K")
        XCTAssertFalse(c.isUnlocked)
        XCTAssertEqual(server.deactivated.count, 2)
    }

    func testRecheckAndOfflineDays() async {
        let c = center()
        await c.activate("K")
        server.valid = .failure(LicenseError(text: "offline"))
        today.addTimeInterval(59 * 86_400)
        await c.refreshIfDue()
        XCTAssertTrue(c.isUnlocked)
        today.addTimeInterval(2 * 86_400)
        await c.refreshIfDue()
        XCTAssertFalse(c.isUnlocked)
        server.valid = .success(true)
        await c.refreshIfDue()
        XCTAssertTrue(c.isUnlocked, "back online")
        server.valid = .success(false)
        today.addTimeInterval(31 * 86_400)
        await c.refreshIfDue()
        XCTAssertFalse(c.isUnlocked)
        XCTAssertNil(store.record)
    }

    func testPlansAreComplete() {
        XCTAssertEqual(LicensePlan.all.map { $0.macs }, [2, 4, 6])
        XCTAssertEqual(Set(LicensePlan.all.flatMap { [$0.liveProduct, $0.testProduct] }).count, 6)
        for p in LicensePlan.all { XCTAssertNotNil(p.checkout) }
    }

    func testServerReplies() throws {
        let ok = try DodoLicenseServer.activation(Data(#"{"id":"lki_1","product":{"name":"Savelark · 2 Macs"}}"#.utf8), status: 201)
        XCTAssertEqual(ok.product, "Savelark · 2 Macs")
        for s in [403, 404, 422, 500] { XCTAssertThrowsError(try DodoLicenseServer.activation(Data(), status: s)) }
    }

    func testBrowserSavesAreRefusedWithoutALicence() throws {
        _ = TestData.folder // before AppState, so that the library is the temporary one
        let s = AppState.shared.store
        let save = try XCTUnwrap(BridgeRequest(["v": 1, "action": "save", "url": "https://locked.example/x"]))
        let before = s.live.count
        XCTAssertEqual(BridgeServer.handle(save, store: s, unlocked: false)["error"] as? String, "locked")
        XCTAssertEqual(s.live.count, before)
        let status = BridgeServer.handle(try XCTUnwrap(BridgeRequest(["v": 1, "action": "status"])), store: s, unlocked: false)
        XCTAssertEqual(status["ok"] as? Bool, true)
        XCTAssertNotNil(status["locked"])
    }
}
