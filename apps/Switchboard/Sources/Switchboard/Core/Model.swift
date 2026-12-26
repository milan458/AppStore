import Foundation
import AppKit

// MARK: - Key combos

struct KeyCombo: Codable, Equatable, Hashable {
    var keyCode: Int
    /// NSEvent.ModifierFlags raw value, filtered to command/option/control/shift/function.
    var modifiers: UInt

    static let relevantMask: NSEvent.ModifierFlags = [.command, .option, .control, .shift, .function]

    var modifierFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiers).intersection(KeyCombo.relevantMask)
    }

    var hasPrimaryModifier: Bool {
        let f = modifierFlags
        return f.contains(.command) || f.contains(.option) || f.contains(.control)
    }

    var displayString: String {
        var s = ""
        let f = modifierFlags
        if f.contains(.control) { s += "⌃" }
        if f.contains(.option) { s += "⌥" }
        if f.contains(.shift) { s += "⇧" }
        if f.contains(.command) { s += "⌘" }
        if f.contains(.function) && !KeyNames.isFunctionKey(keyCode) { s += "fn " }
        s += KeyNames.name(for: keyCode)
        return s
    }

    var carbonModifiers: UInt32 {
        var m: UInt32 = 0
        let f = modifierFlags
        if f.contains(.command) { m |= 256 }   // cmdKey
        if f.contains(.shift) { m |= 512 }     // shiftKey
        if f.contains(.option) { m |= 2048 }   // optionKey
        if f.contains(.control) { m |= 4096 }  // controlKey
        return m
    }

    var cgFlags: CGEventFlags {
        var c: CGEventFlags = []
        let f = modifierFlags
        if f.contains(.command) { c.insert(.maskCommand) }
        if f.contains(.shift) { c.insert(.maskShift) }
        if f.contains(.option) { c.insert(.maskAlternate) }
        if f.contains(.control) { c.insert(.maskControl) }
        if f.contains(.function) { c.insert(.maskSecondaryFn) }
        return c
    }
}

enum KeyNames {
    static let table: [Int: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2",
        20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8",
        29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: "↩", 37: "L",
        38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M",
        47: ".", 48: "⇥", 49: "Space", 50: "`", 51: "⌫", 53: "⎋", 117: "⌦",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
        76: "⌤", 65: "Num.", 67: "Num*", 69: "Num+", 75: "Num/", 78: "Num-", 81: "Num=",
        82: "Num0", 83: "Num1", 84: "Num2", 85: "Num3", 86: "Num4", 87: "Num5", 88: "Num6",
        89: "Num7", 91: "Num8", 92: "Num9"
    ]

    static func name(for keyCode: Int) -> String {
        table[keyCode] ?? "Key\(keyCode)"
    }

    static func isFunctionKey(_ keyCode: Int) -> Bool {
        let fkeys: Set<Int> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
                               123, 124, 125, 126, 115, 119, 116, 121, 117]
        return fkeys.contains(keyCode)
    }

    /// Lower-case key equivalent usable for NSMenuItem display, or nil.
    static func menuKeyEquivalent(for keyCode: Int) -> String? {
        guard let n = table[keyCode] else { return nil }
        if n.count == 1, let c = n.first, c.isLetter || c.isNumber || "=-[];',./`\\".contains(c) {
            return n.lowercased()
        }
        return nil
    }
}

// MARK: - Steps

enum StepCategory: String, CaseIterable {
    case open = "Open"
    case script = "Scripts & Automation"
    case keyboard = "Keyboard & Text"
    case apps = "Apps"
    case system = "System"
    case flow = "Flow"
}

enum StepType: String, Codable, CaseIterable, Identifiable {
    case openURL, openApp, openFile, openWith, revealInFinder, openInTerminal
    case shellScript, appleScript, jxa, shortcut, httpRequest
    case keystroke, typeText, copyText
    case quitApp, forceQuitApp, hideApp, hideOthers, appAction
    case systemToggle
    case notify, delay
    // v1.2
    case joinMeeting, dogearCollection, clipboardHistory, aiText, saveLayout, restoreLayout, switchProfile

    var id: String { rawValue }

