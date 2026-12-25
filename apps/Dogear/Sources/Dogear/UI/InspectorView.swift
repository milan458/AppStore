import AppKit
import SwiftUI

struct InspectorView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState

    var body: some View {
        let ids = Array(ui.selection)
        Group {
            if ids.count == 1, let binding = store.binding(for: ids[0]) {
                BookmarkInspector(bookmark: binding)
                    .id(ids[0])
            } else if ids.count > 1 {
                BulkInspector(ids: ids)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("Select a bookmark to see and edit its details.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct BookmarkInspector: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @Binding var bookmark: Bookmark
    @State private var urlDraft = ""
    @ObservedObject private var archive = PageArchive.shared
    @ObservedObject private var ai = AIAssistant.shared
    @ObservedObject private var watcher = PageWatcher.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Color.clear
                    .aspectRatio(1.91, contentMode: .fit)
                    .overlay {
                        RemoteImage(url: bookmark.imageURL) {
                            ZStack {
                                Color.secondary.opacity(0.08)
                                FaviconView(bookmark: bookmark, size: 40)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                HStack(spacing: 8) {
                    Button {
                        app.open([bookmark])
                    } label: {
                        Label("Open", systemImage: "safari")
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        app.openReader(bookmark.id)
                    } label: {
                        Image(systemName: "doc.text.magnifyingglass")
                    }
                    .help("Open in Reader (⇧⌘R)")
                    Button {
                        Listener.shared.listen(to: bookmark)
                    } label: {
                        Image(systemName: "headphones")
                    }
                    .help("Listen (⌥⌘L)")
                    Button {
                        BrowserBridge.copyLinks([bookmark], markdown: false)
                        Toast.show("Link copied")
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .help("Copy link")
                    Button {
                        app.metadata.enqueue([bookmark.id], front: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Refresh title, description and preview")
                    Spacer()
                    Toggle(isOn: $bookmark.isPinned) {
                        Image(systemName: bookmark.isPinned ? "pin.fill" : "pin")
                    }
                    .toggleStyle(.button)
                    .help("Pin")
                    Toggle(isOn: $bookmark.isReadLater) {
                        Image(systemName: "eyeglasses")
                    }
                    .toggleStyle(.button)
                    .help("Read later")
                }

                field("Title") {
                    TextField("Title", text: $bookmark.title, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                }
                field("Link") {
                    TextField("https://", text: $urlDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { commitURL() }
                        .onAppear { urlDraft = bookmark.url }
                        .onChange(of: bookmark.url) { _, newValue in urlDraft = newValue }
                    if bookmark.linkStatus == .broken {
                        Label("This page returned “not found” the last time it was checked. Fix the link above or delete the bookmark.",
                              systemImage: "bolt.horizontal.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.pink)
                        if archive.hasSavedCopy(bookmark.id) {
                            Button("Open Saved Copy") { app.openReader(bookmark.id, mode: .archive) }
                                .controlSize(.small)
                        }
                    }
                }
                field("Description") {
                    TextField("Description", text: $bookmark.summary, axis: .vertical)
                        .lineLimit(1...6)
                        .textFieldStyle(.roundedBorder)
                }
                aiSection
                field("Collection") {
                    CollectionPicker(title: "", selection: $bookmark.collectionID)
                        .labelsHidden()
                }
                field("Tags") {
                    TagEditor(tags: $bookmark.tags)
                    if let suggested = ai.suggestions[bookmark.id], !suggested.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles").foregroundStyle(.purple)
                            ForEach(suggested, id: \.self) { t in
                                Button("#" + t) {
                                    store.addTag(t, to: [bookmark.id])
                                    ai.suggestions[bookmark.id]?.removeAll { $0 == t }
                                }
                                .buttonStyle(.borderless)
                                .font(.caption)
                            }
                        }
                        .help("Suggested by the on-device model. Click to add.")
                    }
                }
                field("Note") {
                    TextEditor(text: $bookmark.note)
                        .font(.body)
                        .frame(minHeight: 90)
                        .scrollContentBackground(.hidden)
                        .padding(4)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.12)))
                }

                if !bookmark.isBook { savedPageSection }
                if PageWatcher.canWatch(bookmark) { watchSection }
                highlightsSection

                VStack(alignment: .leading, spacing: 4) {
                    info("Added", bookmark.createdAt.formatted(date: .abbreviated, time: .shortened))
                    if bookmark.modifiedAt > bookmark.createdAt.addingTimeInterval(1) {
                        info("Edited", bookmark.modifiedAt.relativeDescription)
                    }
                    info("Opened", bookmark.openCount == 0 ? "Never" : "\(bookmark.openCount)× · last \(bookmark.lastOpenedAt?.relativeDescription ?? "")")
                    if let checked = bookmark.lastCheckedAt {
                        info("Link check", "\(bookmark.linkStatus == .broken ? "Broken" : "OK") · \(checked.relativeDescription)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Button(role: .destructive) {
                    store.trash([bookmark.id])
                    app.ui.selection = []
                } label: {
                    Label("Move to Trash", systemImage: "trash")
                }
                .buttonStyle(.borderless)
            }
            .padding(14)
        }
    }

    // MARK: v1.1 sections

    @ViewBuilder
    private var aiSection: some View {
        if !bookmark.aiSummary.isEmpty || (AIAssistant.isSupported && UserDefaults.standard.bool(forKey: Prefs.aiEnabled)) {
            field("Summary") {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "sparkles").foregroundStyle(.purple).font(.caption)
                    if ai.running.contains(bookmark.id) {
                        ProgressView().controlSize(.small)
                        Text("Summarizing on this Mac…").font(.callout).foregroundStyle(.secondary)
                    } else if bookmark.aiSummary.isEmpty {
                        Text("No summary yet.").font(.callout).foregroundStyle(.secondary)
                    } else {
                        Text(bookmark.aiSummary)
                            .font(.callout)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if AIAssistant.isSupported && !ai.running.contains(bookmark.id) {
                        Button {
                            ai.run(bookmark.id, force: true)
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                        .help("Summarize and suggest tags with the on-device model")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var savedPageSection: some View {
        let id = bookmark.id
        let _ = archive.revision
        field("Saved Page") {
            HStack(spacing: 8) {
                if archive.isBusy(id) {
                    ProgressView().controlSize(.small)
                    Text("Saving a copy…").font(.callout).foregroundStyle(.secondary)
                } else if archive.hasSavedCopy(id) {
                    Image(systemName: archive.hasPDF(id) ? "doc.richtext" : "archivebox.fill").foregroundStyle(.secondary)
                    if let a = archive.article(id), a.isPDF {
                        Text(a.pageCount == 1 ? "PDF · 1 page" : "PDF · \(a.pageCount) pages").font(.callout).foregroundStyle(.secondary)
                    } else if let a = archive.article(id) {
                        Text("\(a.wordCount) words · \(a.readingMinutes) min").font(.callout).foregroundStyle(.secondary)
                    } else {
                        Text("Saved").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button("View") { app.openReader(id, mode: .archive) }
                        .controlSize(.small)
                } else {
                    Text("Not archived on this Mac").font(.callout).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Archive Now") { archive.enqueue([id], force: true) }
                        .controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    private var watchSection: some View {
        let id = bookmark.id
        field("Page Changes") {
            Picker("", selection: Binding<Int>(
                get: { watcher.states[id]?.interval.rawValue ?? 0 },
                set: { v in
                    if let i = WatchInterval(rawValue: v) { watcher.watch([id], interval: i) } else { watcher.stop(id) }
                }
            )) {
                Text("Don’t watch").tag(0)
                Divider()
                ForEach(WatchInterval.allCases) { i in Text("Check \(i.title.lowercased())").tag(i.rawValue) }
            }
            .labelsHidden()
            if let s = watcher.states[id] {
                HStack {
                    WatchStatusText(id: id, state: s).font(.caption)
                    Spacer(minLength: 0)
                    if !s.changes.isEmpty {
                        Button("What Changed") { app.ui.showingChanges = ChangesRequest(id: id) }.controlSize(.small)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var highlightsSection: some View {
        let list = store.highlights(for: bookmark.id)
        if !list.isEmpty {
            field("Highlights (\(list.count))") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(list.prefix(4)) { h in
                        HStack(alignment: .top, spacing: 6) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(HighlightRowColor.color(h.color))
                                .frame(width: 3)
                            Text(h.text).font(.callout).lineLimit(3)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { app.openReader(bookmark.id, highlight: h.id) }
                    }
                    HStack {
                        Button(list.count > 4 ? "Show All in Reader" : "Open in Reader") { app.openReader(bookmark.id) }
                        Button("Copy as Markdown") {
                            BrowserBridge.copyToPasteboard(HighlightExport.markdown(for: [(bookmark, list)]))
                            Toast.show("Highlights copied")
                        }
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private func commitURL() {
        if let u = URLNormalizer.normalizedInput(urlDraft), u != bookmark.url {
            bookmark.url = u
            store.update(bookmark.id) { b in
                b.linkStatus = .unknown
                b.faviconURL = nil
            }
            archive.remove(bookmark.id)
            archive.enqueue([bookmark.id])
            app.metadata.enqueue([bookmark.id], front: true)
        } else {
            urlDraft = bookmark.url
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func info(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label).frame(width: 72, alignment: .leading)
            Text(value)
        }
    }
}

struct BulkInspector: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState
    let ids: [UUID]
    @State private var newTags: [String] = []
    @State private var target: UUID?

    var body: some View {
        let items = ids.compactMap { store.bookmark($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("\(items.count) bookmarks selected")
                    .font(.headline)
                HStack {
                    Button("Open All") { app.openAll(items, from: "the selection") }
                    Button("Copy Links") { BrowserBridge.copyLinks(items, markdown: false) }
                }
                GroupBox("Move to collection") {
                    HStack {
                        CollectionPicker(title: "", selection: $target).labelsHidden()
                        Button("Move") { store.move(ids, to: target) }
                    }
                    .padding(4)
                }
                GroupBox("Add tags") {
                    VStack(alignment: .leading) {
                        TagEditor(tags: $newTags)
                        Button("Add to \(items.count) bookmarks") {
                            for t in newTags { store.addTag(t, to: ids) }
                            newTags = []
                        }
                        .disabled(newTags.isEmpty)
                    }
                    .padding(4)
                }
                GroupBox("Status") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Button("Pin") { store.setPinned(true, ids) }
                            Button("Unpin") { store.setPinned(false, ids) }
                        }
                        HStack {
                            Button("Read Later") { store.setReadLater(true, ids) }
                            Button("Mark as Read") { store.setReadLater(false, ids) }
                        }
                        Button("Refresh Previews") { app.metadata.enqueue(ids, front: true) }
                    }
                    .padding(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button(role: .destructive) {
                    if ui.sidebar == .trash { store.deletePermanently(ids) } else { store.trash(ids) }
                    ui.selection = []
                } label: {
                    Label(ui.sidebar == .trash ? "Delete Permanently" : "Move to Trash", systemImage: "trash")
                }
            }
            .padding(14)
        }
    }
}
