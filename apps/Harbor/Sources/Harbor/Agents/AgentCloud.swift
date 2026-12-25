import AppKit
import Foundation

// v1.21 Tasks on a GitHub repository, in Claude's cloud. LagoonDock opens claude.ai/code with the
// repository and the task filled in; the person picks the environment there and sends it.
// https://code.claude.com/docs/en/web-quickstart#pre-fill-sessions

enum AgentCloud {
    /// Longer addresses get cut off by browsers, so a long task goes over the clipboard instead.
    static let longest = 6000

    /// "owner/name" from what people paste: a slug, a web address or a git remote. nil when it is none of these.
    static func slug(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for start in ["https://github.com/", "http://github.com/", "ssh://git@github.com/", "git@github.com:", "github.com/"] where text.lowercased().hasPrefix(start) {
            text = String(text.dropFirst(start.count))
            break
        }
        if let end = text.firstIndex(where: { $0 == "?" || $0 == "#" }) { text = String(text[..<end]) }
        let parts = text.split(separator: "/").map(String.init)
        guard parts.count >= 2, !text.contains("://"), !text.contains("@") else { return nil }
        var name = parts[1]
        if name.lowercased().hasSuffix(".git") { name = String(name.dropLast(4)) }
        func fine(_ word: String) -> Bool {
            !word.isEmpty && word.count <= 100 && word != "." && word != ".."
                && word.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "-_.".unicodeScalars.contains($0)) }
        }
        return fine(parts[0]) && fine(name) ? parts[0] + "/" + name : nil
    }

    /// The form at claude.ai/code. `whole` is false when the task was too long to go with it.
    static func page(repo: String, task: String) -> (url: URL, whole: Bool)? {
        // Stricter than URLComponents, which leaves + and & in values alone.
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let place = repo.addingPercentEncoding(withAllowedCharacters: allowed.union(CharacterSet(charactersIn: "/"))),
              let words = task.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        let whole = words.utf8.count <= longest
        return URL(string: "https://claude.ai/code?repositories=\(place)" + (whole ? "&prompt=\(words)" : "")).map { ($0, whole) }
    }

    /// The GitHub repository a folder on this Mac is a copy of.
    static func repo(inFolder folder: String) -> String? {
        guard let config = try? String(contentsOfFile: folder + "/.git/config", encoding: .utf8) else { return nil }
        var section = ""
        var first: String?
        for line in config.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { section = line; continue }
            guard section.hasPrefix("[remote "), let equals = line.firstIndex(of: "="),
                  line[..<equals].trimmingCharacters(in: .whitespaces) == "url",
                  line.lowercased().contains("github.com"),
                  let slug = slug(String(line[line.index(after: equals)...])) else { continue }
            if section == "[remote \"origin\"]" { return slug }
            first = first ?? slug
        }
        return first
    }
}
