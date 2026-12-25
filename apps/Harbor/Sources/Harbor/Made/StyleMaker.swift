import AppKit
import SwiftUI

/// Has Claude design a style: one question to the Claude Code on this Mac, with every tool turned
/// off, in an empty folder. What comes back is read as a drawing and nothing else.
@MainActor
final class StyleMaker: ObservableObject {
    static let shared = StyleMaker()

    enum Stage: Equatable {
        case idle, designing, fixing(Int)
        var title: String {
            switch self {
            case .idle: return ""
            case .designing: return "Claude is designing it"
            case .fixing(let count): return "Putting \(count == 1 ? "one thing" : "\(count) things") right"
            }
        }
    }

    @Published private(set) var kind: WidgetKind = .clock
    @Published var ask = ""
    @Published private(set) var stage: Stage = .idle
    @Published private(set) var started: Date?
    @Published private(set) var problem: String?
    /// The style on show, and what it was before the last change.
    @Published private(set) var shownID: String?
    @Published private(set) var before: MadeStyle?

    private var process: AgentProcess?
    /// Which run a late answer belongs to.
    private var run = 0
    private var best: MadeReader?

    static let kinds: [WidgetKind] = MadeCatalog.widgets.compactMap { WidgetKind(rawValue: $0) }
    static let patience: TimeInterval = 360

    var isWorking: Bool { stage != .idle }
    var shown: MadeStyle? { shownID.flatMap { MadeStyles.shared.style($0) } }
    private var shelf: MadeShelf { MadeCatalog.shelf(kind.rawValue) ?? MadeShelf() }

    func choose(_ kind: WidgetKind) {
        guard !isWorking, StyleMaker.kinds.contains(kind), kind != self.kind else { return }
        self.kind = kind
        show(MadeStyles.shared.styles(for: kind).last?.id)
    }

    func show(_ id: String?) {
        guard !isWorking else { return }
        if let id = id, let style = MadeStyles.shared.style(id), let kind = WidgetKind(rawValue: style.widget) { self.kind = kind }
        shownID = id
        before = nil
        problem = nil
        ask = ""
    }

    // MARK: Making

    /// Makes a new style, or changes the one on show.
    func make(changing: Bool) {
        let words = ask.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isWorking, !words.isEmpty else { return }
        let center = AgentCenter.shared
        guard let path = center.path(.claude) else {
            problem = center.found == nil ? "Still looking for Claude Code. Try again in a moment." : "Claude Code isn't on this Mac. Get it below, or ask Claude yourself and paste the answer."
            center.find()
            return
        }
        let old = changing ? shown : nil
        let request = old.map { MadeBrief.change(title: kind.title, spans: kind.madeSpans, shelf: shelf, style: $0, ask: words) }
            ?? MadeBrief.request(title: kind.title, spans: kind.madeSpans, shelf: shelf, ask: words)
        run += 1
        best = nil
        problem = nil
        started = Date()
        stage = .designing
        send(request, words: words, old: old, path: path, first: true)
        let mine = run
        DispatchQueue.main.asyncAfter(deadline: .now() + StyleMaker.patience) {
            MainActor.assumeIsolated {
                let maker = StyleMaker.shared
                if maker.run == mine, maker.isWorking { maker.give(up: "Claude took too long. Try again, or ask for something simpler.") }
            }
        }
    }

    func stop() {
        guard isWorking else { return }
        give(up: nil)
    }

    private func send(_ request: String, words: String, old: MadeStyle?, path: String, first: Bool) {
        let folder = Persistence.url("style-maker")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let arguments = ["-p", "--output-format", "json", "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--no-session-persistence",
                         "--system-prompt", MadeBrief.rules]
        let process = AgentProcess(path: path, arguments: arguments, folder: folder.path, searchPath: AgentCenter.shared.found?.searchPath ?? "/usr/bin:/bin")
        let mine = run
        var output = Data()
        do {
            try process.start(onLine: { line in
                if output.count < 2_000_000 { output.append(line) }
            }, onExit: { status, errors in
                let maker = StyleMaker.shared
                guard maker.run == mine, maker.isWorking else { return }
                maker.process = nil
                maker.answered(output, status: status, errors: errors, request: request, words: words, old: old, path: path, first: first)
            })
        } catch {
            give(up: "Claude Code could not be started: \(error.localizedDescription)")
            return
        }
        self.process = process
        // As input, so nothing in it can be read as an option.
        process.write(Data(request.utf8))
        process.closeInput()
    }

