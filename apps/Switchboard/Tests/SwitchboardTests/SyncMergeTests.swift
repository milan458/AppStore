import XCTest
@testable import Switchboard

final class SyncMergeTests: XCTestCase {
    typealias Object = [String: Any]

    /// A simulated Mac.
    private final class Mac {
        var content: Object
        var state = SyncState()
        init(_ c: Object) { content = c }
        func edit(_ t: Double, _ change: (inout Object) -> Void) {
            change(&content)
            SyncMerge.recordLocal(&state, current: SyncMerge.flatten(content), now: Date(timeIntervalSince1970: t))
        }
        func pull(_ other: Mac) {
            state.records = SyncMerge.merge(state.records, other.state.records)
            content = SyncMerge.build(state.records)
            state.shadow = SyncMerge.flatten(content)
        }
        var text: String { SyncMerge.canonical(content) }
    }

    private func node(_ id: String, _ title: String, _ children: [Object] = [], kind: String = "action") -> Object {
        ["id": id, "title": title, "kind": children.isEmpty ? kind : "submenu", "children": children]
    }
    private func bar(_ id: String, _ nodes: [Object]) -> Object { ["id": id, "name": id, "nodes": nodes] }
    private func titles(_ m: Mac, _ i: Int = 0) -> [String] {
        ((m.content["bars"] as? [Object])?[i]["nodes"] as? [Object] ?? []).compactMap { $0["title"] as? String }
    }
    private func setNodes(_ c: inout Object, _ change: (inout [Object]) -> Void) {
        var bars = c["bars"] as! [Object]
        var n = bars[0]["nodes"] as! [Object]
        change(&n)
        bars[0]["nodes"] = n
        c["bars"] = bars
    }

    private func pair(_ nodes: [Object]) -> (Mac, Mac) {
        let a = Mac(["bars": [bar("B", nodes)], "profiles": [["id": "P", "name": "Work", "barIDs": ["B"]]]])
        a.edit(1) { _ in }
        let b = Mac(["bars": [Object](), "profiles": [Object]()])
        b.pull(a)
        return (a, b)
    }

    func testRoundTrip() {
        let (a, b) = pair([node("1", "one"), node("2", "two", [node("3", "three")]), node("4", "empty", kind: "submenu")])
        XCTAssertEqual(a.text, b.text)
    }

    func testEditsToDifferentActionsBothSurvive() {
        let (a, b) = pair([node("1", "one"), node("2", "two")])
        a.edit(10) { setNodes(&$0) { $0[0]["title"] = "ONE" } }
        b.edit(11) { setNodes(&$0) { $0[1]["title"] = "TWO"; $0.append(node("9", "nine")) } }
        a.pull(b); b.pull(a)
        XCTAssertEqual(titles(a), ["ONE", "TWO", "nine"])
        XCTAssertEqual(a.text, b.text)
    }

    func testNewestWinsAndDeletionSpreads() {
        let (a, b) = pair([node("1", "one"), node("2", "two")])
        a.edit(10) { setNodes(&$0) { $0[0]["title"] = "older" } }
        b.edit(20) { setNodes(&$0) { $0[0]["title"] = "newer" } }
        a.edit(21) { setNodes(&$0) { $0.remove(at: 1) } }
        a.pull(b); b.pull(a)
        XCTAssertEqual(titles(a), ["newer"])
        XCTAssertEqual(a.text, b.text)
    }

    func testMoveAndEditAtTheSameTimeKeepsBoth() {
        let (a, b) = pair([node("1", "one"), node("2", "box", [node("3", "in")])])
        a.edit(20) { setNodes(&$0) { $0[0]["title"] = "ONE" } }
        b.edit(10) { setNodes(&$0) { let n = $0.remove(at: 0); $0[0]["children"] = ($0[0]["children"] as! [Object]) + [n] } }
        a.pull(b); b.pull(a)
        XCTAssertEqual(titles(a), ["box"])
        XCTAssertTrue(a.text.contains("ONE"))
        XCTAssertEqual(a.text, b.text)
    }

    func testSubmenusMovedIntoEachOtherAreNotLost() {
        let (a, b) = pair([node("1", "x", kind: "submenu"), node("2", "y", kind: "submenu")])
        a.edit(10) { setNodes(&$0) { let n = $0.remove(at: 0); $0[0]["children"] = [n] } }
        b.edit(11) { setNodes(&$0) { let n = $0.remove(at: 1); $0[0]["children"] = [n] } }
        a.pull(b); b.pull(a)
        XCTAssertEqual(a.text, b.text)
        XCTAssertTrue(a.text.contains("\"x\"") && a.text.contains("\"y\""))
    }

    func testLocalEditBeatsAClockThatRunsAhead() {
        let (a, b) = pair([node("1", "one")])
        a.edit(9_000) { setNodes(&$0) { $0[0]["title"] = "from the future" } }
        b.pull(a)
        b.edit(20) { setNodes(&$0) { $0[0]["title"] = "correction" } }
        a.pull(b)
        XCTAssertEqual(titles(a), ["correction"])
    }

    func testUnknownKeysFromANewerVersionAreNotStampedAsEdits() {
        let (a, _) = pair([node("1", "one")])
        a.edit(10) { setNodes(&$0) { $0[0]["futureField"] = 1 } }
        let b = Mac(["bars": [Object](), "profiles": [Object]()])
        b.pull(a)
        // This version drops the key when it loads the configuration.
        setNodes(&b.content) { $0[0]["futureField"] = nil }
        b.state.shadow = SyncMerge.flatten(b.content)
        b.edit(30) { _ in }
        XCTAssertEqual(b.state.records["node:1"]?.payload.contains("futureField"), true)
        XCTAssertEqual(b.state.records, SyncMerge.merge(b.state.records, a.state.records))
    }

    func testFreshInstallsDontDuplicateStarterMenus() {
        let mine: Object = ["bars": [bar("L", []).merging(["name": "System"]) { $1 }, bar("own", [])], "profiles": [["id": "P", "barIDs": ["L", "own"]]]]
        let theirs: Object = ["bars": [bar("R", []).merging(["name": "System"]) { $1 }], "profiles": [Object]()]
        let out = SyncMerge.adoptingDuplicates(local: mine, remote: theirs)
        XCTAssertEqual((out["bars"] as? [Object])?.compactMap { $0["id"] as? String }, ["R", "own"])
        XCTAssertEqual((out["profiles"] as? [Object])?.first?["barIDs"] as? [String], ["R", "own"])
    }

    func testTombstonesExpire() {
        let t = Date(timeIntervalSince1970: 0)
        let r = SyncRecord(payload: "", deleted: true, modified: t, moved: t)
        XCTAssertEqual(SyncMerge.pruned(["x": r], now: t.addingTimeInterval(86_400)).count, 1)
        XCTAssertEqual(SyncMerge.pruned(["x": r], now: t.addingTimeInterval(200 * 86_400)).count, 0)
    }
}
