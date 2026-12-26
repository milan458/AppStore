import Foundation

/// v1.2: this week's links that were saved and never opened. The choice is made once a week and kept in this Mac's
/// preferences; "Not Now" and opening a link sync like other bookmark changes.
@MainActor
final class Rediscover: ObservableObject {
    static let shared = Rediscover()

    @Published private(set) var picks: WeeklyPicks?

    init() {
        if let d = UserDefaults.standard.data(forKey: Prefs.rediscoverPicks) {
            picks = try? JSONDecoder().decode(WeeklyPicks.self, from: d)
        }
    }

    /// The picks that are still waiting: opening, dismissing or deleting one removes it from the list.
    func current(in store: LibraryStore) -> [Bookmark] {
        let now = Date()
        return (picks?.ids ?? []).compactMap { store.bookmark($0) }.filter { Resurfacing.isCandidate($0, now: now) }
    }

    /// Chooses again when a new week began. Called at launch, when Savelark becomes active, and every hour.
    func refresh(store: LibraryStore, reshuffle: Bool = false) {
        let now = Date()
        let week = Resurfacing.week(of: now)
        let isNewWeek = picks?.week != week
        // Something with highlights has clearly been read, even if it was never opened from Savelark.
        let candidates = store.live.filter { store.highlights(for: $0.id).isEmpty }
        let new = Resurfacing.picks(current: picks, bookmarks: candidates, now: now, week: week, reshuffle: reshuffle)
        guard new != picks else { return }
        picks = new
        if let d = try? JSONEncoder().encode(new) { UserDefaults.standard.set(d, forKey: Prefs.rediscoverPicks) }
        if isNewWeek, !new.ids.isEmpty, UserDefaults.standard.bool(forKey: Prefs.rediscoverNotify) {
            let first = store.bookmark(new.ids[0])?.displayTitle ?? ""
            let more = new.ids.count - 1
            Notifier.shared.post(id: "rediscover", title: "Links you saved and never opened",
                                 body: more > 0 ? "“\(first)” and \(more) more" : "“\(first)”", action: .rediscover)
        }
    }
}