    private func answered(_ output: Data, status: Int32, errors: String, request: String, words: String, old: MadeStyle?, path: String, first: Bool) {
        let reply = (try? JSONSerialization.jsonObject(with: output)) as? [String: Any]
        let text = reply?["result"] as? String ?? ""
        guard let _ = reply, reply?["is_error"] as? Bool != true, status == 0 else {
            if best?.style != nil { return finish(words, old) }
            return give(up: StyleMaker.explain(text.isEmpty ? errors : text))
        }
        let read = MadeReader.read(text, widget: kind.rawValue, spans: kind.madeSpans, ask: words, id: old?.id ?? MadeStyle.newID())
        if StyleMaker.isBetter(read, than: best) { best = read }
        // One more go when something is off: Claude can't see its drawing, but it can be told what was measured.
        if first, read.style == nil || !read.notes.isEmpty {
            stage = .fixing(max(1, read.notes.count))
            return send(MadeBrief.again(request, answer: text, notes: read.notes), words: words, old: old, path: path, first: false)
        }
        finish(words, old)
    }

    static func isBetter(_ new: MadeReader, than old: MadeReader?) -> Bool {
        guard let old = old, let had = old.style else { return true }
        guard let has = new.style else { return false }
        return has.drawings.count != had.drawings.count ? has.drawings.count > had.drawings.count : new.notes.count <= old.notes.count
    }

    private func finish(_ words: String, _ old: MadeStyle?) {
        guard var style = best?.style else { return give(up: "Claude's answer was not a drawing LagoonDock can use. Try again, or say it differently.") }
        if let old = old {
            style.name = old.name
            style.ask = old.ask + " · " + words
            style.made = old.made
        }
        MadeStyles.shared.save(style)
        rest()
        shownID = style.id
        before = old
        ask = ""
    }

    private func give(up reason: String?) {
        process?.stop()
        rest()
        problem = reason
    }

    private func rest() {
        run += 1
        process = nil
        best = nil
        stage = .idle
        started = nil
    }

    /// Said by the program, in words that say what to do.
    static let signInProblem = "Claude Code isn't signed in on this Mac, or its sign-in has run out. Sign in, then try again."

    static func explain(_ text: String) -> String {
        let low = text.lowercased()
        if low.contains("unknown option") { return "Your Claude Code is too old for this. Run “claude update” in Terminal, then try again." }
        if AgentText.needsSignIn(text) || low.contains("api key") { return signInProblem }
        let line = text.split(separator: "\n").first.map(String.init) ?? ""
        return line.isEmpty ? "Claude Code stopped without an answer." : String(line.prefix(220))
    }

    func undo() {
        guard let old = before, !isWorking else { return }
        MadeStyles.shared.save(old)
        before = nil
    }

    func forget(_ id: String) {
        guard !isWorking else { return }
        MadeStyles.shared.remove(id)
        if shownID == id { show(MadeStyles.shared.styles(for: kind).last?.id) }
    }

    // MARK: Without Claude Code

    /// Everything Claude needs, for pasting into any Claude chat.
    func question() -> String {
        let words = ask.trimmingCharacters(in: .whitespacesAndNewlines)
        return MadeBrief.rules + "\n\n" + MadeBrief.request(title: kind.title, spans: kind.madeSpans, shelf: shelf, ask: words.isEmpty ? "Surprise me." : words)
    }

    /// Takes an answer, or a style someone copied. The style says which widget it is for; an answer doesn't.
    func take(_ text: String) {
        guard !isWorking else { return }
        let named = (MadeReader.object(in: text)?["widget"] as? String).flatMap { WidgetKind(rawValue: $0) }.flatMap { StyleMaker.kinds.contains($0) ? $0 : nil }
        let kind = named ?? self.kind
        let read = MadeReader.read(text, widget: kind.rawValue, spans: kind.madeSpans, ask: ask)
        guard let style = read.style else {
            problem = "That isn't a widget style. Copy Claude's whole answer, from the first { to the last }."
            return
        }
        MadeStyles.shared.save(style)
        show(style.id)
    }
}
