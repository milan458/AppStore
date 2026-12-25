import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// v1.1: on-device summary and tag suggestions with Apple's Foundation Models framework (macOS 26+,
/// Apple Intelligence on). Off by default. Everything stays on the Mac. On older systems, or builds without
/// the framework, `isSupported` is false and the UI hides every AI control.
@MainActor
final class AIAssistant: ObservableObject {
    static let shared = AIAssistant()

    @Published private(set) var running: Set<UUID> = []
    /// Suggested tags per bookmark (this Mac only; applied tags sync like any other edit).
    @Published var suggestions: [UUID: [String]] = [:]
    @Published private(set) var lastError: String?

    var enabled: Bool { UserDefaults.standard.bool(forKey: Prefs.aiEnabled) && AIAssistant.isSupported }

    /// True when the framework exists and the model can run on this Mac.
    static var isSupported: Bool { availabilityProblem == nil }

    /// nil when available; otherwise a short reason for Settings.
    static var availabilityProblem: String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return nil
            case .unavailable(let reason):
                return "Apple Intelligence isn’t available (\(String(describing: reason)))."
            @unknown default:
                return "Apple Intelligence isn’t available."
            }
        }
        return "Requires macOS 26 or later."
        #else
        return "Requires macOS 26 or later."
        #endif
    }

    /// Whether the framework could exist at all on this system (controls whether AI settings are shown).
    static var osSupportsFramework: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }

    /// Called for newly saved bookmarks. Waits briefly for the page metadata and archive text, then runs.
    func requestAfterSave(_ ids: [UUID]) {
        guard enabled else { return }
        for id in ids.prefix(5) { // a bulk paste shouldn't queue dozens of model runs
            Task { @MainActor in
                for _ in 0..<45 {
                    let store = AppState.shared.store
                    guard let b = store.bookmark(id) else { return }
                    let metaDone = b.metadataFetchedAt != nil
                    let archiveDone = !PageArchive.shared.isBusy(id)
                    if metaDone && archiveDone { break }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
                self.run(id)
            }
        }
    }

    func run(_ id: UUID, force: Bool = false) {
        guard AIAssistant.isSupported, !running.contains(id) else { return }
        guard force || enabled else { return }
        let store = AppState.shared.store
        guard let b = store.bookmark(id) else { return }
        let text = PageArchive.shared.article(id)?.text ?? ""
        let known = store.tagCounts.sorted { $0.count > $1.count }.prefix(60).map { $0.name }
        let prompt = AIAssistant.prompt(title: b.displayTitle, url: b.url, description: b.summary, text: text, knownTags: Array(known))
        running.insert(id)
        lastError = nil
        Task { @MainActor in
            let raw = await AIAssistant.generate(prompt)
            self.running.remove(id)
            guard let output = raw else {
                self.lastError = "The on-device model didn’t return a result for this page."
                return
            }
            let parsed = AIAssistant.parse(output)
            if !parsed.summary.isEmpty { store.setAISummary(id, parsed.summary) }
            let current = Set((store.bookmark(id)?.tags ?? []).map { $0.lowercased() })
            let fresh = parsed.tags.filter { !current.contains($0.lowercased()) }
            if UserDefaults.standard.bool(forKey: Prefs.aiAutoTags) {
                if !fresh.isEmpty {
                    // Not an undoable user action: add without touching the undo stack.
                    store.update(id) { b in b.tags = store.cleanTags(b.tags + fresh) }
                }
                self.suggestions[id] = nil
            } else {
                self.suggestions[id] = fresh
            }
        }
    }

    static func prompt(title: String, url: String, description: String, text: String, knownTags: [String]) -> String {
        let body = text.count > 2800 ? String(text.prefix(2800)) : text
        var p = """
        You help organise a personal bookmark library. Read the web page below and answer in exactly this format:
        SUMMARY: <one sentence, at most 25 words, saying what the page is about>
        TAGS: <2 to 5 short lowercase tags, comma separated>

        Prefer tags from this list when they fit: \(knownTags.isEmpty ? "(none yet)" : knownTags.joined(separator: ", "))

        Title: \(title)
        Address: \(url)
        """
        if !description.isEmpty { p += "\nDescription: \(description)" }
        if !body.isEmpty { p += "\nPage text:\n\(body)" }
        return p
    }

    struct Parsed {
        var summary = ""
        var tags: [String] = []
    }

    static func parse(_ output: String) -> Parsed {
        var r = Parsed()
        for rawLine in output.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            let lower = line.lowercased()
            if lower.hasPrefix("summary:") {
                r.summary = String(line.dropFirst("summary:".count)).trimmingCharacters(in: .whitespaces)
            } else if lower.hasPrefix("tags:") {
                let list = String(line.dropFirst("tags:".count))
                r.tags = list.split(separator: ",").map { tag -> String in
                    var t = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    while t.hasPrefix("#") { t.removeFirst() }
                    return t.trimmingCharacters(in: CharacterSet(charactersIn: ".*\"' "))
                }
                .filter { !$0.isEmpty && $0.count <= 32 }
            }
        }
        if r.summary.isEmpty, let first = output.split(separator: "\n").first {
            r.summary = String(first).trimmingCharacters(in: .whitespaces)
        }
        if r.summary.count > 240 { r.summary = String(r.summary.prefix(240)) + "…" }
        var seen = Set<String>()
        r.tags = Array(r.tags.filter { seen.insert($0).inserted }.prefix(5))
        return r
    }

    /// Runs the system model. nil on any failure (model unavailable, guardrails, context too long).
    static func generate(_ prompt: String, instructions: String? = nil) async -> String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            do {
                let session = instructions.map { LanguageModelSession(instructions: $0) } ?? LanguageModelSession()
                let response = try await session.respond(to: prompt)
                return response.content
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}
