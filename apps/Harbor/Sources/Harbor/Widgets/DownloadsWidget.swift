import AppKit
import SwiftUI

struct DownloadEntry: Identifiable, Equatable {
    let id: String
    let url: URL
    let added: Date
    let size: Int64
}

@MainActor
final class DownloadsService: ObservableObject {
    static let shared = DownloadsService()

    @Published private(set) var entries: [DownloadEntry] = []
    @Published private(set) var recentCount = 0
    @Published private(set) var accessDenied = false
    private var timer: Timer?

    var folder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 15, repeats: true) { _ in
            MainActor.assumeIsolated {
                if HarborStore.shared.hasWidget(.downloads) {
                    DownloadsService.shared.reload()
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func reload() {
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .creationDateKey, .fileSizeKey, .isDirectoryKey]
        let limit = max(5, HarborStore.shared.widgets.downloadsCount)
        let dir = folder
        DispatchQueue.global(qos: .utility).async {
            var denied = false
            var list: [DownloadEntry] = []
            do {
                let urls = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
                for url in urls {
                    let values = try? url.resourceValues(forKeys: Set(keys))
                    if url.pathExtension == "download" || url.pathExtension == "crdownload" || url.pathExtension == "part" { continue }
                    let added = values?.addedToDirectoryDate ?? values?.creationDate ?? .distantPast
                    list.append(DownloadEntry(id: url.path, url: url, added: added, size: Int64(values?.fileSize ?? 0)))
                }
            } catch {
                denied = true
            }
            let sorted = Array(list.sorted { $0.added > $1.added }.prefix(limit))
            let dayAgo = Date().addingTimeInterval(-86400)
            let recent = list.filter { $0.added > dayAgo }.count
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let service = DownloadsService.shared
                    service.accessDenied = denied
                    if service.entries != sorted { service.entries = sorted }
                    service.recentCount = recent
                }
            }
        }
    }
}

struct DownloadsTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var service = DownloadsService.shared

    var body: some View {
        HStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: tile * 0.36, weight: .semibold))
                    .frame(width: tile * 0.8, height: tile * 0.8)
                if service.recentCount > 0 {
                    Text("\(service.recentCount)")
                        .font(.system(size: tile * 0.14, weight: .bold))
                        .padding(.horizontal, 3)
                        .background(Capsule().fill(Color.red))
                }
            }
            if wide {
                Text(service.entries.first?.url.lastPathComponent ?? "Downloads")
                    .font(.system(size: tile * 0.14, weight: .semibold))
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
        }
        .onAppear { service.reload() }
    }
}

struct DownloadsDetail: View {
    @ObservedObject private var service = DownloadsService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .downloads) {
                Button("Open Folder") {
                    NSWorkspace.shared.open(service.folder)
                    PopoverController.shared.close()
                }
                .controlSize(.small)
            }
            if service.accessDenied {
                VStack(spacing: 8) {
                    Text("Harbor can't read your Downloads folder.").font(.headline)
                    Text("Allow it in System Settings › Privacy & Security › Files and Folders.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Open Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if service.entries.isEmpty {
                Text("No downloads yet").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(service.entries) { entry in
                            HStack(spacing: 8) {
                                Image(nsImage: IconCache.icon(forPath: entry.url.path)).resizable().frame(width: 28, height: 28)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(entry.url.lastPathComponent).lineLimit(1).font(.system(size: 12, weight: .medium))
                                    Text("\(entry.added.formatted(.relative(presentation: .named)))\(entry.size > 0 ? " · " + Format.bytes(Double(entry.size)) : "")")
                                        .font(.system(size: 10)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([entry.url])
                                } label: {
                                    Image(systemName: "magnifyingglass")
                                }
                                .buttonStyle(.borderless)
                                .help("Show in Finder")
                            }
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { NSWorkspace.shared.open(entry.url) }
                            .onDrag { NSItemProvider(contentsOf: entry.url) ?? NSItemProvider() }
                            .contextMenu {
                                Button("Open") { NSWorkspace.shared.open(entry.url) }
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
                                Button("Add to Shelf") { ShelfStore.shared.add([entry.url]) }
                                Button("Copy Path") { Clipboard.copy(entry.url.path) }
                                Divider()
                                Button("Move to Trash") {
                                    DockActions.moveToTrash([entry.url])
                                    service.reload()
                                }
                            }
                        }
                    }
                }
                Text("Double-click to open · drag a file out to use it").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .onAppear { service.reload() }
    }
}
