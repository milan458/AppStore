import AppKit
import SwiftUI

/// A read-only view of one bookmark from Dogear's library (only the fields Harbor shows).
struct DogearBookmark: Decodable, Identifiable, Equatable {
    var id: UUID
    var url: String
    var title: String
    var isPinned: Bool
    var createdAt: Date
    var modifiedAt: Date
    var lastOpenedAt: Date?
    var trashedAt: Date?
    var deleted: Bool

    enum CodingKeys: String, CodingKey {
        case id, url, title, isPinned, createdAt, modifiedAt, lastOpenedAt, trashedAt, deleted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        url = c.value(.url, "")
        title = c.value(.title, "")
        isPinned = c.value(.isPinned, false)
        createdAt = c.value(.createdAt, Date.distantPast)
        modifiedAt = c.value(.modifiedAt, Date.distantPast)
        lastOpenedAt = c.value(.lastOpenedAt, Date?.none)
        trashedAt = c.value(.trashedAt, Date?.none)
        deleted = c.value(.deleted, false)
    }

    var isLive: Bool { !deleted && trashedAt == nil && !url.isEmpty }

    var host: String {
        guard let h = URL(string: url)?.host else { return url }
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? host : t
    }
}

/// Dogear's library document; bookmarks that fail to decode are skipped, not fatal.
struct DogearLibrary: Decodable {
    var bookmarks: [DogearBookmark] = []

    enum CodingKeys: String, CodingKey { case bookmarks }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var list: [DogearBookmark] = []
        if var array = try? c.nestedUnkeyedContainer(forKey: .bookmarks) {
            while !array.isAtEnd {
                if let b = try? array.decode(DogearBookmark.self) {
                    list.append(b)
                } else if (try? array.decode(SkipValue.self)) == nil {
                    break // Not an object: stop rather than loop on the same element.
                }
            }
        }
        bookmarks = list
    }
}

/// One Mac's file in Dogear's sync folder: library-<deviceID>.json.
struct DogearSyncFile: Decodable {
    var library: DogearLibrary
}

private struct SkipValue: Decodable {}

/// Reads Dogear's bookmarks: first this Mac's own library, otherwise the newest copies in its sync folder.
/// Never writes anything; Dogear stays the only owner of its data.
@MainActor
final class BookmarksService: ObservableObject {
    static let shared = BookmarksService()

    nonisolated static let dogearBundleID = "com.inertiaprojects.dogear"

    @Published private(set) var bookmarks: [DogearBookmark] = []
    @Published private(set) var source = ""
    @Published private(set) var found = false
    private var timer: Timer?
    private var lastStamp = ""
    private var loading = false

    var dogearAppURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: BookmarksService.dogearBundleID)
    }

    var pinned: [DogearBookmark] {
        bookmarks.filter { $0.isPinned }.sorted { $0.modifiedAt > $1.modifiedAt }
    }

    var recent: [DogearBookmark] {
        Array(bookmarks.sorted { ($0.lastOpenedAt ?? $0.createdAt) > ($1.lastOpenedAt ?? $1.createdAt) }.prefix(30))
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated {
                if HarborStore.shared.hasWidget(.bookmarks) {
                    BookmarksService.shared.reload()
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if HarborStore.shared.hasWidget(.bookmarks) { reload() }
    }

    nonisolated static var localLibraryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent(dogearBundleID, isDirectory: true).appendingPathComponent("library.json")
    }

    /// The sync folder Dogear uses: its own setting, else iCloud Drive/Dogear.
    nonisolated static var syncFolderURL: URL {
        if let custom = CFPreferencesCopyAppValue("sync.folder" as CFString, dogearBundleID as CFString) as? String, !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/Dogear", isDirectory: true)
    }

    func reload() {
        guard !loading else { return }
        loading = true
        let previousStamp = lastStamp
        DispatchQueue.global(qos: .utility).async {
            let result = BookmarksService.read(skipIfStamp: previousStamp)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let service = BookmarksService.shared
                    service.loading = false
                    guard let result = result else { return }
                    service.lastStamp = result.stamp
                    service.found = result.found
                    service.source = result.source
                    if service.bookmarks != result.bookmarks { service.bookmarks = result.bookmarks }
                }
            }
        }
    }

    private struct ReadResult {
        var bookmarks: [DogearBookmark]
        var source: String
        var found: Bool
        var stamp: String
    }

    /// Returns nil when nothing changed since `skipIfStamp` (file modification dates).
    nonisolated private static func read(skipIfStamp: String) -> ReadResult? {
        let fm = FileManager.default
        let decoder = JSONDecoder() // Dogear uses the default (reference-date) date encoding.

        let local = localLibraryURL
        if fm.fileExists(atPath: local.path) {
            let stamp = "local:" + modStamp(local)
            if stamp == skipIfStamp { return nil }
            if let data = try? Data(contentsOf: local), let lib = try? decoder.decode(DogearLibrary.self, from: data) {
                return ReadResult(bookmarks: lib.bookmarks.filter { $0.isLive }, source: "Dogear on this Mac", found: true, stamp: stamp)
            }
        }

        // Dogear isn't set up on this Mac: merge the per-Mac files in the sync folder (newest edit wins).
        let folder = syncFolderURL
        let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("library-") && $0.pathExtension == "json" }
        if files.isEmpty {
            let stamp = "none"
            if stamp == skipIfStamp { return nil }
            return ReadResult(bookmarks: [], source: "", found: false, stamp: stamp)
        }
        let stamp = "sync:" + files.map { $0.lastPathComponent + modStamp($0) }.sorted().joined(separator: ",")
        if stamp == skipIfStamp { return nil }
        var merged: [UUID: DogearBookmark] = [:]
        for file in files {
            guard let data = try? Data(contentsOf: file), let sync = try? decoder.decode(DogearSyncFile.self, from: data) else { continue }
            for b in sync.library.bookmarks {
                if let existing = merged[b.id], existing.modifiedAt >= b.modifiedAt { continue }
                merged[b.id] = b
            }
        }
        return ReadResult(bookmarks: merged.values.filter { $0.isLive }, source: "Dogear sync folder", found: true, stamp: stamp)
    }

    nonisolated private static func modStamp(_ url: URL) -> String {
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        return String(date.timeIntervalSince1970)
    }

    func open(_ bookmark: DogearBookmark) {
        var text = bookmark.url.trimmingCharacters(in: .whitespaces)
        if !text.contains("://") { text = "https://" + text }
        if let url = URL(string: text) {
            NSWorkspace.shared.open(url)
        }
    }

    func openDogear() {
        guard let url = dogearAppURL else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
    }
}

