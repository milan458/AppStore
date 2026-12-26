import AppKit
import SwiftUI

enum SidebarItem: Hashable {
    case bar(UUID)
    case templates
    case profiles
    case settings
    case permissions
    case meetings, clipboard, layouts, assistant, sync, license
}

enum BarTab: String, CaseIterable, Identifiable {
    case menu = "Menu"
    case item = "Menu Bar Item"
    case live = "Live Output"
    var id: String { rawValue }
}

final class EditorState: ObservableObject {
    @Published var selection: SidebarItem? = nil {
        didSet {
            if oldValue != selection {
                path = []
                selectedNode = nil
            }
        }
    }
    /// Submenu drill-down within the selected bar item.
    @Published var path: [UUID] = []
    @Published var selectedNode: UUID? = nil
    @Published var tab: BarTab = .menu

    var selectedBarID: UUID? {
        if case .bar(let id) = selection { return id }
        return nil
    }
}

final class EditorWindowController: NSObject, NSWindowDelegate {
    static let shared = EditorWindowController()
    let state = EditorState()
    private var window: NSWindow?

    func show(selecting id: UUID?) {
        if let id = id {
            state.selection = .bar(id)
        } else if state.selection == nil {
            if let first = ConfigStore.shared.config.bars.first {
                state.selection = .bar(first.id)
            } else {
                state.selection = .templates
            }
        }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 700),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "LagoonBar"
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: EditorRootView(store: ConfigStore.shared, state: state))
            w.setContentSize(NSSize(width: 1120, height: 700))
            w.minSize = NSSize(width: 980, height: 560)
            w.center()
            w.setFrameAutosaveName("LagoonBarEditor")
            w.delegate = self
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        ConfigStore.shared.saveNow()
        // Return to a menu-bar-only app once the editor closes.
        DispatchQueue.main.async {
            if !(OnboardingWindowController.shared.isVisible) {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}

struct EditorRootView: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var state: EditorState

    var body: some View {
        NavigationSplitView {
            SidebarView(store: store, state: state)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            detail
        }
        .frame(minWidth: 980, minHeight: 560)
    }

    @ViewBuilder
    var detail: some View {
        switch state.selection {
        case .bar(let id):
            if store.bar(id) != nil {
                BarEditorView(store: store, state: state, barID: id)
                    .id(id)
            } else {
                EmptyDetail(text: "Select a menu bar item")
            }
        case .templates:
            TemplatesView(store: store, state: state)
        case .profiles:
            ProfilesView(store: store)
        case .settings:
            SettingsView(store: store)
        case .permissions:
            PermissionsView()
        case .meetings:
            MeetingsPage(store: store)
        case .clipboard:
            ClipboardPage(store: store)
        case .layouts:
            LayoutsPage(store: store)
        case .assistant:
            AssistantPage(store: store)
        case .sync:
            SyncPage(store: store)
        case .license:
            LicenseSettingsView()
        case .none:
            EmptyDetail(text: "Select a menu bar item, or start from a template.")
        }
    }
}

struct EmptyDetail: View {
    let text: String
    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
            Text(text).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SidebarView: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var state: EditorState

