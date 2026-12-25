import XCTest
@testable import Dogear

final class BridgeTests: XCTestCase {
    private func parse(_ m: [String: Any]) -> BridgeRequest? { BridgeRequest(m.merging(["v": 1]) { a, _ in a }) }
    private func box() -> BridgeMailbox {
        BridgeMailbox(folder: FileManager.default.temporaryDirectory.appendingPathComponent("bridge-\(UUID().uuidString)", isDirectory: true))
    }

    func testChecksWhatComesFromTheBrowser() {
        XCTAssertNil(parse(["action": "save", "url": "file:///etc/passwd"]))
        XCTAssertNil(parse(["action": "save", "url": "javascript:alert(1)"]))
        XCTAssertNil(parse(["action": "save", "url": "dogear://collection/x"]))
        XCTAssertNil(parse(["action": "save", "url": "https://user:secret@a.com"]))
        XCTAssertNil(parse(["action": "save", "url": ["https://a.com"]]))
        XCTAssertNil(parse(["action": "erase"]))
        XCTAssertNil(parse(["action": "status", "v": 2]))
        XCTAssertNil(parse(["action": "reveal", "id": "../../x"]))
        XCTAssertNil(parse(["action": "highlight", "url": "https://a.com", "text": " \n "]))
        XCTAssertEqual(parse(["action": "status", "url": "chrome://settings"]), .status(url: nil))
    }

    func testCutsAndCleansTexts() {
        guard case .save(let s)? = parse(["action": "save", "url": "https://a.com", "title": "  A\n\u{0}B\u{7} " + String(repeating: "x", count: 900),
                                          "tags": (0..<50).map { "t\($0)" } + [7], "note": "one\ntwo", "readLater": "yes", "collectionID": "nope"]) else { return XCTFail() }
        XCTAssertTrue(s.title.hasPrefix("A B x"), s.title)
        XCTAssertLessThanOrEqual(s.title.count, 500)
        XCTAssertEqual(s.tags.count, 30)
        XCTAssertEqual(s.note, "one\ntwo")
        XCTAssertFalse(s.readLater)
        XCTAssertNil(s.collectionID)
    }

    func testMailboxRoundTrip() throws {
        let b = box()
        try b.create()
        XCTAssertEqual((try FileManager.default.attributesOfItem(atPath: b.folder.path)[.posixPermissions]) as? Int, 0o700)
        let answered = expectation(description: "answered")
        DispatchQueue.global().async {
            for _ in 0..<200 {
                if let w = b.waiting().first {
                    XCTAssertEqual(w.request, .status(url: "https://a.com"))
                    b.reply(w.name, ["ok": true, "x": 1]); b.remove(w.name)
                    return answered.fulfill()
                }
                usleep(10_000)
            }
        }
        let r = b.send(["v": 1, "action": "status", "url": "https://a.com"], timeout: 5) {}
        wait(for: [answered], timeout: 5)
        XCTAssertEqual(r["x"] as? Int, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: b.replies.path), [])
    }

    func testSavesWaitAndQuestionsDoNot() throws {
        let b = box()
        var launches = 0
        XCTAssertEqual(b.send(["v": 1, "action": "status"], timeout: 0.8) { launches += 1 }["error"] as? String, "unavailable")
        XCTAssertEqual(b.waiting().count, 0)
        XCTAssertEqual(b.send(["v": 1, "action": "save", "url": "https://a.com"], timeout: 0.8) { launches += 1 }["queued"] as? Bool, true)
        XCTAssertEqual(b.waiting().count, 1)
        XCTAssertEqual(launches, 2)
        XCTAssertEqual(b.send(["v": 1, "action": "save", "url": "https://a.com", "note": String(repeating: "x", count: Bridge.maxMessage)], timeout: 1) {}["error"] as? String, "invalid")
        try Data("junk".utf8).write(to: b.requests.appendingPathComponent("evil.json"))
        try FileManager.default.createSymbolicLink(at: b.requests.appendingPathComponent(UUID().uuidString + ".json"), withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        XCTAssertEqual(b.waiting().count, 1)
    }
}
