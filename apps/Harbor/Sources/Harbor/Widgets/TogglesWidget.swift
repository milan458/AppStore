import AppKit
import SwiftUI
import IOKit.pwr_mgt

enum QuickToggle: String, CaseIterable, Identifiable {
    case darkMode, keepAwake, hiddenFiles, desktopIcons, dockAutohide, mute

    var id: String { rawValue }

    var title: String {
        switch self {
        case .darkMode: return "Dark Mode"
        case .keepAwake: return "Keep Awake"
        case .hiddenFiles: return "Hidden Files"
        case .desktopIcons: return "Desktop Icons"
        case .dockAutohide: return "Hide Dock"
        case .mute: return "Mute"
        }
    }

    var symbol: String {
        switch self {
        case .darkMode: return "moon.fill"
        case .keepAwake: return "cup.and.saucer.fill"
        case .hiddenFiles: return "eye.fill"
        case .desktopIcons: return "menubar.dock.rectangle"
        case .dockAutohide: return "dock.arrow.down.rectangle"
        case .mute: return "speaker.slash.fill"
        }
    }
}

/// State and actions for the Quick Toggles widget.
@MainActor
final class TogglesService: ObservableObject {
    static let shared = TogglesService()

    @Published private(set) var states: [QuickToggle: Bool] = [:]
    @Published var message = ""
    private var assertionID: IOPMAssertionID = 0
    private var awake = false

    func refresh() {
        var s: [QuickToggle: Bool] = [:]
        s[.darkMode] = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        s[.keepAwake] = awake
        s[.hiddenFiles] = TogglesService.finderBool("AppleShowAllFiles", fallback: false)
        s[.desktopIcons] = TogglesService.finderBool("CreateDesktop", fallback: true)
        s[.dockAutohide] = SystemDock.autohide
        s[.mute] = AudioControl.isMuted(AudioControl.defaultOutput())
        states = s
    }

    func isOn(_ t: QuickToggle) -> Bool { states[t] ?? false }

    static func finderBool(_ key: String, fallback: Bool) -> Bool {
        let domain = "com.apple.finder" as CFString
        CFPreferencesAppSynchronize(domain)
        guard let value = CFPreferencesCopyAppValue(key as CFString, domain) else { return fallback }
        if let n = value as? NSNumber { return n.boolValue }
        if let s = value as? String { return ["1", "yes", "true"].contains(s.lowercased()) }
        return fallback
    }

    static func setFinderBool(_ key: String, _ value: Bool) {
        let domain = "com.apple.finder" as CFString
        CFPreferencesSetAppValue(key as CFString, NSNumber(value: value), domain)
        CFPreferencesAppSynchronize(domain)
        Shell.runAsync("/usr/bin/killall", ["Finder"])
    }

    func toggle(_ t: QuickToggle) {
        let on = isOn(t)
        switch t {
        case .darkMode:
            AppleScriptRunner.run("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode") { _, error in
                if let error = error {
                    TogglesService.shared.message = "Allow Automation for System Events: \(error)"
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    TogglesService.shared.refresh()
                }
            }
        case .keepAwake:
            setAwake(!on)
        case .hiddenFiles:
            TogglesService.setFinderBool("AppleShowAllFiles", !on)
        case .desktopIcons:
            TogglesService.setFinderBool("CreateDesktop", !on)
        case .dockAutohide:
            SystemDock.setAutohide(!on)
        case .mute:
            AudioControl.setMuted(AudioControl.defaultOutput(), !on)
        }
        states[t] = !on
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            TogglesService.shared.refresh()
        }
    }

    func setAwake(_ on: Bool) {
        if on && !awake {
            var id: IOPMAssertionID = 0
            let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                     IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                     "Harbor Keep Awake" as CFString, &id)
            if result == kIOReturnSuccess {
                assertionID = id
                awake = true
            }
        } else if !on && awake {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            awake = false
        }
        states[.keepAwake] = awake
    }

    func sleepDisplay() {
        Shell.runAsync("/usr/bin/pmset", ["displaysleepnow"])
    }

    func startScreenSaver() {
        let url = URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }
}

struct TogglesTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var service = TogglesService.shared

    var body: some View {
        if wide {
            HStack(spacing: tile * 0.08) {
                ForEach([QuickToggle.darkMode, .keepAwake, .hiddenFiles], id: \.self) { t in
                    Image(systemName: t.symbol)
                        .font(.system(size: tile * 0.2, weight: .semibold))
                        .frame(width: tile * 0.5, height: tile * 0.5)
                        .background(Circle().fill(service.isOn(t) ? Color.white.opacity(0.35) : Color.black.opacity(0.2)))
                }
            }
            .onAppear { service.refresh() }
        } else {
            Image(systemName: "switch.2").font(.system(size: tile * 0.36, weight: .semibold))
        }
    }
}

struct TogglesDetail: View {
    @ObservedObject private var service = TogglesService.shared

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(kind: .toggles)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(QuickToggle.allCases) { t in
                    let on = service.isOn(t)
                    Button {
                        service.toggle(t)
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: t.symbol)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(on ? Color.white : Color.primary)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(on ? Color.accentColor : Color.primary.opacity(0.1)))
                            Text(t.title).font(.system(size: 11)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Button("Sleep Display") { service.sleepDisplay() }
                Button("Screen Saver") { service.startScreenSaver() }
            }
            .controlSize(.small)
            if !service.message.isEmpty {
                Text(service.message).font(.caption).foregroundStyle(.orange)
            }
            Text("Hidden Files and Desktop Icons restart Finder. Hide Dock restarts the Dock.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(16)
        .onAppear { service.refresh() }
    }
}
