import XCTest
@testable import Dogear

final class HighlightImportTests: XCTestCase {
    private let clippings = """
    \u{FEFF}Thinking (Fast) and Slow (Kahneman, Daniel)
    - Your Highlight on page 12 | location 170-172 | Added on Monday, January 1, 2024 10:00:00 AM

    A reliable way to make people
    ==========
    \u{FEFF}Thinking (Fast) and Slow (Kahneman, Daniel)
    - Your Highlight on page 12 | location 170-174 | Added on Monday, January 1, 2024 10:01:00 AM

    A reliable way to make people believe in falsehoods
    ==========
    Thinking (Fast) and Slow (Kahneman, Daniel)
    - Your Note on page 12 | location 174 | Added on Monday, January 1, 2024 10:02:00 AM

    So true
    ==========
    Thinking (Fast) and Slow (Kahneman, Daniel)
    - Your Bookmark on page 40 | location 600 | Added on Monday, January 1, 2024 10:03:00 AM


    ==========
    Der Prozess (Kafka, Franz)
    - Ihre Markierung bei Position 1406-7 | Hinzugefügt am Montag, 1. Januar 2024 10:00:00

    Jemand musste Josef K. verleumdet haben
    ==========

    """

    func testKindle() throws {
        XCTAssertTrue(HighlightImport.looksLikeKindle(clippings))
        for text in [clippings, clippings.replacingOccurrences(of: "\n", with: "\r\n")] {
            let books = HighlightImport.parseKindle(text)
            XCTAssertEqual(books.map(\.title), ["Thinking (Fast) and Slow", "Der Prozess"])
            XCTAssertEqual(books.map(\.author), ["Kahneman, Daniel", "Kafka, Franz"])
            XCTAssertEqual(books[0].highlights.count, 1, "the longer version replaces the shorter one")
            let h = books[0].highlights[0]
            XCTAssertEqual(h.text, "A reliable way to make people believe in falsehoods")
            XCTAssertEqual(h.note, "So true")
            XCTAssertEqual(h.location, "Page 12 · Location 170–174")
            XCTAssertNotNil(h.createdAt)
            XCTAssertEqual(books[1].highlights[0].location, "Location 1406–1407")
        }
    }

    func testKindleGarbage() {
        XCTAssertTrue(HighlightImport.parseKindle("==========\n\n==========\nonly a title\n==========").isEmpty)
        XCTAssertFalse(HighlightImport.looksLikeKindle("https://a.com\nhttps://b.com"))
        XCTAssertEqual(HighlightImport.splitTitle("No author").1, "")
        XCTAssertEqual(HighlightImport.splitTitle("(Only brackets)").0, "(Only brackets)")
    }

    func testReadwise() throws {
        let csv = #"""
        Highlight,Book Title,Book Author,Amazon Book ID,Note,Color,Tags,Location Type,Location,Highlighted at,Document tags
        "First, with a comma",Deep Work,Cal Newport,B00X47ZVXM,"My ""note""",blue,,location,120,2024-01-05 10:20:30+00:00,"focus, work"
        Second,Deep Work,Cal Newport,B00X47ZVXM,,,,location,130,,
        Third,An article,Someone,,,,,order,3,,
        ,Empty,,,,,,,,,
        """#
        let rows = Importer.csvRows(csv)
        XCTAssertTrue(HighlightImport.looksLikeReadwise(header: rows[0]))
        let s = HighlightImport.parseReadwise(rows: rows)
        XCTAssertEqual(s.map(\.title), ["Deep Work", "An article"])
        XCTAssertEqual(s[0].url, "https://www.amazon.com/dp/B00X47ZVXM")
        XCTAssertEqual(s[0].tags, ["focus", "work"])
        XCTAssertEqual(s[0].highlights.map(\.text), ["First, with a comma", "Second"])
        XCTAssertEqual(s[0].highlights[0].note, "My \"note\"")
        XCTAssertEqual(s[0].highlights[0].color, .blue)
        XCTAssertEqual(s[0].highlights[0].createdAt, Date(timeIntervalSince1970: 1_704_450_030))
        XCTAssertEqual(s[0].highlights[0].location, "Location 120")
        XCTAssertNil(s[1].url)
        XCTAssertTrue(s[1].bookmarkURL.hasPrefix("dogear://book/"))
        XCTAssertFalse(HighlightImport.looksLikeReadwise(header: ["url", "title", "tags"]))
    }

    func testKeysAreStable() {
        let a = HighlightSource(title: "Deep Work!", author: "Newport", url: nil, highlights: [])
        let b = HighlightSource(title: "deep  work", author: "NEWPORT", url: nil, highlights: [])
        XCTAssertEqual(a.key, b.key)
        XCTAssertEqual(StableHash.uuid("x").uuidString, "5A554625-6B54-86FF-BD14-D4190A65E55A")
        XCTAssertNotEqual(StableHash.uuid("x"), StableHash.uuid("y"))
    }
}
