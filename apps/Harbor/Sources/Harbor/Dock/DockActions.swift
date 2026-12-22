import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What happens when tiles are clicked, dropped on, or used from the context menu.
@MainActor
enum DockActions {
    static func primaryClick(_ display: DisplayItem, controller: DockController?) {
        // v1.2 widgets hook: the "+" tile opens the gallery.
        if display.isAddWidget {
            WidgetGallery.shared.toggle(dockID: controller?.dockID, controller: controller)
            return
        }
        let item = display.item
        controller?.suppressPreview(for: display.id)
        switch item.kind {
        case .app:
            openApp(item)
        case .folder:
            if let controller = controller {
                controller.showPopover(FolderStackView(path: item.path), size: CGSize(width: 380, height: 420),
                                       forItem: display.id, activate: true)
            } else {
                NSWorkspace.shared.open(URL(fileURLWithPath: item.path))
            }
        case .file:
            NSWorkspace.shared.open(URL(fileURLWithPath: item.path))
        case .link:
            var text = item.link.trimmingCharacters(in: .whitespaces)
            if !text.contains("://") { text = "https://" + text }
            if let url = URL(string: text) { NSWorkspace.shared.open(url) }
        case .group:
            controller?.showPopover(AppGroupView(item: item), size: CGSize(width: 320, height: 260),
                                    forItem: display.id, activate: true)
        case .trash:
            openTrash()
        case .widget:
            let kind = item.widget
            // v1.3: a click on Drink Water logs a glass; its panel is under right-click.
            if kind == .water {
                WaterStore.shared.add(1)
                return
            }
            controller?.showPopover(WidgetDetailView(kind: kind), size: kind.popoverSize,
                                    forItem: display.id, activate: true, key: "detail")
        case .separator, .spacer:
            break
        }
    }

    /// Opens a widget's panel even when its click does something else (Drink Water).
    static func openDetail(_ display: DisplayItem, controller: DockController?) {
        let item = display.item
        guard item.kind == .widget else {
            primaryClick(display, controller: controller)
            return
        }
        controller?.suppressPreview(for: display.id)
        controller?.showPopover(WidgetDetailView(kind: item.widget), size: item.widget.popoverSize,
                                forItem: display.id, activate: true, key: "detail")
    }

    static func openApp(_ item: DockItem) {
        let running = RunningAppsMonitor.shared.runningApp(for: item)
        if let app = running, app.isActive, HarborStore.shared.settings.clickFrontmostAppHides {
            app.hide()
            return
        }
        let url = running?.bundleURL ?? URL(fileURLWithPath: item.path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            NSSound.beep()
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
    }

    static func open(urls: [URL], withApp item: DockItem) {
        guard !urls.isEmpty else { return }
        let appURL = URL(fileURLWithPath: item.path)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: config, completionHandler: nil)
    }

    static func openTrash() {
        let trash = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".Trash")
        NSWorkspace.shared.open(trash)
    }

    static func moveToTrash(_ urls: [URL]) {
        for url in urls {
            try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
        NSSound(named: NSSound.Name("Pop"))?.play()
    }

    static func copy(urls: [URL], into folder: String) {
        let dest = URL(fileURLWithPath: folder)
        for url in urls {
            let target = dest.appendingPathComponent(url.lastPathComponent)
            if !FileManager.default.fileExists(atPath: target.path) {
                try? FileManager.default.copyItem(at: url, to: target)
            }
        }
    }

    static func revealInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    static func quit(_ item: DockItem) {
        RunningAppsMonitor.shared.runningApp(for: item)?.terminate()
    }

    static func hide(_ item: DockItem) {
        RunningAppsMonitor.shared.runningApp(for: item)?.hide()
    }

    static func showSettings(dockID: UUID?) {
        AppDelegate.shared?.showSettings(section: .docks, dockID: dockID)
    }
}

/// Drag-to-reorder support: tiles carry their item ID with a private type.
enum DockDrag {
    static let typeID = "com.inertiaprojects.harbor.dock-item"
    static let type = UTType(exportedAs: "com.inertiaprojects.harbor.dock-item", conformingTo: .data)

    static func provider(for itemID: UUID) -> NSItemProvider {
        let provider = NSItemProvider()
        let text = itemID.uuidString
        provider.registerDataRepresentation(forTypeIdentifier: typeID, visibility: .ownProcess) { completion in
            completion(text.data(using: .utf8), nil)
            return nil
        }
        return provider
    }

