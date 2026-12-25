import Foundation
import AppKit

/// One parsed line of SwiftBar/xbar-style plugin output.
struct LiveLine {
    var title: String
    var params: [String: String]
    var depth: Int
    var isSeparator: Bool
}

struct LiveOutput {
    var header: [LiveLine] = []
    var body: [LiveLine] = []
    var error: String? = nil
    var updated = Date()
}

enum LiveParser {
    static func parseParams(_ s: String) -> [String: String] {
        var out: [String: String] = [:]
        var key = ""
        var value = ""
        var inKey = true
        var quote: Character? = nil
        func commit() {
            let k = key.trimmingCharacters(in: .whitespaces)
            if !k.isEmpty { out[k] = value }
            key = ""; value = ""; inKey = true
        }
        for ch in s {
            if inKey {
                if ch == "=" { inKey = false }
                else if ch == " " { if !key.isEmpty { key = "" } }
                else { key.append(ch) }
            } else {
                if let q = quote {
                    if ch == q { quote = nil } else { value.append(ch) }
                } else if (ch == "\"" || ch == "'") && value.isEmpty {
                    quote = ch
                } else if ch == " " {
                    commit()
                } else {
                    value.append(ch)
                }
            }
        }
        if !inKey { commit() }
        return out
    }

    static func parseLine(_ raw: String) -> LiveLine {
        var s = raw
        var depth = 0
        while s.hasPrefix("--") {
            if s == "---" { break }
            depth += 1
            s = String(s.dropFirst(2))
        }
        if s.trimmingCharacters(in: .whitespaces) == "---" {
            return LiveLine(title: "", params: [:], depth: depth, isSeparator: true)
        }
        var title = s
        var params: [String: String] = [:]
        if let bar = s.range(of: "|") {
            title = String(s[s.startIndex..<bar.lowerBound])
            params = parseParams(String(s[bar.upperBound...]))
        }
        return LiveLine(title: title.trimmingCharacters(in: .whitespaces), params: params, depth: depth, isSeparator: false)
    }

    static func parse(_ text: String) -> LiveOutput {
        var out = LiveOutput()
        var inHeader = true
        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            if inHeader {
                if line.trimmingCharacters(in: .whitespaces) == "---" { inHeader = false; continue }
                out.header.append(parseLine(line))
            } else {
                out.body.append(parseLine(line))
            }
        }
        return out
    }
}

/// Runs live scripts on an interval and publishes their output to the status bar.
final class LiveScriptManager {
    static let shared = LiveScriptManager()

    private var timers: [UUID: Timer] = [:]
    private var configs: [UUID: LiveConfig] = [:]
    private var running: Set<UUID> = []
    private(set) var outputs: [UUID: LiveOutput] = [:]
    private var cycleIndex: [UUID: Int] = [:]
    private var cycleTimer: Timer?

    var onUpdate: ((UUID) -> Void)?

