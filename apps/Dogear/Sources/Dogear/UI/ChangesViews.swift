import SwiftUI

struct WatchStatusText: View {
    @ObservedObject private var watcher = PageWatcher.shared
    let id: UUID
    let state: WatchState

    var body: some View {
        if watcher.checking == id {
            Text("Checking…").foregroundStyle(.secondary)
        } else if state.paused {
            Text("Stopped after \(state.failures) failed checks. \(state.lastProblem ?? "")").foregroundStyle(.orange)
        } else if let p = state.lastProblem {
            Text("\(p) Next try \(state.nextCheck.relativeDescription).").foregroundStyle(.orange)
        } else if let last = state.lastChecked {
            Text(state.changes.first.map { "Changed \($0.date.relativeDescription)" } ?? "No changes so far").foregroundStyle(.secondary)
                + Text(" · checked \(last.relativeDescription)").foregroundStyle(.secondary)
        } else {
            Text("Waiting for the first check").foregroundStyle(.secondary)
        }
    }
}

/// v1.2 sidebar › Page Changes: watched bookmarks, those with news first.
struct ChangesListView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var ui: UIState
    @ObservedObject private var watcher = PageWatcher.shared
    let items: [Bookmark]

    private var sorted: [Bookmark] {
        func rank(_ b: Bookmark) -> (Int, Date) {
            let s = watcher.states[b.id]
            return ((s?.unseen ?? 0) > 0 ? 1 : 0, s?.changes.first?.date ?? .distantPast)
        }
        return items.sorted { rank($0) > rank($1) }
    }

    var body: some View {
        if items.isEmpty {
            EmptyStateView(symbol: "bell.badge", title: "No pages watched",
                           message: "Right-click a bookmark and choose Watch for Changes. Savelark looks at the page at most once a day and tells you what is different.")
        } else {
            List(selection: $ui.selection) {
                ForEach(sorted) { b in
                    if let s = watcher.states[b.id] { row(b, s).tag(b.id) }
                }
            }
            .listStyle(.inset)
            .contextMenu(forSelectionType: UUID.self) { ids in BookmarkMenu(ids: Array(ids)) } primaryAction: { ids in
                if let id = ids.first { ui.showingChanges = ChangesRequest(id: id) }
            }
        }
    }

    private func row(_ b: Bookmark, _ s: WatchState) -> some View {
        HStack(spacing: 12) {
            Circle().fill(s.unseen > 0 ? Color.accentColor : Color.clear).frame(width: 8, height: 8)
            FaviconView(bookmark: b, size: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(b.displayTitle).fontWeight(s.unseen > 0 ? .semibold : .regular).lineLimit(1)
                if s.unseen > 0, let c = s.changes.first { Text(c.headline).font(.callout).lineLimit(1) }
                WatchStatusText(id: b.id, state: s).font(.caption).lineLimit(2)
            }
            Spacer(minLength: 8)
            if !s.changes.isEmpty {
                Button("What Changed") { ui.showingChanges = ChangesRequest(id: b.id) }
            }
            Button("Check Now") { watcher.checkNow(b.id) }
                .disabled(!watcher.canCheckNow(b.id))
                .help("A page can be checked by hand every 5 minutes")
        }
        .padding(.vertical, 5)
    }
}

/// What is different, newest first.
struct ChangesSheet: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @ObservedObject private var watcher = PageWatcher.shared
    @Environment(\.dismiss) private var dismiss
    let id: UUID

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.bookmark(id)?.displayTitle ?? "Page").font(.title2.weight(.semibold)).lineLimit(2)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(watcher.states[id]?.changes ?? []) { c in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(c.date.formatted(date: .complete, time: .shortened)).font(.headline)
                            ForEach(Array(c.edited.enumerated()), id: \.offset) { _, e in
                                line(e.before, "minus", .red, struck: true)
                                line(e.after, "plus", .green)
                            }
                            ForEach(Array(c.added.enumerated()), id: \.offset) { _, t in line(t, "plus", .green) }
                            ForEach(Array(c.removed.enumerated()), id: \.offset) { _, t in line(t, "minus", .red, struck: true) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Text("Times, dates like “3 hours ago” and view counts are ignored.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Open Page") { if let b = store.bookmark(id) { app.open([b]) } }
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620, height: 520)
        .onAppear { watcher.markSeen(id) }
    }

    private func line(_ text: String, _ symbol: String, _ color: Color, struck: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).font(.caption.weight(.bold)).foregroundStyle(color).frame(width: 12)
            Text(text).strikethrough(struck, color: color).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
        .accessibilityElement(children: .combine)
        .accessibilityLabel((struck ? "Removed: " : "Added: ") + text)
    }
}
