import Foundation

// v1.3: how the browser extensions reach Savelark.
//
//   Chrome & co:  extension → DogearBridge (native messaging helper in the app bundle) → mailbox → Savelark
//   Safari:       extension → DogearSafari.appex (sandboxed handler)                    → mailbox → Savelark
//
// The mailbox is a folder only this user can read: `Bridge/requests` and `Bridge/replies` next to the library. Files
// instead of a socket, because a save then survives when Savelark isn't running, and because nothing listens on a port
// that a web page could try to reach. This file is compiled into the app, the helper and the Safari extension.

enum Bridge {
    static let version = 1
    static let hostName = "com.inertiaprojects.dogear"
    /// The only extensions the helper answers. The first is the ID of the unpacked extension (from `key` in its
    /// manifest). Add the IDs the stores assign: see Extension/store/PUBLISHING.md.
    static let extensionIDs = ["mjjnjfepnjcpimjghjjkllceooneaobk"]
    static var allowedOrigins: [String] { extensionIDs.map { "chrome-extension://\($0)/" } }

    static let maxMessage = 256 * 1024
    static let maxWaiting = 1000
    /// Questions are pointless once the popup has gone; saves are kept however long it takes.
    static let questionLifetime: TimeInterval = 30

    /// The user's real home folder, also inside a sandbox (where FileManager answers with the container).
    static var realHome: URL {
        if let p = getpwuid(getuid()), let dir = p.pointee.pw_dir { return URL(fileURLWithPath: String(cString: dir), isDirectory: true) }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static var defaultFolder: URL {
        if let dir = ProcessInfo.processInfo.environment["DOGEAR_DATA_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent("Bridge", isDirectory: true)
        }
        return realHome.appendingPathComponent("Library/Application Support/com.inertiaprojects.dogear/Bridge", isDirectory: true)
    }

    static func failure(_ code: String, _ message: String) -> [String: Any] {
        ["ok": false, "error": code, "message": message]
    }
}

/// A checked message. Everything from a browser is untrusted: unknown actions, wrong types and other addresses than web
/// pages are refused, and texts are cut to size.
enum BridgeRequest: Equatable {
    struct Save: Equatable {
        var url: String
        var title: String
        var note: String
        var tags: [String]
        var collectionID: UUID?
        var readLater: Bool
        /// Change the bookmark when the page is already saved (the popup showed its current values).
        var update: Bool
    }

    struct NewHighlight: Equatable {
        var url: String
        var title: String
        var text: String
        var prefix: String
        var suffix: String
    }

    case status(url: String?)
    case save(Save)
    case highlight(NewHighlight)
    case reveal(UUID)

    /// Must not be lost when Savelark can't answer in time.
    var isSave: Bool {
        switch self {
        case .save, .highlight: return true
        case .status, .reveal: return false
        }
    }

    init?(_ m: [String: Any]) {
        guard m["v"] as? Int == Bridge.version, let action = m["action"] as? String else { return nil }
        switch action {
        case "status":
            self = .status(url: BridgeRequest.webAddress(m["url"]))
        case "save":
            guard let url = BridgeRequest.webAddress(m["url"]) else { return nil }
            var tags: [String] = []
            for t in (m["tags"] as? [Any] ?? []).prefix(30) {
                let c = BridgeRequest.line(t, 60)
                if !c.isEmpty { tags.append(c) }
            }
            self = .save(Save(url: url, title: BridgeRequest.line(m["title"], 500), note: BridgeRequest.text(m["note"], 10_000), tags: tags,
                              collectionID: (m["collectionID"] as? String).flatMap { UUID(uuidString: $0) },
                              readLater: m["readLater"] as? Bool ?? false, update: m["update"] as? Bool ?? false))
        case "highlight":
            let text = BridgeRequest.text(m["text"], 5000)
            guard let url = BridgeRequest.webAddress(m["url"]), !text.isEmpty else { return nil }
            self = .highlight(NewHighlight(url: url, title: BridgeRequest.line(m["title"], 500), text: text,
                                           prefix: String(BridgeRequest.text(m["prefix"], 200, trim: false).suffix(40)),
                                           suffix: String(BridgeRequest.text(m["suffix"], 200, trim: false).prefix(40))))
        case "reveal":
            guard let id = (m["id"] as? String).flatMap({ UUID(uuidString: $0) }) else { return nil }
            self = .reveal(id)
        default:
            return nil
        }
    }

    static func webAddress(_ v: Any?) -> String? {
        guard let s = v as? String, s.utf8.count <= 8000, !s.contains(where: { $0.isWhitespace }),
              let c = URLComponents(string: s), ["http", "https"].contains(c.scheme?.lowercased() ?? ""),
              let host = c.host, !host.isEmpty, c.user == nil, c.password == nil else { return nil }
        return s
    }

    static func text(_ v: Any?, _ limit: Int, trim: Bool = true) -> String {
        guard let s = v as? String else { return "" }
        let clean = String(String.UnicodeScalarView(s.unicodeScalars.prefix(limit * 4).filter {
            $0 == "\n" || $0 == "\t" || !($0.properties.generalCategory == .control)
        }))
        return String((trim ? clean.trimmingCharacters(in: .whitespacesAndNewlines) : clean).prefix(limit))
    }

