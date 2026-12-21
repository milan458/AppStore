import AppKit
import SwiftUI

/// What happens when tiles are clicked, dropped on, or used from the context menu.
@MainActor
enum DockActions {
    static func primaryClick(_ display: DisplayItem, controller: DockController?) {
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
            controller?.showPopover(WidgetDetailView(kind: kind), size: kind.popoverSize,
                                    forItem: display.id, activate: true)
        case .separator, .spacer:
            break
        }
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
