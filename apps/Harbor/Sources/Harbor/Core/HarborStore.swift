import AppKit
import Combine

/// Single source of truth for everything LagoonDock persists in state.json.
@MainActor
final class HarborStore: ObservableObject {
    static let shared = HarborStore()

    @Published var state: HarborState {
        didSet {
            if state != oldValue {
                saver.schedule { [weak self] in
                    guard let self = self else { return }
                    Persistence.save(self.state, to: HarborStore.fileName)
                }
            }
        }
    }

    static let fileName = "state.json"
    private let saver = Debouncer(delay: 0.6)

    private init() {
        if let loaded = Persistence.load(HarborState.self, from: HarborStore.fileName) {
            state = HarborStore.migrateToV13(loaded)
        } else {
            UserDefaults.standard.set(true, forKey: HarborStore.v13MigrationKey)
            state = HarborStore.makeDefaultState()
            Persistence.save(state, to: HarborStore.fileName)
        }
    }

    static let v13MigrationKey = "v13.themeMigrated"

    /// v1.3, once: docks whose appearance is still exactly the v1.2 default move to the
    /// theme-following background and the spec's 22 pt radius. Docks the user restyled stay as they are.
    static func migrateToV13(_ loaded: HarborState) -> HarborState {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: v13MigrationKey) else { return loaded }
        defaults.set(true, forKey: v13MigrationKey)
        var s = loaded
        for i in s.docks.indices {
            let d = s.docks[i]
            let untouched = d.background == .glass && d.tintHex == "#1C1C1E"
                && abs(d.tintOpacity - 0.6) < 0.001 && abs(d.cornerRadius - 18) < 0.001
            if untouched {
                s.docks[i].background = .theme
                s.docks[i].cornerRadius = 22
            }
        }
        return s
    }

    func saveNow() {
        saver.flush {
            Persistence.save(state, to: HarborStore.fileName)
        }
    }

    // MARK: Convenience accessors

    var settings: AppSettings {
        get { state.settings }
        set { state.settings = newValue }
    }

    var widgets: WidgetSettings {
        get { state.widgets }
        set { state.widgets = newValue }
    }

    func dockIndex(_ id: UUID) -> Int? {
        state.docks.firstIndex { $0.id == id }
    }

    func updateDock(_ id: UUID, _ change: (inout DockConfig) -> Void) {
        guard let i = dockIndex(id) else { return }
        var dock = state.docks[i]
        change(&dock)
        state.docks[i] = dock
    }

    func addItems(_ items: [DockItem], toDock id: UUID, at index: Int? = nil) {
        updateDock(id) { dock in
            let fresh = items.filter { new in
                guard new.kind == .app || new.kind == .folder || new.kind == .file else { return true }
                return !dock.items.contains { $0.path == new.path && $0.kind == new.kind }
            }
            if let index = index, index >= 0, index <= dock.items.count {
                dock.items.insert(contentsOf: fresh, at: index)
            } else {
                dock.items.append(contentsOf: fresh)
            }
        }
    }

    func removeItem(_ itemID: UUID, fromDock id: UUID) {
        updateDock(id) { dock in
            dock.items.removeAll { $0.id == itemID }
        }
    }

    /// True if an enabled dock shows this widget. Background services use it so
    /// nothing polls (or triggers a permission prompt) for widgets the user hasn't added.
    func hasWidget(_ kind: WidgetKind) -> Bool {
        if state.settings.docksHidden { return false }
        return state.docks.contains { dock in
            dock.enabled && dock.items.contains { $0.kind == .widget && $0.widget == kind }
        }
    }

    // MARK: Profiles

    func applyProfile(_ profileID: UUID) {
        guard let profile = state.profiles.first(where: { $0.id == profileID }) else { return }
        var docks = state.docks
        for i in docks.indices {
            docks[i].enabled = profile.enabledDockIDs.contains(docks[i].id)
        }
        state.docks = docks
        state.activeProfileID = profileID
    }

    func saveCurrentAsProfile(named name: String) {
        var profile = DockProfile()
        profile.name = name
        profile.enabledDockIDs = state.docks.filter { $0.enabled }.map { $0.id }
        state.profiles.append(profile)
        state.activeProfileID = profile.id
    }

    // MARK: Defaults

    static func makeDefaultState() -> HarborState {
        var s = HarborState()

        var widgetDock = DockConfig()
        widgetDock.name = "Widgets"
        widgetDock.edge = .bottom
        widgetDock.alignment = .leading
        widgetDock.besideSystemDock = true
        var stats = DockItem.widget(.systemStats)
        stats.wide = false
        var music = DockItem.widget(.nowPlaying)
        music.wide = false
        var weather = DockItem.widget(.weather)
        weather.wide = false
        widgetDock.items = [
            .widget(.clock),
            weather,
            stats,
            music,
            DockItem(kind: .separator),
            .widget(.pomodoro),
            .widget(.clipboard),
            .widget(.shelf),
            .widget(.notes)
        ]

        var appDock = DockConfig()
        appDock.name = "Apps"
        appDock.placement = .edge
        appDock.edge = .right
        appDock.alignment = .center
        appDock.tileSize = 44
        appDock.showRunningApps = true
        var apps: [DockItem] = []
        let candidates = [
            "/System/Library/CoreServices/Finder.app",
            "/Applications/Safari.app",
            "/System/Applications/Mail.app",
            "/System/Applications/Calendar.app",
            "/System/Applications/Notes.app",
            "/System/Applications/Music.app",
            "/System/Applications/System Settings.app"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            apps.append(.app(url: URL(fileURLWithPath: path)))
        }
        var downloads = DockItem(kind: .folder)
        downloads.path = (NSHomeDirectory() as NSString).appendingPathComponent("Downloads")
        apps.append(DockItem(kind: .separator))
        apps.append(downloads)
        apps.append(DockItem(kind: .trash))
        appDock.items = apps
        appDock.enabled = false

        s.docks = [widgetDock, appDock]

        var everything = DockProfile()
        everything.name = "Everything"
        everything.symbol = "square.grid.2x2"
        everything.enabledDockIDs = [widgetDock.id, appDock.id]
        var widgetsOnly = DockProfile()
        widgetsOnly.name = "Widgets only"
        widgetsOnly.symbol = "rectangle.3.group"
        widgetsOnly.enabledDockIDs = [widgetDock.id]
        s.profiles = [widgetsOnly, everything]
        s.activeProfileID = widgetsOnly.id
        return s
    }
}