    static func line(_ v: Any?, _ limit: Int) -> String {
        text(v, limit * 2).split { $0.isWhitespace }.joined(separator: " ").prefix(limit).trimmingCharacters(in: .whitespaces)
    }
}

struct BridgeMailbox {
    var folder: URL
    var requests: URL { folder.appendingPathComponent("requests", isDirectory: true) }
    var replies: URL { folder.appendingPathComponent("replies", isDirectory: true) }

    init(folder: URL = Bridge.defaultFolder) { self.folder = folder }

    func create() throws {
        let fm = FileManager.default
        for f in [folder, requests, replies] {
            try fm.createDirectory(at: f, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    }

    /// Written under another name first, so the other side never reads half a file.
    private func write(_ data: Data, _ name: String, in f: URL) throws {
        let temporary = f.appendingPathComponent("." + name + ".part"), final = f.appendingPathComponent(name)
        try data.write(to: temporary)
        do { try FileManager.default.moveItem(at: temporary, to: final) } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    // MARK: Browser side

    enum SendError: Error { case tooMany }

    private func submit(_ data: Data) throws -> String {
        try create()
        let waiting = (try? FileManager.default.contentsOfDirectory(atPath: requests.path).count) ?? 0
        if waiting >= Bridge.maxWaiting { throw SendError.tooMany }
        let name = UUID().uuidString + ".json"
        try write(data, name, in: requests)
        return name
    }

    private func takeReply(_ name: String) -> [String: Any]? {
        let f = replies.appendingPathComponent(name)
        guard let d = try? Data(contentsOf: f) else { return nil }
        try? FileManager.default.removeItem(at: f)
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }

    /// Hands a message to Savelark and waits for the answer. `launch` starts Savelark; it is called when no answer comes
    /// quickly. A save that isn't answered in time stays in the mailbox and is reported as `queued`.
    func send(_ message: [String: Any], timeout: TimeInterval, launch: () -> Void) -> [String: Any] {
        guard let request = BridgeRequest(message), let data = try? JSONSerialization.data(withJSONObject: message), data.count <= Bridge.maxMessage else {
            return Bridge.failure("invalid", "Savelark can’t save this. It only accepts web pages.")
        }
        let start = Date()
        var name: String?
        var launched = false
        var problem = ""
        while true {
            if name == nil {
                do { name = try submit(data) } catch SendError.tooMany {
                    return Bridge.failure("unavailable", "Too many links are waiting for Savelark. Open Savelark first.")
                } catch { problem = error.localizedDescription } // before Savelark's first launch the folder may not be ours to make
            }
            if let n = name, let r = takeReply(n) { return r }
            let waited = Date().timeIntervalSince(start)
            if !launched, waited > 0.6 || name == nil { launched = true; launch() }
            if waited > timeout { break }
            usleep(waited < 2 ? 20_000 : 100_000)
        }
        guard let n = name else { return Bridge.failure("unavailable", "Savelark couldn’t be reached. " + problem) }
        if request.isSave {
            // Savelark may have picked it up in this very moment.
            if let r = takeReply(n) { return r }
            return ["ok": true, "queued": true]
        }
        try? FileManager.default.removeItem(at: requests.appendingPathComponent(n))
        return Bridge.failure("unavailable", "Savelark didn’t answer. Is it installed and open?")
    }

    // MARK: App side

    struct Waiting {
        var name: String
        var date: Date
        /// nil: not a message this version understands.
        var request: BridgeRequest?
    }

    /// Oldest first. Things that aren't small regular files are removed.
    func waiting() -> [Waiting] {
        let fm = FileManager.default
        var out: [Waiting] = []
        for name in (try? fm.contentsOfDirectory(atPath: requests.path)) ?? [] where name.hasSuffix(".json") && !name.hasPrefix(".") {
            let f = requests.appendingPathComponent(name)
            guard UUID(uuidString: String(name.dropLast(5))) != nil, let a = try? fm.attributesOfItem(atPath: f.path),
                  a[.type] as? FileAttributeType == .typeRegular, (a[.size] as? Int ?? .max) <= Bridge.maxMessage else {
                try? fm.removeItem(at: f)
                continue
            }
            guard let d = try? Data(contentsOf: f) else { continue }
            let m = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            out.append(Waiting(name: name, date: a[.modificationDate] as? Date ?? Date(), request: m.flatMap { BridgeRequest($0) }))
        }
        return out.sorted { $0.date < $1.date }
    }

    func reply(_ name: String, _ message: [String: Any]) {
        if let d = try? JSONSerialization.data(withJSONObject: message) { try? write(d, name, in: replies) }
    }

    func remove(_ name: String) { try? FileManager.default.removeItem(at: requests.appendingPathComponent(name)) }

    /// Answers nobody came back for, and files left by a crash.
    func cleanUp(olderThan age: TimeInterval = 3600) {
        let fm = FileManager.default
        for (f, all) in [(replies, true), (requests, false)] {
            for name in (try? fm.contentsOfDirectory(atPath: f.path)) ?? [] where all || name.hasSuffix(".part") {
                let u = f.appendingPathComponent(name)
                let date = (try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date ?? Date()
                if Date().timeIntervalSince(date) > age { try? fm.removeItem(at: u) }
            }
        }
    }
}