    /// Returns true if the providers carried a Harbor item (and handles the move).
    static func handle(_ providers: [NSItemProvider], toDock dockID: UUID, near targetID: UUID?) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(typeID) }) else { return false }
        _ = provider.loadDataRepresentation(forTypeIdentifier: typeID) { data, _ in
            guard let data = data, let text = String(data: data, encoding: .utf8) else { return }
            // v1.2 widgets hook: a widget dragged out of the gallery.
            if text.hasPrefix(WidgetDrag.prefix) {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        _ = WidgetDrag.drop(text, toDock: dockID, near: targetID)
                    }
                }
                return
            }
            guard let id = UUID(uuidString: text) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    DockActions.moveItem(id, toDock: dockID, near: targetID)
                }
            }
        }
        return true
    }
}

extension DockDrag {
    /// Dropping a Harbor tile on the Trash tile removes it from its dock.
    static func handleRemove(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(typeID) }) else { return false }
        _ = provider.loadDataRepresentation(forTypeIdentifier: typeID) { data, _ in
            guard let data = data, let text = String(data: data, encoding: .utf8), let id = UUID(uuidString: text) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let store = HarborStore.shared
                    var docks = store.state.docks
                    for i in docks.indices {
                        docks[i].items.removeAll { $0.id == id && $0.kind != .trash }
                    }
                    store.state.docks = docks
                    NSSound(named: NSSound.Name("Pop"))?.play()
                }
            }
        }
        return true
    }
}

extension DockActions {
    /// Moves an item within a dock or between docks. Moving right lands after the target, otherwise before.
    static func moveItem(_ id: UUID, toDock dockID: UUID, near targetID: UUID?) {
        if targetID == id { return }
        let store = HarborStore.shared
        var docks = store.state.docks
        guard let src = docks.firstIndex(where: { $0.items.contains { $0.id == id } }),
              let srcIndex = docks[src].items.firstIndex(where: { $0.id == id }),
              let dst = docks.firstIndex(where: { $0.id == dockID }) else { return }
        let originalTarget = targetID.flatMap { t in docks[dst].items.firstIndex { $0.id == t } }
        let item = docks[src].items.remove(at: srcIndex)
        if let t = targetID, let ti = docks[dst].items.firstIndex(where: { $0.id == t }) {
            let movingRight = src == dst && (originalTarget ?? 0) > srcIndex
            docks[dst].items.insert(item, at: movingRight ? ti + 1 : ti)
        } else {
            docks[dst].items.append(item)
        }
        store.state.docks = docks
    }
}

/// Grid of a folder's contents, newest first.
struct FolderStackView: View {
    let path: String
    @State private var entries: [URL] = []

    private let columns = Array(repeating: GridItem(.fixed(78), spacing: 8), count: 4)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(nsImage: IconCache.icon(forPath: path)).resizable().frame(width: 18, height: 18)
                Text(FileManager.default.displayName(atPath: path)).font(.headline)
                Spacer()
                Button("Open in Finder") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: path))
                    PopoverController.shared.close()
                }
                .controlSize(.small)
            }
            .padding(12)
            Divider()
            if entries.isEmpty {
                Spacer()
                Text("This folder is empty").foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(entries, id: \.self) { url in
                            FileCell(url: url)
                        }
                    }
                    .padding(12)
                }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        let url = URL(fileURLWithPath: path)
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey]
        let list = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys,
                                                                   options: [.skipsHiddenFiles])) ?? []
        let dated = list.map { u -> (URL, Date) in
            let values = try? u.resourceValues(forKeys: Set(keys))
            return (u, values?.addedToDirectoryDate ?? values?.contentModificationDate ?? .distantPast)
        }
        entries = dated.sorted { $0.1 > $1.1 }.prefix(80).map { $0.0 }
    }
}

struct FileCell: View {
    let url: URL

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: IconCache.icon(forPath: url.path))
                .resizable()
                .frame(width: 44, height: 44)
            Text(url.lastPathComponent)
                .font(.system(size: 10))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 74)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            NSWorkspace.shared.open(url)
            PopoverController.shared.close()
        }
        .onDrag {
            NSItemProvider(contentsOf: url) ?? NSItemProvider()
        }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.path, forType: .string)
            }
        }
    }
}

/// Popover for an app group tile.
struct AppGroupView: View {
    let item: DockItem
    private let columns = Array(repeating: GridItem(.fixed(70), spacing: 8), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.title.isEmpty ? "App Group" : item.title).font(.headline)
            if item.children.isEmpty {
                Text("Add apps to this group in Harbor Settings › Docks.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(item.children) { child in
                        VStack(spacing: 4) {
                            Image(nsImage: IconCache.icon(forPath: child.path))
                                .resizable()
                                .frame(width: 44, height: 44)
                            Text(child.displayName)
                                .font(.system(size: 10))
                                .lineLimit(1)
                                .frame(width: 66)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            DockActions.openApp(child)
                            PopoverController.shared.close()
                        }
                    }
                }
            }
        }
        .padding(14)
    }
}