    var label: String {
        switch self {
        case .joinMeeting: return "Join Next Meeting"
        case .dogearCollection: return "Open Savelark Collection"
        case .clipboardHistory: return "Show Clipboard History"
        case .aiText: return "AI: Change Selected Text"
        case .saveLayout: return "Save Window Layout"
        case .restoreLayout: return "Restore Window Layout"
        case .switchProfile: return "Switch Profile"
        case .openURL: return "Open URL / Deep Link"
        case .openApp: return "Open App"
        case .openFile: return "Open File or Folder"
        case .openWith: return "Open File With App"
        case .revealInFinder: return "Reveal in Finder"
        case .openInTerminal: return "Open Folder in Terminal"
        case .shellScript: return "Run Shell Script"
        case .appleScript: return "Run AppleScript"
        case .jxa: return "Run JavaScript (JXA)"
        case .shortcut: return "Run Shortcut"
        case .httpRequest: return "HTTP Request"
        case .keystroke: return "Send Keyboard Shortcut"
        case .typeText: return "Type Text Snippet"
        case .copyText: return "Copy Text to Clipboard"
        case .quitApp: return "Quit App"
        case .forceQuitApp: return "Force Quit App"
        case .hideApp: return "Hide App"
        case .hideOthers: return "Hide Other Apps"
        case .appAction: return "App Command"
        case .systemToggle: return "System Setting"
        case .notify: return "Show Notification"
        case .delay: return "Wait"
        }
    }

    var symbol: String {
        switch self {
        case .joinMeeting: return "video"
        case .dogearCollection: return "bookmark"
        case .clipboardHistory: return "clock.arrow.circlepath"
        case .aiText: return "wand.and.stars"
        case .saveLayout: return "rectangle.3.group.bubble"
        case .restoreLayout: return "rectangle.3.group"
        case .switchProfile: return "square.stack.3d.up"
        case .openURL: return "link"
        case .openApp: return "app.badge"
        case .openFile: return "doc"
        case .openWith: return "arrow.up.forward.app"
        case .revealInFinder: return "folder"
        case .openInTerminal: return "terminal"
        case .shellScript: return "chevron.left.forwardslash.chevron.right"
        case .appleScript: return "applescript"
        case .jxa: return "curlybraces"
        case .shortcut: return "square.2.layers.3d"
        case .httpRequest: return "network"
        case .keystroke: return "command"
        case .typeText: return "keyboard"
        case .copyText: return "doc.on.clipboard"
        case .quitApp: return "xmark.app"
        case .forceQuitApp: return "exclamationmark.octagon"
        case .hideApp: return "eye.slash"
        case .hideOthers: return "rectangle.stack.badge.minus"
        case .appAction: return "macwindow.on.rectangle"
        case .systemToggle: return "switch.2"
        case .notify: return "bell"
        case .delay: return "hourglass"
        }
    }

    var category: StepCategory {
        switch self {
        case .openURL, .openApp, .openFile, .openWith, .revealInFinder, .openInTerminal, .joinMeeting, .dogearCollection: return .open
        case .shellScript, .appleScript, .jxa, .shortcut, .httpRequest: return .script
        case .keystroke, .typeText, .copyText, .clipboardHistory, .aiText: return .keyboard
        case .quitApp, .forceQuitApp, .hideApp, .hideOthers, .appAction, .saveLayout, .restoreLayout: return .apps
        case .systemToggle, .switchProfile: return .system
        case .notify, .delay: return .flow
        }
    }

    /// Steps that produce text output that can be shown/copied and passed on as {output}.
    var producesOutput: Bool {
        switch self {
        case .shellScript, .appleScript, .jxa, .shortcut, .httpRequest: return true
        default: return false
        }
    }

    var needsAccessibility: Bool {
        switch self {
        case .keystroke, .typeText, .aiText, .saveLayout, .restoreLayout: return true
        default: return false
        }
    }

    /// False for steps this Mac can't run (AI text without Apple Intelligence); they are not offered.
    var isAvailableHere: Bool { self != .aiText || AITextService.isSupported }
    static var offered: [StepType] { allCases.filter { $0.isAvailableHere } }
}

enum ScriptInterpreter: String, Codable, CaseIterable, Identifiable {
    case zsh, bash, sh, python3, node, ruby, perl
    var id: String { rawValue }
    var label: String {
        switch self {
        case .zsh: return "zsh"
        case .bash: return "bash"
        case .sh: return "sh (POSIX)"
        case .python3: return "Python 3"
        case .node: return "Node.js"
        case .ruby: return "Ruby"
        case .perl: return "Perl"
        }
    }
    var fileExtension: String {
        switch self {
        case .zsh, .bash, .sh: return "sh"
        case .python3: return "py"
        case .node: return "js"
        case .ruby: return "rb"
        case .perl: return "pl"
        }
    }
    var isShell: Bool { self == .zsh || self == .bash || self == .sh }
}

enum ShellEnvironment: String, Codable, CaseIterable, Identifiable {
    case minimal, loginProfile, interactive
    var id: String { rawValue }
    var label: String {
        switch self {
        case .minimal: return "Minimal (fast)"
        case .loginProfile: return "Login profile (PATH, Homebrew)"
        case .interactive: return "Interactive (aliases, .zshrc)"
        }
    }
}

