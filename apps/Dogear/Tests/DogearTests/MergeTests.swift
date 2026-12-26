import XCTest
@testable import Dogear

final class MergeTests: XCTestCase {
    func testNewerFieldWinsPerField() throws {
        var a = Bookmark(url: "https://example.com", title: "Old")
        var b = a
        let before = a
        a.title = "Title from A"
        a.stampChanges(from: before, at: Date().addingTimeInterval(10))
        b.note = "Note from B"
        b.stampChanges(from: before, at: Date().addingTimeInterval(20))
        let m = try XCTUnwrap(Bookmark.merged(local: a, remote: b))
        XCTAssertEqual(m.title, "Title from A")
        XCTAssertEqual(m.note, "Note from B")
    }

    /// Exactly what Savelark 1.1 wrote (SPEC 7.3).
    static let v11JSON = """
    {"formatVersion":2,"bookmarks":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","url":"https://example.com/a","title":"A","summary":"","note":"",
    "tags":["x"],"isPinned":true,"isReadLater":false,"createdAt":700000000,"modifiedAt":700000100,"openCount":3,"deleted":false,"linkStatus":"ok",
    "aiSummary":"","fieldBase":700000000,"fieldDates":{"title":700000100}}],
    "collections":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964AA","name":"Work","symbol":"folder","color":"blue","sortIndex":1,"createdAt":700000000,
    "modifiedAt":700000000,"deleted":false,"fieldBase":700000000,"fieldDates":{}}],"filters":[],"tagStyles":[],
    "highlights":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964BB","bookmarkID":"6F9619FF-8B86-D011-B42D-00C04FC964FF","text":"hello","prefix":"","suffix":"",
    "color":"green","note":"n","createdAt":700000000,"modifiedAt":700000000,"deleted":false}]}
    """

    func testV11LibraryLoadsWithDefaults() throws {
        let lib = try JSONDecoder().decode(Library.self, from: Data(Self.v11JSON.utf8))
        XCTAssertEqual(lib.bookmarks.count, 1)
        XCTAssertEqual(lib.bookmarks[0].title, "A")
        XCTAssertNil(lib.bookmarks[0].resurfaceAfter)
        XCTAssertNil(lib.highlights[0].page)
        XCTAssertTrue(lib.rules.isEmpty && lib.sessions.isEmpty)
        XCTAssertEqual(lib.schemaMinor, 0)
    }

    /// Switchboard and v1.1 Macs read these keys; none may disappear or change type.
    func testWrittenFileKeepsTheV11Schema() throws {
        var lib = try JSONDecoder().decode(Library.self, from: Data(Self.v11JSON.utf8))
        lib.rules = [FilingRule(name: "r")]
        lib.sessions = [TabSession(name: "s", browserID: "x", browserName: "X", windows: [])]
        let out = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(lib)) as? [String: Any])
        let old = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(Self.v11JSON.utf8)) as? [String: Any])
        XCTAssertEqual(out["formatVersion"] as? Int, 2)
        for list in ["bookmarks", "collections", "highlights"] {
            let was = try XCTUnwrap((old[list] as? [[String: Any]])?.first)
            let now = try XCTUnwrap((out[list] as? [[String: Any]])?.first)
            for (k, v) in was { XCTAssertEqual("\(v)", "\(now[k] ?? "missing")", "\(list).\(k)") }
        }
    }

    /// A v1.1 Mac's file has no rules or sessions and drops the new highlight fields. Nothing may be lost here.
    func testMergingAV11PeerLosesNothing() throws {
        var mine = try JSONDecoder().decode(Library.self, from: Data(Self.v11JSON.utf8))
        var peer = mine
        mine.rules = [FilingRule(name: "r")]
        mine.sessions = [TabSession(name: "s", browserID: "x", browserName: "X", windows: [])]
        mine.highlights[0].page = 4
        mine.highlights[0].location = "Page 5"
        mine.bookmarks[0].resurfaceAfter = Date(timeIntervalSinceReferenceDate: 800_000_000)
        peer.highlights[0].note = "edited on the old Mac"
        peer.highlights[0].modifiedAt = Date(timeIntervalSinceReferenceDate: 700_000_500)
        XCTAssertTrue(mine.merge(peer).changed)
        XCTAssertEqual(mine.rules.count, 1)
        XCTAssertEqual(mine.sessions.count, 1)
        XCTAssertEqual(mine.highlights[0].note, "edited on the old Mac")
        XCTAssertEqual(mine.highlights[0].page, 4)
        XCTAssertEqual(mine.highlights[0].location, "Page 5")
        XCTAssertNotNil(mine.bookmarks[0].resurfaceAfter)
        XCTAssertFalse(mine.merge(peer).changed, "merging twice changes nothing")
    }

    func testRulesAndSessionsSyncAndDelete() {
        var a = Library(), b = Library()
        a.rules = [FilingRule(name: "one")]
        a.sessions = [TabSession(name: "s", browserID: "x", browserName: "X", windows: [])]
        XCTAssertTrue(b.merge(a).changed)
        XCTAssertEqual(b.rules.first?.name, "one")
        b.rules[0].deleted = true
        b.rules[0].modifiedAt = Date().addingTimeInterval(5)
        XCTAssertTrue(a.merge(b).changed)
        XCTAssertTrue(a.rules[0].deleted)
        let later = Date().addingTimeInterval(100)
        let peer = PeerSnapshot(writtenAt: later, liveIDs: b.liveIDs)
        XCTAssertEqual(a.pruneTombstones(before: later, peers: [peer]), 1)
        XCTAssertTrue(a.rules.isEmpty)
        XCTAssertEqual(a.sessions.count, 1)
    }
}
