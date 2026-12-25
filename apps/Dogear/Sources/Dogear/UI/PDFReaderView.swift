import AppKit
import PDFKit
import SwiftUI

/// v1.2: a saved PDF in the reader window. Highlights are drawn over the page and stored like all others; the PDF file
/// itself is never changed.
struct PDFReaderView: NSViewRepresentable {
    @ObservedObject var model: ReaderModel
    let url: URL
    let revision: Int

    func makeCoordinator() -> PDFReaderController { PDFReaderController(model: model) }

    func makeNSView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.displaysPageBreaks = true
        context.coordinator.attach(v)
        return v
    }

    func updateNSView(_ v: PDFView, context: Context) {
        context.coordinator.load(url, revision: revision)
        context.coordinator.followScrollTarget()
    }

    static func dismantleNSView(_ v: PDFView, coordinator: PDFReaderController) { coordinator.detach() }
}

@MainActor
final class PDFReaderController: NSObject {
    private weak var model: ReaderModel?
    private weak var view: PDFView?
    private var loaded = ""
    private var observer: NSObjectProtocol?
    private var drawn: [(page: PDFPage, annotation: PDFAnnotation, id: UUID)] = []

    init(model: ReaderModel) { self.model = model }

    func attach(_ v: PDFView) {
        view = v
        model?.pdf = self
        observer = NotificationCenter.default.addObserver(forName: .PDFViewSelectionChanged, object: v, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.selectionChanged() }
        }
        let click = NSClickGestureRecognizer(target: self, action: #selector(clicked(_:)))
        click.delaysPrimaryMouseButtonEvents = false
        v.addGestureRecognizer(click)
    }

    func detach() {
        if let o = observer { NotificationCenter.default.removeObserver(o) }
        observer = nil
        view?.document = nil
    }

    func load(_ url: URL, revision: Int) {
        let key = url.path + "|\(revision)"
        guard loaded != key, let v = view else { return }
        loaded = key
        drawn = []
        v.document = PDFDocument(url: url)
        // Changing published values while SwiftUI is updating the view isn't allowed.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.redraw()
                self?.followScrollTarget()
            }
        }
    }

    // MARK: Highlights

    static func locate(_ h: Highlight, in doc: PDFDocument) -> PDFSelection? {
        func find(_ i: Int) -> PDFSelection? {
            guard i >= 0, i < doc.pageCount, let page = doc.page(at: i), let text = page.string,
                  let r = TextAnchor.find(text: h.text, prefix: h.prefix, suffix: h.suffix, in: text) else { return nil }
            return page.selection(for: r)
        }
        if let p = h.page, let s = find(p) { return s }
        // No page (or a new edition of the file): look everywhere.
        for i in 0..<doc.pageCount where i != h.page {
            if let s = find(i) { return s }
        }
        return nil
    }

    static func nsColor(_ c: HighlightColor) -> NSColor {
        switch c {
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .pink: return .systemPink
        case .purple: return .systemPurple
        }
    }

    /// Draws all highlights again.
    func redraw() {
        for d in drawn { d.page.removeAnnotation(d.annotation) }
        drawn = []
        guard let model = model, let doc = view?.document else { return }
        var missing = Set<UUID>()
        for h in AppState.shared.store.highlights(for: model.bookmarkID) {
            guard let s = PDFReaderController.locate(h, in: doc) else { missing.insert(h.id); continue }
            for line in s.selectionsByLine() {
                for page in line.pages {
                    let a = PDFAnnotation(bounds: line.bounds(for: page), forType: .highlight, withProperties: nil)
                    a.color = PDFReaderController.nsColor(h.color).withAlphaComponent(0.45)
                    page.addAnnotation(a)
                    drawn.append((page, a, h.id))
                }
            }
        }
        if model.missingHighlights != missing { model.missingHighlights = missing }
    }

    func scrollTo(_ id: UUID) {
        guard let h = AppState.shared.store.highlights(for: model?.bookmarkID ?? id).first(where: { $0.id == id }),
              let v = view, let doc = v.document, let s = PDFReaderController.locate(h, in: doc) else { return }
        v.go(to: s)
    }

    func followScrollTarget() {
        guard let t = model?.scrollTarget, view?.document != nil else { return }
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.model?.scrollTarget = nil
                self?.model?.scrollTo(t)
            }
        }
    }

    // MARK: Selection

    /// One entry per page: a highlight belongs to a single page.
    static func parts(of s: PDFSelection, in doc: PDFDocument) -> [ReaderModel.SelectionInfo] {
        s.pages.compactMap { page in
            guard let text = page.string else { return nil }
            var range: NSRange?
            for i in 0..<s.numberOfTextRanges(on: page) {
                let r = s.range(at: i, on: page)
                range = range.map { NSUnionRange($0, r) } ?? r
            }
            guard let r = range, r.length > 0, r.location + r.length <= (text as NSString).length else { return nil }
            let words = (text as NSString).substring(with: r).split { $0.isWhitespace }.joined(separator: " ")
            if words.isEmpty { return nil }
            let c = TextAnchor.context(around: r, in: text)
            return ReaderModel.SelectionInfo(text: words, prefix: c.prefix, suffix: c.suffix, page: doc.index(for: page))
        }
    }

    private func selectionChanged() {
        guard let model = model, let doc = view?.document else { return }
        let parts = view?.currentSelection.map { PDFReaderController.parts(of: $0, in: doc) } ?? []
        if model.pdfSelection != parts { model.pdfSelection = parts }
        if model.selection != parts.first { model.selection = parts.first }
    }

    func clearSelection() { view?.clearSelection() }

    @objc private func clicked(_ g: NSClickGestureRecognizer) {
        guard let v = view else { return }
        let point = g.location(in: v)
        guard let page = v.page(for: point, nearest: false) else { return }
        let p = v.convert(point, to: page)
        if let hit = drawn.first(where: { $0.page === page && $0.annotation.bounds.contains(p) }) {
            model?.showHighlights = true
            model?.focusedHighlight = hit.id
        }
    }
}