    func sync(_ bars: [BarItem]) {
        var active: Set<UUID> = []
        for bar in bars where bar.isVisible && bar.live.enabled && !SyncEngine.shared.isHeld(bar.id) {
            active.insert(bar.id)
            if configs[bar.id] != bar.live || timers[bar.id] == nil {
                configs[bar.id] = bar.live
                timers[bar.id]?.invalidate()
                let interval = max(1, bar.live.intervalSeconds)
                let id = bar.id
                let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.refresh(id) }
                RunLoop.main.add(t, forMode: .common)
                timers[bar.id] = t
                refresh(bar.id)
            }
        }
        for id in Array(timers.keys) where !active.contains(id) {
            timers[id]?.invalidate()
            timers[id] = nil
            configs[id] = nil
            outputs[id] = nil
        }
        if cycleTimer == nil {
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tickCycle() }
            RunLoop.main.add(t, forMode: .common)
            cycleTimer = t
        }
    }

    private var cycleCounter = 0

    private func tickCycle() {
        cycleCounter += 1
        for (id, out) in outputs where out.header.count > 1 {
            let secs = max(1, Int(configs[id]?.cycleSeconds ?? 5))
            if cycleCounter % secs == 0 {
                cycleIndex[id] = ((cycleIndex[id] ?? 0) + 1) % out.header.count
                onUpdate?(id)
            }
        }
    }

    func currentHeader(_ id: UUID) -> LiveLine? {
        guard let out = outputs[id], !out.header.isEmpty else { return nil }
        let idx = (cycleIndex[id] ?? 0) % out.header.count
        return out.header[idx]
    }

    func refreshAll() {
        for id in timers.keys { refresh(id) }
    }

    /// The command for a live item: an inline script, or a plugin file (run directly when executable,
    /// so its own shebang picks the interpreter, as in SwiftBar/xbar).
    static func invocation(for cfg: LiveConfig) -> ScriptRunner.Invocation? {
        let file = cfg.scriptFile.trimmingCharacters(in: .whitespacesAndNewlines)
        if !file.isEmpty {
            let path = ScriptRunner.expandPath(file)
            if FileManager.default.isExecutableFile(atPath: path) {
                switch cfg.shellEnvironment {
                case .minimal:
                    return ScriptRunner.Invocation(executable: path, arguments: [])
                case .loginProfile:
                    return ScriptRunner.Invocation(executable: "/bin/zsh", arguments: ["-l", "-c", "exec \"$0\"", path])
                case .interactive:
                    return ScriptRunner.Invocation(executable: "/bin/zsh", arguments: ["-i", "-c", "exec \"$0\"", path])
                }
            }
            return ScriptRunner.scriptInvocation(text: "", file: path, interpreter: cfg.interpreter, environment: cfg.shellEnvironment, arguments: [])
        }
        return ScriptRunner.scriptInvocation(text: cfg.script, file: "", interpreter: cfg.interpreter, environment: cfg.shellEnvironment, arguments: [])
    }

    static func environment(for cfg: LiveConfig, dark: Bool) -> [String: String] {
        var env = ["OS_APPEARANCE": dark ? "Dark" : "Light"]
        let file = cfg.scriptFile.trimmingCharacters(in: .whitespacesAndNewlines)
        if !file.isEmpty {
            let path = ScriptRunner.expandPath(file)
            env["SWITCHBOARD_PLUGIN_PATH"] = path
            env["SWIFTBAR_PLUGIN_PATH"] = path
        }
        return env
    }

    func refresh(_ id: UUID) {
        guard let cfg = configs[id], !running.contains(id) else { return }
        running.insert(id)
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        DispatchQueue.global(qos: .utility).async {
            var output = LiveOutput()
            if let inv = LiveScriptManager.invocation(for: cfg) {
                let r = ScriptRunner.run(inv, extraEnvironment: LiveScriptManager.environment(for: cfg, dark: dark), timeout: 30)
                output = LiveParser.parse(r.stdout)
                if !r.ok && r.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    output.error = r.errorMessage
                }
            } else {
                output.error = "Could not prepare script"
            }
            DispatchQueue.main.async {
                self.running.remove(id)
                self.outputs[id] = output
                self.onUpdate?(id)
            }
        }
    }

    /// Runs a "test" synchronously-ish for the editor.
    static func test(_ cfg: LiveConfig, completion: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var text = ""
            if let inv = LiveScriptManager.invocation(for: cfg) {
                let r = ScriptRunner.run(inv, extraEnvironment: LiveScriptManager.environment(for: cfg, dark: false), timeout: 30)
                text = r.stdout
                if !r.stderr.isEmpty { text += (text.isEmpty ? "" : "\n") + "stderr: " + r.stderr }
                if let e = r.launchError { text += "\n" + e }
            }
            DispatchQueue.main.async { completion(text) }
        }
    }

    // MARK: - Menu building

    /// Appends live body lines to a menu. Click targets are handled by `LiveMenuTarget`.
    func appendMenuItems(for id: UUID, to menu: NSMenu) -> Bool {
        guard let out = outputs[id] else { return false }
        if let e = out.error {
            let item = NSMenuItem(title: "⚠︎ " + String(e.prefix(80)), action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            return true
        }
        if out.body.isEmpty { return false }
        var stack: [NSMenu] = [menu]
        var lastItem: NSMenuItem?
        for line in out.body {
            let depth = min(line.depth, stack.count)
            if depth > stack.count - 1 {
                // Need a deeper submenu under the last item.
                if let parent = lastItem {
                    let sub = NSMenu()
                    sub.autoenablesItems = false
                    parent.submenu = sub
                    stack.append(sub)
                }
            }
            while stack.count - 1 > depth { stack.removeLast() }
            let target = stack[min(depth, stack.count - 1)]
            if line.isSeparator {
                target.addItem(.separator())
                continue
            }
            let item = LiveMenuTarget.shared.makeItem(line, barID: id)
            target.addItem(item)
            lastItem = item
        }
        return true
    }
}

