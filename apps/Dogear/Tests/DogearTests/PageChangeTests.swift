import XCTest
@testable import Dogear

final class PageChangeTests: XCTestCase {
    func testTextIgnoresMenusScriptsAndMarkup() {
        let html = """
        <html><head><title>T</title><style>a{}</style></head><body><nav><a>Home</a></nav>
        <!-- hidden <p>no</p> --><h1>Big &amp; small</h1><p>One <b>two</b>
        three</p><script>var a = "<p>x</p>";</script><ul><li>a<li>b</ul><footer>© 2026</footer></body></html>
        """
        XCTAssertEqual(PageText.lines(html: html), ["Big & small", "One two three", "a", "b"])
    }

    func testPrefersMainWhenItHasText() {
        let body = String(repeating: "word ", count: 60)
        XCTAssertEqual(PageText.lines(html: "<body><p>menu</p><main class=x><p>\(body)</p></main></body>").count, 1)
        XCTAssertEqual(PageText.lines(html: "<body><p>kept</p><main></main></body>"), ["kept"])
    }

    func testNoiseIsNotAChange() {
        let old = ["Posted 3 hours ago", "12 comments", "Updated at 10:20", "Body"]
        let new = ["Body", "Posted 2 days ago", "1.4k comments", "Updated at 11:45 PM"]
        XCTAssertNil(PageDiff.compare(old: old, new: new))
    }

    func testPriceChangeIsReportedAsAnEdit() throws {
        let c = try XCTUnwrap(PageDiff.compare(old: ["Price: 20 euro per month", "Gone"], new: ["Price: 25 euro per month", "Brand new line"]))
        XCTAssertEqual(c.edited, [.init(before: "Price: 20 euro per month", after: "Price: 25 euro per month")])
        XCTAssertEqual(c.added, ["Brand new line"])
        XCTAssertEqual(c.removed, ["Gone"])
        XCTAssertEqual(c.count, 3)
    }

    func testRepeatedLinesCount() {
        XCTAssertEqual(PageDiff.compare(old: ["a"], new: ["a", "a"])?.added, ["a"])
        XCTAssertNil(PageDiff.compare(old: ["a", "b"], new: ["b", "a"]))
    }

    func testBackoff() {
        let now = Date(timeIntervalSince1970: 1_800_000_000), day = 86400.0
        func delay(_ n: Int, _ r: TimeInterval? = nil) -> Double {
            WatchSchedule.afterFailure(now, interval: .daily, failures: n, retryAfter: r).timeIntervalSince(now) / day
        }
        XCTAssertEqual([1, 2, 3, 4, 9].map { delay($0) }, [2, 4, 8, 14, 14])
        XCTAssertEqual(delay(1, 20 * day), 20)
        let ok = WatchSchedule.afterSuccess(now, interval: .daily, id: UUID()).timeIntervalSince(now) / day
        XCTAssertTrue(ok >= 1 && ok <= 1.1)
        XCTAssertEqual(WatchSchedule.retryAfter("120", now: now), 120)
        XCTAssertEqual(WatchSchedule.retryAfter("Fri, 15 Jan 2027 08:01:00 GMT", now: now), 60)
        XCTAssertNil(WatchSchedule.retryAfter("soon", now: now))
    }

    func testStateStopsAfterRepeatedFailuresAndRecovers() {
        var s = WatchState()
        for _ in 0..<WatchSchedule.giveUpAfter { s.failed("x", at: Date()) }
        XCTAssertTrue(s.paused)
        s.succeeded(at: Date(), id: UUID())
        XCTAssertFalse(s.paused)
        XCTAssertEqual(s.failures, 0)
        for i in 0..<15 { s.record(PageChange(date: Date(), added: ["\(i)"], removed: [], edited: [])) }
        XCTAssertEqual(s.changes.count, WatchState.maxChanges)
        XCTAssertEqual(s.changes[0].added, ["14"])
        XCTAssertEqual(s.unseen, 15)
    }
}
