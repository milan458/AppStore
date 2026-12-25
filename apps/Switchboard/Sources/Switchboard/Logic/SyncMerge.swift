import Foundation

// Folder sync, pure part. The configuration is flattened into small records (one per menu bar item,
// menu entry, profile, and one per list order), each with its own time stamp. Every Mac writes only its
// own file and merges the others record by record, so edits to different actions never overwrite each
// other. Works on plain JSON objects; decoding into the app's types happens elsewhere.

struct SyncRecord: Codable, Equatable {
    /// Canonical JSON of the item without its children, or of an id list for order records.
    var payload: String
    /// Key of the containing record (menu entries only).
    var parent: String? = nil
    /// Key of the menu bar item it belongs to; the fallback home if parents ever form a loop.
    var bar: String? = nil
    var deleted: Bool = false
    /// Stamps of the content and of the position, merged separately: editing an action on one Mac
    /// and moving it on another keeps both changes.
    var modified: Date
    var moved: Date
}

struct SyncSnapshot: Codable, Equatable {
    var payload: String
    var parent: String?
    var bar: String?
}

struct SyncState: Codable, Equatable {
    var records: [String: SyncRecord] = [:]
    /// The local configuration as last seen, to notice local edits.
    var shadow: [String: SyncSnapshot] = [:]
}

enum SyncMerge {
    typealias Object = [String: Any]
    static let barOrder = "order:bars"
    static let profileOrder = "order:profiles"
    static let tombstoneLifetime: TimeInterval = 180 * 86_400

