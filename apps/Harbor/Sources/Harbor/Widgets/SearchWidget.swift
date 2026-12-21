import AppKit
import SwiftUI

/// Spotlight search via NSMetadataQuery, with installed apps listed first.
@MainActor
final class SpotlightSearch: ObservableObject {
    static let shared = SpotlightSearch()

    @Published private(set) var apps: [URL] = []
    @Published private(set) var files: [URL] = []
    @Published private(set) var searching = false

    private var query: NSMetadataQuery?
    private var observer: NSObjectProtocol?
    private var installedApps: [URL] = []

    private func loadApps() {
        guard installedApps.isEmpty else { return }
        let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                    (NSHomeDirectory() as NSString).appendingPathComponent("Applications")]
        var result: [URL] = []
        for dir in dirs {
            let urls = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            result.append(contentsOf: urls.filter { $0.pathExtension == "app" })
        }
        installedApps = result
    }

    func search(_ text: String) {
        stop()
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else {
            apps = []
            files = []
            return
        }
        loadApps()
        let lower = q.lowercased()
        apps = installedApps
            .filter { $0.deletingPathExtension().lastPathComponent.lowercased().contains(lower) }
            .sorted { a, b in
                let an = a.deletingPathExtension().lastPathComponent.lowercased().hasPrefix(lower)
                let bn = b.deletingPathExtension().lastPathComponent.lowercased().hasPrefix(lower)
                if an != bn { return an }
                return a.lastPathComponent < b.lastPathComponent
            }
            .prefix(6)
            .map { $0 }

        let mdq = NSMetadataQuery()
        mdq.predicate = NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemDisplayNameKey, "*\(q)*")
        mdq.searchScopes = [NSMetadataQueryUserHomeScope]
        mdq.sortDescriptors = [NSSortDescriptor(key: "kMDItemLastUsedDate", ascending: false)]
        observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: mdq, queue: .main) { _ in
            MainActor.assumeIsolated {
                SpotlightSearch.shared.collect()
            }
        }
        query = mdq
        searching = true
        mdq.start()
    }

    private func collect() {
        guard let q = query else { return }
        q.disableUpdates()
        var urls: [URL] = []
        let count = min(q.resultCount, 60)
        for i in 0..<count {
            if let item = q.result(at: i) as? NSMetadataItem,
               let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
               !path.contains("/Library/"), !path.hasSuffix(".app") {
                urls.append(URL(fileURLWithPath: path))
            }
            if urls.count >= 30 { break }
        }
        files = urls
        searching = false
        stop()
    }

    func stop() {
        query?.stop()
        query = nil
        if let observer = observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
    }
}

struct SearchTile: View {
    let wide: Bool
    let tile: CGFloat

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass").font(.system(size: tile * 0.32, weight: .semibold))
            if wide {
                Text("Search").font(.system(size: tile * 0.17, weight: .semibold))
                Spacer(minLength: 0)
            }
        }
    }
}

struct SearchDetail: View {
    @ObservedObject private var search = SpotlightSearch.shared
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .search) {
                if search.searching { ProgressView().controlSize(.small) }
            }
            TextField("Search apps and files", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(openFirst)
                .onChange(of: text) { _, value in search.search(value) }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if !search.apps.isEmpty {
                        Text("Applications").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(search.apps, id: \.self) { url in row(url) }
                    }
                    if !search.files.isEmpty {
                        Text("Files").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
                        ForEach(search.files, id: \.self) { url in row(url) }
                    }
                    if text.isEmpty {
                        Text("Type to search with Spotlight. Return opens the first result.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if search.apps.isEmpty && search.files.isEmpty && !search.searching {
                        Text("No results").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(14)
        .onAppear { focused = true }
    }

    private func row(_ url: URL) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: IconCache.icon(forPath: url.path)).resizable().frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text(url.pathExtension == "app" ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent)
                    .font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.04)))
        .contentShape(Rectangle())
        .onTapGesture {
            NSWorkspace.shared.open(url)
            PopoverController.shared.close()
        }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Add to Shelf") { ShelfStore.shared.add([url]) }
        }
    }

    private func openFirst() {
        if let first = search.apps.first ?? search.files.first {
            NSWorkspace.shared.open(first)
            PopoverController.shared.close()
        }
    }
}
