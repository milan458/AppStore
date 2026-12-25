import Foundation

/// What is known about the Wi-Fi connection. `name` is nil when macOS doesn't tell (no Location permission).
struct WiFiState: Equatable {
    var connected: Bool
    var name: String?
}

enum WiFiChange: Equatable {
    case joined(String?)
    case left(String?)
}

enum TriggerLogic {
    /// Differences between two settled Wi-Fi states. A name that is only temporarily unknown is no change.
    static func wifiChanges(from old: WiFiState, to new: WiFiState) -> [WiFiChange] {
        switch (old.connected, new.connected) {
        case (false, false): return []
        case (false, true): return [.joined(new.name)]
        case (true, false): return [.left(old.name)]
        case (true, true):
            guard let a = old.name, let b = new.name, a != b else { return [] }
            return [.left(a), .joined(b)]
        }
    }

    /// Remembers the last known name while connected, so that leaving a network can still be named.
    static func settled(previous: WiFiState, now: WiFiState) -> WiFiState {
        if previous.connected && now.connected && now.name == nil { return previous }
        return now
    }

    /// An empty `wanted` matches any network, even one whose name is unknown.
    static func nameMatches(wanted: String, actual: String?) -> Bool {
        let w = wanted.trimmingCharacters(in: .whitespacesAndNewlines)
        if w.isEmpty { return true }
        return actual == w
    }

    struct Display: Equatable, Hashable {
        var key: String
        var name: String
    }

    static func displayChanges(from old: [Display], to new: [Display]) -> (connected: [Display], disconnected: [Display]) {
        let oldKeys = Set(old.map { $0.key }), newKeys = Set(new.map { $0.key })
        return (new.filter { !oldKeys.contains($0.key) }, old.filter { !newKeys.contains($0.key) })
    }

    /// Whether a changed path reported by the system concerns the watched file or folder.
    /// Finder's bookkeeping files are ignored.
    static func pathMatches(watched: String, isDirectory: Bool, changed: String) -> Bool {
        let w = watched.count > 1 && watched.hasSuffix("/") ? String(watched.dropLast()) : watched
        let c = changed.count > 1 && changed.hasSuffix("/") ? String(changed.dropLast()) : changed
        let name = (c as NSString).lastPathComponent
        if [".DS_Store", ".localized"].contains(name) { return false }
        if c == w { return true }
        return isDirectory && c.hasPrefix(w == "/" ? "/" : w + "/")
    }
}