enum OutputMode: String, Codable, CaseIterable, Identifiable {
    case none, window, notification, clipboard
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "Don't show"
        case .window: return "Output window"
        case .notification: return "Notification"
        case .clipboard: return "Copy to clipboard"
        }
    }
}

enum SystemToggle: String, Codable, CaseIterable, Identifiable {
    case darkMode, hiddenFiles, desktopIcons, dockAutohide, mute, keepAwake, wifi
    case sleepDisplay, lockScreen, screenSaver, emptyTrash, restartFinder, restartDock
    var id: String { rawValue }

    var label: String {
        switch self {
        case .darkMode: return "Dark Mode"
        case .hiddenFiles: return "Show Hidden Files in Finder"
        case .desktopIcons: return "Show Desktop Icons"
        case .dockAutohide: return "Automatically Hide Dock"
        case .mute: return "Mute Sound"
        case .keepAwake: return "Keep Mac Awake"
        case .wifi: return "Wi-Fi"
        case .sleepDisplay: return "Sleep Display"
        case .lockScreen: return "Lock Screen"
        case .screenSaver: return "Start Screen Saver"
        case .emptyTrash: return "Empty Trash"
        case .restartFinder: return "Relaunch Finder"
        case .restartDock: return "Relaunch Dock"
        }
    }

    var symbol: String {
        switch self {
        case .darkMode: return "circle.lefthalf.filled"
        case .hiddenFiles: return "eye"
        case .desktopIcons: return "menubar.dock.rectangle"
        case .dockAutohide: return "dock.rectangle"
        case .mute: return "speaker.slash"
        case .keepAwake: return "cup.and.saucer"
        case .wifi: return "wifi"
        case .sleepDisplay: return "display"
        case .lockScreen: return "lock"
        case .screenSaver: return "sparkles.tv"
        case .emptyTrash: return "trash"
        case .restartFinder: return "arrow.clockwise"
        case .restartDock: return "arrow.clockwise.circle"
        }
    }

    /// Whether the toggle has an on/off state (vs. a one-shot command).
    var isStateful: Bool {
        switch self {
        case .darkMode, .hiddenFiles, .desktopIcons, .dockAutohide, .mute, .keepAwake, .wifi: return true
        default: return false
        }
    }
}

enum ToggleMode: String, Codable, CaseIterable, Identifiable {
    case toggle, on, off
    var id: String { rawValue }
    var label: String {
        switch self {
        case .toggle: return "Toggle"
        case .on: return "Turn On"
        case .off: return "Turn Off"
        }
    }
}

