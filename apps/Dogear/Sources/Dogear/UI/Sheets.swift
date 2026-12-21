import AppKit
import SwiftUI

struct NewBookmarkSheet: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    let initialURL: String

    @State private var url = ""
    @State private var title = ""
    @State private var note = ""
    @State private var tags: [String] = []
    @State private var collectionID: UUID?
    @State private var readLater = false
    @State private var pinned = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New Bookmark").font(.title2.weight(.semibold))
            Form {
                TextField("Link", text: $url, prompt: Text("https://example.com"))
                TextField("Title", text: $title, prompt: Text("Fetched automatically"))
                CollectionPicker(selection: $collectionID)
                LabeledContent("Tags") {
                    TagEditor(tags: $tags)
                }
                TextField("Note", text: $note, axis: .vertical)
                    .lineLimit(2...5)
                Toggle("Read later", isOn: $readLater)
                Toggle("Pin", isOn: $pinned)
            }
            .formStyle(.grouped)
            if let m = message {
                Text(m).font(.callout).foregroundStyle(.orange)
            }
            HStack {
                Text("Tip: paste several links at once with ⇧⌘V.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(URLNormalizer.normalizedInput(url) == nil)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear {
            url = initialURL
            collectionID = app.currentCollectionID()
            readLater = app.ui.sidebar == .readLater || UserDefaults.standard.bool(forKey: Prefs.defaultReadLater)
            pinned = app.ui.sidebar == .pinned
            if case .tag(let t) = app.ui.sidebar { tags = [t] }
        }
    }

    private func save() {
        guard let u = URLNormalizer.normalizedInput(url) else { return }
        let r = store.add(url: u, title: title, note: note, tags: tags, collectionID: collectionID, pinned: pinned, readLater: readLater)
        if !r.isNew {
            message = "That link is already saved as “\(r.bookmark.displayTitle)”."
            app.ui.selection = [r.bookmark.id]
            return
        }
        app.ui.selection = [r.bookmark.id]
        dismiss()
    }
}

