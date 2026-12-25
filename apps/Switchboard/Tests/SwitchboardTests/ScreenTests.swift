import AppKit
import SwiftUI
import XCTest
@testable import Switchboard

/// Draws the new screens. Only when SHOTS names a folder (CI: "[shots]" in the commit message), because it
/// uses the real configuration file.
@MainActor
final class ScreenTests: XCTestCase {
    func testDrawScreens() async throws {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS"], !dir.isEmpty else { throw XCTSkip("SHOTS is not set") }
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let store = ConfigStore.shared, state = EditorState()
        ActionPacks.designer.install(into: store)
        ActionPacks.meeting.install(into: store)
        var c = store.config
        c.settings.meetings.enabled = true
        c.settings.clipboard.enabled = true
        c.settings.assistant.enabled = true
        c.settings.sync.enabled = true
        c.profiles = [Profile(name: "Work", barIDs: c.bars.map { $0.id })]
        var ai = Step(type: .aiText)
        ai.aiTask = .translate
        var layout = Step(type: .restoreLayout)
        layout.target = "Work"
        var node = MenuNode(title: "Everything new", symbol: "sparkles", steps: [ai, layout, Step(type: .dogearCollection), Step(type: .switchProfile)])
        node.triggers = [.wifiJoined, .fileChanged, .displayConnected].map { Trigger(kind: $0) }
        c.bars[0].nodes.insert(node, at: 0)
        store.config = c

        let editor = window(EditorRootView(store: store, state: state), NSSize(width: 1120, height: 760))
        for (item, name) in [(SidebarItem.templates, "packs"), (.meetings, "meetings"), (.clipboard, "clipboard"), (.layouts, "layouts"),
                             (.assistant, "assistant"), (.sync, "sync"), (.permissions, "permissions"), (.bar(c.bars[0].id), "action")] {
            state.selection = item
            if case .bar = item { state.selectedNode = node.id }
            try await shoot(editor, out.appendingPathComponent("\(name).png"))
        }
        let inspector = NodeInspectorContent(store: store, state: state, nodeID: node.id, kind: .action)
        try await shoot(window(inspector, NSSize(width: 400, height: 1500)), out.appendingPathComponent("inspector.png"))
        try await shoot(window(WorkModeSheet(store: store) { _ in }, NSSize(width: 440, height: 420)), out.appendingPathComponent("work-mode.png"))
        let model = LauncherModel()
        model.rebuild()
        model.query = "me"
        try await shoot(window(LauncherView(model: model), NSSize(width: 640, height: 420)), out.appendingPathComponent("search.png"))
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
        try await Task.sleep(nanoseconds: 1_200_000_000)
        let v = try XCTUnwrap(w.contentView)
        v.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(v.bitmapImageRepForCachingDisplay(in: v.bounds))
        v.cacheDisplay(in: v.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
    }
}
