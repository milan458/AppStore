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
        var script = Step(type: .shellScript)
        script.text = "count=$(ls ~/Downloads | wc -l)\necho \"$count files in Downloads\""
        var zoom = Step(type: .openApp)
        zoom.appPath = "/System/Applications/Notes.app"
        let describe = DescribeSheet(add: { _ in }, draft: MenuNode(title: "Start Focus", symbol: "bolt", steps: [zoom, script]),
                                     problems: ["“mute Slack”: “Mute Sound” works for the whole Mac, not for Slack alone."])
        try await shoot(window(describe, NSSize(width: 560, height: 680)), out.appendingPathComponent("describe.png"))
        try await shoot(window(NotchPreview(bars: store.config.bars), NSSize(width: 1000, height: 120)), out.appendingPathComponent("notch.png"))
        let locked = LicenseCenter(server: DodoLicenseServer(), store: NoLicense(), testBuild: false)
        try await shoot(window(LicenseSettingsView(license: locked), NSSize(width: 760, height: 520)), out.appendingPathComponent("licence.png"))
        try await shoot(window(OnboardingView(finish: {}), NSSize(width: 600, height: 520)), out.appendingPathComponent("welcome.png"))
        let logo = Image(nsImage: BrandMark.menuBar).resizable().frame(width: 144, height: 144).padding()
        try await shoot(window(logo, NSSize(width: 180, height: 180)), out.appendingPathComponent("logo.png"))
        let model = LauncherModel()
        model.rebuild()
        model.query = "me"
        try await shoot(window(LauncherView(model: model), NSSize(width: 640, height: 420)), out.appendingPathComponent("search.png"))
    }

    private struct NoLicense: LicenseStore {
        func load() -> LicenseRecord? { nil }
        func save(_ record: LicenseRecord) -> Bool { false }
        func remove() {}
    }

    /// The CI Mac has no notch, so its tray is laid out around an imaginary one.
    private struct NotchPreview: NSViewRepresentable {
        let bars: [BarItem]
        func makeNSView(context: Context) -> NSView {
            let screen = LayoutRect(x: 0, y: 0, width: 1000, height: 120), notch = LayoutRect(x: 407, y: 88, width: 186, height: 32)
            let host = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 120))
            let tray = NotchLogic.tray(notch: notch, screen: screen, widths: bars.map { _ in 34 }, rowHeight: 30)
            let v = NotchTrayView(frame: NSRect(x: tray.panel.x, y: tray.panel.y, width: tray.panel.width, height: tray.panel.height))
            for (i, b) in bars.enumerated() {
                let icon = NSImageView(image: StatusBarController.appearance(b).image ?? NSImage())
                icon.contentTintColor = .white
                icon.frame = NSRect(x: tray.items[i].x, y: tray.items[i].y, width: tray.items[i].width, height: tray.items[i].height)
                v.addSubview(icon)
            }
            host.addSubview(v)
            return host
        }
        func updateNSView(_ nsView: NSView, context: Context) {}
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