    static func canonical(_ o: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]) else { return "" }
        return String(decoding: d, as: UTF8.self)
    }

    private static func parse(_ s: String) -> Any? { try? JSONSerialization.jsonObject(with: Data(s.utf8)) }

    // MARK: Flatten / build

    /// `content` = { bars: [...], profiles: [...] } as encoded by the app.
    static func flatten(_ content: Object) -> [String: SyncSnapshot] {
        var out: [String: SyncSnapshot] = [:]
        func order(_ key: String, _ items: [Object]) {
            out[key] = SyncSnapshot(payload: canonical(items.compactMap { $0["id"] as? String }), parent: nil, bar: nil)
        }
        func nodes(_ list: [Object], parent: String, bar: String) {
            order("order:" + parent, list)
            for var n in list {
                guard let id = n["id"] as? String else { continue }
                let children = n["children"] as? [Object] ?? []
                n["children"] = nil
                let key = "node:" + id
                out[key] = SyncSnapshot(payload: canonical(n), parent: parent, bar: bar)
                if !children.isEmpty || n["kind"] as? String == "submenu" { nodes(children, parent: key, bar: bar) }
            }
        }
        let bars = content["bars"] as? [Object] ?? []
        order(barOrder, bars)
        for var b in bars {
            guard let id = b["id"] as? String else { continue }
            let list = b["nodes"] as? [Object] ?? []
            b["nodes"] = nil
            out["bar:" + id] = SyncSnapshot(payload: canonical(b), parent: nil, bar: nil)
            nodes(list, parent: "bar:" + id, bar: "bar:" + id)
        }
        let profiles = content["profiles"] as? [Object] ?? []
        order(profileOrder, profiles)
        for p in profiles {
            if let id = p["id"] as? String { out["profile:" + id] = SyncSnapshot(payload: canonical(p), parent: nil, bar: nil) }
        }
        return out
    }

    /// Rebuilds { bars, profiles } from the live records.
    static func build(_ records: [String: SyncRecord]) -> Object {
        let live = records.filter { !$0.value.deleted }
        var children: [String: [String]] = [:]
        for (k, r) in live where k.hasPrefix("node:") { children[r.parent ?? "", default: []].append(k) }

        func sorted(_ keys: [String], by orderKey: String) -> [String] {
            let ids = live[orderKey].flatMap { parse($0.payload) as? [String] } ?? []
            var rank: [String: Int] = [:]
            for (i, id) in ids.enumerated() where rank[id] == nil { rank[id] = i }
            func position(_ k: String) -> Int { rank[String(k[k.index(after: k.firstIndex(of: ":")!)...])] ?? Int.max }
            return keys.sorted { a, b in
                let x = position(a), y = position(b)
                return x != y ? x < y : (live[a]!.modified, a) < (live[b]!.modified, b)
            }
        }
        var placed = Set<String>()
        func nodes(under key: String) -> [Object] {
            sorted(children[key] ?? [], by: "order:" + key).compactMap { k in
                guard placed.insert(k).inserted, var o = live[k].flatMap({ parse($0.payload) as? Object }) else { return nil }
                o["children"] = nodes(under: k)
                return o
            }
        }
        var bars: [Object] = []
        var barKeys: [String] = []
        for k in sorted(live.keys.filter { $0.hasPrefix("bar:") }, by: barOrder) {
            guard var o = live[k].flatMap({ parse($0.payload) as? Object }) else { continue }
            o["nodes"] = nodes(under: k)
            bars.append(o)
            barKeys.append(k)
        }
        // Two submenus moved into each other on two Macs: neither is reachable. Put them back in their item.
        for k in live.keys.filter({ $0.hasPrefix("node:") }).sorted() where !placed.contains(k) {
            guard isLoop(k, live), let home = live[k]?.bar, let i = barKeys.firstIndex(of: home), placed.insert(k).inserted,
                  var o = live[k].flatMap({ parse($0.payload) as? Object }) else { continue }
            o["children"] = nodes(under: k)
            bars[i]["nodes"] = (bars[i]["nodes"] as? [Object] ?? []) + [o]
        }
        let profiles = sorted(live.keys.filter { $0.hasPrefix("profile:") }, by: profileOrder).compactMap { live[$0].flatMap { parse($0.payload) as? Object } }
        return ["bars": bars, "profiles": profiles]
    }

    private static func isLoop(_ key: String, _ live: [String: SyncRecord]) -> Bool {
        var seen: Set<String> = [key]
        var k = key
        while let p = live[k]?.parent, live[p] != nil {
            if p == key { return true }
            if !seen.insert(p).inserted { return false }
            k = p
        }
        return false
    }

    // MARK: Stamps and merging

    /// Records local edits made since `state.shadow`.
    static func recordLocal(_ state: inout SyncState, current: [String: SyncSnapshot], now: Date) {
        /// Later than both now and the old stamp, so a local edit always wins over what it replaces,
        /// even if another Mac's clock runs ahead.
        func stamp(_ old: Date?) -> Date { old.map { max(now, $0.addingTimeInterval(0.001)) } ?? now }
        for (k, snap) in current {
            guard var r = state.records[k] else {
                state.records[k] = SyncRecord(payload: snap.payload, parent: snap.parent, bar: snap.bar, modified: now, moved: now)
                continue
            }
            let before = state.shadow[k]
            if before?.payload != snap.payload || (r.deleted && before == nil) {
                r.payload = snap.payload
                r.deleted = false
                r.modified = stamp(r.modified)
            }
            if before?.parent != snap.parent || before?.bar != snap.bar {
                r.parent = snap.parent
                r.bar = snap.bar
                r.moved = stamp(r.moved)
            }
            state.records[k] = r
        }
        for k in state.shadow.keys where current[k] == nil {
            if var r = state.records[k], !r.deleted {
                r.deleted = true
                r.modified = stamp(r.modified)
                state.records[k] = r
            }
        }
        state.shadow = current
    }

    /// Symmetric: both Macs reach the same result whatever the order.
    static func merge(_ a: SyncRecord, _ b: SyncRecord) -> SyncRecord {
        var out = a
        if (b.modified, b.deleted ? 1 : 0, b.payload) > (a.modified, a.deleted ? 1 : 0, a.payload) {
            out.payload = b.payload
            out.deleted = b.deleted
            out.modified = b.modified
        }
        if (b.moved, b.parent ?? "", b.bar ?? "") > (a.moved, a.parent ?? "", a.bar ?? "") {
            out.parent = b.parent
            out.bar = b.bar
            out.moved = b.moved
        }
        return out
    }

    static func merge(_ a: [String: SyncRecord], _ b: [String: SyncRecord]) -> [String: SyncRecord] {
        a.merging(b) { merge($0, $1) }
    }

    static func pruned(_ records: [String: SyncRecord], now: Date) -> [String: SyncRecord] {
        records.filter { !$0.value.deleted || now.timeIntervalSince($0.value.modified) < tombstoneLifetime }
    }

    // MARK: Joining for the first time

    /// Two fresh installs hold the same starter menus under different ids. Local items whose content
    /// equals a remote item are replaced by it instead of showing up twice.
    static func adoptingDuplicates(local: Object, remote: Object) -> Object {
        func plain(_ v: Any) -> Any {
            if let o = v as? Object { return o.filter { $0.key != "id" }.mapValues { plain($0) } }
            if let a = v as? [Any] { return a.map { plain($0) } }
            return v
        }
        var available: [String: [Object]] = [:]
        for b in remote["bars"] as? [Object] ?? [] { available[canonical(plain(b)), default: []].append(b) }
        let localBars = local["bars"] as? [Object] ?? []
        let ownIDs = Set(localBars.compactMap { $0["id"] as? String })
        var renamed: [String: String] = [:]
        let bars = localBars.map { b -> Object in
            let key = canonical(plain(b))
            guard let id = b["id"] as? String, let twin = available[key]?.first, let twinID = twin["id"] as? String, !ownIDs.contains(twinID) else { return b }
            available[key]?.removeFirst()
            renamed[id] = twinID
            return twin
        }
        var out = local
        out["bars"] = bars
        out["profiles"] = (local["profiles"] as? [Object] ?? []).map { p -> Object in
            var q = p
            q["barIDs"] = (p["barIDs"] as? [String] ?? []).map { renamed[$0] ?? $0 }
            return q
        }
        return out
    }
}
