import Foundation

enum ExportFormat: String, CaseIterable, Identifiable {
    case html, json, csv
    var id: String { rawValue }
    var title: String {
        switch self {
        case .html: return "HTML (any browser)"
        case .json: return "JSON (full Savelark backup)"
        case .csv: return "CSV (spreadsheets)"
        }
    }
    var fileExtension: String { rawValue }
}

@MainActor
enum Exporter {
    static func data(_ format: ExportFormat, store: LibraryStore) -> Data {
        switch format {
        case .html: return Data(html(store: store).utf8)
        case .json: return json(store: store)
        case .csv: return Data(csv(store: store).utf8)
        }
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Netscape bookmark file: importable by Safari, Chrome, Firefox, Arc, Raindrop, Pinboard…
    static func html(store: LibraryStore) -> String {
        var out = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <!-- This is an automatically generated file. Exported from Savelark. -->
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DL><p>

        """
        let byCollection = Dictionary(grouping: store.live, by: { $0.collectionID })

        func link(_ b: Bookmark, indent: String) -> String {
            var attrs = "HREF=\"\(escape(b.url))\" ADD_DATE=\"\(Int(b.createdAt.timeIntervalSince1970))\""
            if !b.tags.isEmpty { attrs += " TAGS=\"\(escape(b.tags.joined(separator: ",")))\"" }
            if b.isReadLater { attrs += " TOREAD=\"1\"" }
            var s = "\(indent)<DT><A \(attrs)>\(escape(b.displayTitle))</A>\n"
            let desc = [b.summary, b.note].filter { !$0.isEmpty }.joined(separator: "\n\n")
            if !desc.isEmpty { s += "\(indent)<DD>\(escape(desc))\n" }
            return s
        }

        func folder(_ node: CollectionNode, depth: Int) -> String {
            let indent = String(repeating: "    ", count: depth)
            var s = "\(indent)<DT><H3 ADD_DATE=\"\(Int(node.collection.createdAt.timeIntervalSince1970))\">\(escape(node.collection.name))</H3>\n"
            s += "\(indent)<DL><p>\n"
            for child in node.children ?? [] { s += folder(child, depth: depth + 1) }
            for b in SortOrder.oldest.sort(byCollection[node.collection.id] ?? []) { s += link(b, indent: indent + "    ") }
            s += "\(indent)</DL><p>\n"
            return s
        }

        for node in store.collectionTree { out += folder(node, depth: 1) }
        let unsorted = store.live.filter { $0.collectionID == nil || store.collection($0.collectionID) == nil }
        for b in SortOrder.oldest.sort(unsorted) { out += link(b, indent: "    ") }
        out += "</DL><p>\n"
        return out
    }

    static func json(store: LibraryStore) -> Data {
        var lib = store.library
        lib.bookmarks = lib.bookmarks.filter { !$0.deleted }
        lib.collections = lib.collections.filter { !$0.deleted }
        lib.filters = lib.filters.filter { !$0.deleted }
        lib.highlights = lib.highlights.filter { !$0.deleted }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? enc.encode(lib)) ?? Data()
    }

    static func csvField(_ s: String) -> String {
        if s.contains(",") || s.contains("\"") || s.contains("\n") || s.contains("\r") {
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }

    static func csv(store: LibraryStore) -> String {
        let iso = ISO8601DateFormatter()
        var lines = ["title,url,excerpt,note,tags,folder,created,favorite,read_later"]
        for b in SortOrder.oldest.sort(store.live) {
            let fields = [
                b.displayTitle, b.url, b.summary, b.note, b.tags.joined(separator: ", "),
                store.collectionPath(b.collectionID).replacingOccurrences(of: " › ", with: "/"),
                iso.string(from: b.createdAt), b.isPinned ? "true" : "false", b.isReadLater ? "true" : "false",
            ]
            lines.append(fields.map(csvField).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
