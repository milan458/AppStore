import Foundation

enum ImportError: Error {
    case permissionDenied(String)
    case notFound(String)
    case unreadable(String)

    var message: String {
        switch self {
        case .permissionDenied(let p):
            return "macOS blocked access to \(p). Give Savelark Full Disk Access (System Settings › Privacy & Security › Full Disk Access), then try again — or choose the file yourself."
        case .notFound(let p):
            return "Couldn’t find \(p)."
        case .unreadable(let why):
            return "Couldn’t read this file: \(why)"
        }
    }
}

/// A browser whose bookmarks Savelark can read directly from disk.
struct BrowserSource: Identifiable, Hashable {
    enum Kind: Hashable { case safari, chromium, arc }
    var id: String { name }
    var name: String
    var kind: Kind
    var path: String       // file (Safari) or browser data folder (Chromium)

    static var all: [BrowserSource] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let support = home + "/Library/Application Support"
        return [
            BrowserSource(name: "Safari", kind: .safari, path: home + "/Library/Safari/Bookmarks.plist"),
            BrowserSource(name: "Google Chrome", kind: .chromium, path: support + "/Google/Chrome"),
            BrowserSource(name: "Arc", kind: .arc, path: support + "/Arc"),
            BrowserSource(name: "Brave", kind: .chromium, path: support + "/BraveSoftware/Brave-Browser"),
            BrowserSource(name: "Microsoft Edge", kind: .chromium, path: support + "/Microsoft Edge"),
            BrowserSource(name: "Vivaldi", kind: .chromium, path: support + "/Vivaldi"),
            BrowserSource(name: "Chromium", kind: .chromium, path: support + "/Chromium"),
        ]
    }

    var isInstalled: Bool {
        FileManager.default.fileExists(atPath: path)
    }
}

enum Importer {
    // MARK: Browsers on disk

    static func importBrowser(_ source: BrowserSource) -> Result<[ImportedItem], ImportError> {
        switch source.kind {
        case .safari:
            let url = URL(fileURLWithPath: source.path)
            guard FileManager.default.fileExists(atPath: source.path) else { return .failure(.notFound("Safari’s bookmarks")) }
            do {
                let data = try Data(contentsOf: url)
                return parseSafariPlist(data)
            } catch {
                return .failure(.permissionDenied("Safari’s bookmarks"))
            }
        case .chromium:
            return importChromiumProfiles(root: source.path, browserName: source.name)
        case .arc:
            var items: [ImportedItem] = []
            // Arc keeps the sidebar (spaces, pinned tabs, folders) in StorableSidebar.json.
            let sidebar = URL(fileURLWithPath: source.path + "/StorableSidebar.json")
            if let data = try? Data(contentsOf: sidebar) {
                items.append(contentsOf: parseArcSidebar(data))
            }
            if case .success(let more) = importChromiumProfiles(root: source.path + "/User Data", browserName: "Arc") {
                items.append(contentsOf: more)
            }
            if items.isEmpty { return .failure(.notFound("Arc bookmarks")) }
            return .success(items)
        }
    }

