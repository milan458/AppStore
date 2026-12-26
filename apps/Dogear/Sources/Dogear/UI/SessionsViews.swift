import AppKit
import SwiftUI

/// v1.2 sidebar › Sessions.
struct SessionsView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    let query: String
    @State private var renaming: TabSession?
    @State private var draft = ""

    private var list: [TabSession] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return store.sessions }
        return store.sessions.filter { s in
            s.name.localizedCaseInsensitiveContains(q) || s.tabs.contains { $0.title.localizedCaseInsensitiveContains(q) || $0.url.localizedCaseInsensitiveContains(q) }
        }
    }

    var body: some View {
        Group {
            if list.isEmpty {
                EmptyStateView(symbol: "macwindow.on.rectangle", title: query.isEmpty ? "No saved sessions" : "No matching sessions",
                               message: "A session remembers every open tab of a browser, so you can close them and come back later.",
                               actionTitle: query.isEmpty ? "Save Browser Tabs…" : nil) { app.saveSession() }
            } else {
                List {
                    ForEach(list) { s in SessionRow(session: s) { draft = s.name; renaming = s } }
                }
                .listStyle(.inset)
            }
        }
        .alert("Rename Session", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $draft)
            Button("Rename") {
                let n = draft.trimmingCharacters(in: .whitespaces)
                if let r = renaming, !n.isEmpty { store.renameSession(r.id, n) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }
}

private struct SessionRow: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    let session: TabSession
    var onRename: () -> Void
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            ForEach(Array(session.tabs.enumerated()), id: \.offset) { _, t in
                HStack(spacing: 8) {
                    Text(t.title.isEmpty ? t.url : t.title).lineLimit(1)
                    Spacer()
                    Text(URL(string: t.url)?.host ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .help(t.url)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { if let u = URL(string: t.url) { BrowserBridge.open([u]) } }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "macwindow.on.rectangle").foregroundStyle(.indigo)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.name).font(.headline).lineLimit(1)
                    Text(details).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Reopen") { app.reopen(session) }
                Menu {
                    Button("Add as Bookmarks") { addAsBookmarks() }
                    Button("Rename…", action: onRename)
                    Divider()
                    Button("Delete Session", role: .destructive) { delete() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(.vertical, 4)
        }
    }

    private var details: String {
        let n = session.tabs.count
        var s = n == 1 ? "1 tab" : "\(n) tabs"
        if session.windows.count > 1 { s += " in \(session.windows.count) windows" }
        return s + " · \(session.browserName) · " + session.createdAt.relativeDescription
    }

    private func addAsBookmarks() {
        guard AppState.shared.canSave() else { return }
        let r = store.importItems(session.tabs.map { ImportedItem(url: $0.url, title: $0.title) }, into: nil, folderName: session.name)
        Toast.show(r.added == 1 ? "Added 1 bookmark" : "Added \(r.added) bookmarks")
    }

    private func delete() {
        let a = NSAlert()
        a.messageText = "Delete “\(session.name)”?"
        a.informativeText = "This can’t be undone. Bookmarks you made from it stay."
        a.addButton(withTitle: "Delete")
        a.addButton(withTitle: "Cancel")
        if a.runModal() == .alertFirstButtonReturn { store.deleteSession(session.id) }
    }
}

/// Reads the tabs, saves them, and only then offers to close them.
struct SaveSessionSheet: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var browsers: [BrowserBridge.RunningBrowser] = []
    @State private var browser: BrowserBridge.RunningBrowser?
    @State private var windows: [SessionWindow] = []
    @State private var name = ""
    @State private var reading = false
    @State private var readingID: String?
    @State private var problem: String?
    @State private var saved: TabSession?
    @State private var closing = false
    @State private var closedMessage: String?

    private var count: Int { windows.reduce(0) { $0 + $1.tabs.count } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let s = saved { after(s) } else { before }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            browsers = BrowserBridge.runningScriptableBrowsers()
            name = TabSession.defaultName()
            browser = browsers.first
            read()
        }
    }

    @ViewBuilder
    private var before: some View {
        Text("Save Browser Tabs").font(.title2.weight(.semibold))
        if browsers.isEmpty {
            Text("Open Safari, Chrome, Arc, Brave, Edge, Vivaldi or Opera first. Firefox doesn’t let other apps see its tabs.")
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Picker("Browser", selection: $browser) {
                ForEach(browsers) { b in Text(b.name).tag(BrowserBridge.RunningBrowser?.some(b)) }
            }
            .onChange(of: browser) { _, _ in read() }
            TextField("Name", text: $name).textFieldStyle(.roundedBorder)
            if reading {
                HStack { ProgressView().controlSize(.small); Text("Reading tabs…").foregroundStyle(.secondary) }
            } else if let p = problem {
                Text(p).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            } else {
                List {
                    ForEach(Array(windows.enumerated()), id: \.offset) { i, w in
                        Section(windows.count > 1 ? "Window \(i + 1)" : "\(count) tabs") {
                            ForEach(Array(w.tabs.enumerated()), id: \.offset) { _, t in
                                Text(t.title.isEmpty ? t.url : t.title).lineLimit(1).help(t.url)
                            }
                        }
                    }
                }
                .frame(height: 200)
                Text(browser.map { BrowserBridge.safariFamily.contains($0.id) } ?? false
                     ? "Safari doesn’t tell Savelark which windows are private, so close private windows first if you don’t want them saved."
                     : "Private windows are left out.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        HStack {
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button(count == 1 ? "Save 1 Tab" : "Save \(count) Tabs") { save() }
                .keyboardShortcut(.defaultAction)
                .disabled(count == 0 || reading)
        }
    }

    @ViewBuilder
    private func after(_ s: TabSession) -> some View {
        Label("Saved \(s.tabs.count) tabs", systemImage: "checkmark.circle.fill").font(.title2.weight(.semibold))
        if let m = closedMessage {
            Text(m).fixedSize(horizontal: false, vertical: true)
        } else {
            Text("They are still open in \(s.browserName). You can close them now, or leave them as they are.")
                .fixedSize(horizontal: false, vertical: true)
        }
        HStack {
            if closedMessage == nil {
                Button("Close These Tabs…") { close(s) }.disabled(closing)
                if closing { ProgressView().controlSize(.small) }
            }
            Spacer()
            Button("Done") {
                app.ui.searchText = ""
                app.ui.sidebar = .sessions
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    private func read() {
        guard let b = browser, readingID != b.id else { return }
        windows = []
        problem = nil
        reading = true
        readingID = b.id
        BrowserBridge.readAllTabs(of: b) { r in
            guard browser == b else { return } // another browser was picked meanwhile
            reading = false
            readingID = nil
            switch r {
            case .success(let w):
                windows = w
                if w.isEmpty { problem = "\(b.name) has no web pages open." }
            case .failure(let e):
                problem = e.message
            }
        }
    }

    private func save() {
        guard let b = browser else { return }
        let n = name.trimmingCharacters(in: .whitespaces)
        let s = TabSession(name: n.isEmpty ? TabSession.defaultName() : n, browserID: b.id, browserName: b.name, windows: windows)
        store.addSession(s)
        store.saveNow() // on disk before anything may be closed
        saved = s
    }

    private func close(_ s: TabSession) {
        let a = NSAlert()
        a.messageText = s.tabs.count == 1 ? "Close the saved tab in \(s.browserName)?" : "Close the \(s.tabs.count) saved tabs in \(s.browserName)?"
        a.informativeText = "Text you typed on those pages and didn’t send is lost. Tabs that have moved to another page stay open."
        a.addButton(withTitle: "Close Tabs")
        a.addButton(withTitle: "Keep Them Open")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        if let e = store.lastSaveError {
            closedMessage = "Nothing was closed, because the session couldn’t be written to disk: \(e)"
            return
        }
        closing = true
        BrowserBridge.closeTabs(s.tabs.map { $0.url }, of: BrowserBridge.RunningBrowser(id: s.browserID, name: s.browserName)) { r in
            closing = false
            switch r {
            case .success(let n): closedMessage = n == 1 ? "Closed 1 tab." : "Closed \(n) tabs."
            case .failure(let e): closedMessage = e.message
            }
        }
    }
}
