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
                    }
                }
                field("Description") {
                    TextField("Description", text: $bookmark.summary, axis: .vertical)
                        .lineLimit(1...6)
                        .textFieldStyle(.roundedBorder)
                }
                field("Collection") {
                    CollectionPicker(title: "", selection: $bookmark.collectionID)
                        .labelsHidden()
                }
                field("Tags") {
                    TagEditor(tags: $bookmark.tags)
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

    private func commitURL() {
        if let u = URLNormalizer.normalizedInput(urlDraft), u != bookmark.url {
            bookmark.url = u
            store.update(bookmark.id) { b in
                b.linkStatus = .unknown
                b.faviconURL = nil
            }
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
                    Button("Open All") { app.open(items) }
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