struct CollectionEditorSheet: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState
    @Environment(\.dismiss) private var dismiss
    let request: CollectionEditorRequest

    @State private var name = ""
    @State private var symbol = "folder"
    @State private var color: PaletteColor = .blue
    @State private var parentID: UUID?
    @State private var openWith = ""

    private let symbolColumns = Array(repeating: GridItem(.fixed(30), spacing: 6), count: 10)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 26))
                    .foregroundStyle(color.color)
                    .frame(width: 44, height: 44)
                    .background(color.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                TextField("Collection name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .font(.title3)
            }
            Picker("Inside", selection: $parentID) {
                Text("Top level").tag(UUID?.none)
                Divider()
                ForEach(validParents, id: \.collection.id) { entry in
                    Text(String(repeating: "    ", count: entry.depth) + entry.collection.name)
                        .tag(UUID?.some(entry.collection.id))
                }
            }
            BrowserTargetPicker(title: "Open links in", selection: $openWith)
                .help("Links in this collection (and its sub-collections) open in this browser or browser profile")
            Text("Color").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(PaletteColor.allCases) { c in
                    Circle()
                        .fill(c.color)
                        .frame(width: 20, height: 20)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(c == color ? 0.8 : 0), lineWidth: 2).padding(-3))
                        .onTapGesture { color = c }
                        .help(c.title)
                }
            }
            Text("Icon").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: symbolColumns, spacing: 6) {
                ForEach(collectionSymbols, id: \.self) { s in
                    Image(systemName: s)
                        .frame(width: 30, height: 30)
                        .background(s == symbol ? color.color.opacity(0.25) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                        .onTapGesture { symbol = s }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(request.id == nil ? "Create" : "Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear {
            parentID = request.parentID
            if let id = request.id, let c = store.collection(id) {
                name = c.name
                symbol = c.symbol
                color = c.color
                parentID = c.parentID
                openWith = c.openWith ?? ""
            }
        }
    }

    private var validParents: [(collection: BookmarkCollection, depth: Int)] {
        guard let id = request.id else { return store.flatCollections }
        let excluded = store.descendantIDs(of: id)
        return store.flatCollections.filter { !excluded.contains($0.collection.id) }
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if let id = request.id {
            let rule = openWith.isEmpty ? nil : openWith
            store.updateCollection(id) { c in
                c.name = n
                c.symbol = symbol
                c.color = color
                c.openWith = rule
            }
            if store.collection(id)?.parentID != parentID {
                store.moveCollection(id, under: parentID)
            }
        } else {
            let c = store.addCollection(name: n, parentID: parentID, symbol: symbol, color: color)
            if !openWith.isEmpty {
                let rule = openWith
                store.updateCollection(c.id, undo: nil) { $0.openWith = rule }
            }
            ui.sidebar = .collection(c.id)
        }
        dismiss()
    }
}

struct FilterEditorSheet: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState
    @Environment(\.dismiss) private var dismiss
    let filter: SavedFilter
    @State private var name = ""
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(store.filter(filter.id) == nil ? "Save Search" : "Edit Saved Search").font(.title2.weight(.semibold))
            Form {
                TextField("Name", text: $name)
                TextField("Query", text: $query)
                Text("\(store.search(query, in: store.live).count) bookmarks match right now.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            Text("Examples: `#swift is:later`, `site:github.com -#archived`, `\"design system\" in:work`")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    let n = name.trimmingCharacters(in: .whitespaces)
                    if store.filter(filter.id) != nil {
                        store.updateFilter(filter.id, name: n, query: query)
                    } else {
                        let f = store.addFilter(name: n, query: query)
                        ui.searchText = ""
                        ui.sidebar = .filter(f.id)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || query.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear {
            name = filter.name
            query = filter.query
        }
    }
}

struct SearchHelpView: View {
    @Environment(\.dismiss) private var dismiss

    private let rows: [(String, String)] = [
        ("swift ui", "Every word must match the title, link, description, note or tags (fuzzy on titles)"),
        ("\"exact phrase\"", "Match the phrase exactly"),
        ("-word", "Exclude bookmarks containing the word"),
        ("#tag", "Has the tag (also matches nested tags like tag/sub)"),
        ("-#tag", "Doesn’t have the tag"),
        ("site:github.com", "From this website"),
        ("in:work", "In a collection whose name contains “work”"),
        ("is:pinned", "Pinned bookmarks"),
        ("is:later", "Marked read later"),
        ("is:broken", "Flagged by the link checker"),
        ("is:untagged", "Bookmarks without tags"),
        ("has:note", "Bookmarks with a note"),
        ("text:word", "The saved page text contains the word (pages archived on this Mac)"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Search Syntax").font(.title2.weight(.semibold))
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(rows.indices, id: \.self) { i in
                    GridRow {
                        Text(rows[i].0).font(.body.monospaced()).foregroundStyle(.tint)
                        Text(rows[i].1).foregroundStyle(.secondary)
                    }
                }
            }
            Text("Combine them freely: `#recipes site:nytimes.com -#tried`. Save any search to the sidebar with Save Search….")
                .font(.callout)
            Text("Plain words also search the text of saved pages, ranked below title and tag matches. Turn this off in Settings › Reading.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 560)
    }
}

// MARK: - Duplicates

struct DuplicatesView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState

    var body: some View {
        let groups = store.duplicateGroups()
        if groups.isEmpty {
            EmptyStateView(symbol: "checkmark.seal", title: "No duplicates",
                           message: "Links count as duplicates when they match after ignoring http/https, www, trailing slashes, #anchors and tracking parameters like utm_source.")
        } else {
            VStack(spacing: 0) {
                HStack {
                    Text("\(groups.count) links are saved more than once. Merging keeps the oldest copy, adds the others’ tags and notes to it, and moves the rest to the Trash.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Merge All") {
                        for g in groups { store.mergeDuplicates(g) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(14)
                Divider()
                List {
                    ForEach(groups.map { DuplicateGroup(items: $0) }) { dg in
                        let group = dg.items
                        Section {
                            ForEach(Array(group.enumerated()), id: \.element.id) { index, b in
                                HStack(spacing: 10) {
                                    FaviconView(bookmark: b, size: 18)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(b.displayTitle).lineLimit(1)
                                        Text(b.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Text(store.collection(b.collectionID)?.name ?? "Unsorted")
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text(b.createdAt.shortDescription)
                                        .font(.caption).foregroundStyle(.secondary)
                                    if index == 0 {
                                        Text("Keep").font(.caption.weight(.semibold)).foregroundStyle(.green)
                                    }
                                }
                                .contextMenu {
                                    Button("Open") { app.open([b]) }
                                    Button("Show in Collection") { app.reveal(b.id) }
                                    Button("Move to Trash", role: .destructive) { store.trash([b.id]) }
                                }
                            }
                        } header: {
                            HStack {
                                Text(URLNormalizer.key(group[0].url)).lineLimit(1)
                                Spacer()
                                Button("Merge") { store.mergeDuplicates(group) }
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
    }
}

struct DuplicateGroup: Identifiable {
    var items: [Bookmark]
    var id: UUID { items[0].id }
}
