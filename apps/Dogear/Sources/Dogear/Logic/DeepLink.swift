import Foundation

/// The `dogear://` addresses Savelark answers to. `collection/<UUID>` and `collection/<UUID>/open` are a contract with
/// other apps (Switchboard): don't change their meaning. v1.4: `savelark://` works the same way.
enum DeepLink: Equatable {
    struct Save: Equatable {
        var url: String
        var title: String
        var tags: [String]
        var readLater: Bool
        /// Save without showing the Quick Save panel.
        var silent: Bool
    }

    case save(Save)
    case search(String)
    case showCollection(UUID)
    case openCollection(UUID)
    /// A book created by a highlight import: `dogear://book/<key>`.
    case book(String)
    /// v1.3: sent by the browser helper to start Savelark without opening its window.
    case wake
    /// v1.3: the browser extension settings.
    case browserSettings
    /// v1.4: Settings › Licence, with the key filled in when there is one: `savelark://activate?key=…`.
    case licence(String)
    case unknown

    init?(_ url: URL) {
        guard ["dogear", "savelark"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var params: [String: String] = [:]
        for item in comps?.queryItems ?? [] { params[item.name.lowercased()] = item.value ?? "" }
        let path = url.path.split(separator: "/").map(String.init)
        switch (url.host ?? "").lowercased() {
        case "add", "save":
            self = .save(Save(url: params["url"] ?? "", title: params["title"] ?? "",
                              tags: (params["tags"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
                              readLater: params["later"] == "1", silent: params["silent"] == "1"))
        case "search", "find":
            self = .search(params["q"] ?? "")
        case "collection":
            guard let first = path.first, let id = UUID(uuidString: first) else { self = .unknown; return }
            if path.count == 1 {
                self = .showCollection(id)
            } else if path.count == 2, path[1].lowercased() == "open" {
                self = .openCollection(id)
            } else {
                self = .unknown
            }
        case "wake":
            self = .wake
        case "browser-settings":
            self = .browserSettings
        case "activate", "licence", "license":
            self = .licence(params["key"] ?? "")
        case "book":
            self = path.first.map { .book($0) } ?? .unknown
        default:
            self = .unknown
        }
    }

    static func collectionURL(_ id: UUID) -> URL { URL(string: "dogear://collection/\(id.uuidString)")! }

    /// Opening more links than this at once asks first.
    static let confirmOpenAbove = 10
}
