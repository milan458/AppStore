import AppIntents
import Foundation

// v1.2: actions for Apple's Shortcuts app. The compiler alone isn't enough for Shortcuts to see these:
// Support/bundle-extras.sh runs Apple's metadata step and puts Metadata.appintents in the bundle.
// Everything runs inside Savelark and works on the local library.

struct DogearActionError: Error, CustomLocalizedStringResourceConvertible {
    var text: String
    var localizedStringResource: LocalizedStringResource { "\(text)" }
}

struct CollectionEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Collection"
    static var defaultQuery = CollectionEntityQuery()

    var id: UUID
    @Property(title: "Name") var name: String

    init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct CollectionEntityQuery: EntityStringQuery {
    @MainActor
    private func all() -> [CollectionEntity] {
        let store = AppState.shared.store
        return store.flatCollections.map { CollectionEntity(id: $0.collection.id, name: store.collectionPath($0.collection.id)) }
    }

    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [CollectionEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [CollectionEntity] {
        all().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    @MainActor
    func suggestedEntities() async throws -> [CollectionEntity] { all() }
}

struct BookmarkEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Bookmark"
    static var defaultQuery = BookmarkEntityQuery()

    var id: UUID
    @Property(title: "Title") var title: String
    @Property(title: "Link") var url: URL?
    @Property(title: "Description") var summary: String
    @Property(title: "Tags") var tags: [String]
    @Property(title: "Date Added") var createdAt: Date

    init(_ b: Bookmark) {
        id = b.id
        title = b.displayTitle
        url = b.urlValue
        summary = b.summary
        tags = b.tags
        createdAt = b.createdAt
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(url?.host ?? "")")
    }
}

struct BookmarkEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [BookmarkEntity] {
        identifiers.compactMap { AppState.shared.store.bookmark($0) }.filter { $0.isLive }.map { BookmarkEntity($0) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [BookmarkEntity] {
        let store = AppState.shared.store
        return store.search(string, in: store.live).prefix(30).map { BookmarkEntity($0) }
    }

    @MainActor
    func suggestedEntities() async throws -> [BookmarkEntity] {
        SortOrder.newest.sort(AppState.shared.store.live).prefix(20).map { BookmarkEntity($0) }
    }
}

struct SaveLinkIntent: AppIntent {
    static var title: LocalizedStringResource = "Save Link"
    static var description = IntentDescription("Saves a link to Savelark. Your filing rules apply to it.")

    @Parameter(title: "Link") var url: URL
    @Parameter(title: "Title") var linkTitle: String?
    @Parameter(title: "Collection") var collection: CollectionEntity?
    @Parameter(title: "Tags") var tags: [String]?
    @Parameter(title: "Read Later", default: false) var readLater: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Save \(\.$url) to Savelark") {
            \.$linkTitle
            \.$collection
            \.$tags
            \.$readLater
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<BookmarkEntity> {
        guard LicenseCenter.shared.isUnlocked else {
            throw DogearActionError(text: "Savelark needs a licence to save links. Open Savelark › Settings › Licence.")
        }
        guard let link = URLNormalizer.normalizedInput(url.absoluteString) else {
            throw DogearActionError(text: "That isn’t a link Savelark can save.")
        }
        let r = AppState.shared.store.add(url: link, title: linkTitle ?? "", tags: tags ?? [],
                                          collectionID: collection?.id, readLater: readLater)
        return .result(value: BookmarkEntity(r.bookmark))
    }
}

struct FindBookmarksIntent: AppIntent {
    static var title: LocalizedStringResource = "Find Bookmarks"
    static var description = IntentDescription("Searches Savelark. Uses the same search language as the app, for example #recipes site:example.com is:later.")

    @Parameter(title: "Search") var query: String
    @Parameter(title: "Limit", default: 10) var limit: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Find bookmarks matching \(\.$query)") { \.$limit }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[BookmarkEntity]> {
        let store = AppState.shared.store
        let found = store.search(query, in: store.live).prefix(max(1, limit)).map { BookmarkEntity($0) }
        return .result(value: Array(found))
    }
}

struct NextReadLaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Next Read Later Link"
    static var description = IntentDescription("Returns the oldest bookmark marked Read Later.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<BookmarkEntity> {
        guard let b = SortOrder.oldest.sort(AppState.shared.store.items(for: .readLater)).first else {
            throw DogearActionError(text: "Nothing is marked Read Later.")
        }
        return .result(value: BookmarkEntity(b))
    }
}

struct ShowCollectionIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Collection"
    static var description = IntentDescription("Shows a collection in Savelark’s window.")
    static var openAppWhenRun = true

    @Parameter(title: "Collection") var collection: CollectionEntity

    static var parameterSummary: some ParameterSummary { Summary("Show \(\.$collection) in Savelark") }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppState.shared.ui.searchText = ""
        AppState.shared.ui.sidebar = .collection(collection.id)
        AppState.shared.showMain()
        return .result()
    }
}

struct DogearShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SaveLinkIntent(), phrases: ["Save a link to \(.applicationName)"],
                    shortTitle: "Save Link", systemImageName: "bookmark")
        AppShortcut(intent: NextReadLaterIntent(), phrases: ["Get my next link from \(.applicationName)"],
                    shortTitle: "Next Read Later Link", systemImageName: "eyeglasses")
    }
}
