import AppKit
import SwiftUI

// MARK: - Global highlights list (sidebar › Highlights)

/// Every highlight, grouped by bookmark, newest first (Readwise/GoodLinks-style review list).
struct HighlightsListView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    let query: String

    private var groups: [(Bookmark, [Highlight])] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        var order: [UUID] = []
        var byBookmark: [UUID: [Highlight]] = [:]
        for h in store.liveHighlights { // newest first
            guard let b = store.bookmark(h.bookmarkID), b.isLive else { continue }
            if !q.isEmpty {
                let hay = (h.text + " " + h.note + " " + b.displayTitle + " " + b.host).lowercased()
                if !q.split(separator: " ").allSatisfy({ hay.contains($0) }) { continue }
            }
            if byBookmark[h.bookmarkID] == nil { order.append(h.bookmarkID) }
            byBookmark[h.bookmarkID, default: []].append(h)
        }
        return order.compactMap { id in
            guard let b = store.bookmark(id) else { return nil }
            return (b, (byBookmark[id] ?? []).sorted { $0.createdAt < $1.createdAt })
        }
    }

    var body: some View {
        let list = groups
        if list.isEmpty {
            EmptyStateView(symbol: "highlighter",
                           title: query.isEmpty ? "No highlights yet" : "No matching highlights",
                           message: "Open a bookmark in the reader (⇧⌘R), select text and press ⇧⌘H to highlight it.")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(list.map { HighlightGroup(bookmark: $0.0, highlights: $0.1) }) { g in
                        HighlightGroupView(bookmark: g.bookmark, highlights: g.highlights)
                    }
                }
                .padding(18)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct HighlightGroup: Identifiable {
    var bookmark: Bookmark
    var highlights: [Highlight]
    var id: UUID { bookmark.id }
}

struct HighlightGroupView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    let bookmark: Bookmark
    let highlights: [Highlight]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FaviconView(bookmark: bookmark, size: 16)
                VStack(alignment: .leading, spacing: 0) {
                    Text(bookmark.displayTitle).font(.headline).lineLimit(1)
                    Text(bookmark.host).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !bookmark.isBook {
                    Button("Open in Reader") { app.openReader(bookmark.id) }
                        .buttonStyle(.borderless)
                }
                Menu {
                    Button("Copy as Markdown") {
                        BrowserBridge.copyToPasteboard(HighlightExport.markdown(for: [(bookmark, highlights)]))
                        Toast.show("Highlights copied")
                    }
                    Button("Export Markdown…") {
                        HighlightExport.save(HighlightExport.markdown(for: [(bookmark, highlights)]), suggestedName: bookmark.displayTitle)
                    }
                    Button("Show Bookmark") { app.reveal(bookmark.id) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            ForEach(highlights) { h in
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(HighlightRowColor.color(h.color))
                        .frame(width: 4)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(h.text)
                            .font(.body)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        if !h.note.isEmpty {
                            Text(h.note)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text([h.placeDescription, h.createdAt.relativeDescription].compactMap { $0 }.joined(separator: " · ")).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { app.openReader(bookmark.id, highlight: h.id) }
                .contextMenu {
                    if !bookmark.isBook { Button("Show in Reader") { app.openReader(bookmark.id, highlight: h.id) } }
                    Button("Copy Text") { BrowserBridge.copyToPasteboard(h.text) }
                    Menu("Color") {
                        ForEach(HighlightColor.allCases) { c in
                            Button(c.title) { store.updateHighlight(h.id) { $0.color = c } }
                        }
                    }
                    Divider()
                    Button("Delete Highlight", role: .destructive) { store.deleteHighlight(h.id) }
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

extension Highlight {
    /// "Page 3" for PDFs, or where it was in an imported book.
    var placeDescription: String? { location ?? page.map { "Page \($0 + 1)" } }
}

enum HighlightRowColor {
    static func color(_ c: HighlightColor) -> Color {
        switch c {
        case .yellow: return .yellow
        case .green: return .green
        case .blue: return .blue
        case .pink: return .pink
        case .purple: return .purple
        }
    }
}

// MARK: - Toolbar fallback

/// Shown above the content only when the window has no SwiftUI-bridged toolbar (see AppState.checkToolbar).
struct FallbackToolbar: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var ui: UIState

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search  #tag  site:  is:later  text:", text: $ui.searchText)
                    .textFieldStyle(.plain)
                if !ui.searchText.isEmpty {
                    Button {
                        ui.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.primary.opacity(0.12)))
            .frame(maxWidth: 360)
            Spacer()
            Picker("View", selection: $ui.viewMode) {
                ForEach(ViewMode.allCases) { mode in
                    Image(systemName: mode.symbol).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Menu {
                Picker("Sort By", selection: $ui.sortOrder) {
                    ForEach(SortOrder.allCases) { s in Text(s.title).tag(s) }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Button {
                app.newBookmark()
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(.borderless)
            Button {
                ui.showInspector.toggle()
            } label: {
                Image(systemName: "sidebar.right")
            }
            .buttonStyle(.borderless)
        }
    }
}