struct Step: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var type: StepType = .openURL
    /// URL template, file/folder path, shortcut name, or HTTP URL depending on type.
    var target: String = ""
    /// App bundle path for openApp/openWith/keystroke target/quit/hide (empty = frontmost app where it applies).
    var appPath: String = ""
    /// Inline script, text snippet, notification body or HTTP body.
    var text: String = ""
    /// When non-empty, scripts are loaded from this file instead of `text`.
    var scriptFile: String = ""
    var interpreter: ScriptInterpreter = .zsh
    var shellEnvironment: ShellEnvironment = .loginProfile
    var arguments: [String] = []
    var output: OutputMode = .none
    var keyCombo: KeyCombo? = nil
    var toggle: SystemToggle = .darkMode
    var toggleMode: ToggleMode = .toggle
    var method: String = "GET"
    /// HTTP headers, one "Name: Value" per line.
    var headers: String = ""
    var delaySeconds: Double = 0.5
    var restoreFocus: Bool = false
    /// v1.1: what an `.appAction` step does to `appPath`.
    var appAction: AppActionKind = .open
    // v1.2. Layout steps keep the layout's name in `target`; Dogear and profile steps keep an id there.
    var aiTask: AITextTask = .rewrite
    var aiLanguage: String = "English"
    var aiResult: AITextResult = .replace
    /// `.restoreLayout`: also open apps that aren't running.
    var opensApps: Bool = false
    /// `.dogearCollection`: open every bookmark instead of showing the collection.
    var openAll: Bool = true

    init(type: StepType) {
        self.type = type
        if type == .shellScript { output = .window }
        if type == .httpRequest { output = .window }
    }

    enum CodingKeys: String, CodingKey {
        case id, type, target, appPath, text, scriptFile, interpreter, shellEnvironment, arguments
        case output, keyCombo, toggle, toggleMode, method, headers, delaySeconds, restoreFocus
        case appAction
        case aiTask, aiLanguage, aiResult, opensApps, openAll
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        type = (try? c.decodeIfPresent(StepType.self, forKey: .type)) ?? .openURL
        target = (try? c.decodeIfPresent(String.self, forKey: .target)) ?? ""
        appPath = (try? c.decodeIfPresent(String.self, forKey: .appPath)) ?? ""
        text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        scriptFile = (try? c.decodeIfPresent(String.self, forKey: .scriptFile)) ?? ""
        interpreter = (try? c.decodeIfPresent(ScriptInterpreter.self, forKey: .interpreter)) ?? .zsh
        shellEnvironment = (try? c.decodeIfPresent(ShellEnvironment.self, forKey: .shellEnvironment)) ?? .loginProfile
        arguments = (try? c.decodeIfPresent([String].self, forKey: .arguments)) ?? []
        output = (try? c.decodeIfPresent(OutputMode.self, forKey: .output)) ?? .none
        keyCombo = (try? c.decodeIfPresent(KeyCombo.self, forKey: .keyCombo)) ?? nil
        toggle = (try? c.decodeIfPresent(SystemToggle.self, forKey: .toggle)) ?? .darkMode
        toggleMode = (try? c.decodeIfPresent(ToggleMode.self, forKey: .toggleMode)) ?? .toggle
        method = (try? c.decodeIfPresent(String.self, forKey: .method)) ?? "GET"
        headers = (try? c.decodeIfPresent(String.self, forKey: .headers)) ?? ""
        delaySeconds = (try? c.decodeIfPresent(Double.self, forKey: .delaySeconds)) ?? 0.5
        restoreFocus = (try? c.decodeIfPresent(Bool.self, forKey: .restoreFocus)) ?? false
        appAction = (try? c.decodeIfPresent(AppActionKind.self, forKey: .appAction)) ?? .open
        aiTask = (try? c.decodeIfPresent(AITextTask.self, forKey: .aiTask)) ?? .rewrite
        aiLanguage = (try? c.decodeIfPresent(String.self, forKey: .aiLanguage)) ?? "English"
        aiResult = (try? c.decodeIfPresent(AITextResult.self, forKey: .aiResult)) ?? .replace
        opensApps = (try? c.decodeIfPresent(Bool.self, forKey: .opensApps)) ?? false
        openAll = (try? c.decodeIfPresent(Bool.self, forKey: .openAll)) ?? true
    }

    /// Short human summary used in lists.
    var summary: String {
        switch type {
        case .openURL, .httpRequest: return target.isEmpty ? "No URL" : target
        case .openApp: return appPath.isEmpty ? "No app chosen" : AppInfo.displayName(forPath: appPath)
        case .openFile, .revealInFinder, .openInTerminal:
            return target.isEmpty ? "No path" : (target as NSString).abbreviatingWithTildeInPath
        case .openWith:
            let app = appPath.isEmpty ? "?" : AppInfo.displayName(forPath: appPath)
            return "\((target as NSString).lastPathComponent) → \(app)"
        case .shellScript, .appleScript, .jxa:
            if !scriptFile.isEmpty { return (scriptFile as NSString).lastPathComponent }
            let first = text.split(separator: "\n").first.map(String.init) ?? ""
            return first.isEmpty ? "Empty script" : first
        case .shortcut: return target.isEmpty ? "No shortcut chosen" : target
        case .keystroke:
            let combo = keyCombo?.displayString ?? "No keys"
            return appPath.isEmpty ? combo : "\(combo) → \(AppInfo.displayName(forPath: appPath))"
        case .typeText, .copyText, .notify:
            let first = text.split(separator: "\n").first.map(String.init) ?? ""
            return first.isEmpty ? "Empty" : first
        case .quitApp, .forceQuitApp, .hideApp:
            return appPath.isEmpty ? "Frontmost app" : AppInfo.displayName(forPath: appPath)
        case .hideOthers: return "Keep frontmost app"
        case .appAction:
            let app = appPath.isEmpty ? "Frontmost app" : AppInfo.displayName(forPath: appPath)
            return "\(appAction.label) · \(app)"
        case .systemToggle:
            return toggle.isStateful ? "\(toggleMode.label): \(toggle.label)" : toggle.label
        case .delay: return String(format: "%.1f s", delaySeconds)
        case .joinMeeting: return "From your calendar"
        case .clipboardHistory: return "Search what you copied"
        case .saveLayout, .restoreLayout: return target.isEmpty ? "No layout name" : target
        case .aiText:
            let what = aiTask == .translate ? "Translate to \(aiLanguage)" : (aiTask == .custom ? (text.isEmpty ? "No instruction" : text) : aiTask.label)
            return "\(what) → \(aiResult.label.lowercased())"
        case .dogearCollection:
            let name = UUID(uuidString: target).flatMap { DogearBridge.shared.library?.collectionName($0) }
            return target.isEmpty ? "No collection chosen" : (name ?? "Collection") + (openAll ? " (open all)" : "")
        case .switchProfile:
            if target.isEmpty { return "All Items" }
            return ConfigStore.shared.config.profiles.first(where: { $0.id.uuidString == target })?.name ?? "Missing profile"
        }
    }
}