struct BookmarksTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var service = BookmarksService.shared

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "bookmark.fill")
                .font(.system(size: tile * 0.34, weight: .semibold))
                .frame(width: tile * 0.8, height: tile * 0.8)
            if wide {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Bookmarks").font(.system(size: tile * 0.15, weight: .semibold))
                    Text(service.found ? "\(service.pinned.count) pinned" : "Dogear")
                        .font(.system(size: tile * 0.13)).opacity(0.85).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .onAppear { service.reload() }
    }
}

struct BookmarksDetail: View {
    @ObservedObject private var service = BookmarksService.shared
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .bookmarks) {
                if service.dogearAppURL != nil {
                    Button("Open Dogear") {
                        PopoverController.shared.close()
                        service.openDogear()
                    }
                    .controlSize(.small)
                }
            }
            if !service.found {
                VStack(spacing: 8) {
                    Image(systemName: "bookmark.slash").font(.system(size: 30)).foregroundStyle(.secondary)
                    Text("No Dogear library found").font(.headline)
                    Text("This widget shows pinned and recent bookmarks from Dogear, the bookmark manager by Inertia Projects. Save a bookmark in Dogear and it appears here.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TextField("Search bookmarks", text: $query)
                    .textFieldStyle(.roundedBorder)
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        if !query.isEmpty {
                            let q = query.lowercased()
                            let hits = service.bookmarks.filter {
                                $0.displayTitle.lowercased().contains(q) || $0.url.lowercased().contains(q)
                            }
                            if hits.isEmpty {
                                Text("No matches").font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(hits.prefix(50)) { BookmarkRowView(bookmark: $0) }
                        } else {
                            if !service.pinned.isEmpty {
                                sectionTitle("Pinned")
                                ForEach(service.pinned) { BookmarkRowView(bookmark: $0) }
                            }
                            sectionTitle("Recent")
                            if service.recent.isEmpty {
                                Text("No bookmarks yet").font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(service.recent) { BookmarkRowView(bookmark: $0) }
                        }
                    }
                }
                Text("From \(service.source) · read-only").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .onAppear { service.reload() }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 4)
    }
}

struct BookmarkRowView: View {
    let bookmark: DogearBookmark
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            let host = bookmark.host
            let hue = Double(host.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 360 }) / 360
            Text(String(host.prefix(1)).uppercased())
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(hue: hue, saturation: 0.55, brightness: 0.75)))
            VStack(alignment: .leading, spacing: 1) {
                Text(bookmark.displayTitle).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(host).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if bookmark.isPinned {
                Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.secondary)
            }
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 7).fill(hovering ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.03)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            BookmarksService.shared.open(bookmark)
            PopoverController.shared.close()
        }
        .help(bookmark.url)
        .contextMenu {
            Button("Open") { BookmarksService.shared.open(bookmark) }
            Button("Copy Link") { Clipboard.copy(bookmark.url) }
            Button("Copy as Markdown") { Clipboard.copy("[\(bookmark.displayTitle)](\(bookmark.url))") }
        }
    }
}
