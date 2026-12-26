import AppKit
import CoreSpotlight
import SwiftUI

@main
struct DogearApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage(Prefs.showMenuBarIcon) private var showMenuBarIcon = true

    init() {
        Prefs.registerDefaults()
    }

    var body: some Scene {
        MenuBarExtra(isInserted: $showMenuBarIcon) {
            MenuBarView()
                .environmentObject(AppState.shared)
                .environmentObject(AppState.shared.store)
        } label: {
            MenuBarGlyph()
        }
        .menuBarExtraStyle(.window)
        .commands {
            DogearCommands()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppState.shared.start()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated {
            AppState.shared.showMain()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppState.shared.store.saveNow()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppState.shared.sync.poll(force: false)
            AppState.shared.refreshWeekly()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            for url in urls { AppState.shared.handleURLScheme(url) }
        }
    }

    /// v1.1: a bookmark chosen in Spotlight opens its link (⌘-click in Spotlight shows it in Savelark instead is not
    /// possible to detect, so "Show in Savelark" is in the app's own launcher).
    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        guard userActivity.activityType == CSSearchableItemActionType,
              let s = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              let id = UUID(uuidString: s) else { return false }
        MainActor.assumeIsolated {
            let app = AppState.shared
            if let b = app.store.bookmark(id), b.isLive {
                app.open([b])
            } else {
                app.showMain()
            }
        }
        return true
    }
}

/// The bird in the menu bar, drawn by macOS in the menu bar's own colour.
struct MenuBarGlyph: View {
    static let image: NSImage? = {
        let i = Bundle.main.image(forResource: "MenuBarIcon")
        i?.size = NSSize(width: 18, height: 18)
        i?.isTemplate = true
        return i
    }()

    var body: some View {
        if let i = Self.image {
            Image(nsImage: i).accessibilityLabel("Savelark")
        } else {
            Image(systemName: "bookmark.fill").accessibilityLabel("Savelark")
        }
    }
}

struct DogearCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .appInfo) {
            if Updates.isAvailable {
                Button("Check for Updates…") { Updates.shared.check() }
            }
            Button("Licence…") { AppState.shared.showSettings(tab: .licence) }
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { AppState.shared.showSettings() }
                .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(replacing: .newItem) {
            Button("New Bookmark…") { AppState.shared.newBookmark() }
                .keyboardShortcut("n", modifiers: .command)
            Button("Add Link from Clipboard") { AppState.shared.addFromClipboard() }
                .keyboardShortcut("v", modifiers: [.command, .shift])
            Button("New Collection…") { AppState.shared.ui.collectionEditor = CollectionEditorRequest(id: nil, parentID: nil) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Add PDF…") { AppState.shared.choosePDFs() }
            Divider()
            Button("Save Browser Tabs as Session…") { AppState.shared.saveSession() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            Button("Save Current Browser Tab") { AppState.shared.quickSaveFromBrowser() }
            Button("Open Launcher") { AppState.shared.toggleLauncher() }
                .keyboardShortcut("k", modifiers: .command)
        }
        CommandGroup(after: .importExport) {
            Button("Import Bookmarks…") { AppState.shared.showSettings(tab: .importExport) }
            Button("Export Bookmarks…") { AppState.shared.showSettings(tab: .importExport) }
        }
        CommandMenu("Bookmark") {
            Button("Open") { AppState.shared.openSelection() }
                .keyboardShortcut("o", modifiers: .command)
            Button("Copy Link") { AppState.shared.copySelection(markdown: false) }
                .keyboardShortcut("c", modifiers: [.command, .option])
            Button("Copy as Markdown") { AppState.shared.copySelection(markdown: true) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Divider()
            Button("Toggle Pin") { AppState.shared.togglePinSelection() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("Toggle Read Later") { AppState.shared.toggleReadLaterSelection() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Button("Open in Reader") { AppState.shared.openReaderSelection() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Listen") { AppState.shared.listenSelection() }
                .keyboardShortcut("l", modifiers: [.command, .option])
            Button("Refresh Preview") { AppState.shared.refreshMetadataSelection() }
                .keyboardShortcut("r", modifiers: .command)
            Divider()
            Button("Move to Trash") { AppState.shared.trashSelection() }
                .keyboardShortcut(.delete, modifiers: .command)
        }
        CommandGroup(after: .sidebar) {
            Button("Grid") { AppState.shared.ui.viewMode = .grid }
                .keyboardShortcut("1", modifiers: .command)
            Button("List") { AppState.shared.ui.viewMode = .list }
                .keyboardShortcut("2", modifiers: .command)
            Button("Compact") { AppState.shared.ui.viewMode = .compact }
                .keyboardShortcut("3", modifiers: .command)
            Divider()
            Button("Ask Your Library") {
                AppState.shared.ui.sidebar = .ask
                AppState.shared.showMain()
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])
            Button("Show Inspector") { AppState.shared.ui.showInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
            Divider()
        }
        CommandGroup(replacing: .help) {
            Button("Show Welcome Guide") { AppState.shared.showOnboarding() }
            Button("Search Syntax") { AppState.shared.ui.showSearchHelp = true; AppState.shared.showMain() }
        }
    }
}
