import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var ui: UIState

    var body: some View {
        TabView(selection: $ui.settingsTab) {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)
            ShortcutSettings()
                .tabItem { Label("Capture", systemImage: "keyboard") }
                .tag(SettingsTab.shortcuts)
            SyncSettings()
                .tabItem { Label("Sync", systemImage: "icloud") }
                .tag(SettingsTab.sync)
            ImportExportSettings()
                .tabItem { Label("Import & Export", systemImage: "square.and.arrow.down.on.square") }
                .tag(SettingsTab.importExport)
            LibrarySettings()
                .tabItem { Label("Library", systemImage: "books.vertical") }
                .tag(SettingsTab.library)
        }
        .frame(width: 640, height: 520)
    }
}

// MARK: - General

struct GeneralSettings: View {
    @EnvironmentObject var app: AppState
    @AppStorage(Prefs.showMenuBarIcon) private var showMenuBarIcon = true
    @AppStorage(Prefs.hideDockIcon) private var hideDockIcon = false
    @AppStorage(Prefs.openWithAppPath) private var openWithAppPath = ""
    @AppStorage(Prefs.defaultReadLater) private var defaultReadLater = false
    @AppStorage(Prefs.showPreviews) private var showPreviews = true
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Open Dogear at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, newValue in
                        loginError = LaunchAtLogin.set(newValue)
                        launchAtLogin = LaunchAtLogin.isEnabled || (newValue && LaunchAtLogin.needsApproval)
                    }
                if LaunchAtLogin.needsApproval {
                    Text("Approve Dogear in System Settings › General › Login Items.")
                        .font(.caption).foregroundStyle(.orange)
                }
                if let e = loginError {
                    Text(e).font(.caption).foregroundStyle(.orange)
                }
                Toggle("Show in menu bar", isOn: $showMenuBarIcon)
                    .disabled(hideDockIcon)
                Toggle("Hide Dock icon", isOn: $hideDockIcon)
                    .disabled(!showMenuBarIcon)
                    .onChange(of: hideDockIcon) { _, _ in
                        app.applyDockPolicy()
                        app.showSettings()
                    }
                Text("Dogear keeps running in the menu bar when its window is closed, so the shortcuts keep working.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Picker("Open links with", selection: $openWithAppPath) {
                    Text("Default browser").tag("")
                    Divider()
                    ForEach(InstalledBrowsers.list, id: \.self) { url in
                        Text(BrowserBridge.appName(url)).tag(url.path)
                    }
                }
                Toggle("Mark new links as Read Later", isOn: $defaultReadLater)
                Toggle("Show preview images", isOn: $showPreviews)
            }
        }
        .formStyle(.grouped)
        .onAppear { launchAtLogin = LaunchAtLogin.isEnabled }
    }
}

// MARK: - Capture

struct ShortcutSettings: View {
    @EnvironmentObject var app: AppState
    @State private var testResult: String?

    static let bookmarklet = "javascript:location.href='dogear://add?url='+encodeURIComponent(location.href)+'&title='+encodeURIComponent(document.title)"

