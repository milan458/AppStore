import XCTest
@testable import Switchboard

final class DescribeTests: XCTestCase {
    private let catalog = DescribeCatalog(apps: [("Zoom", "/A/zoom.us.app"), ("Slack", "/A/Slack.app"), ("Google Chrome", "/A/Chrome.app"), ("Notes", "/A/Notes.app"), ("Dark Mode Pro", "/A/D.app")],
                                          shortcuts: ["Water Plants"], layouts: ["Work"], profiles: [("Focus", "ID1")],
                                          settings: [("Mute Sound", "mute"), ("Dark Mode", "darkMode")], schemes: ["slack"])

    private func run(_ request: String, _ steps: [[String: Any]]) throws -> DescribedAction {
        let d = try JSONSerialization.data(withJSONObject: ["title": "T", "steps": steps])
        return try XCTUnwrap(DescribeLogic.validate(String(decoding: d, as: UTF8.self), request: request, catalog: catalog))
    }

    func testTheExampleRequest() throws {
        let a = try run("open Zoom, mute Slack and start a timer for 5 minutes", [
            ["part": "open Zoom", "kind": "open_app", "app": "zoom"],
            ["part": "mute Slack", "kind": "system_setting", "value": "Mute Sound", "mode": "on"],
            ["part": "start a timer for 5 minutes", "kind": "wait_seconds", "value": "300"],
            ["part": "start a timer for 5 minutes", "kind": "show_notification", "value": "Time is up"]])
        XCTAssertEqual(a.steps.map { $0.kind }, [.openApp, .wait, .notify])
        XCTAssertEqual(a.steps.first?.appPath, "/A/zoom.us.app")
        XCTAssertEqual(a.problems.count, 1)
        XCTAssertTrue(a.problems[0].contains("not for Slack alone"), a.problems[0])
    }

    func testForgottenWishesAreReported() throws {
        let a = try run("open Zoom, mute Slack and start a timer", [["part": "open Zoom", "kind": "open_app", "app": "Zoom"]])
        XCTAssertEqual(a.problems.count, 2)
        // Claiming words that aren't in the request doesn't count.
        let b = try run("open Zoom and water the garden", [["part": "open Zoom and everything", "kind": "open_app", "app": "Zoom"]])
        XCTAssertEqual(b.problems.count, 2)
    }

    func testInventedThingsAreRefused() throws {
        for s: [String: Any] in [["kind": "open_app", "app": "Photoshop"], ["kind": "fly"], ["kind": "open_link", "value": "madeup://x"], ["kind": "open_link", "value": "javascript:alert(1)"],
                                 ["kind": "system_setting", "value": "Night Shift"], ["kind": "press_keys", "value": "hyper+q"], ["kind": "run_apple_shortcut", "value": "Nope"],
                                 ["kind": "restore_window_layout", "value": "Home"], ["kind": "switch_profile", "value": "X"], ["kind": "wait_seconds", "value": "3600"],
                                 ["kind": "shell_script", "value": " "], ["kind": "open_file_or_folder", "value": "Downloads"], ["kind": "not_possible"]] {
            let a = try run("x", [s.merging(["part": "x"]) { $1 }])
            XCTAssertEqual(a.steps, [], "\(s)")
            XCTAssertEqual(a.problems.count, 1, "\(s)")
        }
        XCTAssertNil(DescribeLogic.validate("Sure! Here you go", request: "x", catalog: catalog))
    }

    func testGoodStepsAreFilledIn() throws {
        let a = try run("x", [["part": "x", "kind": "open_app", "app": "chrome"], ["kind": "open_link", "value": "example.com/a?q={query}"], ["kind": "system_setting", "value": "dark mode", "mode": "off"],
                              ["kind": "press_keys", "value": "cmd+shift+4"], ["kind": "switch_profile", "value": "focus"], ["kind": "shell_script", "value": "date"]])
        XCTAssertEqual(a.problems, [])
        XCTAssertEqual(a.steps[0].appPath, "/A/Chrome.app")
        XCTAssertEqual(a.steps[1].value, "https://example.com/a?q={query}")
        XCTAssertEqual(a.steps[2].value, "darkMode")
        XCTAssertEqual(a.steps[2].mode, "off")
        XCTAssertEqual(a.steps[3].keyName, "4")
        XCTAssertEqual(a.steps[3].modifiers, ["command", "shift"])
        XCTAssertEqual(a.steps[4].value, "ID1")
        XCTAssertTrue(a.hasScript)
    }