// MARK: - Menu tree

enum NodeKind: String, Codable, CaseIterable {
    case action, submenu, separator, header
}

struct MenuNode: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var kind: NodeKind = .action
    var title: String = "New Action"
    var symbol: String = ""
    var tintHex: String = ""
    var steps: [Step] = []
    var children: [MenuNode] = []
    var hotkey: KeyCombo? = nil
    var confirm: Bool = false
    var isHidden: Bool = false
    /// v1.1: custom image icon (file name in the Icons folder); wins over `symbol`.
    var iconImage: String = ""
    /// v1.1: extra ways to run this action (leader key, double-tap, schedule, wake, app launch/quit).
    var triggers: [Trigger] = []

    init(kind: NodeKind = .action, title: String = "New Action", symbol: String = "", steps: [Step] = [], children: [MenuNode] = []) {
        self.kind = kind
        self.title = title
        self.symbol = symbol
        self.steps = steps
        self.children = children
    }

    /// Has triggers that run it without anyone pressing anything.
    var isAutomatic: Bool { triggers.contains { $0.enabled && !$0.kind.isKeyboard } }
    var isAvailableHere: Bool { steps.allSatisfy { $0.type.isAvailableHere } }

    static func separator() -> MenuNode { MenuNode(kind: .separator, title: "") }
    static func header(_ t: String) -> MenuNode { MenuNode(kind: .header, title: t) }

    enum CodingKeys: String, CodingKey {
        case id, kind, title, symbol, tintHex, steps, children, hotkey, confirm, isHidden
        case iconImage, triggers
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        kind = (try? c.decodeIfPresent(NodeKind.self, forKey: .kind)) ?? .action
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        symbol = (try? c.decodeIfPresent(String.self, forKey: .symbol)) ?? ""
        tintHex = (try? c.decodeIfPresent(String.self, forKey: .tintHex)) ?? ""
        steps = (try? c.decodeIfPresent([Step].self, forKey: .steps)) ?? []
        children = (try? c.decodeIfPresent([MenuNode].self, forKey: .children)) ?? []
        hotkey = (try? c.decodeIfPresent(KeyCombo.self, forKey: .hotkey)) ?? nil
        confirm = (try? c.decodeIfPresent(Bool.self, forKey: .confirm)) ?? false
        isHidden = (try? c.decodeIfPresent(Bool.self, forKey: .isHidden)) ?? false
        iconImage = (try? c.decodeIfPresent(String.self, forKey: .iconImage)) ?? ""
        triggers = (try? c.decodeIfPresent([Trigger].self, forKey: .triggers)) ?? []
    }

    /// Deep copy with fresh identifiers (used for duplicate / import / templates).
    func withFreshIDs() -> MenuNode {
        var copy = self
        copy.id = UUID()
        copy.steps = steps.map { s in var t = s; t.id = UUID(); return t }
        copy.triggers = triggers.map { t in var u = t; u.id = UUID(); return u }
        copy.children = children.map { $0.withFreshIDs() }
        return copy
    }
}

extension Array where Element == MenuNode {
    func findNode(_ id: UUID) -> MenuNode? {
        for n in self {
            if n.id == id { return n }
            if let f = n.children.findNode(id) { return f }
        }
        return nil
    }

    @discardableResult
    mutating func mutateNode(_ id: UUID, _ change: (inout MenuNode) -> Void) -> Bool {
        for i in indices {
            if self[i].id == id {
                change(&self[i])
                return true
            }
            if self[i].children.mutateNode(id, change) { return true }
        }
        return false
    }

    @discardableResult
    mutating func removeNode(_ id: UUID) -> MenuNode? {
        if let idx = firstIndex(where: { $0.id == id }) {
            return remove(at: idx)
        }
        for i in indices {
            if let r = self[i].children.removeNode(id) { return r }
        }
        return nil
    }

    /// Inserts a copy after the node with the given id (at any depth).
    @discardableResult
    mutating func insertAfter(_ id: UUID, _ node: MenuNode) -> Bool {
        if let idx = firstIndex(where: { $0.id == id }) {
            insert(node, at: idx + 1)
            return true
        }
        for i in indices {
            if self[i].children.insertAfter(id, node) { return true }
        }
        return false
    }

