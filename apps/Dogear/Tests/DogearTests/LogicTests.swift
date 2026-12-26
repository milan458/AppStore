import XCTest
@testable import Dogear

final class DeepLinkTests: XCTestCase {
    private let id = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
    private func link(_ s: String) -> DeepLink? { DeepLink(URL(string: s)!) }

    func testCollectionContract() {
        XCTAssertEqual(link("dogear://collection/6F9619FF-8B86-D011-B42D-00C04FC964FF"), .showCollection(id))
        XCTAssertEqual(link("dogear://collection/6f9619ff-8b86-d011-b42d-00c04fc964ff/open"), .openCollection(id))
        XCTAssertEqual(link("DOGEAR://Collection/6F9619FF-8B86-D011-B42D-00C04FC964FF/"), .showCollection(id))
        XCTAssertEqual(link("dogear://collection/not-an-id"), .unknown)
        XCTAssertEqual(link("dogear://collection/6F9619FF-8B86-D011-B42D-00C04FC964FF/delete"), .unknown)
        XCTAssertEqual(DeepLink(DeepLink.collectionURL(id)), .showCollection(id))
        XCTAssertNil(link("https://collection/6F9619FF-8B86-D011-B42D-00C04FC964FF"))
    }

    func testSave() {
        XCTAssertEqual(link("dogear://add?url=https%3A%2F%2Fa.com%2F%3Fx%3D1%26y%3D2&title=A%20B&tags=one,%20two&silent=1&later=1"),
                       .save(.init(url: "https://a.com/?x=1&y=2", title: "A B", tags: ["one", "two"], readLater: true, silent: true)))
        XCTAssertEqual(link("dogear://search?q=swift"), .search("swift"))
        XCTAssertEqual(link("dogear://whatever"), .unknown)
        XCTAssertEqual(link("savelark://collection/6F9619FF-8B86-D011-B42D-00C04FC964FF"), .showCollection(id))
        XCTAssertEqual(link("savelark://activate?key=AB-12"), .licence("AB-12"))
        XCTAssertEqual(link("savelark://licence"), .licence(""))
        XCTAssertNil(link("https://collection/6F9619FF-8B86-D011-B42D-00C04FC964FF"))
    }
}

final class FilingRuleTests: XCTestCase {
    private let code = UUID(), news = UUID()
    private func b(_ url: String, _ title: String = "", in c: UUID? = nil) -> Bookmark { Bookmark(url: url, title: title, collectionID: c) }
    private func change(_ b: Bookmark, _ rules: [FilingRule], _ m: RuleEngine.Moment = .saving) -> RuleChange? {
        RuleEngine.change(for: b, rules: rules, moment: m) { [self.code, self.news].contains($0) }
    }

    func testSiteIncludesSubdomainsButNotLookalikes() {
        let c = RuleCondition(field: .site, op: .equals, value: "https://www.GitHub.com/")
        XCTAssertTrue(c.matches(b("https://github.com/a")))
        XCTAssertTrue(c.matches(b("https://gist.github.com/a")))
        XCTAssertFalse(c.matches(b("https://notgithub.com/a")))
        XCTAssertFalse(c.matches(b("https://example.com/?u=github.com")))
    }

