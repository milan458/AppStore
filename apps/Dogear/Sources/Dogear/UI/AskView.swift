import SwiftUI

/// v1.2 "Ask your library". Runs entirely on this Mac.
@MainActor
final class AskModel: ObservableObject {
    static let shared = AskModel()

    enum Outcome: Equatable {
        case answer(AskAnswer)
        /// Matches without a written answer, and why.
        case matches(String)
        case nothing(String)
    }

    @Published var question = ""
    @Published private(set) var asked = ""
    @Published private(set) var busy = false
    @Published private(set) var sources: [AskSource] = []
    @Published private(set) var outcome: Outcome?
    private var run = 0

    static func documents(store: LibraryStore) -> [AskDocument] {
        store.live.map { b in
            AskDocument(id: b.id, title: b.displayTitle, host: b.host, tags: b.tags,
                        summary: b.aiSummary.isEmpty ? b.summary : b.summary + " " + b.aiSummary, note: b.note,
                        highlights: store.highlights(for: b.id).map { $0.note.isEmpty ? $0.text : $0.text + " – " + $0.note },
                        pageText: PageTextIndex.shared.text(for: b.id) ?? "")
        }
    }

    func ask(store: LibraryStore) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return }
        run += 1
        let current = run
        asked = q
        sources = []
        outcome = nil
        if LibraryQuestion.keywords(q).isEmpty {
            outcome = .nothing("Name a topic, for example: what did I save about pricing pages?")
            return
        }
        busy = true
        let documents = AskModel.documents(store: store)
        Task { @MainActor in
            let found = await Task.detached(priority: .userInitiated) { LibraryQuestion.retrieve(q, from: documents) }.value
            guard current == self.run else { return } // a newer question replaced this one
            self.sources = found
            if found.isEmpty {
                self.outcome = .nothing("Nothing in your library is about this.")
            } else if !AIAssistant.isSupported {
                self.outcome = .matches("Written answers need Apple Intelligence on macOS 26 or later, which isn’t available on this Mac. These bookmarks fit your question.")
            } else {
                let raw = await AIAssistant.generate(LibraryQuestion.prompt(q, sources: found), instructions: LibraryQuestion.instructions)
                guard current == self.run else { return }
                if let r = raw {
                    self.outcome = LibraryQuestion.parse(r, sources: found).map { .answer($0) }
                        ?? .matches("These bookmarks mention it, but they don’t clearly answer the question.")
                } else {
                    self.outcome = .matches("The on-device model couldn’t write an answer for this question.")
                }
            }
            self.busy = false
        }
    }
}

struct AskView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @ObservedObject private var model = AskModel.shared
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    TextField("What did I save about…", text: $model.question)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)
                        .focused($focused)
                        .onSubmit { model.ask(store: store) }
                    Button("Ask") { model.ask(store: store) }
                        .controlSize(.large)
                        .buttonStyle(.borderedProminent)
                        .disabled(model.question.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if !model.asked.isEmpty { Text(model.asked).font(.title3.weight(.semibold)) }
                if model.busy {
                    HStack { ProgressView().controlSize(.small); Text("Looking through your library…").foregroundStyle(.secondary) }
                }
                switch model.outcome {
                case .answer(let a)?:
                    Text(verbatim: a.text).font(.body).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    list("Sources") { a.cited.contains($0.id) }
                    if model.sources.contains(where: { !a.cited.contains($0.id) }) { list("Also related") { !a.cited.contains($0.id) } }
                    Text("Written on this Mac from the bookmarks above. It can be wrong: check the source.")
                        .font(.caption).foregroundStyle(.secondary)
                case .matches(let why)?:
                    Text(why).foregroundStyle(.secondary)
                    list("Matching bookmarks") { _ in true }
                case .nothing(let why)?:
                    Text(why).foregroundStyle(.secondary)
                case nil:
                    if !model.busy {
                        Text("Ask in your own words. Savelark looks in titles, tags, notes, highlights and saved pages. Everything stays on this Mac.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear { focused = true }
    }

    @ViewBuilder
    private func list(_ title: String, _ include: @escaping (AskSource) -> Bool) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        ForEach(Array(model.sources.enumerated()).filter { include($0.element) }, id: \.element.id) { n, s in
            if let b = store.bookmark(s.id), b.isLive { row(n + 1, b, s) }
        }
    }

    private func row(_ number: Int, _ b: Bookmark, _ s: AskSource) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)").font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(.secondary).frame(width: 16)
            FaviconView(bookmark: b, size: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(b.displayTitle).font(.headline).lineLimit(2)
                Text(b.host).font(.caption).foregroundStyle(.secondary)
                if !s.excerpt.isEmpty { Text(verbatim: s.excerpt).font(.callout).foregroundStyle(.secondary).lineLimit(3) }
            }
            Spacer(minLength: 8)
            if !b.isBook { Button("Read") { app.openReader(b.id) } }
            Button("Open") { app.open([b]) }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .contextMenu { BookmarkMenu(ids: [b.id]) }
    }
}
