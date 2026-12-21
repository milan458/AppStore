import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

/// v1.1: makes bookmarks findable in Spotlight (title, site, description, AI summary, tags, note).
/// Choosing a result opens the link (see AppDelegate `continue userActivity`). Toggle in Settings › Reading.
@MainActor
final class SpotlightIndexer {
    static let shared = SpotlightIndexer()
    static let domain = "com.inertiaprojects.dogear.bookmarks"

    /// Hash of what was last sent to Spotlight per bookmark, so only changes are re-indexed.
    private var indexed: [UUID: Int] = [:]
    private var work: DispatchWorkItem?
    private var didInitialPass = false

    var enabled: Bool { UserDefaults.standard.bool(forKey: Prefs.spotlightEnabled) }

    func scheduleUpdate(delay: TimeInterval = 3) {
        guard enabled, CSSearchableIndex.isIndexingAvailable() else { return }
        work?.cancel()
        let item = DispatchWorkItem {
            MainActor.assumeIsolated { SpotlightIndexer.shared.update() }
        }
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func update() {
        guard enabled, CSSearchableIndex.isIndexingAvailable() else { return }
        let store = AppState.shared.store
        var items: [CSSearchableItem] = []
        var liveIDs = Set<UUID>()
        for b in store.live {
            liveIDs.insert(b.id)
            let collection = store.collection(b.collectionID)?.name ?? ""
            var hasher = Hasher()
            hasher.combine(b.displayTitle)
            hasher.combine(b.url)
            hasher.combine(b.summary)
            hasher.combine(b.aiSummary)
            hasher.combine(b.note)
            hasher.combine(b.tags)
            hasher.combine(collection)
            let h = hasher.finalize()
            if indexed[b.id] == h { continue }
            indexed[b.id] = h
            let attrs = CSSearchableItemAttributeSet(contentType: UTType.url)
            attrs.title = b.displayTitle
            var desc = b.host
            let summary = b.aiSummary.isEmpty ? b.summary : b.aiSummary
            if !summary.isEmpty { desc += " — " + summary }
            attrs.contentDescription = desc
            var keywords = b.tags
            keywords.append(b.host)
            if !collection.isEmpty { keywords.append(collection) }
            attrs.keywords = keywords
            if !b.note.isEmpty { attrs.comment = b.note }
            attrs.addedDate = b.createdAt
            attrs.contentModificationDate = b.modifiedAt
            if let last = b.lastOpenedAt { attrs.lastUsedDate = last }
            let item = CSSearchableItem(uniqueIdentifier: b.id.uuidString, domainIdentifier: SpotlightIndexer.domain, attributeSet: attrs)
            items.append(item)
        }
        let removed = indexed.keys.filter { !liveIDs.contains($0) }
        for id in removed { indexed[id] = nil }

        let index = CSSearchableIndex.default()
        var start = 0
        while start < items.count {
            let batch = Array(items[start..<min(start + 500, items.count)])
            index.indexSearchableItems(batch, completionHandler: nil)
            start += 500
        }
        if !removed.isEmpty {
            index.deleteSearchableItems(withIdentifiers: removed.map { $0.uuidString }, completionHandler: nil)
        }
        if !didInitialPass {
            didInitialPass = true
        }
    }

    func disable() {
        work?.cancel()
        indexed.removeAll()
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [SpotlightIndexer.domain], completionHandler: nil)
    }

    func reindexAll() {
        indexed.removeAll()
        scheduleUpdate(delay: 0.2)
    }
}
