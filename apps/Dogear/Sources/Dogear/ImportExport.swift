import Foundation

struct ImportLink {
    var url: String
    var title: String
    var added: Date?
    var tags: [String] = []
    var note: String = ""
    var readLater: Bool = false
    var pinned: Bool = false
}

indirect enum ImportNode {
    case folder(name: String, children: [ImportNode])
    case link(ImportLink)

    var linkCount: Int {
        switch self {
        case .link: return 1
        case .folder(_, let children): return children.reduce(0) { $0 + $1.linkCount }
        }
    }
}

enum ImportError: Error {
    case unreadable(String)
    case permissionDenied(String)
    case empty

    var message: String {
        switch self {
        case .unreadable(let s): return s
        case .permissionDenied(let s): return s
        case .empty: return "No bookmarks were found in that file."
        }
    }
}

struct ChromiumProfile: Identifiable, Hashable {
    let browser: String
    let profileName: String
    let bookmarksFile: URL
    var id: String { bookmarksFile.path }
    var displayName: String { profileName.isEmpty ? browser : "\(browser) — \(profileName)" }
}

enum Importer {

    // MARK: Safari

    static var safariBookmarksURL: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Safari/Bookmarks.plist")
    }

    static func safari(from url: URL = safariBookmarksURL) throws -> [ImportNode] {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            let ns = error as NSError
            if ns.domain == NSCocoaErrorDomain && (ns.code == NSFileReadNoPermissionError || ns.code == 257) {
                throw ImportError.permissionDenied("macOS protects Safari's bookmarks. Give Dogear Full Disk Access, then try again.")
            }
            if let posix = ns.userInfo[NSUnderlyingErrorKey] as? NSError, posix.domain == NSPOSIXErrorDomain, posix.code == 1 {
                throw ImportError.permissionDenied("macOS protects Safari's bookmarks. Give Dogear Full Disk Access, then try again.")
            }
            throw ImportError.unreadable("Couldn't read Safari's bookmarks: \(error.localizedDescription)")
        }
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let root = plist as? [String: Any] else {
            throw ImportError.unreadable("Safari's bookmarks file isn't in the expected format.")
        }
        let nodes = safariChildren(root["Children"] as? [[String: Any]] ?? [])
        if nodes.isEmpty { throw ImportError.empty }
        return nodes
    }

    private static func safariChildren(_ items: [[String: Any]], readingList: Bool = false) -> [ImportNode] {
        var out: [ImportNode] = []
        for item in items {
            let type = item["WebBookmarkType"] as? String ?? ""
            if type == "WebBookmarkTypeList" {
                var title = item["Title"] as? String ?? "Folder"
                var isRL = readingList
                if title == "com.apple.ReadingList" { title = "Reading List"; isRL = true }
                if title == "BookmarksBar" { title = "Favorites" }
                if title == "BookmarksMenu" { title = "Bookmarks Menu" }
                let kids = safariChildren(item["Children"] as? [[String: Any]] ?? [], readingList: isRL)
                if !kids.isEmpty { out.append(.folder(name: title, children: kids)) }
            } else if type == "WebBookmarkTypeLeaf" {
                guard let url = item["URLString"] as? String, !url.isEmpty else { continue }
                let uri = item["URIDictionary"] as? [String: Any]
                let title = uri?["title"] as? String ?? ""
                var link = ImportLink(url: url, title: title, added: nil)
                if let rl = item["ReadingList"] as? [String: Any] {
                    link.added = rl["DateAdded"] as? Date
                    if let preview = rl["PreviewText"] as? String { link.note = preview }
                }
                link.readLater = readingList
                out.append(.link(link))
            }
        }
        return out
    }

    // MARK: Chromium family (Chrome, Brave, Edge, Arc, Vivaldi, Opera, Chromium)

    static let chromiumBrowsers: [(name: String, path: String)] = [
        ("Google Chrome", "Google/Chrome"),
        ("Brave", "BraveSoftware/Brave-Browser"),
        ("Microsoft Edge", "Microsoft Edge"),
        ("Arc", "Arc/User Data"),
        ("Vivaldi", "Vivaldi"),
        ("Chromium", "Chromium"),
        ("Opera", "com.operasoftware.Opera")
    ]

    static func findChromiumProfiles() -> [ChromiumProfile] {
        let fm = FileManager.default
        let appSupport = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        var result: [ChromiumProfile] = []
        for browser in chromiumBrowsers {
            let base = appSupport.appendingPathComponent(browser.path, isDirectory: true)
            guard fm.fileExists(atPath: base.path) else { continue }
            let names = profileNames(base)
            if fm.fileExists(atPath: base.appendingPathComponent("Bookmarks").path) {
                result.append(ChromiumProfile(browser: browser.name, profileName: "", bookmarksFile: base.appendingPathComponent("Bookmarks")))
            }
            let dirs = (try? fm.contentsOfDirectory(atPath: base.path)) ?? []
            for dir in dirs.sorted() where dir == "Default" || dir.hasPrefix("Profile ") {
                let file = base.appendingPathComponent(dir).appendingPathComponent("Bookmarks")
                if fm.fileExists(atPath: file.path) {
                    result.append(ChromiumProfile(browser: browser.name, profileName: names[dir] ?? dir, bookmarksFile: file))
                }
            }
        }
        return result
    }

    private static func profileNames(_ base: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: base.appendingPathComponent("Local State")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = json["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        for (dir, value) in cache {
            if let info = value as? [String: Any], let name = info["name"] as? String { out[dir] = name }
        }
        return out
    }

    static func chromium(from url: URL) throws -> [ImportNode] {
        guard let data = try? Data(contentsOf: url) else {
            throw ImportError.unreadable("Couldn't read \(url.path).")
        }
        return try chromium(data: data)
    }

    static func chromium(data: Data) throws -> [ImportNode] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let roots = json["roots"] as? [String: Any] else {
            throw ImportError.unreadable("That isn't a Chromium bookmarks file.")
        }
        var out: [ImportNode] = []
        let order = ["bookmark_bar", "other", "synced"]
        let keys = order + roots.keys.filter { !order.contains($0) }.sorted()
        for key in keys {
            guard let node = roots[key] as? [String: Any] else { continue }
            if let converted = chromiumNode(node) { out.append(converted) }
        }
        if out.isEmpty { throw ImportError.empty }
        return out
    }

    private static func chromiumNode(_ node: [String: Any]) -> ImportNode? {
        let type = node["type"] as? String ?? ""
        let name = node["name"] as? String ?? ""
        if type == "url" {
            guard let url = node["url"] as? String, !url.isEmpty else { return nil }
            return .link(ImportLink(url: url, title: name, added: chromiumDate(node["date_added"])))
        }
        if type == "folder" || node["children"] != nil {
            let kids = (node["children"] as? [[String: Any]] ?? []).compactMap { chromiumNode($0) }
            if kids.isEmpty { return nil }
            return .folder(name: name.isEmpty ? "Folder" : name, children: kids)
        }
        return nil
    }

    /// Chromium stores microseconds since 1601-01-01.
    private static func chromiumDate(_ value: Any?) -> Date? {
        guard let s = value as? String, let micro = Double(s), micro > 0 else { return nil }
        let seconds = micro / 1_000_000 - 11_644_473_600
        return Date(timeIntervalSince1970: seconds)
    }

    // MARK: Arc sidebar (pinned tabs and folders live outside the Bookmarks file)

    static var arcSidebarURL: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/Arc/StorableSidebar.json")
    }

    static func arcSidebar(from url: URL = arcSidebarURL) throws -> [ImportNode] {
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sidebar = json["sidebar"] as? [String: Any],
              let containers = sidebar["containers"] as? [Any] else {
            throw ImportError.unreadable("Couldn't read Arc's sidebar file.")
        }
        var items: [String: [String: Any]] = [:]
        var spaces: [[String: Any]] = []
        for c in containers {
            guard let dict = c as? [String: Any] else { continue }
            for entry in dict["items"] as? [Any] ?? [] {
                if let item = entry as? [String: Any], let id = item["id"] as? String { items[id] = item }
            }
            for entry in dict["spaces"] as? [Any] ?? [] {
                if let space = entry as? [String: Any] { spaces.append(space) }
            }
        }

        func build(_ id: String, depth: Int) -> ImportNode? {
            guard depth < 30, let item = items[id] else { return nil }
            if let dataDict = item["data"] as? [String: Any], let tab = dataDict["tab"] as? [String: Any] {
                guard let url = tab["savedURL"] as? String, !url.isEmpty else { return nil }
                let title = (item["title"] as? String) ?? (tab["savedTitle"] as? String) ?? ""
                return .link(ImportLink(url: url, title: title, added: nil))
            }
            let kids = (item["childrenIds"] as? [String] ?? []).compactMap { build($0, depth: depth + 1) }
            if kids.isEmpty { return nil }
            let title = (item["title"] as? String) ?? "Folder"
            return .folder(name: title, children: kids)
        }

        var out: [ImportNode] = []
        for space in spaces {
            let title = space["title"] as? String ?? "Space"
            let ids = space["containerIDs"] as? [String] ?? []
            // containerIDs looks like ["pinned", <id>, "unpinned", <id>]; only pinned tabs are kept.
            var pinnedRoot: String?
            for (i, v) in ids.enumerated() where v == "pinned" && i + 1 < ids.count { pinnedRoot = ids[i + 1] }
            guard let root = pinnedRoot, let rootItem = items[root] else { continue }
            let kids = (rootItem["childrenIds"] as? [String] ?? []).compactMap { build($0, depth: 1) }
            if !kids.isEmpty { out.append(.folder(name: title, children: kids)) }
        }
        if out.isEmpty { throw ImportError.empty }
        return out
    }

    // MARK: Netscape bookmark HTML (browsers, Raindrop, Pinboard, Pocket, Anybox…)

    private final class FolderBuilder {
        var name: String
        var children: [ImportNode] = []
        init(_ name: String) { self.name = name }
    }

    static func netscapeHTML(_ html: String) throws -> [ImportNode] {
        let pattern = "<h3([^>]*)>([\\s\\S]*?)</h3>|<dl[^>]*>|</dl>|<a\\s([^>]*)>([\\s\\S]*?)</a>|<dd>([^<]*)"
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { throw ImportError.empty }
        let ns = html as NSString
        let root = FolderBuilder("")
        var stack: [FolderBuilder?] = []
        var pendingFolder: String?
        var lastLinkOwner: FolderBuilder?

        func current() -> FolderBuilder {
            for b in stack.reversed() { if let b = b { return b } }
            return root
        }

        for m in re.matches(in: html, options: [], range: NSRange(location: 0, length: ns.length)) {
            let token = ns.substring(with: m.range).lowercased()
            if token.hasPrefix("<h3") {
                pendingFolder = MetadataFetcher.decodeEntities(ns.substring(with: m.range(at: 2))).trimmingCharacters(in: .whitespacesAndNewlines)
                lastLinkOwner = nil
            } else if token.hasPrefix("</dl") {
                if let top = stack.popLast(), let folder = top {
                    if !folder.children.isEmpty {
                        current().children.append(.folder(name: folder.name.isEmpty ? "Folder" : folder.name, children: folder.children))
                    }
                }
                lastLinkOwner = nil
            } else if token.hasPrefix("<dl") {
                if let name = pendingFolder {
                    stack.append(FolderBuilder(name))
                    pendingFolder = nil
                } else {
                    stack.append(nil)
                }
            } else if token.hasPrefix("<a") {
                let attrs = MetadataFetcher.attributes(of: "<a " + ns.substring(with: m.range(at: 3)) + ">")
                guard let href = attrs["href"], !href.isEmpty, !href.lowercased().hasPrefix("javascript:"), !href.lowercased().hasPrefix("place:") else { continue }
                let rawTitle = ns.substring(with: m.range(at: 4))
                let title = MetadataFetcher.decodeEntities(rawTitle.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                var link = ImportLink(url: MetadataFetcher.decodeEntities(href), title: title, added: nil)
                if let d = attrs["add_date"], let t = Double(d), t > 0 {
                    link.added = Date(timeIntervalSince1970: t > 100_000_000_000 ? t / 1000 : t)
                }
                if let tags = attrs["tags"], !tags.isEmpty {
                    link.tags = tags.split(whereSeparator: { $0 == "," }).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                }
                if attrs["toread"] == "1" { link.readLater = true }
                current().children.append(.link(link))
                lastLinkOwner = current()
            } else if token.hasPrefix("<dd") {
                let text = MetadataFetcher.decodeEntities(ns.substring(with: m.range(at: 5))).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty, let owner = lastLinkOwner, let last = owner.children.last, case .link(var link) = last {
                    link.note = text
                    owner.children[owner.children.count - 1] = .link(link)
                }
                lastLinkOwner = nil
            }
        }
        // Close anything left open.
        while let top = stack.popLast() {
            if let folder = top, !folder.children.isEmpty {
                current().children.append(.folder(name: folder.name, children: folder.children))
            }
        }
        if root.children.isEmpty { throw ImportError.empty }
        // Most exports wrap everything in a single top-level folder; unwrap it.
        if root.children.count == 1, case .folder(_, let kids) = root.children[0] { return kids }
        return root.children
    }

    // MARK: CSV (Raindrop, Pocket, generic)

    static func parseCSV(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = Array(text.unicodeScalars)
        if iterator.first == "\u{FEFF}" { iterator.removeFirst() }
        var i = 0
        while i < iterator.count {
            let c = iterator[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < iterator.count && iterator[i + 1] == "\"" {
                        field.unicodeScalars.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.unicodeScalars.append(c)
                }
            } else {
                if c == "\"" {
                    inQuotes = true
                } else if c == "," {
                    row.append(field); field = ""
                } else if c == "\n" || c == "\r" {
                    if c == "\r" && i + 1 < iterator.count && iterator[i + 1] == "\n" { i += 1 }
                    row.append(field); field = ""
                    if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                    row = []
                } else {
                    field.unicodeScalars.append(c)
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

    static func csv(_ text: String) throws -> [ImportNode] {
        let rows = parseCSV(text)
        guard rows.count > 1 else { throw ImportError.empty }
        let header = rows[0].map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
        func col(_ names: [String]) -> Int? {
            for n in names { if let i = header.firstIndex(of: n) { return i } }
            return nil
        }
        guard let urlCol = col(["url", "link", "href", "address"]) else {
            throw ImportError.unreadable("The CSV needs a column named “url”.")
        }
        let titleCol = col(["title", "name"])
        let tagsCol = col(["tags", "tag", "labels"])
        let folderCol = col(["folder", "collection", "category", "path"])
        let noteCol = col(["note", "notes", "comment"])
        let descCol = col(["description", "excerpt", "extended"])
        let dateCol = col(["created", "created_at", "date", "time_added", "added", "add_date"])
        let favCol = col(["favorite", "pinned", "starred", "favourite"])
        let statusCol = col(["status", "read_later", "toread", "unread"])

        let rootBuilder = FolderBuilder("")
        var folderBuilders: [String: FolderBuilder] = [:]
        var folderOrder: [String] = []

        func cell(_ row: [String], _ c: Int?) -> String {
            guard let c = c, c < row.count else { return "" }
            return row[c].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        for row in rows.dropFirst() {
            let url = cell(row, urlCol)
            if url.isEmpty { continue }
            var link = ImportLink(url: url, title: cell(row, titleCol), added: nil)
            let tags = cell(row, tagsCol)
            if !tags.isEmpty {
                link.tags = tags.split(whereSeparator: { $0 == "," || $0 == "|" || $0 == ";" })
                    .map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            }
            let note = cell(row, noteCol)
            let desc = cell(row, descCol)
            link.note = [note, desc].filter { !$0.isEmpty }.joined(separator: "\n\n")
            let date = cell(row, dateCol)
            if !date.isEmpty {
                if let t = Double(date) { link.added = Date(timeIntervalSince1970: t > 100_000_000_000 ? t / 1000 : t) }
                else { link.added = ISO8601Parsing.parse(date) }
            }
            let fav = cell(row, favCol).lowercased()
            link.pinned = fav == "true" || fav == "1" || fav == "yes"
            let status = cell(row, statusCol).lowercased()
            link.readLater = status == "unread" || status == "true" || status == "1" || status == "yes"

            let folder = cell(row, folderCol)
            if folder.isEmpty || folder.lowercased() == "unsorted" {
                rootBuilder.children.append(.link(link))
            } else {
                if folderBuilders[folder] == nil {
                    folderBuilders[folder] = FolderBuilder(folder)
                    folderOrder.append(folder)
                }
                folderBuilders[folder]?.children.append(.link(link))
            }
        }
        // Rebuild nested folders from "A/B" paths.
        var result = rootBuilder.children
        var tree: [String: FolderBuilder] = [:]
        var topLevel: [FolderBuilder] = []
        func builder(forPath path: [String]) -> FolderBuilder {
            let key = path.joined(separator: "/")
            if let b = tree[key] { return b }
            let b = FolderBuilder(path.last ?? "Folder")
            tree[key] = b
            if path.count == 1 {
                topLevel.append(b)
            }
            return b
        }
        var parentLinks: [(parentKey: String, childKey: String)] = []
        for path in folderOrder {
            let parts = path.split(separator: "/").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !parts.isEmpty else { continue }
            for depth in 1...parts.count {
                let sub = Array(parts.prefix(depth))
                let existed = tree[sub.joined(separator: "/")] != nil
                _ = builder(forPath: sub)
                if !existed && depth > 1 {
                    parentLinks.append((Array(parts.prefix(depth - 1)).joined(separator: "/"), sub.joined(separator: "/")))
                }
            }
            builder(forPath: parts).children.append(contentsOf: folderBuilders[path]?.children ?? [])
        }
        func materialize(_ b: FolderBuilder, key: String) -> ImportNode {
            var kids = b.children
            for link in parentLinks where link.parentKey == key {
                if let child = tree[link.childKey] { kids.append(materialize(child, key: link.childKey)) }
            }
            return .folder(name: b.name, children: kids)
        }
        for b in topLevel {
            let key = tree.first(where: { $0.value === b })?.key ?? b.name
            result.append(materialize(b, key: key))
        }
        if result.isEmpty { throw ImportError.empty }
        return result
    }

    // MARK: Applying an import

    /// Creates a top-level collection named `rootName` with the imported structure inside.
    /// Returns (added, skippedDuplicates).
    @MainActor
    static func apply(_ nodes: [ImportNode], rootName: String, store: LibraryStore, skipDuplicates: Bool) -> (Int, Int) {
        var folders: [Folder] = []
        var bookmarks: [Bookmark] = []
        var seen = Set<String>()
        if skipDuplicates {
            for b in store.library.bookmarks where b.trashedAt == nil { seen.insert(URLTools.normalizedKey(b.url)) }
        }
        var skipped = 0
        var order: Double = 0
        let rootSiblings = store.library.folders.filter { $0.parentID == nil }
        let root = Folder(name: rootName, parentID: nil, symbol: "square.and.arrow.down",
                          colorName: Palette.stableColorName(for: rootName),
                          sortIndex: (rootSiblings.map { $0.sortIndex }.max() ?? 0) + 1)
        folders.append(root)

        func walk(_ list: [ImportNode], parent: UUID) {
            for node in list {
                switch node {
                case .folder(let name, let children):
                    order += 1
                    let f = Folder(name: name, parentID: parent, symbol: "folder",
                                   colorName: Palette.stableColorName(for: name), sortIndex: order)
                    folders.append(f)
                    walk(children, parent: f.id)
                case .link(let link):
                    guard let url = URLTools.cleanURLString(link.url) ?? (link.url.contains(":") ? link.url : nil) else { continue }
                    let key = URLTools.normalizedKey(url)
                    if skipDuplicates && seen.contains(key) { skipped += 1; continue }
                    seen.insert(key)
                    var b = Bookmark(url: url, title: link.title, folderID: parent)
                    if let d = link.added { b.createdAt = d }
                    b.updatedAt = Date()
                    b.tags = store.normalizeTags(link.tags)
                    b.note = link.note
                    b.isReadLater = link.readLater
                    b.isPinned = link.pinned
                    bookmarks.append(b)
                }
            }
        }
        walk(nodes, parent: root.id)
        // Drop folders that ended up empty (everything inside was a duplicate).
        var used = Set<UUID>()
        for b in bookmarks { if let f = b.folderID { used.insert(f) } }
        var changed = true
        while changed {
            changed = false
            for f in folders where used.contains(f.id) {
                if let p = f.parentID, !used.contains(p) { used.insert(p); changed = true }
            }
        }
        folders = folders.filter { used.contains($0.id) }
        if !bookmarks.isEmpty {
            store.insertBookmarks(bookmarks.reversed(), folders: folders)
        }
        return (bookmarks.count, skipped)
    }
}

// MARK: - Export

enum Exporter {
    @MainActor
    static func netscapeHTML(store: LibraryStore) -> String {
        var out = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <!-- This is an automatically generated file. Exported from Dogear. -->
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DL><p>

        """
        let active = store.activeBookmarks
        var byFolder: [UUID?: [Bookmark]] = [:]
        let folderIDs = Set(store.library.folders.map { $0.id })
        for b in active {
            var f = b.folderID
            if let id = f, !folderIDs.contains(id) { f = nil }
            byFolder[f, default: []].append(b)
        }

        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        func writeLinks(_ list: [Bookmark], indent: String) {
            for b in list {
                var attrs = "HREF=\"\(esc(b.url))\" ADD_DATE=\"\(Int(b.createdAt.timeIntervalSince1970))\" LAST_MODIFIED=\"\(Int(b.updatedAt.timeIntervalSince1970))\""
                if !b.tags.isEmpty { attrs += " TAGS=\"\(esc(b.tags.joined(separator: ",")))\"" }
                if b.isReadLater { attrs += " TOREAD=\"1\"" }
                out += "\(indent)<DT><A \(attrs)>\(esc(b.displayTitle))</A>\n"
                let desc = [b.note, b.summary].filter { !$0.isEmpty }.joined(separator: "\n\n")
                if !desc.isEmpty { out += "\(indent)<DD>\(esc(desc))\n" }
            }
        }
        func writeFolders(_ nodes: [FolderNode], indent: String) {
            for n in nodes {
                out += "\(indent)<DT><H3 ADD_DATE=\"\(Int(n.folder.createdAt.timeIntervalSince1970))\">\(esc(n.folder.name))</H3>\n"
                out += "\(indent)<DL><p>\n"
                writeFolders(n.children ?? [], indent: indent + "    ")
                writeLinks(byFolder[n.folder.id] ?? [], indent: indent + "    ")
                out += "\(indent)</DL><p>\n"
            }
        }
        writeFolders(store.folderTree, indent: "    ")
        writeLinks(byFolder[nil] ?? [], indent: "    ")
        out += "</DL><p>\n"
        return out
    }

    @MainActor
    static func json(store: LibraryStore) throws -> Data {
        try Library.makeEncoder().encode(store.library)
    }

    @MainActor
    static func csv(store: LibraryStore) -> String {
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let iso = ISO8601DateFormatter()
        var lines = ["id,title,url,folder,tags,note,description,created,pinned,read_later"]
        for b in store.activeBookmarks {
            let folderPath = store.folderPath(b.folderID).replacingOccurrences(of: " › ", with: "/")
            lines.append([
                q(b.id.uuidString), q(b.displayTitle), q(b.url), q(folderPath), q(b.tags.joined(separator: ",")),
                q(b.note), q(b.summary), q(iso.string(from: b.createdAt)), b.isPinned ? "true" : "false", b.isReadLater ? "true" : "false"
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
