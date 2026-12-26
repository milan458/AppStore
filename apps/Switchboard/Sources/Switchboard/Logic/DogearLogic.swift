import Foundation

struct DogearBookmark: Equatable, Identifiable {
    var id: UUID
    var title: String
    var url: URL
    var collectionID: UUID?
    var tags: [String]
    var isPinned: Bool
}

struct DogearCollection: Equatable, Identifiable {
    var id: UUID
    var name: String
    var symbol: String
}

struct DogearLibrary: Equatable {
    var bookmarks: [DogearBookmark] = []
    var collections: [DogearCollection] = []

    /// Reads Dogear's library.json (Dogear SPEC 7.3). Keeps live bookmarks only
    /// (`deleted == false && trashedAt == nil`), ignores unknown keys and skips records it can't read.
    static func parse(_ data: Data) -> DogearLibrary? {
        guard let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        var lib = DogearLibrary()
        for c in top["collections"] as? [[String: Any]] ?? [] {
            guard let id = uuid(c["id"]), !flag(c["deleted"]) else { continue }
            let name = c["name"] as? String ?? ""
            lib.collections.append(DogearCollection(id: id, name: name.isEmpty ? "Untitled" : name, symbol: c["symbol"] as? String ?? "folder"))
        }
        for b in top["bookmarks"] as? [[String: Any]] ?? [] {
            guard let id = uuid(b["id"]), !flag(b["deleted"]), b["trashedAt"] == nil || b["trashedAt"] is NSNull,
                  let raw = b["url"] as? String, let url = URL(string: raw), isOpenable(url) else { continue }
            let title = (b["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            lib.bookmarks.append(DogearBookmark(id: id, title: title.isEmpty ? (url.host ?? raw) : title, url: url,
                                                collectionID: uuid(b["collectionID"]), tags: b["tags"] as? [String] ?? [],
                                                isPinned: flag(b["isPinned"])))
        }
        return lib
    }

    /// Web pages, and from Dogear 1.2 local PDFs and imported books. Nothing else is opened on Dogear's word.
    private static func isOpenable(_ u: URL) -> Bool {
        switch u.scheme?.lowercased() {
        case "http", "https": return true
        case "file": return u.pathExtension.lowercased() == "pdf"
        case "dogear": return u.host == "book"
        default: return false
        }
    }

    private static func uuid(_ v: Any?) -> UUID? { (v as? String).flatMap { UUID(uuidString: $0) } }
    private static func flag(_ v: Any?) -> Bool { (v as? Bool) ?? false }

    func collectionName(_ id: UUID?) -> String? { id.flatMap { c in collections.first(where: { $0.id == c })?.name } }
}

enum DogearLinks {
    /// Every version answers dogear://; savelark:// exists only from 1.4 on.
    /// `dogear://collection/<UUID>` shows a collection, `…/open` opens all its bookmarks.
    static func collection(_ id: UUID, openAll: Bool) -> URL? {
        URL(string: "dogear://collection/\(id.uuidString)" + (openAll ? "/open" : ""))
    }
}
