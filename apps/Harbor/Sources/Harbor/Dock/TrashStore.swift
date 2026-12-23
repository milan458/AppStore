import AppKit
import SwiftUI

// v1.8: the Trash tile shows whether the Trash is full, and opens a panel to put things back,
// delete them, or empty it.

/// Where each file in the Trash came from, read from the records Finder keeps in `.DS_Store`.
enum TrashRecords {
    struct Origin: Equatable {
        /// The folder it was in, relative to the volume ("Users/me/Desktop/").
        var folder = ""
        /// Its name before it was trashed (Finder renames duplicates).
        var name = ""
    }

    /// Records are: name length (UInt32), the name in UTF-16, a four-letter code, "ustr",
    /// a text length and the text, all big-endian. `ptbL` is the folder and `ptbN` the name.
    static func parse(_ data: Data) -> [String: Origin] {
        let b = [UInt8](data)
        var result: [String: Origin] = [:]
        guard b.count > 24 else { return result }
        var i = 8
        while i + 12 <= b.count {
            guard b[i] == 0x70, b[i + 1] == 0x74, b[i + 2] == 0x62, b[i + 3] == 0x4C || b[i + 3] == 0x4E,
                  b[i + 4] == 0x75, b[i + 5] == 0x73, b[i + 6] == 0x74, b[i + 7] == 0x72 else {
                i += 1
                continue
            }
            let isFolder = b[i + 3] == 0x4C
            let length = number(b, i + 8)
            guard length > 0, length < 4096, i + 12 + length * 2 <= b.count, let file = nameBefore(b, i) else {
                i += 1
                continue
            }
            let value = text(b, i + 12, length)
            var origin = result[file] ?? Origin()
            if isFolder { origin.folder = value } else { origin.name = value }
            result[file] = origin
            i += 12 + length * 2
        }
        return result.filter { !$0.value.folder.isEmpty }
    }

    private static func number(_ b: [UInt8], _ i: Int) -> Int {
        (Int(b[i]) << 24) | (Int(b[i + 1]) << 16) | (Int(b[i + 2]) << 8) | Int(b[i + 3])
    }

    private static func text(_ b: [UInt8], _ start: Int, _ length: Int) -> String {
        var units: [UInt16] = []
        units.reserveCapacity(length)
        for k in 0..<length {
            units.append((UInt16(b[start + k * 2]) << 8) | UInt16(b[start + k * 2 + 1]))
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// The file name that ends right before `end`: the one length whose prefix agrees with it.
    private static func nameBefore(_ b: [UInt8], _ end: Int) -> String? {
        for length in 1...255 {
            let start = end - length * 2
            if start < 4 { return nil }
            if number(b, start - 4) == length { return text(b, start, length) }
        }
        return nil
    }
}

struct TrashEntry: Identifiable, Equatable {
    let url: URL
    /// Where Put Back sends it, when that is known.
    let origin: URL?
    var id: String { url.path }
}

@MainActor
final class TrashStore: ObservableObject {
    static let shared = TrashStore()
    static let originsFile = "trash-origins.json"

    @Published private(set) var isFull = false
    @Published private(set) var entries: [TrashEntry] = []
    /// macOS only lets apps with Full Disk Access list the Trash.
    @Published private(set) var denied = false
    @Published var message = ""

    /// Files LagoonDock itself moved to the Trash, by the name they have there.
    private var ownOrigins: [String: String] = Persistence.load([String: String].self, from: TrashStore.originsFile) ?? [:]

    static var folder: URL {
        #if DEBUG
        if let path = ProcessInfo.processInfo.environment["HARBOR_TRASH_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        #endif
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".Trash", isDirectory: true)
    }

    /// Cheap enough for the once-a-second tick: a folder's link count is its number of items on
    /// APFS, and reading it needs no permission.
    func checkFull() {
        var info = stat()
        guard stat(TrashStore.folder.path, &info) == 0 else { return }
        var count = Int(info.st_nlink) - 2
        var other = stat()
        if stat(TrashStore.folder.appendingPathComponent(".DS_Store").path, &other) == 0 { count -= 1 }
        let full = count > 0
        if full != isFull { isFull = full }
    }

    func reload() {
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey]
        guard let list = try? FileManager.default.contentsOfDirectory(at: TrashStore.folder, includingPropertiesForKeys: keys, options: []) else {
            denied = true
            entries = []
            checkFull()
            return
        }
        denied = false
        let records = (try? Data(contentsOf: TrashStore.folder.appendingPathComponent(".DS_Store"))).map { TrashRecords.parse($0) } ?? [:]
        let dated = list.filter { $0.lastPathComponent != ".DS_Store" && $0.lastPathComponent != ".localized" }.map { url -> (URL, Date) in
            (url, (try? url.resourceValues(forKeys: Set(keys)))?.addedToDirectoryDate ?? Date.distantPast)
        }
        entries = dated.sorted { $0.1 > $1.1 }.map { pair in
            TrashEntry(url: pair.0, origin: origin(of: pair.0, records: records))
        }
        isFull = !entries.isEmpty
        // Forget files that have left the Trash, so a later one with the same name isn't mistaken for them.
        let names = Set(list.map { $0.lastPathComponent })
        ownOrigins = ownOrigins.filter { names.contains($0.key) }
    }

    private func origin(of url: URL, records: [String: TrashRecords.Origin]) -> URL? {
        let name = url.lastPathComponent
        guard let record = records[name] else { return ownOrigins[name].map { URL(fileURLWithPath: $0) } }
        let folder = record.folder.hasPrefix("/") ? record.folder : "/" + record.folder
        return URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent(record.name.isEmpty ? name : record.name)
    }

    // MARK: Actions

    /// Returns how many files could not be moved.
    @discardableResult
    func add(_ urls: [URL]) -> Int {
        var failed = 0
        for url in urls {
            var result: NSURL?
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: &result)
                if let name = result?.lastPathComponent { ownOrigins[name] = url.path }
            } catch {
                failed += 1
            }
        }
        Persistence.save(ownOrigins, to: TrashStore.originsFile)
        checkFull()
        return failed
    }

    /// Returns where it went.
    @discardableResult
    func putBack(_ entry: TrashEntry) -> URL? {
        guard let origin = entry.origin else { return nil }
        let files = FileManager.default
        let folder = origin.deletingLastPathComponent()
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = TrashStore.free(origin)
            try files.moveItem(at: entry.url, to: target)
            ownOrigins[entry.url.lastPathComponent] = nil
            Persistence.save(ownOrigins, to: TrashStore.originsFile)
            message = "Put “\(target.lastPathComponent)” back in \(files.displayName(atPath: folder.path))."
            reload()
            return target
        } catch {
            message = "Couldn't put it back: \(error.localizedDescription)"
            return nil
        }
    }

    /// The same path, or the first numbered one that is free. Nothing is ever overwritten.
    static func free(_ url: URL) -> URL {
        let files = FileManager.default
        guard files.fileExists(atPath: url.path) else { return url }
        let folder = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        var n = 2
        while true {
            let name = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            let candidate = folder.appendingPathComponent(name)
            if !files.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }

    func delete(_ entry: TrashEntry) {
        guard Prompt.confirm(title: "Delete “\(entry.url.lastPathComponent)” permanently?",
                             message: "It is removed right away. This can't be undone.", confirm: "Delete") else { return }
        do {
            try FileManager.default.removeItem(at: entry.url)
            message = ""
        } catch {
            message = "Couldn't delete it: \(error.localizedDescription)"
        }
        reload()
    }

    /// Finder does the emptying, so it also covers other disks and works without Full Disk Access.
    func empty() {
        let count = entries.count
        let what = denied || count == 0 ? "everything in the Trash" : (count == 1 ? "the item in the Trash" : "the \(count) items in the Trash")
        guard Prompt.confirm(title: "Empty the Trash?", message: "This permanently deletes \(what). It can't be undone.",
                             confirm: "Empty Trash") else { return }
        let script = """
        tell application "Finder"
            set oldWarning to warns before emptying of trash
            set warns before emptying of trash to false
            try
                empty trash
            on error message number code
                set warns before emptying of trash to oldWarning
                if code is not -128 then error message number code
            end try
            set warns before emptying of trash to oldWarning
        end tell
        """
        AppleScriptRunner.run(script) { _, error in
            let store = TrashStore.shared
            if let error = error {
                store.message = "Finder couldn't empty the Trash: \(error)"
            } else {
                store.message = ""
                store.ownOrigins = [:]
                Persistence.save(store.ownOrigins, to: TrashStore.originsFile)
            }
            store.reload()
        }
    }
}

