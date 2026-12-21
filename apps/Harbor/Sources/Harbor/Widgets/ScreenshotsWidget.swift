import AppKit
import SwiftUI
import Quartz
import ImageIO
import CoreServices

struct ScreenshotEntry: Identifiable, Equatable {
    let id: String
    let url: URL
    let created: Date
    var isMovie: Bool { ["mov", "mp4"].contains(url.pathExtension.lowercased()) }
}

/// Lists recent screenshots and screen recordings from the folder macOS saves them to.
@MainActor
final class ScreenshotsService: ObservableObject {
    static let shared = ScreenshotsService()

    @Published private(set) var entries: [ScreenshotEntry] = []
    @Published private(set) var accessDenied = false
    @Published private(set) var thumbnails: [String: NSImage] = [:]
    private var timer: Timer?
    private var loading = false

    /// `defaults read com.apple.screencapture location`, or the Desktop.
    var folder: URL {
        CFPreferencesAppSynchronize("com.apple.screencapture" as CFString)
        if let value = CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString) as? String,
           !value.isEmpty {
            let path = (value as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Desktop")
    }

    var isDesktop: Bool {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.standardizedFileURL.path
        return folder.standardizedFileURL.path == desktop
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 10, repeats: true) { _ in
            MainActor.assumeIsolated {
                if HarborStore.shared.hasWidget(.screenshots) {
                    ScreenshotsService.shared.reload()
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if HarborStore.shared.hasWidget(.screenshots) { reload() }
    }

    func reload() {
        guard !loading else { return }
        loading = true
        let dir = folder
        let onlyScreenshots = isDesktop
        let limit = max(6, HarborStore.shared.widgets.screenshotsCount)
        DispatchQueue.global(qos: .utility).async {
            var denied = false
            var list: [ScreenshotEntry] = []
            let keys: [URLResourceKey] = [.creationDateKey, .isRegularFileKey]
            let types = Set(["png", "jpg", "jpeg", "heic", "tiff", "tif", "pdf", "gif", "mov", "mp4"])
            do {
                let urls = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
                for url in urls where types.contains(url.pathExtension.lowercased()) {
                    let values = try? url.resourceValues(forKeys: Set(keys))
                    guard values?.isRegularFile ?? true else { continue }
                    // On the Desktop, keep only real screen captures; in a dedicated folder, keep everything.
                    if onlyScreenshots && !ScreenshotsService.isScreenCapture(url) { continue }
                    list.append(ScreenshotEntry(id: url.path, url: url, created: values?.creationDate ?? .distantPast))
                }
            } catch {
                denied = true
            }
            let sorted = Array(list.sorted { $0.created > $1.created }.prefix(limit))
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let service = ScreenshotsService.shared
                    service.loading = false
                    service.accessDenied = denied
                    if service.entries != sorted {
                        service.entries = sorted
                        service.loadThumbnails()
                    }
                }
            }
        }
    }

    /// Spotlight marks screen captures with kMDItemIsScreenCapture; the file-name check covers
    /// folders Spotlight doesn't index yet.
    nonisolated static func isScreenCapture(_ url: URL) -> Bool {
        if let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
           let value = MDItemCopyAttribute(item, "kMDItemIsScreenCapture" as CFString) {
            if let number = value as? NSNumber, number.boolValue { return true }
        }
        let name = url.lastPathComponent.lowercased()
        let prefixes = ["screenshot", "screen shot", "screen recording", "bildschirmfoto", "capture d", "captura de pantalla",
                        "istantanea", "schermafbeelding", "skärmavbild", "スクリーンショット", "截屏", "屏幕快照"]
        return prefixes.contains { name.hasPrefix($0) }
    }

    private func loadThumbnails() {
        let wanted = entries.filter { thumbnails[$0.id] == nil }
        let keep = Set(entries.map { $0.id })
        thumbnails = thumbnails.filter { keep.contains($0.key) }
        guard !wanted.isEmpty else { return }
        let items = wanted.map { ($0.id, $0.url, $0.isMovie) }
        DispatchQueue.global(qos: .utility).async {
            var made: [(String, CGImage)] = []
            for (id, url, isMovie) in items where !isMovie {
                if let image = ScreenshotsService.thumbnail(url, maxPixel: 360) {
                    made.append((id, image))
                }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let service = ScreenshotsService.shared
                    var next = service.thumbnails
                    for (id, cg) in made {
                        next[id] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                    }
                    service.thumbnails = next
                }
            }
        }
    }

    nonisolated static func thumbnail(_ url: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    func image(for entry: ScreenshotEntry) -> NSImage {
        thumbnails[entry.id] ?? IconCache.icon(forPath: entry.url.path)
    }

    func copyImage(_ entry: ScreenshotEntry) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if !entry.isMovie, let image = NSImage(contentsOf: entry.url) {
            pb.writeObjects([image])
        } else {
            pb.writeObjects([entry.url as NSURL])
        }
        ClipboardStore.shared.ignoreNextChange()
    }