    func testKeys() {
        XCTAssertEqual(DescribeLogic.keys("⌘⇧K")?.key, "K")
        XCTAssertEqual(DescribeLogic.keys("⌘⇧K")?.modifiers, ["command", "shift"])
        XCTAssertEqual(DescribeLogic.keys("ctrl + space")?.key, "Space")
        XCTAssertEqual(DescribeLogic.keys("F11")?.key, "F11")
        XCTAssertNil(DescribeLogic.keys("cmd"))
        XCTAssertNil(DescribeLogic.keys(""))
    }
}

final class NotchTests: XCTestCase {
    private let screen = LayoutRect(x: 0, y: 0, width: 1512, height: 982)
    private var notch: LayoutRect { LayoutRect(x: 663, y: 950, width: 186, height: 32) }

    func testGeometry() {
        let l = LayoutRect(x: 0, y: 950, width: 663, height: 32), r = LayoutRect(x: 849, y: 950, width: 663, height: 32)
        XCTAssertEqual(NotchLogic.notch(screen: screen, safeTop: 32, left: l, right: r), notch)
        XCTAssertNil(NotchLogic.notch(screen: screen, safeTop: 0, left: nil, right: nil))
        XCTAssertNil(NotchLogic.notch(screen: screen, safeTop: 32, left: nil, right: r))
    }

    private func check(_ widths: [Double], on s: LayoutRect? = nil, _ n: LayoutRect? = nil, line: UInt = #line) -> NotchLogic.Tray {
        let s = s ?? screen, n = n ?? notch
        let t = NotchLogic.tray(notch: n, screen: s, widths: widths, rowHeight: 30)
        XCTAssertEqual(t.panel.maxY, s.maxY, accuracy: 0.01, line: line)
        XCTAssertGreaterThanOrEqual(t.panel.x, s.x, line: line)
        XCTAssertLessThanOrEqual(t.panel.maxX, s.maxX, line: line)
        let hole = LayoutRect(x: n.x - t.panel.x, y: n.y - t.panel.y, width: n.width, height: n.height)
        for (i, a) in t.items.enumerated() {
            XCTAssertEqual(a.overlap(hole), 0, "item \(i) is behind the notch", line: line)
            XCTAssertTrue(a.x >= 0 && a.maxX <= t.panel.width + 0.01 && a.y >= 0 && a.maxY <= t.panel.height + 0.01, "item \(i) is outside", line: line)
            for b in t.items[(i + 1)...] { XCTAssertEqual(a.overlap(b), 0, "items overlap", line: line) }
        }
        return t
    }

    func testFewItemsSitBesideTheNotch() {
        let t = check([40, 40, 40, 40])
        XCTAssertEqual(t.items.filter { $0.y > 0 && $0.height == 32 }.count, 4)
        XCTAssertEqual(t.items.map { $0.x }, t.items.map { $0.x }.sorted(), "left to right in the user's order")
        XCTAssertEqual(t.panel.midX, notch.midX, accuracy: 0.01)
    }

    func testManyItemsContinueBelow() {
        let t = check([Double](repeating: 110, count: 17))
        XCTAssertTrue(t.items.contains { $0.height == 30 })
        _ = check([])
        _ = check([900])
        _ = check([Double](repeating: 60, count: 40), on: LayoutRect(x: -1512, y: 300, width: 1512, height: 982), LayoutRect(x: -849, y: 1250, width: 186, height: 32))
    }
}
