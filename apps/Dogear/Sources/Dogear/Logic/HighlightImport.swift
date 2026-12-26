import Foundation

// v1.2: highlights from Kindle's "My Clippings.txt" and Readwise's CSV export.

struct ImportedHighlight: Equatable {
    var text: String
    var note: String = ""
    /// "Page 12 · Location 170–172", as far as the file says.
    var location: String = ""
    var color: HighlightColor = .yellow
    var createdAt: Date?
}

/// A book or article with its highlights.
struct HighlightSource: Equatable {
    var title: String
    var author: String
    var url: String?
    var tags: [String] = []
    var highlights: [ImportedHighlight]

    /// The same book gets the same key on every Mac.
    var key: String {
        let k = HighlightImport.squash(title) + "|" + HighlightImport.squash(author)
        return StableHash.uuid("book|" + k).uuidString.lowercased()
    }

    /// Where the bookmark points: the source's own link, or a Savelark address that shows the highlights.
    var bookmarkURL: String { url ?? "dogear://book/\(key)" }
}

struct HighlightImportSummary: Equatable {
    var highlights = 0
    var skipped = 0
    var sources = 0
    var newBookmarks = 0
}

enum HighlightImport {
    static func squash(_ s: String) -> String {
        s.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    // MARK: Kindle

    static func looksLikeKindle(_ text: String) -> Bool {
        text.components(separatedBy: .newlines).contains { $0.trimmingCharacters(in: .whitespaces) == "==========" }
    }

    private enum ClipKind { case highlight, note, bookmark }

    /// The kind is a word in the language of the Kindle's menus.
    private static func kind(of meta: String) -> ClipKind {
        // Only the part before the first "|" (the date can contain anything).
        let head = (meta.split(separator: "|").first.map(String.init) ?? meta).lowercased()
        let bookmark = ["bookmark", "lesezeichen", "signet", "marcador", "segnalibro", "bladwijzer", "ブックマーク", "书签", "закладка"]
        let note = ["note", "notiz", "nota", "notitie", "メモ", "笔记", "заметка"]
        if bookmark.contains(where: { head.contains($0) }) { return .bookmark }
        if note.contains(where: { head.contains($0) }) { return .note }
        return .highlight
    }

    static func parseKindle(_ raw: String) -> [HighlightSource] {
        struct Clip {
            var kind: ClipKind
            var text: String
            var page: String
            var location: (start: Int, end: Int)?
            var date: Date?
        }
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        var order: [String] = []
        var books: [String: (title: String, author: String, clips: [Clip])] = [:]

        for entry in text.components(separatedBy: "==========") {
            var lines = entry.components(separatedBy: "\n")
            while let f = lines.first, f.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
            guard lines.count >= 2 else { continue }
            let head = lines[0].trimmingCharacters(in: .whitespaces)
            let meta = lines[1].trimmingCharacters(in: .whitespaces)
            guard meta.hasPrefix("-") else { continue }
            let body = lines.dropFirst(2).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if books[head] == nil {
                let (t, a) = splitTitle(head)
                books[head] = (t, a, [])
                order.append(head)
            }
            let k = kind(of: meta)
            if k == .bookmark || body.isEmpty { continue }
            // "- Your Highlight on page 12 | location 170-172 | Added on Monday, 1 January 2024 10:00:00"
            let parts = meta.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            let positions = parts.count > 1 ? Array(parts.dropLast()) : parts
            var page = ""
            var location: (Int, Int)?
            for p in positions {
                let nums = numbers(in: p)
                guard let n = nums.first else { continue }
                let lower = p.lowercased()
                let isPage = ["page", "seite", "página", "pagina", "ページ", "页", "страниц"].contains { lower.contains($0) }
                if isPage {
                    page = String(n)
                } else {
                    location = (n, expandEnd(n, nums.count > 1 ? nums[1] : n))
                }
            }
            books[head]?.clips.append(Clip(kind: k, text: body, page: page, location: location, date: parts.last.flatMap(kindleDate)))
        }

        return order.compactMap { head in
            guard let book = books[head] else { return nil }
            var kept: [(clip: Clip, note: String)] = []
            for c in book.clips where c.kind == .highlight {
                // Changing a highlight on the Kindle adds a new entry and leaves the old one: keep the newer.
                if let i = kept.lastIndex(where: { old in
                    let a = squash(old.clip.text), b = squash(c.text)
                    guard a.contains(b) || b.contains(a) else { return false }
                    guard let x = old.clip.location, let y = c.location else { return a == b }
                    return x.start <= y.end && y.start <= x.end
                }) {
                    kept[i].clip = c
                } else {
                    kept.append((c, ""))
                }
            }
            for n in book.clips where n.kind == .note {
                // A note belongs to the highlight that ends where the note was made.
                let i = kept.firstIndex { h in
                    if let a = h.clip.location, let b = n.location { return a.start <= b.start && b.start <= a.end }
                    return !n.page.isEmpty && h.clip.page == n.page
                }
                if let i = i {
                    kept[i].note = kept[i].note.isEmpty ? n.text : kept[i].note + "\n" + n.text
                } else {
                    kept.append((n, "")) // a note on its own is still worth keeping
                }
            }
            if kept.isEmpty { return nil }
            let list = kept.map { k -> ImportedHighlight in
                var where_: [String] = []
                if !k.clip.page.isEmpty { where_.append("Page \(k.clip.page)") }
                if let l = k.clip.location { where_.append(l.start == l.end ? "Location \(l.start)" : "Location \(l.start)–\(l.end)") }
                return ImportedHighlight(text: k.clip.text, note: k.note, location: where_.joined(separator: " · "), createdAt: k.clip.date)
            }
            return HighlightSource(title: book.title, author: book.author, url: nil, highlights: list)
        }
    }

    /// "Title (Series) (Last, First)" → title and author: the author is in the last brackets.
    static func splitTitle(_ s: String) -> (String, String) {
        guard s.hasSuffix(")") else { return (s, "") }
        var depth = 0
        var i = s.endIndex
        while i > s.startIndex {
            i = s.index(before: i)
            if s[i] == ")" { depth += 1 }
            if s[i] == "(" {
                depth -= 1
                if depth == 0 { break }
            }
        }
        let title = s[..<i].trimmingCharacters(in: .whitespaces)
        if depth != 0 || title.isEmpty { return (s, "") }
        let author = s[s.index(after: i)...].dropLast().trimmingCharacters(in: .whitespaces)
        return (title, author)
    }

    private static func numbers(in s: String) -> [Int] {
        s.split { !("0"..."9").contains($0) }.compactMap { Int($0) }
    }

    /// Old Kindles shorten ranges: "1406-7" means 1406–1407.
    private static func expandEnd(_ start: Int, _ end: Int) -> Int {
        if end >= start { return end }
        let s = String(start), e = String(end)
        return Int(s.dropLast(e.count) + e) ?? start
    }

    private static func kindleDate(_ part: String) -> Date? {
        guard let r = part.range(of: "added on ", options: .caseInsensitive) else { return nil }
        let s = String(part[r.upperBound...]).trimmingCharacters(in: .whitespaces)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEEE, MMMM d, yyyy h:mm:ss a", "EEEE, d MMMM yyyy HH:mm:ss", "EEEE, d MMMM yy HH:mm:ss", "EEEE, MMMM d, yyyy, hh:mm a"] {
            f.dateFormat = format
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    // MARK: Readwise

    private static func column(_ s: String) -> String { squash(s) }

    static func looksLikeReadwise(header: [String]) -> Bool {
        let h = Set(header.map(column))
        return h.contains("highlight") && (h.contains("book title") || h.contains("title"))
    }

    static func parseReadwise(rows: [[String]]) -> [HighlightSource] {
        guard let header = rows.first?.map(column) else { return [] }
        func col(_ names: String...) -> Int? { names.lazy.compactMap { header.firstIndex(of: $0) }.first }
        guard let textCol = col("highlight"), let titleCol = col("book title", "title") else { return [] }
        let authorCol = col("book author", "author")
        let asinCol = col("amazon book id")
        let urlCol = col("source url", "url", "document url")
        let noteCol = col("note", "notes")
        let colorCol = col("color", "colour")
        let kindCol = col("location type")
        let locationCol = col("location")
        let dateCol = col("highlighted at", "date")
        let docTagsCol = col("document tags")

        var order: [String] = []
        var sources: [String: HighlightSource] = [:]
        for row in rows.dropFirst() {
            func v(_ i: Int?) -> String {
                guard let i = i, i < row.count else { return "" }
                return row[i].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let text = v(textCol), title = v(titleCol)
            if text.isEmpty || title.isEmpty { continue }
            let key = title + "\u{1F}" + v(authorCol)
            if sources[key] == nil {
                var url: String?
                let link = v(urlCol), asin = v(asinCol)
                if link.lowercased().hasPrefix("http") {
                    url = link
                } else if asin.count == 10, asin.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
                    url = "https://www.amazon.com/dp/" + asin
                }
                let tags = v(docTagsCol).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                sources[key] = HighlightSource(title: title, author: v(authorCol), url: url, tags: tags, highlights: [])
                order.append(key)
            }
            var h = ImportedHighlight(text: text, note: v(noteCol))
            let place = v(locationCol)
            if !place.isEmpty, place != "0" {
                let kind = v(kindCol).lowercased()
                h.location = (kind == "page" ? "Page " : kind == "location" ? "Location " : "Position ") + place
            }
            h.color = HighlightColor(rawValue: v(colorCol).lowercased()) ?? .yellow
            h.createdAt = parseDate(v(dateCol))
            sources[key]?.highlights.append(h)
        }
        return order.compactMap { sources[$0] }
    }

    /// Readwise writes "2024-01-05 10:20:30+00:00".
    private static func parseDate(_ s: String) -> Date? {
        if s.isEmpty { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        for format in ["yyyy-MM-dd HH:mm:ssXXXXX", "yyyy-MM-dd HH:mm:ss.SSSSSSXXXXX", "yyyy-MM-dd'T'HH:mm:ssXXXXX", "yyyy-MM-dd HH:mm:ss",
                       "MMMM d, yyyy h:mm:ss a", "yyyy-MM-dd"] {
            f.dateFormat = format
            if let d = f.date(from: s) { return d }
        }
        return nil
    }
}