    func allNodes() -> [MenuNode] {
        var out: [MenuNode] = []
        for n in self {
            out.append(n)
            out.append(contentsOf: n.children.allNodes())
        }
        return out
    }

    /// Path of titles leading to the node (excluding the node itself).
    func pathTitles(to id: UUID) -> [String]? {
        for n in self {
            if n.id == id { return [] }
            if let p = n.children.pathTitles(to: id) { return [n.title] + p }
        }
        return nil
    }
}

// MARK: - Bar items

enum BarMode: String, Codable, CaseIterable, Identifiable {
    case menu, button
    var id: String { rawValue }
    var label: String {
        switch self {
        case .menu: return "Show a menu"
        case .button: return "Run the first action"
        }
    }
}

struct LiveConfig: Codable, Equatable {
    var enabled: Bool = false
    var script: String = "date +%H:%M"
    var interpreter: ScriptInterpreter = .zsh
    var shellEnvironment: ShellEnvironment = .loginProfile
    var intervalSeconds: Double = 60
    /// Cycle through multiple header lines (SwiftBar-style).
    var cycleSeconds: Double = 5
    /// v1.1: run this plugin file (e.g. an imported SwiftBar plugin) instead of `script`.
    var scriptFile: String = ""

    init() {}

    enum CodingKeys: String, CodingKey {
        case enabled, script, interpreter, shellEnvironment, intervalSeconds, cycleSeconds, scriptFile
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        script = (try? c.decodeIfPresent(String.self, forKey: .script)) ?? ""
        interpreter = (try? c.decodeIfPresent(ScriptInterpreter.self, forKey: .interpreter)) ?? .zsh
        shellEnvironment = (try? c.decodeIfPresent(ShellEnvironment.self, forKey: .shellEnvironment)) ?? .loginProfile
        intervalSeconds = (try? c.decodeIfPresent(Double.self, forKey: .intervalSeconds)) ?? 60
        cycleSeconds = (try? c.decodeIfPresent(Double.self, forKey: .cycleSeconds)) ?? 5
        scriptFile = (try? c.decodeIfPresent(String.self, forKey: .scriptFile)) ?? ""
    }
}

struct BarItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String = "New Item"
    var symbol: String = "bolt.fill"
    var title: String = ""
    var showTitle: Bool = false
    var tintHex: String = ""
    var isVisible: Bool = true
    var mode: BarMode = .menu
    var nodes: [MenuNode] = []
    var hotkey: KeyCombo? = nil
    var live: LiveConfig = LiveConfig()
    var showFooter: Bool = true
    /// v1.1: custom image icon (file name in the Icons folder); wins over `symbol`.
    var iconImage: String = ""
    /// v1.1: render the custom image as a monochrome template (adapts to light/dark menu bar).
    var iconTemplate: Bool = false
    /// v1.1: app-centric item. When set, the bar shows this app's icon and its default commands.
    var appPath: String = ""
    var appActions: [AppActionKind] = AppActionKind.defaults

    var isAppItem: Bool { !appPath.isEmpty }

    init(name: String = "New Item", symbol: String = "bolt.fill", nodes: [MenuNode] = []) {
        self.name = name
        self.symbol = symbol
        self.nodes = nodes
    }

    enum CodingKeys: String, CodingKey {
        case id, name, symbol, title, showTitle, tintHex, isVisible, mode, nodes, hotkey, live, showFooter
        case iconImage, iconTemplate, appPath, appActions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Item"
        symbol = (try? c.decodeIfPresent(String.self, forKey: .symbol)) ?? "bolt.fill"
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        showTitle = (try? c.decodeIfPresent(Bool.self, forKey: .showTitle)) ?? false
        tintHex = (try? c.decodeIfPresent(String.self, forKey: .tintHex)) ?? ""
        isVisible = (try? c.decodeIfPresent(Bool.self, forKey: .isVisible)) ?? true
        mode = (try? c.decodeIfPresent(BarMode.self, forKey: .mode)) ?? .menu
        nodes = (try? c.decodeIfPresent([MenuNode].self, forKey: .nodes)) ?? []
        hotkey = (try? c.decodeIfPresent(KeyCombo.self, forKey: .hotkey)) ?? nil
        live = (try? c.decodeIfPresent(LiveConfig.self, forKey: .live)) ?? LiveConfig()
        showFooter = (try? c.decodeIfPresent(Bool.self, forKey: .showFooter)) ?? true
        iconImage = (try? c.decodeIfPresent(String.self, forKey: .iconImage)) ?? ""
        iconTemplate = (try? c.decodeIfPresent(Bool.self, forKey: .iconTemplate)) ?? false
        appPath = (try? c.decodeIfPresent(String.self, forKey: .appPath)) ?? ""
        appActions = (try? c.decodeIfPresent([AppActionKind].self, forKey: .appActions)) ?? AppActionKind.defaults
    }

    func withFreshIDs() -> BarItem {
        var copy = self
        copy.id = UUID()
        copy.nodes = nodes.map { $0.withFreshIDs() }
        return copy
    }

    /// Runs without anyone pressing anything.
    var isAutomatic: Bool { live.enabled }

    var firstAction: MenuNode? {
        nodes.allNodes().first(where: { $0.kind == .action && !$0.steps.isEmpty })
    }
}

