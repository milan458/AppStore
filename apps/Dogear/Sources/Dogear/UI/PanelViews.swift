import AppKit
import Combine
import SwiftUI

// MARK: - Quick Save panel

struct QuickSaveView: View {
    @ObservedObject var model: QuickSaveModel
    @EnvironmentObject var store: LibraryStore
    var onSave: () -> Void
    var onCancel: () -> Void
    @FocusState private var focus: Field?

    enum Field { case url, title, tags, note }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let p = model.problem {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(p).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                if p.contains("Automation") {
                    Button("Open Automation Settings") { BrowserBridge.openAutomationSettings() }
                        .buttonStyle(.link)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text("Link").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    TextField("https://", text: $model.url)
                        .textFieldStyle(.roundedBorder)
                        .focused($focus, equals: .url)
                        .onSubmit { onSave() }
                }
                GridRow {
                    Text("Title").foregroundStyle(.secondary)
                    TextField("Fetched automatically", text: $model.title)
                        .textFieldStyle(.roundedBorder)
                        .focused($focus, equals: .title)
                        .onSubmit { onSave() }
                }
                GridRow {
                    Text("Collection").foregroundStyle(.secondary)
                    CollectionPicker(title: "", selection: $model.collectionID)
                        .labelsHidden()
                }
                GridRow(alignment: .top) {
                    Text("Tags").foregroundStyle(.secondary).padding(.top, 4)
                    TagEditor(tags: $model.tags, placeholder: "Type a tag and press Return")
                }
                GridRow(alignment: .top) {
                    Text("Note").foregroundStyle(.secondary).padding(.top, 4)
                    TextField("Optional note", text: $model.note, axis: .vertical)
                        .lineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                        .focused($focus, equals: .note)
                }
                GridRow {
                    Color.clear.frame(width: 1, height: 1)
                    HStack(spacing: 16) {
                        Toggle("Read later", isOn: $model.readLater)
                        Toggle("Pin", isOn: $model.pinned)
                    }
                    .toggleStyle(.checkbox)
                }
            }
            Spacer(minLength: 0)
            HStack {
                if model.existingID != nil {
                    Label("Already saved — this updates it", systemImage: "checkmark.seal")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(model.existingID == nil ? "Save" : "Update", action: onSave)
                    .keyboardShortcut(.defaultAction)
                    .disabled(URLNormalizer.normalizedInput(model.url) == nil)
            }
        }
        .padding(18)
        .padding(.top, 4)
        .frame(width: 520)
        .frame(minHeight: 380)
        .onAppear {
            focus = model.url.isEmpty ? .url : .tags
        }
        .onChange(of: model.focusToken) { _, _ in
            // The panel is reused: focus again each time it is shown (after it became key).
            DispatchQueue.main.async {
                focus = model.url.isEmpty ? .url : .tags
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.12))
                if let img = model.previewImage {
                    RemoteImage(url: img) { Color.clear }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else if let icon = model.previewIcon {
                    RemoteImage(url: icon, contentMode: .fit) { Image(systemName: "bookmark").foregroundStyle(.secondary) }
                        .padding(10)
                } else {
                    Image(systemName: "bookmark.fill").font(.title2).foregroundStyle(.tint)
                }
            }
            .frame(width: 84, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title.isEmpty ? (model.url.isEmpty ? "Save a link" : model.url) : model.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(model.source.map { "From \($0)" } ?? "Paste or type a link")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

// MARK: - Launcher

struct LauncherView: View {
    @ObservedObject var model: LauncherModel
    @EnvironmentObject var store: LibraryStore
    var onOpen: (Bookmark) -> Void
    var onClose: () -> Void
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                TextField("Search bookmarks", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 22, weight: .regular))
                    .focused($searchFocused)
                Text("⌘1–9")
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            Divider()
            if model.results.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Image(systemName: "bookmark.slash").font(.largeTitle).foregroundStyle(.tertiary)
                    Text(store.live.isEmpty ? "No bookmarks yet" : "No matches").foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(model.results.enumerated()), id: \.element.id) { index, b in
                                LauncherRow(bookmark: b, index: index, selected: index == model.selectedIndex)
                                    .id(b.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture(count: 2) { onOpen(b) }
                                    .onTapGesture { model.selectedIndex = index }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: model.selectedIndex) { _, newValue in
                        if model.results.indices.contains(newValue) {
                            proxy.scrollTo(model.results[newValue].id)
                        }
                    }
                }
            }
            Divider()
            HStack(spacing: 14) {
                hint("↩", "Open")
                hint("⌥↩", "Open in background")
                hint("⌘↩", "Show in Savelark")
                hint("⇧↩", "Reader")
                hint("⌘C", "Copy link")
                hint("⇧⌘C", "Copy Markdown")
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(width: 640, height: 440)
        .onAppear { searchFocused = true }
        .onChange(of: model.focusToken) { _, _ in
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(key).font(.caption.monospaced().weight(.semibold))
            Text(label)
        }
    }
}

