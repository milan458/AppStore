import AppKit
import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var sync: SyncEngine
    @State private var step = 0
    @State private var syncOn = SyncEngine.iCloudDriveAvailable
    @State private var launchAtLogin = true
    @State private var testResult: String?

    private let lastStep = 5
    @ObservedObject private var license = LicenseCenter.shared

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                Group {
                    switch step {
                    case 0: welcome
                    case 1: licence
                    case 2: capture
                    case 3: syncStep
                    case 4: importStep
                    default: finish
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 36)
                .padding(.top, 28)
                .padding(.bottom, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                HStack(spacing: 6) {
                    ForEach(0...lastStep, id: \.self) { i in
                        Circle()
                            .fill(i == step ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: 7, height: 7)
                    }
                }
                Spacer()
                if step > 0 {
                    Button("Back") { step -= 1 }
                }
                if step < lastStep {
                    Button("Continue") { advance() }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Start Using Savelark") { complete() }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
        }
        .frame(width: 620, height: 520)
    }

    private func advance() {
        if step == 2 {
            if sync.enabled != syncOn { sync.enabled = syncOn }
        }
        step += 1
    }

    private func complete() {
        LaunchAtLogin.set(launchAtLogin)
        app.finishOnboarding()
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            Text("Welcome to Savelark")
                .font(.largeTitle.weight(.bold))
            Text("A fast, private home for every link worth keeping.")
                .font(.title3)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 14) {
                feature("bolt.fill", .orange, "Save in a keystroke", "Grab the page you’re looking at from any major browser with one shortcut.")
                feature("magnifyingglass", .blue, "Find anything instantly", "Fuzzy search across titles, links, tags and notes — from anywhere with the launcher.")
                feature("folder.fill", .green, "Organise your way", "Nested collections, coloured tags, pins, read-later and saved searches.")
                feature("icloud.fill", .teal, "Yours, synced", "No account. Your library is a file on your Mac, synced through iCloud Drive or any folder.")
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
    }

    private var licence: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("Your licence", "key")
            LicenseSettingsView(padding: 0)
            if !license.isUnlocked {
                Text("You can also do this later in Settings › Licence.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var capture: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("Save from your browser", "keyboard")
            Text("Press the shortcut while you’re on a page in Safari, Chrome, Arc, Brave, Edge or Vivaldi. A small panel appears where you can add tags, a note or a collection — or just press Return.")
                .fixedSize(horizontal: false, vertical: true)
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    LabeledContent("Save current tab") { ShortcutRecorder(action: .saveTab) }
                    LabeledContent("Search your bookmarks") { ShortcutRecorder(action: .launcher) }
                }
                .padding(6)
            }
            Label("The first time you save from a browser, macOS asks whether Savelark may control it. Click OK — Savelark only reads the current tab’s address and title.", systemImage: "hand.raised")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Try It with Your Browser") {
                    if let t = app.captureForMenuBar() {
                        testResult = "It works: “\(t.title.isEmpty ? t.url : t.title)” from \(t.browserName)."
                    } else if let b = app.lastBrowserApp {
                        if case .failure(let e) = BrowserBridge.captureTab(from: b) { testResult = e.message }
                    } else {
                        testResult = "Open a web page in your browser first, then click again."
                    }
                }
                HStack(spacing: 4) {
                    Text("Also in the menu bar:")
                    MenuBarGlyph()
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            if let r = testResult {
                Text(r).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var syncStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("Sync between your Macs", "icloud")
            Text("Savelark can keep your library in a synced folder. Each Mac writes its own small file there and merges the others’ changes, so there are no accounts or servers involved.")
                .fixedSize(horizontal: false, vertical: true)
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Sync using \(sync.folderDisplayName)", isOn: $syncOn)
                        .disabled(sync.folderURL == nil)
                    if sync.folderURL == nil {
                        Text("iCloud Drive isn’t turned on. You can pick a Dropbox or other synced folder later in Settings › Sync.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Choose a Different Folder…") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.canCreateDirectories = true
                        panel.prompt = "Use This Folder"
                        if panel.runModal() == .OK, let url = panel.url {
                            sync.folderURL = url
                            syncOn = true
                        }
                    }
                    .buttonStyle(.link)
                }
                .padding(6)
            }
            Text("Turn this on with the same folder on each Mac. You can change it any time in Settings.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var importStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("Bring your bookmarks", "square.and.arrow.down")
            Text("Import from a browser on this Mac or from a file exported by another bookmark app. You can skip this and do it later from Settings › Import & Export.")
                .fixedSize(horizontal: false, vertical: true)
            ImportPanel()
        }
    }

    private var finish: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("You’re all set", "checkmark.seal")
            Toggle("Open Savelark at login so the shortcuts always work", isOn: $launchAtLogin)
            VStack(alignment: .leading, spacing: 10) {
                tip("\(HotKeyCenter.shared.shortcut(for: .saveTab)?.display ?? "—")", "Save the current browser tab")
                tip("\(HotKeyCenter.shared.shortcut(for: .launcher)?.display ?? "—")", "Search and open bookmarks from anywhere")
                tip("⇧⌘V", "Paste links into Savelark")
                tip("Drag", "Links onto the window, or bookmarks onto collections and tags")
                tip("#tag site: is:later", "Search operators")
            }
            .padding(.top, 6)
        }
    }

    // MARK: Pieces

    private func stepTitle(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(.tint)
            Text(title).font(.title.weight(.bold))
        }
    }

    private func feature(_ symbol: String, _ color: Color, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(color)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tip(_ key: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Text(key)
                .font(.callout.monospaced().weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                .frame(minWidth: 150, alignment: .leading)
            Text(text).foregroundStyle(.secondary)
        }
    }
}