    func testEmptyAndUnknownConditionsNeverMatch() throws {
        XCTAssertFalse(RuleCondition(field: .url, op: .doesNotContain, value: "  ").matches(b("https://a.com")))
        let newer = try JSONDecoder().decode(RuleCondition.self, from: Data(#"{"field":"mood","op":"contains","value":"a"}"#.utf8))
        XCTAssertFalse(newer.matches(b("https://a.com")))
        XCTAssertFalse(FilingRule(conditions: []).matches(b("https://a.com")))
    }

    func testAllVersusAny() {
        let cs = [RuleCondition(field: .site, op: .equals, value: "a.com"), RuleCondition(field: .title, op: .contains, value: "CAFÉ")]
        XCTAssertFalse(FilingRule(conditions: cs, matchAll: true).matches(b("https://a.com", "Tea")))
        XCTAssertTrue(FilingRule(conditions: cs, matchAll: false).matches(b("https://a.com", "Tea")))
        XCTAssertTrue(FilingRule(conditions: cs, matchAll: true).matches(b("https://a.com", "The cafe guide")))
    }

    func testFirstCollectionWinsAndTagsAddUp() throws {
        let any = [RuleCondition(field: .url, op: .contains, value: "a.com")]
        let rules = [FilingRule(name: "1", conditions: any, collectionID: code, tags: ["dev"]),
                     FilingRule(name: "2", conditions: any, collectionID: news, tags: ["Dev", "read"], markReadLater: true)]
        let c = try XCTUnwrap(change(b("https://a.com"), rules))
        XCTAssertEqual(c.moveTo, code)
        XCTAssertEqual(c.addTags, ["dev", "read"])
        XCTAssertTrue(c.readLater)
        XCTAssertEqual(c.ruleNames, ["1", "2"])
        var bm = b("https://a.com")
        c.apply(to: &bm)
        XCTAssertNil(change(bm, rules), "running again changes nothing")
    }

    func testUserChosenCollectionStays() {
        let r = FilingRule(conditions: [RuleCondition(field: .site, op: .equals, value: "a.com")], collectionID: code)
        XCTAssertNil(change(b("https://a.com", in: news), [r]))
        XCTAssertNil(change(b("https://a.com", in: news), [r], .existing(moveFiled: false)))
        XCTAssertEqual(change(b("https://a.com", in: news), [r], .existing(moveFiled: true))?.moveTo, code)
        XCTAssertEqual(change(b("https://a.com", in: UUID()), [r])?.moveTo, code, "a deleted collection counts as none")
    }

    func testTitleRulesWaitForTheTitle() {
        let r = FilingRule(conditions: [RuleCondition(field: .title, op: .doesNotContain, value: "news")], tags: ["x"])
        XCTAssertNil(change(b("https://a.com"), [r]))
        XCTAssertNotNil(change(b("https://a.com", "Hello"), [r], .titleArrived))
    }

    func testDisabledDeletedAndMissingCollection() {
        let cs = [RuleCondition(field: .site, op: .equals, value: "a.com")]
        var off = FilingRule(conditions: cs, tags: ["x"]); off.isEnabled = false
        var gone = FilingRule(conditions: cs, tags: ["x"]); gone.deleted = true
        XCTAssertNil(change(b("https://a.com"), [off, gone, FilingRule(conditions: cs, collectionID: UUID())]))
    }

    func testOpenedLinksAreNotMarkedReadLaterAgain() {
        let r = FilingRule(conditions: [RuleCondition(field: .site, op: .equals, value: "a.com")], markReadLater: true)
        var opened = b("https://a.com"); opened.openCount = 1
        XCTAssertNil(change(opened, [r], .existing(moveFiled: false)))
        XCTAssertNotNil(change(b("https://a.com"), [r], .existing(moveFiled: false)))
    }
}

final class ResurfacingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func old(_ n: Int) -> [Bookmark] {
        (0..<n).map { Bookmark(url: "https://e.com/\($0)", createdAt: now.addingTimeInterval(-30 * 86400)) }
    }

    func testOnlyOldUnopenedLiveLinks() {
        var list = old(6)
        list[0].openCount = 1
        list[1].trashedAt = now
        list[2].createdAt = now.addingTimeInterval(-86400)
        list[3].resurfaceAfter = now.addingTimeInterval(1)
        list[4].linkStatus = .broken
        XCTAssertEqual(Resurfacing.picks(current: nil, bookmarks: list, now: now, week: "w").ids, [list[5].id])
    }

    func testStableWithinTheWeekAndNewNextWeek() {
        let list = old(40)
        let first = Resurfacing.picks(current: nil, bookmarks: list, now: now, week: "w1")
        XCTAssertEqual(first.ids.count, Resurfacing.count)
        XCTAssertEqual(Resurfacing.picks(current: first, bookmarks: list.reversed(), now: now, week: "w1"), first)
        let next = Resurfacing.picks(current: first, bookmarks: list, now: now, week: "w2")
        XCTAssertTrue(Set(next.ids).isDisjoint(with: first.ids))
        let again = Resurfacing.picks(current: first, bookmarks: list, now: now, week: "w1", reshuffle: true)
        XCTAssertTrue(Set(again.ids).isDisjoint(with: first.ids))
    }

    func testISOWeek() {
        let utc = TimeZone(identifier: "UTC")!
        XCTAssertEqual(Resurfacing.week(of: Date(timeIntervalSince1970: 1_798_156_800), timeZone: utc), "2026-W52") // 25 Dec 2026
        XCTAssertEqual(Resurfacing.week(of: Date(timeIntervalSince1970: 1_798_761_600), timeZone: utc), "2026-W53") // 1 Jan 2027
    }
}

final class SpeechScriptTests: XCTestCase {
    func testSplitsKeepAllWords() {
        let long = (1...200).map { "This is sentence number \($0)." }.joined(separator: " ")
        let s = SpeechScript(title: "Title", text: "Title\n\n\(long)\n* * *\nEnd")
        XCTAssertEqual(s.pieces.first, "Title")
        XCTAssertEqual(s.pieces.last, "End")
        XCTAssertFalse(s.pieces.contains("* * *"))
        XCTAssertEqual(s.pieces.filter { $0 == "Title" }.count, 1)
        XCTAssertTrue(s.pieces.allSatisfy { $0.count <= SpeechScript.maxPiece })
        XCTAssertEqual(s.pieces.dropFirst().dropLast().joined(separator: " "), long)
    }