    static func importChromiumProfiles(root: String, browserName: String) -> Result<[ImportedItem], ImportError> {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: root) else { return .failure(.notFound("\(browserName) bookmarks")) }
        let profiles = entries.filter { $0 == "Default" || $0.hasPrefix("Profile ") }.sorted()
        var items: [ImportedItem] = []
        for p in profiles {
            let file = URL(fileURLWithPath: root + "/" + p + "/Bookmarks")
            guard let data = try? Data(contentsOf: file) else { continue }
            var parsed = parseChromiumJSON(data)
            if profiles.count > 1 {
                let profileName = p == "Default" ? "Default profile" : p
                parsed = parsed.map { item in
                    var i = item
                    i.folderPath.insert(profileName, at: 0)
                    return i
                }
            }
            items.append(contentsOf: parsed)
        }
        if items.isEmpty { return .failure(.notFound("\(browserName) bookmarks")) }
        return .success(items)
    }

    // MARK: Files

    static func importFile(_ url: URL) -> Result<[ImportedItem], ImportError> {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return .failure(.permissionDenied(url.lastPathComponent))
        }
        let ext = url.pathExtension.lowercased()
        if ext == "plist" { return parseSafariPlist(data) }
        if ext == "csv" { return .success(parseCSV(String(decoding: data, as: UTF8.self))) }
        if ext == "json" || url.lastPathComponent == "Bookmarks" {
            return parseAnyJSON(data)
        }
        let text = String(decoding: data, as: UTF8.self)
        if text.range(of: "<DL", options: .caseInsensitive) != nil || text.range(of: "<A ", options: .caseInsensitive) != nil {
            return .success(parseNetscapeHTML(text))
        }
        if let r = try? parseAnyJSON(data).get(), !r.isEmpty { return .success(r) }
        // Last resort: one link per line / any URLs in the text.
        let urls = URLNormalizer.extractURLs(from: text)
        if urls.isEmpty { return .failure(.unreadable("no bookmarks found")) }
        return .success(urls.map { ImportedItem(url: $0, title: "") })
    }

    /// v1.2: Kindle's "My Clippings.txt" or a Readwise CSV. nil when the file is neither.
    static func highlightSources(_ data: Data) -> [HighlightSource]? {
        // Bookmark exports can be huge; the first lines are enough to tell.
        let start = String(decoding: data.prefix(20_000), as: UTF8.self)
        if HighlightImport.looksLikeKindle(start) {
            return HighlightImport.parseKindle(String(decoding: data, as: UTF8.self))
        }
        let firstLine = start.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").first ?? ""
        if let header = csvRows(firstLine).first, HighlightImport.looksLikeReadwise(header: header) {
            return HighlightImport.parseReadwise(rows: csvRows(String(decoding: data, as: UTF8.self)))
        }
        return nil
    }

    /// v1.2: the whole library of a Savelark JSON backup, for highlights, sessions and rules.
    static func dogearBackup(_ data: Data) -> Library? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if obj["formatVersion"] != nil, obj["bookmarks"] != nil { return try? JSONDecoder().decode(Library.self, from: data) }
        return nil
    }

    // MARK: Safari

    static func parseSafariPlist(_ data: Data) -> Result<[ImportedItem], ImportError> {
        guard let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return .failure(.unreadable("not a Safari bookmarks file"))
        }
        var items: [ImportedItem] = []
        func walk(_ node: [String: Any], path: [String], readingList: Bool) {
            let type = node["WebBookmarkType"] as? String ?? ""
            if type == "WebBookmarkTypeLeaf" {
                guard let u = node["URLString"] as? String else { return }
                let uri = node["URIDictionary"] as? [String: Any]
                let title = (uri?["title"] as? String) ?? (node["Title"] as? String) ?? ""
                var item = ImportedItem(url: u, title: title, folderPath: readingList ? [] : path)
                if let rl = node["ReadingList"] as? [String: Any] {
                    item.summary = (rl["PreviewText"] as? String) ?? ""
                    item.createdAt = rl["DateAdded"] as? Date
                    item.readLater = true
                } else if readingList {
                    item.readLater = true
                }
                items.append(item)
            } else if type == "WebBookmarkTypeList" {
                let title = node["Title"] as? String ?? ""
                var newPath = path
                var isRL = readingList
                switch title {
                case "", "BookmarksBar", "BookmarksMenu":
                    if title == "BookmarksBar" { newPath = path + ["Favorites"] }
                    if title == "BookmarksMenu" { newPath = path + ["Bookmarks Menu"] }
                case "com.apple.ReadingList":
                    isRL = true
                default:
                    newPath = path + [title]
                }
                for child in node["Children"] as? [[String: Any]] ?? [] {
                    walk(child, path: newPath, readingList: isRL)
                }
            }
            // WebBookmarkTypeProxy (History) is skipped.
        }
        walk(root, path: [], readingList: false)
        return .success(items)
    }

    // MARK: Chromium

    static func parseChromiumJSON(_ data: Data) -> [ImportedItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let roots = root["roots"] as? [String: Any] else { return [] }
        var items: [ImportedItem] = []
        func walk(_ node: [String: Any], path: [String]) {
            let type = node["type"] as? String ?? ""
            if type == "url" {
                guard let u = node["url"] as? String else { return }
                var item = ImportedItem(url: u, title: node["name"] as? String ?? "", folderPath: path)
                if let s = node["date_added"] as? String, let micro = Double(s), micro > 0 {
                    item.createdAt = Date(timeIntervalSince1970: micro / 1_000_000 - 11_644_473_600)
                }
                items.append(item)
            } else if type == "folder" {
                let name = node["name"] as? String ?? "Folder"
                for child in node["children"] as? [[String: Any]] ?? [] {
                    walk(child, path: path + [name])
                }
            }
        }
        let order = ["bookmark_bar", "other", "synced"]
        for key in order {
            if let node = roots[key] as? [String: Any] { walk(node, path: []) }
        }
        return items
    }

    /// Best effort: Arc's sidebar format is undocumented. Collects every saved tab with its folder names.
    static func parseArcSidebar(_ data: Data) -> [ImportedItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var items: [ImportedItem] = []
        var titlesByID: [String: (title: String, parent: String?)] = [:]
        var tabs: [(id: String, parent: String?, url: String, title: String)] = []

        func visit(_ value: Any) {
            if let dict = value as? [String: Any] {
                let id = dict["id"] as? String
                let parent = dict["parentID"] as? String
                if let id = id {
                    let title = (dict["title"] as? String) ?? ""
                    titlesByID[id] = (title, parent)
                }
                if let dataDict = dict["data"] as? [String: Any], let tab = dataDict["tab"] as? [String: Any],
                   let url = tab["savedURL"] as? String {
                    let title = (dict["title"] as? String) ?? (tab["savedTitle"] as? String) ?? ""
                    tabs.append((id ?? UUID().uuidString, parent, url, title))
                }
                for (_, v) in dict { visit(v) }
            } else if let arr = value as? [Any] {
                for v in arr { visit(v) }
            }
        }
        visit(root)

        var seen = Set<String>()
        for t in tabs {
            if seen.contains(t.url) { continue }
            seen.insert(t.url)
            var path: [String] = []
            var p = t.parent
            var guardCount = 0
            while let pid = p, let entry = titlesByID[pid], guardCount < 12 {
                if !entry.title.isEmpty { path.insert(entry.title, at: 0) }
                p = entry.parent
                guardCount += 1
            }
            items.append(ImportedItem(url: t.url, title: t.title, folderPath: ["Arc"] + path))
        }
        return items
    }

    // MARK: Netscape HTML (every browser's export, Pocket, Raindrop, Pinboard HTML…)

    static func parseNetscapeHTML(_ html: String) -> [ImportedItem] {
        let pattern = #"<DT>\s*<H3[^>]*>([\s\S]*?)</H3>|<DL[^>]*>|</DL>|<A\s([^>]*)>([\s\S]*?)</A>|<DD>([^<]*)"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = html as NSString
        var items: [ImportedItem] = []
        var stack: [String?] = []
        var pendingFolder: String?
        var lastWasLink = false
        var sawFirstDL = false

        for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let whole = ns.substring(with: m.range)
            let upper = whole.prefix(4).uppercased()
            if m.range(at: 1).location != NSNotFound {
                pendingFolder = MetadataFetcher.decodeEntities(ns.substring(with: m.range(at: 1))).trimmingCharacters(in: .whitespacesAndNewlines)
                lastWasLink = false
            } else if upper.hasPrefix("<DL") {
                if !sawFirstDL && pendingFolder == nil {
                    sawFirstDL = true
                    stack.append(nil)
                } else {
                    stack.append(pendingFolder)
                }
                sawFirstDL = true
                pendingFolder = nil
                lastWasLink = false
            } else if upper.hasPrefix("</DL") {
                if !stack.isEmpty { stack.removeLast() }
                lastWasLink = false
            } else if m.range(at: 2).location != NSNotFound {
                let attrs = MetadataFetcher.attributes(of: "<a " + ns.substring(with: m.range(at: 2)) + ">")
                guard let href = attrs["href"], !href.isEmpty, !href.lowercased().hasPrefix("javascript:"),
                      !href.lowercased().hasPrefix("place:") else { lastWasLink = false; continue }
                let title = MetadataFetcher.decodeEntities(ns.substring(with: m.range(at: 3)))
                    .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                var item = ImportedItem(url: MetadataFetcher.decodeEntities(href), title: title,
                                        folderPath: stack.compactMap { $0 }.filter { !$0.isEmpty })
                if let d = attrs["add_date"] ?? attrs["time_added"], let secs = Double(d), secs > 0 {
                    item.createdAt = Date(timeIntervalSince1970: secs > 10_000_000_000 ? secs / 1_000_000 : secs)
                }
                if let tags = attrs["tags"], !tags.isEmpty {
                    item.tags = tags.split(whereSeparator: { $0 == "," || $0 == "|" }).map { String($0).trimmingCharacters(in: .whitespaces) }
                }
                if attrs["toread"] == "1" || attrs["data-read-later"] == "1" { item.readLater = true }
                items.append(item)
                lastWasLink = true
            } else if m.range(at: 4).location != NSNotFound {
                if lastWasLink, !items.isEmpty {
                    let d = MetadataFetcher.decodeEntities(ns.substring(with: m.range(at: 4))).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !d.isEmpty { items[items.count - 1].summary = d }
                }
                lastWasLink = false
            }
        }
        return items
    }

    // MARK: JSON (Savelark, Pinboard, Chromium, generic arrays)

    static func parseAnyJSON(_ data: Data) -> Result<[ImportedItem], ImportError> {
        if let lib = try? JSONDecoder().decode(Library.self, from: data), !lib.bookmarks.isEmpty {
            return .success(fromLibrary(lib))
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) else {
            return .failure(.unreadable("invalid JSON"))
        }
        if let dict = obj as? [String: Any] {
            if dict["roots"] != nil { return .success(parseChromiumJSON(data)) }
            for key in ["items", "bookmarks", "links", "data"] {
                if let arr = dict[key] as? [[String: Any]] { return .success(parseGenericArray(arr)) }
            }
        }
        if let arr = obj as? [[String: Any]] {
            return .success(parseGenericArray(arr))
        }
        return .failure(.unreadable("unrecognised JSON layout"))
    }

    static func fromLibrary(_ lib: Library) -> [ImportedItem] {
        var names: [UUID: BookmarkCollection] = [:]
        for c in lib.collections where !c.deleted { names[c.id] = c }
        func path(_ id: UUID?) -> [String] {
            var result: [String] = []
            var current = id
            var guardCount = 0
            while let cid = current, let c = names[cid], guardCount < 32 {
                result.insert(c.name, at: 0)
                current = c.parentID
                guardCount += 1
            }
            return result
        }
        return lib.bookmarks.filter { $0.isLive }.map { b in
            ImportedItem(url: b.url, title: b.title, summary: b.summary, note: b.note, tags: b.tags,
                         folderPath: path(b.collectionID), createdAt: b.createdAt, readLater: b.isReadLater, pinned: b.isPinned)
        }
    }

    /// Pinboard (`href`, `description`, `extended`, `tags`, `toread`, `time`), Raindrop-like and generic layouts.
    static func parseGenericArray(_ arr: [[String: Any]]) -> [ImportedItem] {
        var items: [ImportedItem] = []
        for d in arr {
            guard let url = (d["href"] ?? d["url"] ?? d["link"] ?? d["uri"]) as? String else { continue }
            let isPinboard = d["href"] != nil
            let title = (isPinboard ? d["description"] : (d["title"] ?? d["name"])) as? String ?? ""
            let summary = (isPinboard ? d["extended"] : (d["excerpt"] ?? d["description"])) as? String ?? ""
            var item = ImportedItem(url: url, title: title, summary: summary)
            item.note = (d["note"] as? String) ?? ""
            if let tags = d["tags"] as? [String] {
                item.tags = tags
            } else if let tags = d["tags"] as? String {
                let sep: Character = tags.contains(",") ? "," : " "
                item.tags = tags.split(separator: sep).map { String($0).trimmingCharacters(in: .whitespaces) }
            }
            if let folder = (d["folder"] ?? d["collection"]) as? String, !folder.isEmpty {
                item.folderPath = folder.split(separator: "/").map { String($0).trimmingCharacters(in: .whitespaces) }
            }
            if let toread = d["toread"] as? String { item.readLater = toread == "yes" }
            if let fav = d["favorite"] as? Bool { item.pinned = fav }
            if let time = (d["time"] ?? d["created"] ?? d["created_at"]) as? String { item.createdAt = parseDate(time) }
            items.append(item)
        }
        return items
    }

    // MARK: CSV (Raindrop export and generic)

    static func parseCSV(_ text: String) -> [ImportedItem] {
        let rows = csvRows(text)
        guard let header = rows.first?.map({ $0.lowercased().trimmingCharacters(in: .whitespaces) }) else { return [] }
        func col(_ names: [String]) -> Int? {
            for n in names { if let i = header.firstIndex(of: n) { return i } }
            return nil
        }
        guard let urlCol = col(["url", "link", "href", "uri"]) else { return [] }
        let titleCol = col(["title", "name"])
        let summaryCol = col(["excerpt", "description", "extended"])
        let noteCol = col(["note", "notes"])
        let tagsCol = col(["tags", "tag"])
        let folderCol = col(["folder", "collection", "path"])
        let createdCol = col(["created", "created_at", "date", "time", "added"])
        let favCol = col(["favorite", "favourite", "pinned", "starred"])

        var items: [ImportedItem] = []
        for row in rows.dropFirst() {
            func v(_ i: Int?) -> String {
                guard let i = i, i < row.count else { return "" }
                return row[i].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let url = v(urlCol)
            if url.isEmpty { continue }
            var item = ImportedItem(url: url, title: v(titleCol), summary: v(summaryCol))
            item.note = v(noteCol)
            let tags = v(tagsCol)
            if !tags.isEmpty {
                let sep: Character = tags.contains(",") ? "," : " "
                item.tags = tags.split(separator: sep).map { String($0).trimmingCharacters(in: .whitespaces) }
            }
            let folder = v(folderCol)
            if !folder.isEmpty && folder.lowercased() != "unsorted" {
                item.folderPath = folder.split(separator: "/").map { String($0).trimmingCharacters(in: .whitespaces) }
            }
            item.createdAt = parseDate(v(createdCol))
            let fav = v(favCol).lowercased()
            item.pinned = fav == "true" || fav == "1" || fav == "yes"
            items.append(item)
        }
        return items
    }

    static func csvRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var chars = Array(text)
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else {
                if c == "\"" {
                    inQuotes = true
                } else if c == "," {
                    row.append(field)
                    field = ""
                } else if c == "\n" || c == "\r\n" || c == "\r" {
                    row.append(field)
                    field = ""
                    if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                    row = []
                } else {
                    field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }

    static func parseDate(_ s: String) -> Date? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return nil }
        if let n = Double(t), n > 0 {
            return Date(timeIntervalSince1970: n > 10_000_000_000 ? n / 1000 : n)
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: t) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: t) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] {
            f.dateFormat = format
            if let d = f.date(from: t) { return d }
        }
        return nil
    }
}