struct LauncherRow: View {
    @EnvironmentObject var store: LibraryStore
    let bookmark: Bookmark
    let index: Int
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            FaviconView(bookmark: bookmark, size: 22)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    if bookmark.isPinned {
                        Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange)
                    }
                    Text(bookmark.displayTitle).lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text(bookmark.host).lineLimit(1)
                    if let c = store.collection(bookmark.collectionID) {
                        Text("· " + c.name).lineLimit(1)
                    }
                    if !bookmark.tags.isEmpty {
                        Text(bookmark.tags.prefix(3).map { "#" + $0 }.joined(separator: " ")).lineLimit(1)
                    }
                }
                .font(.caption)
                .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
            }
            Spacer()
            if index < 9 {
                Text("⌘\(index + 1)")
                    .font(.caption.monospaced())
                    .foregroundStyle(selected ? Color.white.opacity(0.8) : Color.secondary.opacity(0.6))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .foregroundStyle(selected ? Color.white : Color.primary)
        .background(selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 7))
    }
}

// MARK: - Menu bar popover

struct MenuBarView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @State private var tab: BrowserTab?
    @State private var query = ""
    @State private var savedID: UUID?
    @State private var collectionID: UUID?
    @State private var hostWindow: NSWindow?

    private var items: [Bookmark] {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            let pinned = store.live.filter { $0.isPinned }.sorted { $0.displayTitle < $1.displayTitle }
            let recent = SortOrder.newest.sort(store.live.filter { !$0.isPinned })
            return Array((pinned + recent).prefix(14))
        }
        return Array(store.search(query, in: store.live).prefix(20))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Savelark").font(.headline)
                Spacer()
                Button {
                    app.showMain()
                } label: {
                    Image(systemName: "macwindow")
                }
                .buttonStyle(.borderless)
                .help("Open Savelark")
                Button {
                    app.showSettings()
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("Settings")
            }

            currentTabCard
            Button { app.saveSession() } label: { Label("Save All Tabs as Session…", systemImage: "macwindow.on.rectangle") }
                .buttonStyle(.borderless)
                .font(.callout)

            TextField("Search", text: $query)
                .textFieldStyle(.roundedBorder)

            ScrollView {
                VStack(spacing: 1) {
                    ForEach(items) { b in
                        MenuBarRow(bookmark: b)
                    }
                    if items.isEmpty {
                        Text(store.live.isEmpty ? "Saved links appear here." : "No matches")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 20)
                    }
                }
            }
            .frame(height: 260)

            Divider()
            HStack {
                Button("Launcher") { app.toggleLauncher() }
                Button("Add from Clipboard") { app.addFromClipboard() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(12)
        .frame(width: 340)
        .background(WindowReader { hostWindow = $0 })
        .onAppear { refresh() }
        // v1.1: a MenuBarExtra window keeps its view alive, so onAppear runs only once. Refresh whenever the
        // popover's window becomes key (each time it opens).
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if let w = note.object as? NSWindow, w === hostWindow { refresh() }
        }
    }

    private func refresh() {
        tab = app.captureForMenuBar()
        savedID = nil
        query = ""
        if let s = UserDefaults.standard.string(forKey: Prefs.lastImportFolderID), let id = UUID(uuidString: s), store.collection(id) != nil {
            collectionID = id
        }
    }

    @ViewBuilder
    private var currentTabCard: some View {
        if let t = tab {
            let existing = store.existing(urlKey: URLNormalizer.key(t.url))
            VStack(alignment: .leading, spacing: 6) {
                Text("Current tab in \(t.browserName)").font(.caption).foregroundStyle(.secondary)
                Text(t.title.isEmpty ? t.url : t.title).font(.callout.weight(.medium)).lineLimit(2)
                HStack {
                    CollectionPicker(title: "", selection: $collectionID)
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(maxWidth: 150)
                    Spacer()
                    if existing != nil || savedID != nil {
                        Label("Saved", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.callout)
                    } else {
                        Button("More…") {
                            app.quickSave.show(url: t.url, title: t.title, source: t.browserName, problem: nil)
                        }
                        .controlSize(.small)
                        Button("Save") {
                            guard app.canSave() else { return }
                            UserDefaults.standard.set(collectionID?.uuidString ?? "", forKey: Prefs.lastImportFolderID)
                            let r = store.add(url: t.url, title: t.title, collectionID: collectionID,
                                              readLater: UserDefaults.standard.bool(forKey: Prefs.defaultReadLater))
                            savedID = r.bookmark.id
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(10)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        } else {
            Button {
                app.quickSaveFromBrowser()
            } label: {
                Label("Save a link…", systemImage: "plus.circle")
            }
        }
    }
}

struct MenuBarRow: View {
    @EnvironmentObject var app: AppState
    let bookmark: Bookmark
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            FaviconView(bookmark: bookmark, size: 16)
            Text(bookmark.displayTitle).lineLimit(1)
            Spacer()
            if bookmark.isPinned {
                Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(hover ? Color.accentColor.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { app.open([bookmark]) }
        .help(bookmark.url)
        .contextMenu {
            Button("Open") { app.open([bookmark]) }
            Button("Copy Link") { BrowserBridge.copyLinks([bookmark], markdown: false) }
            Button("Copy as Markdown") { BrowserBridge.copyLinks([bookmark], markdown: true) }
            Button("Show in Savelark") { app.reveal(bookmark.id) }
        }
    }
}

/// Reports the NSWindow that hosts a SwiftUI view.
struct WindowReader: NSViewRepresentable {
    var onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let v = WindowReaderView()
        v.onWindow = onWindow
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class WindowReaderView: NSView {
        var onWindow: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let w = window
            DispatchQueue.main.async { [weak self] in self?.onWindow?(w) }
        }
    }
}
