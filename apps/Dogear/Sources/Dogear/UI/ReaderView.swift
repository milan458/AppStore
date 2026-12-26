import AppKit
import SwiftUI
import WebKit

// MARK: - Window management

/// One reader window per bookmark (GoodLinks-style). Plain SwiftUI controls inside the window, no NSToolbar,
/// so it does not depend on toolbar bridging.
@MainActor
final class ReaderWindows {
    static let shared = ReaderWindows()
    private var windows: [UUID: NSWindow] = [:]
    private var observers: [UUID: NSObjectProtocol] = [:]

    func open(_ id: UUID, mode: ReaderModel.Mode = .reader, highlight: UUID? = nil) {
        let app = AppState.shared
        guard let b = app.store.bookmark(id) else { return }
        if let w = windows[id] {
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            if let model = models[id] {
                model.mode = mode
                if let h = highlight { model.scrollTarget = h }
            }
            return
        }
        let model = ReaderModel(bookmarkID: id)
        model.mode = mode
        model.scrollTarget = highlight
        models[id] = model
        let root = AnyView(ReaderView(model: model)
            .environmentObject(app)
            .environmentObject(app.store)
            .environmentObject(PageArchive.shared))
        let hosting = NSHostingController(rootView: root)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 760),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.contentViewController = hosting
        w.title = b.displayTitle
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 520, height: 420)
        w.setContentSize(NSSize(width: 980, height: 760))
        w.setFrameAutosaveName("DogearReaderWindow")
        if windows.isEmpty { w.center() } else if let last = windows.values.first {
            w.setFrameTopLeftPoint(NSPoint(x: last.frame.minX + 24, y: last.frame.maxY - 24))
        }
        windows[id] = w
        observers[id] = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
            MainActor.assumeIsolated { ReaderWindows.shared.closed(id) }
        }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        model.load()
    }

    private var models: [UUID: ReaderModel] = [:]

    private func closed(_ id: UUID) {
        if let o = observers[id] { NotificationCenter.default.removeObserver(o) }
        observers[id] = nil
        models[id]?.tearDown()
        models[id] = nil
        // Release the window after it finished closing.
        let w = windows.removeValue(forKey: id)
        DispatchQueue.main.async { _ = w }
    }
}

// MARK: - Model

@MainActor
final class ReaderModel: ObservableObject {
    enum Mode: String { case reader, archive }

    let bookmarkID: UUID
    @Published var article: ArticleContent?
    @Published var loading = false
    @Published var failed = false
    @Published var mode: Mode = .reader
    @Published var selection: SelectionInfo?
    /// v1.2: a PDF selection, one part per page (`selection` is the first).
    @Published var pdfSelection: [SelectionInfo] = []
    weak var pdf: PDFReaderController?
    @Published var showHighlights = true
    @Published var missingHighlights: Set<UUID> = []
    @Published var scrollTarget: UUID?
    @Published var focusedHighlight: UUID?

    weak var webView: WKWebView?

    struct SelectionInfo: Equatable {
        var text: String
        var prefix: String
        var suffix: String
        var page: Int?
    }

    init(bookmarkID: UUID) {
        self.bookmarkID = bookmarkID
    }

    func load(refresh: Bool = false) {
        loading = true
        failed = false
        PageArchive.shared.loadArticle(bookmarkID, refresh: refresh) { [weak self] a in
            MainActor.assumeIsolated {
                guard let self = self else { return }
                self.loading = false
                self.article = a
                self.failed = a == nil
                if a == nil && PageArchive.shared.hasWebArchive(self.bookmarkID) && !refresh {
                    self.mode = .archive
                }
            }
        }
    }