    func trash(_ entry: ScreenshotEntry) {
        DockActions.moveToTrash([entry.url])
        entries.removeAll { $0.id == entry.id }
        reload()
    }

    func openScreenshotApp() {
        let candidates = ["/System/Applications/Utilities/Screenshot.app", "/Applications/Utilities/Screenshot.app"]
        if let path = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: config, completionHandler: nil)
        }
    }
}

/// Shows files in the system Quick Look panel (space-bar preview), with arrow-key browsing.
@MainActor
final class QuickLook: NSObject, QLPreviewPanelDataSource {
    static let shared = QuickLook()
    private var urls: [URL] = []

    func show(_ urls: [URL], index: Int) {
        guard !urls.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        self.urls = urls
        NSApp.activate()
        panel.dataSource = self
        panel.reloadData()
        panel.currentPreviewItemIndex = max(0, min(index, urls.count - 1))
        panel.makeKeyAndOrderFront(nil)
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { urls.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        MainActor.assumeIsolated {
            guard index >= 0 && index < urls.count else { return nil }
            return urls[index] as NSURL
        }
    }
}

struct ScreenshotsTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var service = ScreenshotsService.shared

    var body: some View {
        HStack(spacing: 6) {
            if let first = service.entries.first, service.thumbnails[first.id] != nil {
                Image(nsImage: service.image(for: first))
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: tile * 0.78, height: tile * 0.78)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
            } else {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: tile * 0.36, weight: .semibold))
                    .frame(width: tile * 0.8, height: tile * 0.8)
            }
            if wide {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Screenshots").font(.system(size: tile * 0.15, weight: .semibold))
                    if let first = service.entries.first {
                        Text(first.created.formatted(.relative(presentation: .named)))
                            .font(.system(size: tile * 0.13)).opacity(0.85).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .onAppear { service.reload() }
    }
}

struct ScreenshotsDetail: View {
    @ObservedObject private var service = ScreenshotsService.shared
    private let columns = Array(repeating: GridItem(.fixed(112), spacing: 10), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .screenshots) {
                Button {
                    PopoverController.shared.close()
                    service.openScreenshotApp()
                } label: {
                    Image(systemName: "camera")
                }
                .help("Take a screenshot (opens the Screenshot app)")
                .controlSize(.small)
                Button("Open Folder") {
                    NSWorkspace.shared.open(service.folder)
                    PopoverController.shared.close()
                }
                .controlSize(.small)
            }
            if service.accessDenied {
                VStack(spacing: 8) {
                    Text("Harbor can't read your screenshot folder.").font(.headline)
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
                VStack(spacing: 6) {
                    Image(systemName: "camera.viewfinder").font(.system(size: 30)).foregroundStyle(.secondary)
                    Text("No screenshots yet").foregroundStyle(.secondary)
                    Text("Press ⇧⌘4 to take one. Harbor watches \(service.folder.lastPathComponent).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(Array(service.entries.enumerated()), id: \.element.id) { index, entry in
                            ScreenshotCell(entry: entry, index: index)
                        }
                    }
                }
                Text("Click to Quick Look · double-click to open · drag into any app")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .onAppear { service.reload() }
    }
}

struct ScreenshotCell: View {
    let entry: ScreenshotEntry
    let index: Int
    @ObservedObject private var service = ScreenshotsService.shared

    var body: some View {
        VStack(spacing: 3) {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: service.image(for: entry))
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 112, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
                if entry.isMovie {
                    Image(systemName: "video.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(4)
                        .background(Circle().fill(.black.opacity(0.55)))
                        .padding(4)
                }
            }
            Text(entry.created.formatted(date: .abbreviated, time: .shortened))
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            NSWorkspace.shared.open(entry.url)
            PopoverController.shared.close()
        }
        .onTapGesture {
            let urls = service.entries.map { $0.url }
            PopoverController.shared.close()
            QuickLook.shared.show(urls, index: index)
        }
        .onDrag { NSItemProvider(contentsOf: entry.url) ?? NSItemProvider() }
        .contextMenu {
            Button("Quick Look") {
                PopoverController.shared.close()
                QuickLook.shared.show(service.entries.map { $0.url }, index: index)
            }
            Button("Open") { NSWorkspace.shared.open(entry.url) }
            Button(entry.isMovie ? "Copy File" : "Copy Image") { service.copyImage(entry) }
            Button("Copy Path") { Clipboard.copy(entry.url.path) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
            Button("Add to Shelf") { ShelfStore.shared.add([entry.url]) }
            Divider()
            Button("Move to Trash") { service.trash(entry) }
        }
    }
}