    var body: some View {
        List(selection: $state.selection) {
            Section("Menu Bar Items") {
                ForEach(store.config.bars) { bar in
                    BarRow(bar: bar)
                        .tag(SidebarItem.bar(bar.id))
                        .contextMenu {
                            Button(bar.isVisible ? "Hide from Menu Bar" : "Show in Menu Bar") {
                                store.updateBar(bar.id) { $0.isVisible.toggle() }
                            }
                            Button("Duplicate") {
                                if let id = store.duplicateBar(bar.id) { state.selection = .bar(id) }
                            }
                            Button("Export…") { ImportExport.exportBars([bar]) }
                            Divider()
                            Button("Delete", role: .destructive) { deleteBar(bar) }
                        }
                }
                .onMove { from, to in
                    store.config.bars.move(fromOffsets: from, toOffset: to)
                }
            }
            Section("LagoonBar") {
                Label("Packs & Templates", systemImage: "square.grid.2x2").tag(SidebarItem.templates)
                Label("Profiles", systemImage: "square.stack.3d.up").tag(SidebarItem.profiles)
                Label("Next Meeting", systemImage: "video").tag(SidebarItem.meetings)
                Label("Clipboard History", systemImage: "clock.arrow.circlepath").tag(SidebarItem.clipboard)
                Label("Window Layouts", systemImage: "rectangle.3.group").tag(SidebarItem.layouts)
                Label("AI Assistants", systemImage: "sparkles").tag(SidebarItem.assistant)
                Label("Sync", systemImage: "arrow.triangle.2.circlepath").tag(SidebarItem.sync)
                Label("Permissions", systemImage: "hand.raised").tag(SidebarItem.permissions)
                Label("Settings", systemImage: "gearshape").tag(SidebarItem.settings)
                Label("Licence", systemImage: "key").tag(SidebarItem.license)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 4) {
                Menu {
                    Button("New Menu") { addBar(live: false) }
                    Button("New App Item…") { addAppBar() }
                    Button("New Live Script Item") { addBar(live: true) }
                    Button("From Template…") { state.selection = .templates }
                } label: {
                    Image(systemName: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Add a menu bar item")
                Button {
                    if case .bar(let id) = state.selection, let b = store.bar(id) { deleteBar(b) }
                } label: {
                    Image(systemName: "minus")
                }
                .buttonStyle(.borderless)
                .disabled(state.selectedBarID == nil)
                Spacer()
                Menu {
                    Button("Import (Add to Current)…") { ImportExport.importConfig(mode: .merge) }
                    Button("Import (Replace All)…") { ImportExport.importConfig(mode: .replace) }
                    Button("Import SwiftBar/xbar Plugin Folder…") {
                        let added = PluginImport.importFolder(into: store)
                        if let first = added.first {
                            state.selection = .bar(first.id)
                            state.tab = .live
                        }
                    }
                    Divider()
                    Button("Export All…") { ImportExport.exportBars(nil) }
                } label: {
                    Image(systemName: "square.and.arrow.up.on.square")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Import or export")
            }
            .padding(8)
        }
    }

    func addBar(live: Bool) {
        var bar = BarItem(name: live ? "Live Item" : "New Menu", symbol: live ? "" : "bolt.fill")
        if live {
            bar.live.enabled = true
            bar.live.script = "echo \"$(date +%H:%M) | sfimage=clock\"\necho \"---\"\necho \"Today is $(date '+%A, %B %d')\"\necho \"Open Calendar | bash=/usr/bin/open param1=-a param2=Calendar\""
            bar.live.intervalSeconds = 30
        } else {
            bar.nodes = [MenuNode(kind: .action, title: "New Action", symbol: "bolt", steps: [])]
        }
        store.addBar(bar)
        state.selection = .bar(bar.id)
        state.tab = live ? .live : .menu
    }

    func addAppBar() {
        guard let path = Panels.chooseApp() else { return }
        var bar = BarItem(name: AppInfo.displayName(forPath: path), symbol: "")
        bar.appPath = path
        store.addBar(bar)
        state.selection = .bar(bar.id)
        state.tab = .item
    }

    func deleteBar(_ bar: BarItem) {
        let a = NSAlert()
        a.messageText = "Delete “\(bar.name)”?"
        a.informativeText = "This removes the menu bar item and all of its actions. Export it first if you might want it back."
        a.addButton(withTitle: "Delete")
        a.addButton(withTitle: "Cancel")
        a.alertStyle = .warning
        if a.runModal() == .alertFirstButtonReturn {
            store.removeBar(bar.id)
            if let first = store.config.bars.first { state.selection = .bar(first.id) } else { state.selection = .templates }
        }
    }
}

struct BarRow: View {
    let bar: BarItem
    var body: some View {
        HStack(spacing: 8) {
            BarIconView(bar: bar, size: 16)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(bar.name).lineLimit(1)
                Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if !bar.isVisible {
                Image(systemName: "eye.slash").foregroundStyle(.secondary).font(.caption)
            }
            if let hk = bar.hotkey {
                Text(hk.displayString).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    var subtitle: String {
        let count = bar.nodes.allNodes().filter { $0.kind == .action }.count
        var parts: [String] = []
        if bar.isAppItem { parts.append("App") }
        if bar.live.enabled { parts.append("Live") }
        parts.append(count == 1 ? "1 action" : "\(count) actions")
        if bar.mode == .button { parts.append("click runs") }
        return parts.joined(separator: " · ")
    }
}