// MARK: - Settings & config

struct AppSettings: Codable, Equatable {
    var showControlItem: Bool = true
    var launcherHotkey: KeyCombo? = KeyCombo(keyCode: 49, modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue)
    var outputAutoCloseSeconds: Double = 10
    var onboardingDone: Bool = false
    var notifyOnFailure: Bool = true

    // v1.1
    var displayMode: DisplayMode = .menuBar
    var floatingSize: FloatingSize = .medium
    var floatingShowTitles: Bool = true
    /// Floating bar origin per display (key: display identifier).
    var floatingPositions: [String: FloatPoint] = [:]
    var displayModeHotkey: KeyCombo? = nil
    var collapseHotkey: KeyCombo? = nil
    /// Default ⌃⌥K (⌃⌥B belongs to Dogear's launcher in the Inertia bundle).
    var focusBarHotkey: KeyCombo? = AppSettings.defaultFocusBarHotkey
    /// True once the user records or clears this shortcut themselves; until then it follows the default.
    var focusBarHotkeyUserSet: Bool = false
    static let defaultFocusBarHotkey = KeyCombo(keyCode: 40, modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue)
    /// The early 1.1 default, migrated to ⌃⌥K when it wasn't the user's own choice.
    static let legacyFocusBarHotkey = KeyCombo(keyCode: 11, modifiers: NSEvent.ModifierFlags([.control, .option]).rawValue)
    var leaderKey: KeyCombo? = nil
    var leaderTimeout: Double = 2
    var autoSwitchProfiles: Bool = false
    var launcherApps: Bool = true
    var launcherSettingsPanes: Bool = true
    var launcherCalculator: Bool = true

    // v1.2
    var launcherBookmarks: Bool = true
    var meetings: MeetingSettings = MeetingSettings()
    var clipboard: ClipboardSettings = ClipboardSettings()
    var assistant: AssistantSettings = AssistantSettings()
    var sync: SyncSettings = SyncSettings()

    init() {}

    enum CodingKeys: String, CodingKey {
        case showControlItem, launcherHotkey, outputAutoCloseSeconds, onboardingDone, notifyOnFailure
        case displayMode, floatingSize, floatingShowTitles, floatingPositions, displayModeHotkey, collapseHotkey
        case focusBarHotkey, focusBarHotkeyUserSet, leaderKey, leaderTimeout, autoSwitchProfiles
        case launcherApps, launcherSettingsPanes, launcherCalculator
        case launcherBookmarks, meetings, clipboard, assistant, sync
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showControlItem = (try? c.decodeIfPresent(Bool.self, forKey: .showControlItem)) ?? true
        launcherHotkey = (try? c.decodeIfPresent(KeyCombo.self, forKey: .launcherHotkey)) ?? nil
        outputAutoCloseSeconds = (try? c.decodeIfPresent(Double.self, forKey: .outputAutoCloseSeconds)) ?? 10
        onboardingDone = (try? c.decodeIfPresent(Bool.self, forKey: .onboardingDone)) ?? false
        notifyOnFailure = (try? c.decodeIfPresent(Bool.self, forKey: .notifyOnFailure)) ?? true
        displayMode = (try? c.decodeIfPresent(DisplayMode.self, forKey: .displayMode)) ?? .menuBar
        floatingSize = (try? c.decodeIfPresent(FloatingSize.self, forKey: .floatingSize)) ?? .medium
        floatingShowTitles = (try? c.decodeIfPresent(Bool.self, forKey: .floatingShowTitles)) ?? true
        floatingPositions = (try? c.decodeIfPresent([String: FloatPoint].self, forKey: .floatingPositions)) ?? [:]
        displayModeHotkey = (try? c.decodeIfPresent(KeyCombo.self, forKey: .displayModeHotkey)) ?? nil
        collapseHotkey = (try? c.decodeIfPresent(KeyCombo.self, forKey: .collapseHotkey)) ?? nil
        if c.contains(.focusBarHotkey) {
            focusBarHotkey = (try? c.decodeIfPresent(KeyCombo.self, forKey: .focusBarHotkey)) ?? nil
        }
        focusBarHotkeyUserSet = (try? c.decodeIfPresent(Bool.self, forKey: .focusBarHotkeyUserSet)) ?? false
        leaderKey = (try? c.decodeIfPresent(KeyCombo.self, forKey: .leaderKey)) ?? nil
        leaderTimeout = (try? c.decodeIfPresent(Double.self, forKey: .leaderTimeout)) ?? 2
        autoSwitchProfiles = (try? c.decodeIfPresent(Bool.self, forKey: .autoSwitchProfiles)) ?? false
        launcherApps = (try? c.decodeIfPresent(Bool.self, forKey: .launcherApps)) ?? true
        launcherSettingsPanes = (try? c.decodeIfPresent(Bool.self, forKey: .launcherSettingsPanes)) ?? true
        launcherCalculator = (try? c.decodeIfPresent(Bool.self, forKey: .launcherCalculator)) ?? true
        launcherBookmarks = (try? c.decodeIfPresent(Bool.self, forKey: .launcherBookmarks)) ?? true
        meetings = (try? c.decodeIfPresent(MeetingSettings.self, forKey: .meetings)) ?? MeetingSettings()
        clipboard = (try? c.decodeIfPresent(ClipboardSettings.self, forKey: .clipboard)) ?? ClipboardSettings()
        assistant = (try? c.decodeIfPresent(AssistantSettings.self, forKey: .assistant)) ?? AssistantSettings()
        sync = (try? c.decodeIfPresent(SyncSettings.self, forKey: .sync)) ?? SyncSettings()
    }
}

