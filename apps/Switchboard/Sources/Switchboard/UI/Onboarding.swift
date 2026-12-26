import AppKit
import SwiftUI
import Combine

final class OnboardingWindowController: NSObject, NSWindowDelegate {
    static let shared = OnboardingWindowController()
    private var window: NSWindow?

    var isVisible: Bool { window?.isVisible ?? false }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 520),
                             styleMask: [.titled, .closable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: OnboardingView(finish: { [weak self] in self?.finish() }))
            w.setContentSize(NSSize(width: 600, height: 520))
            w.center()
            w.delegate = self
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func finish() {
        ConfigStore.shared.config.settings.onboardingDone = true
        window?.close()
        if LicenseCenter.shared.isUnlocked { EditorWindowController.shared.show(selecting: nil) } else { LicenseCenter.showPage() }
    }

    func windowWillClose(_ notification: Notification) {
        if !ConfigStore.shared.config.settings.onboardingDone {
            ConfigStore.shared.config.settings.onboardingDone = true
        }
        DispatchQueue.main.async {
            if NSApp.windows.filter({ $0.isVisible && $0.styleMask.contains(.titled) && !($0 is NSPanel) }).isEmpty {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}

struct OnboardingView: View {
    var finish: () -> Void
    @State private var page = 0
    @State private var axGranted = Permissions.accessibilityGranted
    @State private var loginEnabled = LoginItem.isEnabled
    @State private var chosen: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case 0: welcome
                case 1: permissions
                default: setup
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 40)
            .padding(.top, 36)
            Divider()
            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill(i == page ? Color.accentColor : Color.secondary.opacity(0.3)).frame(width: 7, height: 7)
                    }
                }
                Spacer()
                if page > 0 {
                    Button("Back") { page -= 1 }
                }
                if page < 2 {
                    Button("Continue") { page += 1 }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Start Using LagoonBar") {
                        addChosenTemplates()
                        finish()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
        }
        .frame(width: 600, height: 520)
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in
            axGranted = Permissions.accessibilityGranted
            loginEnabled = LoginItem.isEnabled
        }
    }

    var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
            Text("Welcome to LagoonBar").font(.largeTitle.weight(.bold))
            Text("Build your own menu bar items and fill them with the things you do all day.")
                .font(.title3)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 12) {
                FeatureLine(symbol: "menubar.rectangle", title: "Custom menus", detail: "Icons, submenus, headers and separators — as many items as you like.")
                FeatureLine(symbol: "bolt.fill", title: "Real actions", detail: "Apps, files, deep links, shell, AppleScript, Shortcuts, keystrokes, snippets, system toggles, chains.")
                FeatureLine(symbol: "text.alignleft", title: "Live output", detail: "Show a script's output right in the menu bar, refreshed on a timer.")
                FeatureLine(symbol: "keyboard", title: "Hotkeys & search", detail: "Give any action a global shortcut, or press ⌃⌥Space to search them all.")
            }
            Spacer()
        }
    }

    var permissions: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("A couple of permissions").font(.largeTitle.weight(.bold))
            Text("LagoonBar works without any of these. Grant them when you need the features they unlock.")
                .foregroundStyle(.secondary)
            PermissionRow(title: "Accessibility", symbol: "accessibility",
                          detail: "For “Send Keyboard Shortcut”, “Type Text Snippet” and Lock Screen. Switch LagoonBar on in the list that opens.",
                          granted: axGranted, actionTitle: "Grant Access…") {
                Permissions.promptAccessibility()
                Permissions.openAccessibilitySettings()
            }
            PermissionRow(title: "Notifications", symbol: "bell.badge",
                          detail: "For script results and to tell you when an action fails.",
                          granted: nil, actionTitle: "Allow…") {
                Notifier.shared.requestAuthorization()
            }
            HelpText("When a script or toggle first controls another app (like System Events for Dark Mode), macOS will ask you once.")
            Spacer()
        }
    }

    var setup: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Make it yours").font(.largeTitle.weight(.bold))
            Toggle("Launch LagoonBar at login", isOn: Binding(get: { loginEnabled }, set: { v in
                LoginItem.set(v)
                loginEnabled = LoginItem.isEnabled
            }))
            .toggleStyle(.switch)
            Text("You already have **System** and **Quick Links** menus. Add a pack for your work, or single starters:")
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(ActionPacks.all) { p in
                        Toggle(isOn: Binding(get: { chosen.contains(p.id) }, set: { v in
                            if v { chosen.insert(p.id) } else { chosen.remove(p.id) }
                        })) {
                            HStack(spacing: 10) {
                                Image(systemName: p.symbol).frame(width: 22).foregroundStyle(Color.accentColor)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.name + " pack").fontWeight(.medium)
                                    Text(p.summary).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                    Divider()
                    ForEach(Templates.all.filter { $0.id != "system" && $0.id != "links" }) { t in
                        Toggle(isOn: Binding(get: { chosen.contains(t.id) }, set: { v in
                            if v { chosen.insert(t.id) } else { chosen.remove(t.id) }
                        })) {
                            HStack(spacing: 10) {
                                Image(systemName: t.symbol).frame(width: 22).foregroundStyle(Color.accentColor)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(t.name)
                                    Text(t.summary).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    func addChosenTemplates() {
        for p in ActionPacks.all where chosen.contains(p.id) { p.install(into: ConfigStore.shared) }
        for t in Templates.all where chosen.contains(t.id) {
            let bar = t.make()
            // A pack may have brought it along.
            if !ConfigStore.shared.config.bars.contains(where: { $0.name == bar.name }) { ConfigStore.shared.addBar(bar) }
        }
    }
}

struct FeatureLine: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
