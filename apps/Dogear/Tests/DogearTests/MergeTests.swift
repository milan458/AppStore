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
}