    func testOneEndlessWordAndProgress() {
        let s = SpeechScript(title: "", text: String(repeating: "a", count: 5000))
        XCTAssertEqual(s.pieces.joined().count, 5000)
        XCTAssertEqual(s.progress(piece: 0), 0)
        XCTAssertEqual(s.progress(piece: 99), 1)
        XCTAssertEqual(s.piece(at: 0), 0)
        XCTAssertEqual(s.piece(at: 1), s.pieces.count - 1)
        XCTAssertTrue(SpeechScript(title: "", text: " \n ").pieces.isEmpty)
    }
}

final class TextAnchorTests: XCTestCase {
    func testLineBreaksAndContextPickTheRightPlace() {
        let page = "A cat sat.\nThe quick\nbrown fox. Then the quick brown fox ran."
        let ns = page as NSString
        let first = TextAnchor.find(text: "quick brown fox", prefix: "sat. The ", suffix: ". Then", in: page)
        XCTAssertEqual(first.map(ns.substring), "quick\nbrown fox")
        let second = TextAnchor.find(text: "quick brown fox", prefix: "Then the ", suffix: " ran", in: page)
        XCTAssertEqual(second?.location, ns.range(of: "quick brown fox ran").location)
        XCTAssertNil(TextAnchor.find(text: "dog", prefix: "", suffix: "", in: page))
        XCTAssertNil(TextAnchor.find(text: " \n", prefix: "", suffix: "", in: page))
    }

    func testContextDoesNotSplitEmoji() {
        let page = String(repeating: "👩‍👩‍👧", count: 20) + "word" + String(repeating: "👍🏽", count: 30)
        let r = (page as NSString).range(of: "word")
        let c = TextAnchor.context(around: r, in: page)
        XCTAssertFalse(c.prefix.contains("\u{FFFD}") || c.suffix.contains("\u{FFFD}"))
        XCTAssertEqual(TextAnchor.find(text: "word", prefix: c.prefix, suffix: c.suffix, in: page), r)
    }
}

final class TabSessionTests: XCTestCase {
    func testKeepsWebPagesOnly() {
        let w = TabScripts.windows(from: [(["https://a.com", "chrome://settings", "HTTP://b.com"], ["A", "S"]), (["about:blank"], [])])
        XCTAssertEqual(w, [SessionWindow(tabs: [SessionTab(url: "https://a.com", title: "A"), SessionTab(url: "HTTP://b.com", title: "")])])
    }

    func testAddressesCannotBreakOutOfTheScript() {
        let s = TabScripts.close(browserID: "com.apple.Safari", safari: true, urls: [#"https://a.com/"} & (do shell script "x") & {"\"#])
        XCTAssertTrue(s.contains(#"{"https://a.com/\"} & (do shell script \"x\") & {\"\\"}"#))
    }

    func testRoundTrip() throws {
        let s = TabSession(name: "n", browserID: "b", browserName: "B", windows: [SessionWindow(tabs: [SessionTab(url: "https://a.com", title: "A")])])
        XCTAssertEqual(try JSONDecoder().decode(TabSession.self, from: JSONEncoder().encode(s)), s)
    }
}
