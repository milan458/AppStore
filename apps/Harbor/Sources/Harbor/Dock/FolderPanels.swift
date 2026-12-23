import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Panels of folder tiles and app groups. v1.8: Quick Look, a full file menu, and drops on what's inside.

/// Grid of a folder's contents, newest first.
struct FolderStackView: View {
    let path: String
    @State private var entries: [URL] = []
    @State private var hovered: URL?
    @State private var targeted = false
    @FocusState private var focused: Bool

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
                            FileCell(url: url, hovered: hovered == url, onHover: { inside in
                                if inside { hovered = url } else if hovered == url { hovered = nil }
                            }, onQuickLook: { quickLook(url) }, onChange: load)
                        }
                    }
                    .padding(12)
                }
                Divider()
                Text("Space or the eye shows a preview · right-click for more")
                    .font(.caption2).foregroundStyle(.secondary)
                    .padding(.top, 6)
                    .padding(.bottom, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.accentColor.opacity(targeted ? 0.12 : 0))
        .contentShape(Rectangle())
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.space) {
            guard let url = hovered ?? entries.first else { return .ignored }
            quickLook(url)
            return .handled
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $targeted) { providers in
            DropLoader.loadFileURLs(providers) { urls in
                DockActions.copy(urls: urls, into: path)
                load()
            }
            return true
        }
        .onAppear {
            load()
            focused = true
        }
    }

    private func quickLook(_ url: URL) {
        let list = entries
        PopoverController.shared.close()
        QuickLook.shared.show(list, index: list.firstIndex(of: url) ?? 0)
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
    let hovered: Bool
    let onHover: (Bool) -> Void
    let onQuickLook: () -> Void
    let onChange: () -> Void
    @State private var targeted = false

    private var isApp: Bool { url.pathExtension.lowercased() == "app" }
    private var isFolder: Bool { !isApp && url.hasDirectoryPath }

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: IconCache.icon(forPath: url.path))
                .resizable()
                .frame(width: 44, height: 44)
                .scaleEffect(targeted ? 1.12 : 1)
                .overlay(alignment: .topTrailing) {
                    if hovered && !isApp {
                        Button(action: onQuickLook) {
                            Image(systemName: "eye.circle.fill").symbolRenderingMode(.palette)
                                .foregroundStyle(Color.white, Color.black.opacity(0.65))
                                .font(.system(size: 16))
                        }
                        .buttonStyle(.plain)
                        .help("Quick Look")
                        .offset(x: 7, y: -5)
                    }
                }
            Text(url.lastPathComponent)
                .font(.system(size: 10))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 74)
        }
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(targeted ? Color.accentColor.opacity(0.3) : Color.primary.opacity(hovered ? 0.07 : 0)))
        .contentShape(Rectangle())
        .onHover(perform: onHover)
        .animation(HarborTheme.press, value: targeted)
        .onTapGesture {
            NSWorkspace.shared.open(url)
            PopoverController.shared.close()
        }
        .onDrag {
            NSItemProvider(contentsOf: url) ?? NSItemProvider()
        }
        .modifier(DropOnFile(active: isApp || isFolder, targeted: $targeted) { urls in
            if isApp {
                DockActions.open(urls: urls, withApp: DockItem.app(url: url))
            } else {
                DockActions.copy(urls: urls, into: url.path)
            }
            PopoverController.shared.close()
        })
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Quick Look", action: onQuickLook)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Divider()
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([url as NSURL])
            }
            Button("Copy Name") { Clipboard.copy(url.lastPathComponent) }
            Button("Copy Path") { Clipboard.copy(url.path) }
            Button("Add to Shelf") { ShelfStore.shared.add([url]) }
            Divider()
            Button("Move to Trash") {
                DockActions.moveToTrash([url])
                onChange()
            }
        }
    }
}

/// Only apps and folders take drops; other files leave them to the panel around them.
private struct DropOnFile: ViewModifier {
    let active: Bool
    @Binding var targeted: Bool
    let action: ([URL]) -> Void

    func body(content: Content) -> some View {
        if active {
            content.onDrop(of: [UTType.fileURL], isTargeted: $targeted) { providers in
                DropLoader.loadFileURLs(providers, completion: action)
                return true
            }
        } else {
            content
        }
    }
}

/// Panel of an app group. With `files`, it asks which app should open them.
struct AppGroupView: View {
    let item: DockItem
    var files: [URL] = []
    private let columns = Array(repeating: GridItem(.fixed(74), spacing: 8), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(files.isEmpty ? (item.title.isEmpty ? "App Group" : item.title) : AppCell.prompt(files))
                .font(.headline).lineLimit(1).truncationMode(.middle)
            if item.children.isEmpty {
                Text("Drop apps on this group, or add them in LagoonDock Settings › Docks.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(item.children) { child in
                        AppCell(item: child, name: child.displayName, files: files)
                    }
                }
            }
        }
        .padding(14)
    }
}