/// Handles clicks on live-script menu lines (href, bash/shell, refresh).
final class LiveMenuTarget: NSObject {
    static let shared = LiveMenuTarget()

    final class Payload: NSObject {
        let line: LiveLine
        let barID: UUID
        init(_ l: LiveLine, _ b: UUID) { line = l; barID = b }
    }

    func makeItem(_ line: LiveLine, barID: UUID) -> NSMenuItem {
        let p = line.params
        let item = NSMenuItem(title: line.title, action: #selector(clicked(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = Payload(line, barID)
        item.isEnabled = p["disabled"] != "true"
        var attrs: [NSAttributedString.Key: Any] = [:]
        if let c = p["color"], let color = LiveMenuTarget.color(c) { attrs[.foregroundColor] = color }
        if let size = p["size"], let s = Double(size) {
            attrs[.font] = NSFont.menuFont(ofSize: CGFloat(s))
        }
        if !attrs.isEmpty {
            item.attributedTitle = NSAttributedString(string: line.title, attributes: attrs)
        }
        if let sf = p["sfimage"], let img = NSImage(systemSymbolName: sf, accessibilityDescription: nil) {
            img.isTemplate = true
            item.image = img
        }
        if p["checked"] == "true" { item.state = .on }
        if let tip = p["tooltip"] { item.toolTip = tip }
        return item
    }

    static func color(_ s: String) -> NSColor? {
        let first = s.split(separator: ",").first.map(String.init) ?? s
        if first.hasPrefix("#") { return NSColor(hex: first) }
        switch first.lowercased() {
        case "red": return .systemRed
        case "green": return .systemGreen
        case "blue": return .systemBlue
        case "orange": return .systemOrange
        case "yellow": return .systemYellow
        case "purple": return .systemPurple
        case "pink": return .systemPink
        case "gray", "grey": return .systemGray
        case "white": return .white
        case "black": return .black
        default: return nil
        }
    }

    @objc func clicked(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? Payload else { return }
        let p = payload.line.params
        if let href = p["href"], let url = URL(string: href) {
            NSWorkspace.shared.open(url)
        }
        let command = p["bash"] ?? p["shell"]
        if let cmd = command {
            var args: [String] = []
            if let a0 = p["param0"] { args.append(a0) }
            var i = 1
            while let a = p["param\(i)"] {
                args.append(a)
                i += 1
            }
            let inTerminal = p["terminal"] == "true"
            let refresh = p["refresh"] == "true"
            let barID = payload.barID
            if inTerminal {
                let full = ([cmd] + args).map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
                let escaped = full.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                DispatchQueue.global().async {
                    _ = ScriptRunner.osascript("tell application \"Terminal\"\nactivate\ndo script \"\(escaped)\"\nend tell")
                }
            } else {
                DispatchQueue.global().async {
                    let exe = ScriptRunner.expandPath(cmd)
                    let inv: ScriptRunner.Invocation
                    if FileManager.default.isExecutableFile(atPath: exe) {
                        inv = ScriptRunner.Invocation(executable: exe, arguments: args)
                    } else {
                        // The command itself may contain arguments; the params are quoted.
                        let quoted = args.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
                        inv = ScriptRunner.Invocation(executable: "/bin/zsh", arguments: ["-l", "-c", ([cmd] + quoted).joined(separator: " ")])
                    }
                    _ = ScriptRunner.run(inv, timeout: 120)
                    if refresh {
                        DispatchQueue.main.async { LiveScriptManager.shared.refresh(barID) }
                    }
                }
                return
            }
        }
        if p["refresh"] == "true" {
            LiveScriptManager.shared.refresh(payload.barID)
        }
    }
}
