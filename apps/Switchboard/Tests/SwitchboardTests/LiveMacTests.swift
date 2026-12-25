import AppKit
import XCTest
@testable import Switchboard

/// Works on a real TextEdit window through Accessibility. CI only: it types and moves windows.
final class LiveMacTests: XCTestCase {
    private var app: NSRunningApplication!
    private var file: URL!

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["CI"] == "true" else { throw XCTSkip("only on CI") }
        guard Permissions.accessibilityGranted else { throw XCTSkip("no Accessibility permission here") }
        file = FileManager.default.temporaryDirectory.appendingPathComponent("switchboard-live-\(UUID().uuidString.prefix(6)).txt")
        try "helo wrld".write(to: file, atomically: true, encoding: .utf8)
        let textEdit = try XCTUnwrap(NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit"))
        let opened = expectation(description: "TextEdit opens")
        NSWorkspace.shared.open([file], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration()) { a, _ in
            self.app = a
            opened.fulfill()
        }
        wait(for: [opened], timeout: 40)
        XCTAssertNotNil(app)
        offMain { for _ in 0..<60 where self.window() == nil { usleep(250_000) } }
        XCTAssertNotNil(window(), "TextEdit window")
    }

    override func tearDown() { app?.forceTerminate() }

    /// The app runs these calls on a background queue while the main thread stays free.
    private func offMain(_ work: @escaping () -> Void) {
        let done = expectation(description: "work")
        DispatchQueue.global(qos: .userInitiated).async { work(); done.fulfill() }
        wait(for: [done], timeout: 45)
    }

    private func window() -> AXUIElement? {
        WindowLayouts.standardWindows(app).first { AppCommands.string($0, "AXTitle").contains(file.deletingPathExtension().lastPathComponent) }
    }

    private func frame() throws -> LayoutRect {
        let id = try XCTUnwrap(app.bundleIdentifier), title = AppCommands.string(try XCTUnwrap(window()), "AXTitle")
        var error: String?
        offMain { error = WindowLayouts.shared.save(name: "probe") }
        XCTAssertNil(error)
        return try XCTUnwrap(WindowLayouts.shared.layout(named: "probe")?.windows.first { $0.bundleID == id && $0.title == title }).frame
    }

    private func move(_ x: Double, _ y: Double, _ w: Double, _ h: Double) throws {
        let el = try XCTUnwrap(window())
        var p = CGPoint(x: x, y: y), s = CGSize(width: w, height: h)
        AXUIElementSetAttributeValue(el, "AXPosition" as CFString, try XCTUnwrap(AXValueCreate(.cgPoint, &p)))
        AXUIElementSetAttributeValue(el, "AXSize" as CFString, try XCTUnwrap(AXValueCreate(.cgSize, &s)))
        usleep(300_000)
    }

    func testLayoutPutsAWindowBack() throws {
        try move(120, 140, 520, 380)
        let before = try frame()
        var error: String?
        offMain { error = WindowLayouts.shared.save(name: "Test") }
        XCTAssertNil(error)
        try move(300, 260, 400, 300)
        XCTAssertNotEqual(try frame(), before)
        offMain { error = WindowLayouts.shared.restore(name: "test", opensApps: false) }
        XCTAssertNil(error)
        usleep(300_000)
        XCTAssertEqual(try frame(), before)
        for l in WindowLayouts.shared.layouts { WindowLayouts.shared.delete(l.id) }
        offMain { error = WindowLayouts.shared.restore(name: "Test", opensApps: false) }
        XCTAssertNotNil(error, "a deleted layout can't be restored")
    }

    func testSelectedTextIsReadAndReplacedAndTheClipboardKept() throws {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("mine", forType: .string)
        var selection: AITextService.Selection?
        var still = false, after = true
        offMain {
            AppTracker.bringToFront(self.app)
            usleep(300_000)
            KeySender.send(KeyCombo(keyCode: 0, modifiers: NSEvent.ModifierFlags.command.rawValue))   // ⌘A
            usleep(400_000)
            selection = AITextService.selection(in: self.app)
            guard let s = selection else { return }
            still = AITextService.isStillSelected(s, in: self.app)
            KeySender.paste("hello world")
            after = AITextService.isStillSelected(s, in: self.app)
        }
        XCTAssertEqual(selection?.text, "helo wrld")
        XCTAssertTrue(still)
        XCTAssertFalse(after, "the old text is no longer selected")
        let area = AppCommands.element(AppCommands.attribute(AppCommands.appElement(app), "AXFocusedUIElement"))
        XCTAssertEqual(area.map { AppCommands.string($0, "AXValue") }, "hello world")
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "mine")
    }
}