// MARK: - Panel

struct TrashView: View {
    @ObservedObject private var store = TrashStore.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Trash").font(.headline)
                if !store.entries.isEmpty {
                    Text("\(store.entries.count)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Open in Finder") {
                    DockActions.openTrash()
                    PopoverController.shared.close()
                }
                Button("Empty Trash…") { store.empty() }
                    .disabled(!store.isFull && !store.denied)
            }
            .controlSize(.small)
            .padding(12)
            Divider()
            if store.denied {
                notice(symbol: "lock", title: "LagoonDock can't see inside the Trash",
                       text: "Turn on Full Disk Access for LagoonDock to list files here and put them back. Emptying the Trash works without it.") {
                    Button("Open Full Disk Access") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            } else if store.entries.isEmpty {
                notice(symbol: "trash", title: "The Trash is empty", text: "Drop files on the Trash in your dock to throw them away.") { EmptyView() }
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(store.entries) { TrashRow(entry: $0) }
                    }
                    .padding(8)
                }
            }
            if !store.message.isEmpty {
                Divider()
                Text(store.message).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
        }
        .onAppear {
            store.message = ""
            store.reload()
        }
    }

    private func notice<A: View>(symbol: String, title: String, text: String, @ViewBuilder action: () -> A) -> some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: symbol).font(.system(size: 26, weight: .light)).foregroundStyle(.secondary)
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            action()
            Spacer()
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity)
    }
}

private struct TrashRow: View {
    let entry: TrashEntry
    @ObservedObject private var store = TrashStore.shared
    @State private var hover = false

    private var place: String {
        guard let origin = entry.origin else { return "Original place unknown" }
        let folder = origin.deletingLastPathComponent().path
        return "From " + folder.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: IconCache.icon(forPath: entry.url.path)).resizable().frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.url.lastPathComponent).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text(place).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 6)
            if entry.origin != nil {
                Button("Put Back") { store.putBack(entry) }
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(hover ? 0.07 : 0)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onDrag { NSItemProvider(contentsOf: entry.url) ?? NSItemProvider() }
        .contextMenu {
            if entry.origin != nil { Button("Put Back") { store.putBack(entry) } }
            Button("Quick Look") {
                let urls = store.entries.map { $0.url }
                PopoverController.shared.close()
                QuickLook.shared.show(urls, index: urls.firstIndex(of: entry.url) ?? 0)
            }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
            Divider()
            Button("Delete Permanently…") { store.delete(entry) }
        }
    }
}