    func tearDown() {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "dogear")
        webView = nil
    }

    // MARK: JS bridge

    func run(_ js: String, completion: ((Any?) -> Void)? = nil) {
        webView?.evaluateJavaScript(js) { value, _ in
            MainActor.assumeIsolated { completion?(value) }
        }
    }

    static func jsString(_ s: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [s]), let json = String(data: data, encoding: .utf8) else { return "\"\"" }
        return String(json.dropFirst().dropLast())
    }

    static func jsHighlight(_ h: Highlight) -> String {
        let obj: [String: String] = ["id": h.id.uuidString, "text": h.text, "prefix": h.prefix, "suffix": h.suffix, "color": h.color.css]
        guard let data = try? JSONSerialization.data(withJSONObject: obj), let json = String(data: data, encoding: .utf8) else { return "{}" }
        return json
    }

    /// Paints all highlights after the page loaded and records the ones whose text could not be found.
    func applyAll() {
        let list = AppState.shared.store.highlights(for: bookmarkID)
        let js = "JSON.stringify(window.dogear.apply([" + list.map { ReaderModel.jsHighlight($0) }.joined(separator: ",") + "]))"
        run(js) { [weak self] value in
            guard let self = self else { return }
            var missing = Set<UUID>()
            if let s = value as? String, let data = s.data(using: .utf8), let arr = try? JSONSerialization.jsonObject(with: data) as? [String] {
                for x in arr { if let u = UUID(uuidString: x) { missing.insert(u) } }
            }
            self.missingHighlights = missing
            if let t = self.scrollTarget {
                self.scrollTarget = nil
                self.scrollTo(t)
            }
        }
        applyStyle()
    }

    func applyStyle() {
        let d = UserDefaults.standard
        let size = d.double(forKey: Prefs.readerFontSize)
        let width = d.double(forKey: Prefs.readerWidth)
        let font = d.string(forKey: Prefs.readerFont) ?? "serif"
        let theme = d.string(forKey: Prefs.readerTheme) ?? "auto"
        run("window.dogear && window.dogear.setStyle(\(Int(size)), \(Int(width)), \(ReaderModel.jsString(font)), \(ReaderModel.jsString(theme)))")
    }

    func highlightSelection(_ color: HighlightColor) {
        if let pdf = pdf {
            for part in pdfSelection {
                var h = Highlight(bookmarkID: bookmarkID, text: part.text, prefix: part.prefix, suffix: part.suffix, color: color)
                h.page = part.page
                AppState.shared.store.addHighlight(h)
                focusedHighlight = h.id
            }
            UserDefaults.standard.set(color.rawValue, forKey: "reader.lastHighlightColor")
            pdf.clearSelection()
            pdfSelection = []
            selection = nil
            pdf.redraw()
            return
        }
        guard let sel = selection, !sel.text.isEmpty else { return }
        let h = Highlight(bookmarkID: bookmarkID, text: sel.text, prefix: sel.prefix, suffix: sel.suffix, color: color)
        AppState.shared.store.addHighlight(h)
        UserDefaults.standard.set(color.rawValue, forKey: "reader.lastHighlightColor")
        run("window.dogear.add(\(ReaderModel.jsHighlight(h))); window.dogear.clearSelection();")
        selection = nil
        focusedHighlight = h.id
    }

    func remove(_ h: Highlight) {
        AppState.shared.store.deleteHighlight(h.id)
        if let pdf = pdf { pdf.redraw(); return }
        run("window.dogear.remove(\(ReaderModel.jsString(h.id.uuidString)))")
    }

    func recolor(_ h: Highlight, _ c: HighlightColor) {
        AppState.shared.store.updateHighlight(h.id) { $0.color = c }
        if let pdf = pdf { pdf.redraw(); return }
        run("window.dogear.recolor(\(ReaderModel.jsString(h.id.uuidString)), \(ReaderModel.jsString(c.css)))")
    }

    func scrollTo(_ id: UUID) {
        focusedHighlight = id
        if let pdf = pdf { pdf.scrollTo(id); return }
        run("window.dogear.scrollTo(\(ReaderModel.jsString(id.uuidString)))")
    }

    var lastColor: HighlightColor {
        HighlightColor(rawValue: UserDefaults.standard.string(forKey: "reader.lastHighlightColor") ?? "") ?? .yellow
    }
}

// MARK: - View

struct ReaderView: View {
    @ObservedObject var model: ReaderModel
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var archive: PageArchive
    @AppStorage(Prefs.readerFontSize) private var fontSize = 19.0
    @AppStorage(Prefs.readerWidth) private var width = 680.0
    @AppStorage(Prefs.readerFont) private var font = "serif"
    @AppStorage(Prefs.readerTheme) private var theme = "auto"
    @State private var showStyle = false
    @ObservedObject private var listener = Listener.shared

    /// v1.2: PDFs are shown as they are; there is no separate reader text.
    private var isPDF: Bool { archive.hasPDF(model.bookmarkID) }