    var body: some View {
        Form {
            Section("Global shortcuts") {
                LabeledContent(HotKeyAction.saveTab.title) { ShortcutRecorder(action: .saveTab) }
                LabeledContent(HotKeyAction.launcher.title) { ShortcutRecorder(action: .launcher) }
                if let w = app.hotKeyWarning {
                    Text(w).font(.caption).foregroundStyle(.orange)
                }
            }
            Section("Browsers") {
                Text("The save shortcut reads the address and title of the front tab in Safari, Chrome, Arc, Brave, Edge, Vivaldi, Opera and Chromium. The first time, macOS asks whether Dogear may control that browser — click OK. Dogear only asks for the current tab’s address and title.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Test with Front Browser") {
                        if let t = app.captureForMenuBar() {
                            testResult = "✓ \(t.browserName): \(t.title.isEmpty ? t.url : t.title)"
                        } else if let b = app.lastBrowserApp {
                            switch BrowserBridge.captureTab(from: b) {
                            case .success(let t): testResult = "✓ \(t.browserName): \(t.title)"
                            case .failure(let e): testResult = e.message
                            }
                        } else {
                            testResult = "Open a page in a supported browser first, then come back and click Test."
                        }
                    }
                    Button("Automation Settings…") { BrowserBridge.openAutomationSettings() }
                }
                if let r = testResult {
                    Text(r).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Bookmarklet (Firefox and any other browser)") {
                Text("Drag this into your browser’s bookmarks bar, or create a bookmark with this address. Clicking it sends the current page to Dogear.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(Self.bookmarklet)
                        .font(.caption.monospaced())
                        .lineLimit(2)
                        .textSelection(.enabled)
                    Button("Copy") {
                        BrowserBridge.copyToPasteboard(Self.bookmarklet)
                        testResult = "Bookmarklet copied."
                    }
                }
                Text("Add `&silent=1` before the last quote to save without showing the Quick Save panel.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Sync

struct SyncSettings: View {
    @EnvironmentObject var sync: SyncEngine
    @EnvironmentObject var store: LibraryStore
    @State private var enabled = false

    var body: some View {
        Form {
            Section {
                Toggle("Sync bookmarks between my Macs", isOn: $enabled)
                    .onChange(of: enabled) { _, newValue in
                        if sync.enabled != newValue { sync.enabled = newValue }
                    }
                LabeledContent("Sync folder") {
                    HStack {
                        Text(sync.folderDisplayName)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button("Choose…") { chooseFolder() }
                    }
                }
                if SyncEngine.iCloudDriveAvailable, sync.folderURL != SyncEngine.defaultFolder {
                    Button("Use iCloud Drive") {
                        UserDefaults.standard.removeObject(forKey: Prefs.syncFolder)
                        sync.folderURL = nil
                    }
                }
                if !SyncEngine.iCloudDriveAvailable && sync.folderURL == nil {
                    Text("iCloud Drive isn’t turned on for this Mac. Choose a Dropbox, Google Drive or other synced folder instead.")
                        .font(.caption).foregroundStyle(.orange)
                }
            } footer: {
                Text("Dogear keeps a small file per Mac in this folder and merges the others’ changes. Pick the same folder on each Mac. Works with iCloud Drive, Dropbox, Google Drive, OneDrive or Syncthing — no account needed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Status") {
                LabeledContent("State") {
                    if let e = sync.lastError {
                        Text(e).foregroundStyle(.orange)
                    } else if sync.isActive {
                        Text(sync.lastSync.map { "Up to date · \($0.relativeDescription)" } ?? "Starting…")
                    } else {
                        Text("Off")
                    }
                }
                LabeledContent("This Mac") { Text(sync.deviceName) }
                ForEach(sync.peers) { p in
                    LabeledContent(p.name) {
                        Text("\(p.bookmarkCount) bookmarks · \(p.writtenAt.relativeDescription)")
                    }
                }
                HStack {
                    Button("Sync Now") { sync.syncNow() }
                        .disabled(!sync.isActive)
                    Button("Show in Finder") {
                        if let f = sync.folderURL { NSWorkspace.shared.activateFileViewerSelecting([f]) }
                    }
                    .disabled(sync.folderURL == nil || !sync.isActive)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { enabled = sync.enabled }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Use This Folder"
        panel.message = "Choose a folder that syncs between your Macs (iCloud Drive, Dropbox…)."
        if let f = sync.folderURL { panel.directoryURL = f.deletingLastPathComponent() }
        if panel.runModal() == .OK, let url = panel.url {
            sync.folderURL = url
        }
    }
}

// MARK: - Import & Export

struct ImportExportSettings: View {
    @EnvironmentObject var store: LibraryStore

    var body: some View {
        Form {
            Section("Import") {
                ImportPanel()
            }
            Section("Export") {
                ForEach(ExportFormat.allCases) { f in
                    LabeledContent(f.title) {
                        Button("Export…") { export(f) }
                    }
                }
                Text("HTML exports keep collections as folders and can be imported by Safari, Chrome, Firefox, Arc, Raindrop and Pinboard. JSON is a full backup that Dogear can re-import.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func export(_ format: ExportFormat) {
        let panel = NSSavePanel()
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let stamp = df.string(from: Date())
        panel.nameFieldStringValue = "Dogear Bookmarks \(stamp).\(format.fileExtension)"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try Exporter.data(format, store: store).write(to: url, options: .atomic)
                Toast.show("Exported \(store.live.count) bookmarks")
            } catch {
                let alert = NSAlert(error: error)
                alert.runModal()
            }
        }
    }
}

/// Browser import buttons + file import, shared by Settings and onboarding.
struct ImportPanel: View {
    @EnvironmentObject var store: LibraryStore
    @State private var result: String?
    @State private var needsFullDiskAccess = false
    @State private var intoNewCollection = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let sources = BrowserSource.all.filter { $0.isInstalled }
            if sources.isEmpty {
                Text("No supported browser data found on this Mac.").foregroundStyle(.secondary)
            }
            FlowLayout(spacing: 8) {
                ForEach(sources) { s in
                    Button("From \(s.name)") { run(s) }
                }
                Button("From File…") { chooseFile() }
            }
            Toggle("Put imported bookmarks in a new collection", isOn: $intoNewCollection)
                .toggleStyle(.checkbox)
                .font(.callout)
            Text("Files: browser HTML exports (Safari, Chrome, Firefox, Pocket, Raindrop, Pinboard), Pinboard or Dogear JSON, Raindrop CSV, Chrome “Bookmarks” files and Safari Bookmarks.plist. Links you already have are skipped.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if needsFullDiskAccess {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Safari keeps its bookmarks in a protected folder. To import them directly, turn on Dogear under Full Disk Access, then quit and reopen Dogear. Alternatively, in Safari choose File › Export › Bookmarks… and import that file here.")
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Open Full Disk Access Settings") { BrowserBridge.openFullDiskAccessSettings() }
                        Button("Choose Bookmarks.plist…") { chooseSafariPlist() }
                    }
                    .controlSize(.small)
                }
                .padding(8)
                .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }
            if let r = result {
                Text(r).font(.callout.weight(.medium))
            }
        }
    }

    private func run(_ source: BrowserSource) {
        needsFullDiskAccess = false
        switch Importer.importBrowser(source) {
        case .success(let items):
            finish(items, name: source.name)
        case .failure(let e):
            if case .permissionDenied = e, source.kind == .safari { needsFullDiskAccess = true }
            result = e.message
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.html, .json, .commaSeparatedText, .propertyList, .plainText, .data]
        panel.message = "Choose a bookmarks file to import"
        if panel.runModal() == .OK, let url = panel.url {
            importFile(url)
        }
    }

    private func chooseSafariPlist() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Safari")
        panel.message = "Select Bookmarks.plist (press ⇧⌘. to show hidden folders if needed)"
        if panel.runModal() == .OK, let url = panel.url {
            importFile(url)
        }
    }

    private func importFile(_ url: URL) {
        switch Importer.importFile(url) {
        case .success(let items):
            needsFullDiskAccess = false
            finish(items, name: url.deletingPathExtension().lastPathComponent)
        case .failure(let e):
            if case .permissionDenied = e { needsFullDiskAccess = true }
            result = e.message
        }
    }

    private func finish(_ items: [ImportedItem], name: String) {
        if items.isEmpty {
            result = "No bookmarks found in \(name)."
            return
        }
        let s = store.importItems(items, into: nil, folderName: intoNewCollection ? "Imported from \(name)" : nil)
        var text = "Imported \(s.added) bookmark\(s.added == 1 ? "" : "s") from \(name)"
        if s.skipped > 0 { text += ", skipped \(s.skipped) already saved or invalid" }
        result = text + "."
    }
}

// MARK: - Library

struct LibrarySettings: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState
    @EnvironmentObject var checker: LinkChecker
    @State private var cacheSize: Int64 = 0

    var body: some View {
        Form {
            Section("Library") {
                LabeledContent("Bookmarks") { Text("\(store.live.count)") }
                LabeledContent("Collections") { Text("\(store.collections.count)") }
                LabeledContent("Tags") { Text("\(store.tagCounts.count)") }
                LabeledContent("In Trash") { Text("\(store.trashed.count)") }
                Button("Show Library File in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([store.storageURL])
                }
            }
            Section("Maintenance") {
                HStack {
                    Button(checker.isRunning ? "Checking \(checker.checked)/\(checker.total)…" : "Check All Links") {
                        checker.check(store.live, store: store)
                    }
                    .disabled(checker.isRunning)
                    if checker.isRunning {
                        Button("Stop") { checker.cancel() }
                    } else if checker.total > 0 {
                        Text("\(checker.brokenFound) broken").foregroundStyle(.secondary)
                    }
                }
                Button("Find Duplicates") {
                    ui.sidebar = .duplicates
                    app.showMain()
                }
                Button("Fetch Missing Previews") {
                    let ids = store.live.filter { $0.imageURL == nil || $0.metadataFetchedAt == nil }.map { $0.id }
                    app.metadata.enqueue(ids)
                }
                LabeledContent("Image cache") {
                    HStack {
                        Text(ByteCountFormatter.string(fromByteCount: cacheSize, countStyle: .file))
                        Button("Clear") {
                            ImageCache.shared.clearDisk()
                            cacheSize = ImageCache.shared.diskUsage()
                        }
                    }
                }
            }
            Section {
                Button("Show Welcome Guide Again") { app.showOnboarding() }
            }
        }
        .formStyle(.grouped)
        .onAppear { cacheSize = ImageCache.shared.diskUsage() }
    }
}
