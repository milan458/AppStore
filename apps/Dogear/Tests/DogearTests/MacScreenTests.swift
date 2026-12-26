// Mac only
import AppKit
import SwiftUI
import XCTest
@testable import Dogear

/// Draws the new screens with sample data. Only when SHOTS names a folder (CI: "[shots]" in the commit message).
@MainActor
final class MacScreenTests: XCTestCase {
    func testDrawScreens() async throws {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS"], !dir.isEmpty else { throw XCTSkip("SHOTS is not set") }
        _ = TestData.folder
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let app = AppState.shared, store = app.store
        let code = store.addCollection(name: "Code", symbol: "terminal", color: .indigo)
        _ = store.addCollection(name: "Recipes", symbol: "fork.knife", color: .orange)
        let old = Date().addingTimeInterval(-90 * 86400)
        _ = store.importItems((1...12).map { i in
            ImportedItem(url: "https://site\(i % 4).example/\(i)", title: "Saved article number \(i) about something interesting",
                         summary: "A short description of the page.", tags: i % 3 == 0 ? ["reading"] : [], createdAt: old)
        }, into: nil, folderName: nil)
        store.saveRule(FilingRule(name: "GitHub to Code", conditions: [RuleCondition(field: .site, op: .equals, value: "github.com")], collectionID: code.id, tags: ["dev"]))
        store.saveRule(FilingRule(conditions: [RuleCondition(field: .site, op: .equals, value: "site1.example")], tags: ["one"], markReadLater: true))
        store.addSession(TabSession(name: "Holiday planning", browserID: "com.apple.Safari", browserName: "Safari",
                                    windows: [SessionWindow(tabs: [SessionTab(url: "https://a.com", title: "Trains"), SessionTab(url: "https://b.com", title: "Hotels")])]))
        _ = store.importHighlights([HighlightSource(title: "Deep Work", author: "Cal Newport", url: nil,
                                                    highlights: [ImportedHighlight(text: "Clarity about what matters provides clarity about what does not.", note: "Yes", location: "Page 62")])], collectionName: "Books")
        Rediscover.shared.refresh(store: store)
        XCTAssertFalse(Rediscover.shared.current(in: store).isEmpty)
        app.ui.showInspector = true
        app.ui.toolbarMissing = true

        let main = MainView().environmentObject(app).environmentObject(store).environmentObject(app.ui)
            .environmentObject(app.sync).environmentObject(app.checker).environmentObject(app.metadata)
        let w = window(main, NSSize(width: 1180, height: 740))
        AskModel.shared.question = "What did I save about clarity?"
        AskModel.shared.ask(store: store)
        for (item, name) in [(SidebarItem.ask, "ask"), (.rediscover, "rediscover"), (.sessions, "sessions"), (.highlights, "highlights"), (.all, "all")] {
            app.ui.sidebar = item
            if item == .all { app.ui.selection = [store.live[0].id] }
            try await shoot(w, out.appendingPathComponent("main-\(name).png"))
        }
        app.ui.settingsTab = .automation
        let settings = SettingsView().environmentObject(app).environmentObject(store).environmentObject(app.ui)
            .environmentObject(app.sync).environmentObject(app.checker)
        try await shoot(window(settings, NSSize(width: 640, height: 520)), out.appendingPathComponent("settings.png"))
        LicenseCenter.shared.testBuildNeedsLicence = true
        defer { LicenseCenter.shared.testBuildNeedsLicence = false }
        app.ui.settingsTab = .licence
        try await shoot(window(settings, NSSize(width: 640, height: 620)), out.appendingPathComponent("settings-licence.png"))
        app.ui.sidebar = .all
        try await shoot(w, out.appendingPathComponent("main-unlicensed.png"))
        try await shoot(window(OnboardingView().environmentObject(app).environmentObject(store).environmentObject(app.sync), NSSize(width: 620, height: 520)), out.appendingPathComponent("welcome.png"))
        app.ui.settingsTab = .general
        try await shoot(window(settings, NSSize(width: 640, height: 520)), out.appendingPathComponent("settings-general.png"))
        app.ui.settingsTab = .shortcuts
        try await shoot(window(settings, NSSize(width: 640, height: 900)), out.appendingPathComponent("settings-capture.png"))
        try await shoot(window(RuleEditorSheet(rule: store.rules[0]).environmentObject(store), NSSize(width: 560, height: 540)), out.appendingPathComponent("rule.png"))
        try await shoot(window(RunRulesSheet().environmentObject(store), NSSize(width: 600, height: 500)), out.appendingPathComponent("run-rules.png"))
        try await shoot(window(ListenBar(), NSSize(width: 700, height: 44)), out.appendingPathComponent("listen.png"))
    }

    private func window<V: View>(_ v: V, _ size: NSSize) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: 40, y: 40), size: size), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: v)
        w.setContentSize(size)
        w.orderFrontRegardless()
        return w
    }

    private func shoot(_ w: NSWindow, _ url: URL) async throws {
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let v = try XCTUnwrap(w.contentView)
        v.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(v.bitmapImageRepForCachingDisplay(in: v.bounds))
        v.cacheDisplay(in: v.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
    }
}