    private var bookmark: Bookmark? { store.bookmark(model.bookmarkID) }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            HStack(spacing: 0) {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if model.showHighlights && (model.mode == .reader || isPDF) {
                    Divider()
                    HighlightsPane(model: model)
                        .frame(width: 280)
                }
            }
            if listener.bookmarkID == model.bookmarkID {
                Divider()
                ListenBar()
            }
        }
        .frame(minWidth: 520, minHeight: 420)
        .onChange(of: fontSize) { _, _ in model.applyStyle() }
        .onChange(of: width) { _, _ in model.applyStyle() }
        .onChange(of: font) { _, _ in model.applyStyle() }
        .onChange(of: theme) { _, _ in model.applyStyle() }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            if let b = bookmark {
                FaviconView(bookmark: b, size: 16)
                VStack(alignment: .leading, spacing: 0) {
                    Text(b.displayTitle).font(.headline).lineLimit(1)
                    Text(b.host).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            if !isPDF && (archive.hasWebArchive(model.bookmarkID) || model.mode == .archive) {
                Picker("", selection: $model.mode) {
                    Text("Reader").tag(ReaderModel.Mode.reader)
                    Text("Saved Page").tag(ReaderModel.Mode.archive)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 180)
                .help("Reader text, or the full page as it was saved (works offline and after the link breaks)")
            }
            if let b = bookmark, isPDF || model.article != nil {
                Button { listener.listen(to: b) } label: { Image(systemName: "headphones") }
                    .help("Read aloud")
                    .disabled(listener.bookmarkID == model.bookmarkID)
            }
            if model.mode == .reader || isPDF {
                Menu {
                    ForEach(HighlightColor.allCases) { c in
                        Button {
                            model.highlightSelection(c)
                        } label: {
                            Label(c.title, systemImage: "circle.fill")
                        }
                    }
                } label: {
                    Label("Highlight", systemImage: "highlighter")
                } primaryAction: {
                    model.highlightSelection(model.lastColor)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(model.selection == nil)
                .help("Highlight the selected text (⇧⌘H)")
                // Keyboard shortcut for the last-used colour (menus can't carry one reliably).
                Button("Highlight") { model.highlightSelection(model.lastColor) }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                    .disabled(model.selection == nil)
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)

                if !isPDF {
                    Button {
                        showStyle.toggle()
                    } label: {
                        Image(systemName: "textformat.size")
                    }
                    .help("Text size, font and theme")
                    .popover(isPresented: $showStyle, arrowEdge: .bottom) { stylePopover }
                }

                Button {
                    model.showHighlights.toggle()
                } label: {
                    Image(systemName: "sidebar.right")
                }
                .help("Show or hide highlights")
            }
            Button {
                if let b = bookmark { app.open([b]) }
            } label: {
                Image(systemName: "safari")
            }
            .help("Open the original page in your browser")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var stylePopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { fontSize = max(13, fontSize - 1) } label: { Image(systemName: "textformat.size.smaller") }
                Slider(value: $fontSize, in: 13...30, step: 1)
                Button { fontSize = min(30, fontSize + 1) } label: { Image(systemName: "textformat.size.larger") }
            }
            Picker("Font", selection: $font) {
                Text("Serif").tag("serif")
                Text("Sans").tag("sans")
                Text("Mono").tag("mono")
            }
            .pickerStyle(.segmented)
            Picker("Theme", selection: $theme) {
                Text("Auto").tag("auto")
                Text("Light").tag("light")
                Text("Sepia").tag("sepia")
                Text("Dark").tag("dark")
            }
            .pickerStyle(.segmented)
            HStack {
                Text("Width").font(.caption).foregroundStyle(.secondary)
                Slider(value: $width, in: 520...960, step: 20)
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    @ViewBuilder
    private var content: some View {
        if isPDF {
            PDFReaderView(model: model, url: archive.pdfURL(model.bookmarkID), revision: Int(model.article?.extractedAt.timeIntervalSince1970 ?? 0))
        } else if model.mode == .archive {
            if archive.hasWebArchive(model.bookmarkID), let b = bookmark {
                ArchiveWebView(fileURL: archive.webArchiveURL(model.bookmarkID), baseURL: b.urlValue)
            } else {
                EmptyStateView(symbol: "archivebox", title: "No saved copy",
                               message: "This page hasn’t been archived on this Mac yet.",
                               actionTitle: "Archive Now") {
                    archive.enqueue([model.bookmarkID], force: true)
                }
            }
        } else if let a = model.article, let b = bookmark {
            ReaderWebView(model: model, html: ReaderScripts.page(a, fallbackTitle: b.displayTitle, host: b.host,
                                                                 fontSize: fontSize, width: width, font: font, theme: theme),
                          baseURL: b.urlValue)
        } else if model.loading {
            VStack(spacing: 10) {
                ProgressView()
                Text("Preparing reader view…").foregroundStyle(.secondary)
            }
        } else {
            VStack(spacing: 12) {
                EmptyStateView(symbol: "doc.plaintext", title: "No article text found",
                               message: "Savelark couldn’t find readable text on this page. It may need a login, be mostly video or images, or block automated access.")
                HStack {
                    Button("Try Again") { model.load(refresh: true) }
                    if archive.hasWebArchive(model.bookmarkID) {
                        Button("Show Saved Page") { model.mode = .archive }
                    }
                    Button("Open in Browser") { if let b = bookmark { app.open([b]) } }
                }
                .padding(.bottom, 40)
            }
        }
    }
}

// MARK: - Highlights pane

struct HighlightsPane: View {
    @ObservedObject var model: ReaderModel
    @EnvironmentObject var store: LibraryStore

    var body: some View {
        let list = store.highlights(for: model.bookmarkID)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Highlights").font(.headline)
                Spacer()
                Menu {
                    Button("Copy as Markdown") {
                        if let b = store.bookmark(model.bookmarkID) {
                            BrowserBridge.copyToPasteboard(HighlightExport.markdown(for: [(b, list)]))
                            Toast.show("Highlights copied")
                        }
                    }
                    Button("Export Markdown…") {
                        if let b = store.bookmark(model.bookmarkID) {
                            HighlightExport.save(HighlightExport.markdown(for: [(b, list)]), suggestedName: b.displayTitle)
                        }
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(list.isEmpty)
            }
            .padding(12)
            Divider()
            if list.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "highlighter").font(.system(size: 28, weight: .light)).foregroundStyle(.tertiary)
                    Text("Select text and click Highlight (⇧⌘H).")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(list) { h in
                                HighlightCard(highlight: h, model: model, missing: model.missingHighlights.contains(h.id))
                                    .id(h.id)
                            }
                        }
                        .padding(12)
                    }
                    .onChange(of: model.focusedHighlight) { _, id in
                        if let id = id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                    }
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct HighlightCard: View {
    let highlight: Highlight
    @ObservedObject var model: ReaderModel
    let missing: Bool
    @EnvironmentObject var store: LibraryStore
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(color(highlight.color))
                    .frame(width: 4)
                Text(highlight.text)
                    .font(.callout)
                    .lineLimit(8)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture { model.scrollTo(highlight.id) }
            if let place = highlight.placeDescription {
                Text(place).font(.caption2).foregroundStyle(.secondary)
            }
            if missing {
                Label("Not found in the current page text", systemImage: "exclamationmark.triangle")
                    .font(.caption2).foregroundStyle(.orange)
            }
            TextField("Add a note…", text: $note, axis: .vertical)
                .font(.caption)
                .textFieldStyle(.plain)
                .lineLimit(1...5)
                .onSubmit { save() }
                .onChange(of: note) { _, _ in save() }
            HStack(spacing: 6) {
                ForEach(HighlightColor.allCases) { c in
                    Button {
                        model.recolor(highlight, c)
                    } label: {
                        Circle().fill(color(c)).frame(width: 11, height: 11)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(c == highlight.color ? 0.6 : 0), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .help(c.title)
                }
                Spacer()
                Button {
                    BrowserBridge.copyToPasteboard(highlight.text)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help("Copy")
                Button(role: .destructive) {
                    model.remove(highlight)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete highlight")
            }
            .font(.caption)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(model.focusedHighlight == highlight.id ? Color.accentColor : Color.primary.opacity(0.08)))
        .onAppear { note = highlight.note }
    }

    private func save() {
        if note != highlight.note {
            store.updateHighlight(highlight.id) { $0.note = note }
        }
    }

    func color(_ c: HighlightColor) -> Color {
        switch c {
        case .yellow: return .yellow
        case .green: return .green
        case .blue: return .blue
        case .pink: return .pink
        case .purple: return .purple
        }
    }
}

// MARK: - Web views

/// Receives messages from the reader page. Holds the model weakly (WKUserContentController retains handlers).
final class ReaderMessageHandler: NSObject, WKScriptMessageHandler {
    weak var model: ReaderModel?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        let text = (body["text"] as? String) ?? ""
        let prefix = (body["prefix"] as? String) ?? ""
        let suffix = (body["suffix"] as? String) ?? ""
        let id = (body["id"] as? String).flatMap { UUID(uuidString: $0) }
        MainActor.assumeIsolated {
            guard let model = self.model else { return }
            switch type {
            case "selection":
                let info = text.isEmpty ? nil : ReaderModel.SelectionInfo(text: text, prefix: prefix, suffix: suffix)
                if model.selection != info { model.selection = info }
            case "click":
                if let id = id {
                    model.showHighlights = true
                    model.focusedHighlight = id
                }
            default:
                break
            }
        }
    }
}

struct ReaderWebView: NSViewRepresentable {
    @ObservedObject var model: ReaderModel
    let html: String
    let baseURL: URL?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let ucc = WKUserContentController()
        let handler = ReaderMessageHandler()
        handler.model = model
        ucc.add(handler, name: "dogear")
        ucc.addUserScript(WKUserScript(source: ReaderScripts.reader, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        config.userContentController = ucc
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = context.coordinator
        context.coordinator.model = model
        model.webView = wv
        return wv
    }

    func updateNSView(_ wv: WKWebView, context: Context) {
        // Style changes are applied live via JS; only a different article reloads the page.
        let key = model.bookmarkID.uuidString + "|" + String(model.article?.extractedAt.timeIntervalSince1970 ?? 0)
        if context.coordinator.loadedKey != key {
            context.coordinator.loadedKey = key
            wv.loadHTMLString(html, baseURL: baseURL)
        }
    }

    static func dismantleNSView(_ wv: WKWebView, coordinator: Coordinator) {
        wv.configuration.userContentController.removeScriptMessageHandler(forName: "dogear")
        wv.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var model: ReaderModel?
        var loadedKey = ""

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            MainActor.assumeIsolated { self.model?.applyAll() }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated, let u = navigationAction.request.url {
                NSWorkspace.shared.open(u)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}

/// Shows a saved `.webarchive` (works offline).
struct ArchiveWebView: NSViewRepresentable {
    let fileURL: URL
    let baseURL: URL?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = context.coordinator
        return wv
    }

    func updateNSView(_ wv: WKWebView, context: Context) {
        if context.coordinator.loaded == fileURL { return }
        context.coordinator.loaded = fileURL
        if let data = try? Data(contentsOf: fileURL), let base = baseURL ?? URL(string: "about:blank") {
            wv.load(data, mimeType: "application/x-webarchive", characterEncodingName: "utf-8", baseURL: base)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var loaded: URL?

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated, let u = navigationAction.request.url {
                NSWorkspace.shared.open(u)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}

// MARK: - Markdown export

enum HighlightExport {
    /// Markdown for one or more bookmarks' highlights (Readwise-style: a heading per source, a quote per highlight).
    static func markdown(for groups: [(Bookmark, [Highlight])]) -> String {
        var out: [String] = []
        for (b, list) in groups where !list.isEmpty {
            out.append("## " + b.markdownLink)
            out.append("")
            var meta: [String] = [b.host]
            if !b.tags.isEmpty { meta.append(b.tags.map { "#" + $0 }.joined(separator: " ")) }
            out.append("*" + meta.joined(separator: " · ") + "*")
            out.append("")
            for h in list {
                let quoted = h.text.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }.joined(separator: "\n")
                out.append(quoted)
                if !h.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    out.append("")
                    out.append("**Note:** " + h.note.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                out.append("")
            }
        }
        return out.joined(separator: "\n")
    }

    @MainActor
    static func save(_ text: String, suggestedName: String) {
        let panel = NSSavePanel()
        let safe = suggestedName.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = String(safe.prefix(80)) + ".md"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try text.data(using: .utf8)?.write(to: url, options: .atomic)
                Toast.show("Highlights exported")
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }
}
