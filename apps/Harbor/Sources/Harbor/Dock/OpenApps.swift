import AppKit
import ApplicationServices
import SwiftUI

// v1.8: running apps as one folder in the dock, Quit All, and minimised windows as tiles.

extension DisplayItem {
    static let openAppsID = "harbor.open-apps"
    private static let openAppsItemID = UUID(uuidString: "00000000-0000-0000-0000-00000000AD01") ?? UUID()

    /// The one tile that holds every running app.
    static func openAppsTile() -> DisplayItem {
        var item = DockItem(kind: .openApps)
        item.id = openAppsItemID
        return DisplayItem(id: openAppsID, item: item, isRunningExtra: true, isPlaceholder: false)
    }
}

extension DockActions {
    /// Finder can't be quit for good, and LagoonDock is not in the list.
    static var quittableApps: [NSRunningApplication] {
        RunningAppsMonitor.shared.apps.filter { $0.bundleIdentifier != "com.apple.finder" }
    }

    static func quitAll() {
        let apps = quittableApps
        guard !apps.isEmpty else { return }
        let names = apps.compactMap { $0.localizedName }.joined(separator: ", ")
        guard Prompt.confirm(title: apps.count == 1 ? "Quit 1 app?" : "Quit all \(apps.count) apps?",
                             message: "\(names)\n\nApps with unsaved work will ask you first.", confirm: "Quit All") else { return }
        for app in apps { app.terminate() }
    }
}

/// Icons of the running apps in one tile.
struct OpenAppsTileIcon: View {
    @ObservedObject private var running = RunningAppsMonitor.shared

    var body: some View {
        IconStack(paths: running.apps.compactMap { $0.bundleURL?.path })
    }
}

/// Up to four small icons on a plate (app groups and the running-apps folder).
struct IconStack: View {
    let paths: [String]

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let icon = side * 0.36
            let gap = side * 0.04
            let shown = Array(paths.prefix(4))
            ZStack {
                RoundedRectangle(cornerRadius: side * 0.24, style: .continuous).fill(Color.primary.opacity(0.12))
                RoundedRectangle(cornerRadius: side * 0.24, style: .continuous).strokeBorder(Color.primary.opacity(0.16))
                VStack(alignment: .leading, spacing: gap) {
                    ForEach([0, 2], id: \.self) { row in
                        HStack(spacing: gap) {
                            ForEach(row..<(row + 2), id: \.self) { i in
                                if i < shown.count {
                                    Image(nsImage: IconCache.icon(forPath: shown[i])).resizable().interpolation(.high)
                                        .frame(width: icon, height: icon)
                                } else {
                                    Color.clear.frame(width: icon, height: icon)
                                }
                            }
                        }
                    }
                }
            }
            .frame(width: side, height: side)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .padding(2)
    }
}

/// The panel of the running-apps folder.
struct OpenAppsView: View {
    /// Files dropped on the folder, waiting for an app.
    var files: [URL] = []
    @ObservedObject private var running = RunningAppsMonitor.shared
    private let columns = Array(repeating: GridItem(.fixed(74), spacing: 8), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(files.isEmpty ? "Running Apps" : AppCell.prompt(files)).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                if files.isEmpty {
                    Button("Quit All…") { DockActions.quitAll() }
                        .controlSize(.small)
                        .disabled(DockActions.quittableApps.isEmpty)
                }
            }
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(running.apps, id: \.processIdentifier) { app in
                        if let url = app.bundleURL {
                            AppCell(item: DockItem.app(url: url), name: app.localizedName ?? "App", files: files,
                                    running: app)
                        }
                    }
                }
            }
        }
        .padding(14)
    }
}

/// An app inside a panel: click to open, drop files on it to open them with it.
struct AppCell: View {
    let item: DockItem
    let name: String
    var files: [URL] = []
    var running: NSRunningApplication? = nil
    @State private var hover = false
    @State private var targeted = false

    static func prompt(_ files: [URL]) -> String {
        files.count == 1 ? "Open “\(files[0].lastPathComponent)” with" : "Open \(files.count) files with"
    }

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: IconCache.icon(forPath: item.path)).resizable().interpolation(.high)
                .frame(width: 44, height: 44)
                .scaleEffect(targeted ? 1.12 : 1)
                .opacity(running?.isHidden == true ? 0.5 : 1)
                .overlay(alignment: .topTrailing) {
                    if hover, files.isEmpty, let app = running, app.bundleIdentifier != "com.apple.finder" {
                        Button { app.terminate() } label: {
                            Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette)
                                .foregroundStyle(Color.white, Color.black.opacity(0.65))
                                .font(.system(size: 15))
                        }
                        .buttonStyle(.plain)
                        .help("Quit \(name)")
                        .offset(x: 5, y: -5)
                    }
                }
            Text(name).font(.system(size: 10)).lineLimit(1).frame(width: 70)
        }
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(targeted ? Color.accentColor.opacity(0.3) : Color.primary.opacity(hover ? 0.08 : 0)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .animation(HarborTheme.press, value: targeted)
        .onTapGesture {
            if files.isEmpty { DockActions.openApp(item) } else { DockActions.open(urls: files, withApp: item) }
            PopoverController.shared.close()
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            DropLoader.loadFileURLs(providers) { urls in
                DockActions.open(urls: urls, withApp: item)
                PopoverController.shared.close()
            }
            return true
        }
        .contextMenu {
            Button(running == nil ? "Open" : "Show") { DockActions.openApp(item) }
            if let app = running {
                Button("Hide") { app.hide() }
                if app.bundleIdentifier != "com.apple.finder" { Button("Quit") { app.terminate() } }
            }
            Divider()
            Button("Show in Finder") { DockActions.revealInFinder(item.path) }
        }
    }
}

