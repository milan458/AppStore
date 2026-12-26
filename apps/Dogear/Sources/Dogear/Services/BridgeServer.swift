import AppKit
import Foundation

/// v1.3: answers the browser extensions (see BridgeMailbox.swift for the way in).
@MainActor
final class BridgeServer {
    static let shared = BridgeServer()

    private let mailbox: BridgeMailbox
    private weak var store: LibraryStore?
    private var watcher: DispatchSourceFileSystemObject?
    private var timer: Timer?

    init(mailbox: BridgeMailbox = BridgeMailbox(folder: DataFolder.base.appendingPathComponent("Bridge", isDirectory: true))) {
        self.mailbox = mailbox
    }

    func start(store: LibraryStore) {
        self.store = store
        try? mailbox.create()
        mailbox.cleanUp()
        watch()
        // In case the folder was deleted and made again, which ends the watching.
        let t = Timer(timeInterval: 10, repeats: true) { [weak self] _ in Task { @MainActor in self?.process() } }
        t.tolerance = 3
        RunLoop.main.add(t, forMode: .common)
        timer = t
        process()
    }

    func stop() {
        watcher?.cancel()
        watcher = nil
        timer?.invalidate()
    }

    private func watch() {
        let fd = open(mailbox.requests.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        s.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.process() } }
        s.setCancelHandler { close(fd) }
        s.resume()
        watcher = s
    }

    func process() {
        guard let store = store else { return }
        for w in mailbox.waiting() {
            guard let r = w.request else {
                mailbox.reply(w.name, Bridge.failure("invalid", "This version of Savelark doesn’t understand the extension. Update both."))
                mailbox.remove(w.name)
                continue
            }
            let late = Date().timeIntervalSince(w.date) > Bridge.questionLifetime
            if late && !r.isSave { mailbox.remove(w.name); continue }
            // Told "it waits" already, so it waits for the licence too.
            if late && !LicenseCenter.shared.isUnlocked { continue }
            let answer = BridgeServer.handle(r, store: store)
            if r.isSave {
                store.saveNow()
                if let e = store.lastSaveError {
                    // Leave it in the mailbox: it is tried again when Savelark can write.
                    NSLog("Savelark: a save from the browser is waiting, the library can’t be written: %@", e)
                    continue
                }
                if late { Toast.show("Saved a link that was waiting") }
            }
            mailbox.reply(w.name, answer)
            mailbox.remove(w.name)
        }
    }

    static func handle(_ r: BridgeRequest, store: LibraryStore, unlocked licence: Bool? = nil) -> [String: Any] {
        let unlocked = licence ?? LicenseCenter.shared.isUnlocked
        if r.isSave && !unlocked { return Bridge.failure("locked", needsLicence) }
        switch r {
        case .status(let url):
            var out: [String: Any] = ["ok": true]
            if !unlocked { out["locked"] = needsLicence }
            out["collections"] = store.flatCollections.prefix(2000).map { ["id": $0.collection.id.uuidString, "name": $0.collection.name, "depth": $0.depth] as [String: Any] }
            out["tags"] = store.tagCounts.sorted { $0.count > $1.count }.prefix(500).map { $0.name }
            out["readLater"] = UserDefaults.standard.bool(forKey: Prefs.defaultReadLater)
            if let u = url, let b = store.existing(urlKey: URLNormalizer.key(u)) { out["bookmark"] = describe(b, store) }
            return out
        case .save(let s):
            let collection = s.collectionID.flatMap { store.collection($0)?.id }
            if let b = store.existing(urlKey: URLNormalizer.key(s.url)) {
                if s.update {
                    store.update(b.id, undo: "Edit") { x in
                        if !s.title.isEmpty { x.title = s.title }
                        x.note = s.note
                        x.tags = store.cleanTags(s.tags)
                        x.collectionID = collection
                        x.isReadLater = s.readLater
                    }
                } else {
                    // The sender didn't know the page was saved: add what came along, replace nothing.
                    store.update(b.id, undo: "Edit") { x in
                        x.tags = store.cleanTags(x.tags + s.tags)
                        if !s.note.isEmpty, !x.note.contains(s.note) { x.note = x.note.isEmpty ? s.note : x.note + "\n\n" + s.note }
                        if x.collectionID == nil { x.collectionID = collection }
                        if s.readLater { x.isReadLater = true }
                    }
                }
                return ["ok": true, "isNew": false, "bookmark": describe(store.bookmark(b.id) ?? b, store)]
            }
            let b = store.add(url: s.url, title: s.title, note: s.note, tags: s.tags, collectionID: collection, readLater: s.readLater).bookmark
            return ["ok": true, "isNew": true, "bookmark": describe(b, store)]
        case .highlight(let h):
            let b = store.add(url: h.url, title: h.title).bookmark // returns the existing one when there is one
            let wanted = HighlightImport.squash(h.text)
            let known = store.highlights(for: b.id).contains { HighlightImport.squash($0.text) == wanted }
            if !known { store.addHighlight(Highlight(bookmarkID: b.id, text: h.text, prefix: h.prefix, suffix: h.suffix, color: .yellow)) }
            return ["ok": true, "isNew": !known, "bookmark": describe(b, store)]
        case .reveal(let id):
            guard let b = store.bookmark(id), b.isLive else { return Bridge.failure("missing", "This bookmark is no longer in Savelark.") }
            AppState.shared.reveal(id)
            return ["ok": true]
        }
    }

    private static let needsLicence = "Savelark needs a licence to save new links."

    private static func describe(_ b: Bookmark, _ store: LibraryStore) -> [String: Any] {
        var out: [String: Any] = ["id": b.id.uuidString, "title": b.title, "note": b.note, "tags": b.tags, "readLater": b.isReadLater]
        if let c = store.collection(b.collectionID) {
            out["collectionID"] = c.id.uuidString
            out["collection"] = c.name
        }
        return out
    }
}