struct Config: Codable, Equatable {
    /// Format version written by this build. v1 → v2 (1.1) and v2 → v3 (1.2) only add fields.
    static let currentVersion = 3

    var format: String = "switchboard"
    var version: Int = Config.currentVersion
    var bars: [BarItem] = []
    var settings: AppSettings = AppSettings()
    /// v1.1: named sets of menu bar items. Empty = everything visible (v1 behavior).
    var profiles: [Profile] = []
    /// v1.1: manually chosen profile; nil = "All Items".
    var activeProfileID: UUID? = nil

    init() {}

    enum CodingKeys: String, CodingKey {
        case format, version, bars, settings, profiles, activeProfileID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = (try? c.decodeIfPresent(String.self, forKey: .format)) ?? "switchboard"
        version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? 1
        bars = (try? c.decodeIfPresent([BarItem].self, forKey: .bars)) ?? []
        settings = (try? c.decodeIfPresent(AppSettings.self, forKey: .settings)) ?? AppSettings()
        profiles = (try? c.decodeIfPresent([Profile].self, forKey: .profiles)) ?? []
        activeProfileID = (try? c.decodeIfPresent(UUID.self, forKey: .activeProfileID)) ?? nil
    }
}

// MARK: - Helpers

enum AppInfo {
    static func displayName(forPath path: String) -> String {
        let url = URL(fileURLWithPath: path)
        if let b = Bundle(url: url) {
            if let n = b.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !n.isEmpty { return n }
            if let n = b.object(forInfoDictionaryKey: "CFBundleName") as? String, !n.isEmpty { return n }
        }
        return url.deletingPathExtension().lastPathComponent
    }

    static func bundleID(forPath path: String) -> String? {
        Bundle(url: URL(fileURLWithPath: path))?.bundleIdentifier
    }

    static func icon(forPath path: String) -> NSImage {
        NSWorkspace.shared.icon(forFile: path)
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        let r = CGFloat((v >> 16) & 0xFF) / 255.0
        let g = CGFloat((v >> 8) & 0xFF) / 255.0
        let b = CGFloat(v & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "" }
        let r = Int((c.redComponent * 255).rounded())
        let g = Int((c.greenComponent * 255).rounded())
        let b = Int((c.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }
}

enum SymbolImage {
    /// Returns an image for an SF Symbol name, optionally tinted. Falls back to a generic symbol.
    static func make(_ name: String, tintHex: String = "", pointSize: CGFloat = 0, fallback: String = "questionmark.square.dashed") -> NSImage? {
        let base = NSImage(systemSymbolName: name.isEmpty ? fallback : name, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: fallback, accessibilityDescription: nil)
        guard var img = base else { return nil }
        if pointSize > 0, let sized = img.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)) {
            img = sized
        }
        if let color = NSColor(hex: tintHex) {
            if let tinted = img.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [color])) {
                tinted.isTemplate = false
                return tinted
            }
        }
        img.isTemplate = true
        return img
    }
}