// MARK: - Minimised windows

/// Windows sitting in the macOS Dock, found through Accessibility.
@MainActor
final class MinimizedWindows: ObservableObject {
    static let shared = MinimizedWindows()

    struct Entry: Equatable {
        let pid: pid_t
        let title: String
        let frame: CGRect
        let display: DisplayItem
    }

    @Published private(set) var entries: [Entry] = []
    private var busy = false

    /// Called once a second while a dock shows minimised windows. Asking every app can be slow,
    /// so it happens off the main thread.
    func refresh() {
        #if DEBUG
        if debugFixed { return }
        #endif
        guard WindowAX.isTrusted else {
            if !entries.isEmpty { entries = [] }
            return
        }
        guard !busy else { return }
        busy = true
        let apps = RunningAppsMonitor.shared.apps.map { (pid: $0.processIdentifier, path: $0.bundleURL?.path ?? "", name: $0.localizedName ?? "App") }
        DispatchQueue.global(qos: .utility).async {
            var found: [(pid: pid_t, path: String, name: String, title: String, frame: CGRect)] = []
            for app in apps {
                for w in WindowAX.windows(pid: app.pid) where WindowAX.bool(w, kAXMinimizedAttribute) {
                    found.append((app.pid, app.path, app.name, WindowAX.string(w, kAXTitleAttribute), WindowAX.frame(w)))
                }
            }
            let result = found
            DispatchQueue.main.async {
                MainActor.assumeIsolated { MinimizedWindows.shared.apply(result) }
            }
        }
    }

    private func apply(_ found: [(pid: pid_t, path: String, name: String, title: String, frame: CGRect)]) {
        busy = false
        var old = entries
        var fresh: [Entry] = []
        for f in found {
            // Keep the tile (and its identity) of a window that was already there.
            if let i = old.firstIndex(where: { $0.pid == f.pid && $0.title == f.title && $0.frame == f.frame }) {
                fresh.append(old.remove(at: i))
                continue
            }
            var item = DockItem(kind: .window)
            item.path = f.path
            item.title = f.title.isEmpty ? f.name : f.title
            let display = DisplayItem(id: "window-" + item.id.uuidString, item: item, isRunningExtra: true, isPlaceholder: false)
            fresh.append(Entry(pid: f.pid, title: f.title, frame: f.frame, display: display))
        }
        // Keep the order they were minimised in: known ones first, new ones at the end.
        let known = entries.filter { e in fresh.contains { $0.display.id == e.display.id } }
        let added = fresh.filter { e in !known.contains { $0.display.id == e.display.id } }
        let next = known + added
        if next != entries { entries = next }
    }

    private func entry(_ id: String) -> Entry? { entries.first { $0.display.id == id } }

    func restore(_ id: String) {
        guard let e = entry(id) else { return }
        WindowAX.focus(pid: e.pid, title: e.title, frame: e.frame)
        entries.removeAll { $0.display.id == id }
    }

    func close(_ id: String) {
        guard let e = entry(id) else { return }
        WindowAX.close(pid: e.pid, title: e.title, frame: e.frame)
        refresh()
    }

    #if DEBUG
    /// Sample windows for the snapshot run; an empty list goes back to real ones.
    private var debugFixed = false
    func debugSet(_ list: [Entry]) {
        debugFixed = !list.isEmpty
        entries = list
    }
    #endif
}

/// A minimised window: a small window with its app's icon in the corner. macOS gives no picture
/// of a window once it is minimised.
struct MinimizedWindowIcon: View {
    let item: DockItem

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let shape = RoundedRectangle(cornerRadius: w * 0.1, style: .continuous)
            ZStack(alignment: .bottomTrailing) {
                VStack(spacing: 0) {
                    HStack(spacing: w * 0.035) {
                        ForEach(0..<3, id: \.self) { _ in Circle().fill(Color.black.opacity(0.28)).frame(width: w * 0.055, height: w * 0.055) }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, w * 0.07)
                    .frame(height: h * 0.17)
                    .background(Color.black.opacity(0.08))
                    VStack(alignment: .leading, spacing: h * 0.055) {
                        ForEach([0.75, 0.9, 0.5], id: \.self) { f in
                            Capsule().fill(Color.black.opacity(0.13)).frame(width: w * 0.62 * f, height: h * 0.045)
                        }
                    }
                    .padding(w * 0.07)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .background(Color(white: 0.95))
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.black.opacity(0.18), lineWidth: 0.5))
                .frame(width: w * 0.88, height: h * 0.7)
                .frame(width: w, height: h)
                Image(nsImage: IconCache.icon(forPath: item.path)).resizable().interpolation(.high)
                    .frame(width: w * 0.46, height: h * 0.46)
                    .offset(x: w * 0.02, y: h * 0.0)
            }
        }
    }
}
