import Foundation

/// "Describe it": turns the on-device model's answer into steps Switchboard really has. The model only
/// proposes; everything it names (apps, settings, shortcuts, keys, links) is checked here, and whatever
/// can't be matched is reported instead of guessed.
enum DescribeKind: String, CaseIterable {
    case openApp = "open_app", quitApp = "quit_app", hideApp = "hide_app", hideOthers = "hide_other_apps"
    case openURL = "open_link", openPath = "open_file_or_folder"
    case setting = "system_setting", keys = "press_keys", typeText = "type_text", copyText = "copy_text"
    case notify = "show_notification", wait = "wait_seconds", shortcut = "run_apple_shortcut"
    case joinMeeting = "join_next_meeting", layout = "restore_window_layout", profile = "switch_profile"
    case shell = "shell_script", appleScript = "applescript"
    case unsupported = "not_possible"

    var isScript: Bool { self == .shell || self == .appleScript }
}

/// What exists on this Mac.
struct DescribeCatalog {
    var apps: [(name: String, path: String)] = []
    var shortcuts: [String] = []
    var layouts: [String] = []
    var profiles: [(name: String, id: String)] = []
    /// Name of each on/off or one-shot system setting, and its identifier in the app.
    var settings: [(name: String, id: String)] = []
    /// Link schemes of the built-in deep-link library.
    var schemes: Set<String> = []
}

struct DescribedStep: Equatable {
    var kind: DescribeKind
    /// Meaning depends on the kind: link, path, text, script, setting / profile id, shortcut or layout name.
    var value: String = ""
    var appPath: String = ""
    /// Settings: "on", "off" or "toggle".
    var mode: String = "toggle"
    var seconds: Double = 0
    var keyName: String = ""
    var modifiers: Set<String> = []
}

struct DescribedAction: Equatable {
    var title: String
    var steps: [DescribedStep]
    /// Plain sentences about what could not be done.
    var problems: [String]
    var hasScript: Bool { steps.contains { $0.kind.isScript } }
}

enum DescribeLogic {
    static let maxRequest = 600
    static let maxSteps = 10

    static func instructions(_ c: DescribeCatalog) -> String {
        func list(_ name: String, _ items: [String]) -> String { items.isEmpty ? "" : "\n\(name): " + items.prefix(20).joined(separator: ", ") }
        return """
        You turn a request into steps for a Mac launcher. Use only these kinds:
        open_app, quit_app, hide_app: app = the app's name. hide_other_apps.
        open_link: value = a full https address the user gave or a well-known site. {query} asks at run time.
        open_file_or_folder: value = a path such as ~/Downloads.
        system_setting: value = one of the settings below, mode = on, off or toggle.
        press_keys: value such as cmd+shift+4; app = the app to send it to, if any.
        type_text, copy_text, show_notification: value = the text.
        wait_seconds: value = a number up to 600. A timer is wait_seconds followed by show_notification.
        run_apple_shortcut, restore_window_layout, switch_profile: value = a name listed below. join_next_meeting.
        shell_script, applescript: value = the complete script. Only when no other kind fits, and only if you are sure it works.
        not_possible: when nothing fits. Never replace a wish by something different: muting one app is not_possible, because mute silences the whole Mac.
        For every step, copy the words of the request it covers into "part". Cover each wish once, in order.\(list("Settings", c.settings.map { $0.name }))\(list("Shortcuts", c.shortcuts))\(list("Layouts", c.layouts))\(list("Profiles", c.profiles.map { $0.name }))
        """
    }

    // MARK: Validation

    /// `json` = { title, steps: [{ part, kind, value, app, mode }] }. nil when it isn't usable at all.
    static func validate(_ json: String, request: String, catalog: DescribeCatalog) -> DescribedAction? {
        guard let top = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any], let raw = top["steps"] as? [[String: Any]] else { return nil }
        var steps: [DescribedStep] = [], problems: [String] = [], quoted: [String] = []
        for o in raw.prefix(maxSteps) {
            func text(_ k: String) -> String { ((o[k] as? String) ?? (o[k] as? NSNumber)?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            let part = text("part")
            // Only words that are really in the request count as covered.
            if !part.isEmpty, request.range(of: part, options: .caseInsensitive) != nil { quoted.append(part) }
            let about = part.isEmpty ? "One step" : "“\(part)”"
            guard let kind = DescribeKind(rawValue: text("kind")) else { problems.append("\(about): no matching step."); continue }
            switch check(kind, value: text("value"), app: text("app"), mode: text("mode").lowercased(), part: part, catalog: catalog) {
            case .success(let s): steps.append(s)
            case .failure(let p): problems.append("\(about): \(p.text)")
            }
        }
        if raw.count > maxSteps { problems.append("Only the first \(maxSteps) steps were used.") }
        for wish in uncovered(request, quoted: quoted) { problems.append("“\(wish)”: nothing was proposed for this.") }
        let title = ((top["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return DescribedAction(title: title.isEmpty ? "New Action" : String(title.prefix(60)), steps: steps, problems: problems)
    }

    struct Problem: Error { let text: String }

    private static func check(_ kind: DescribeKind, value: String, app: String, mode: String, part: String, catalog: DescribeCatalog) -> Result<DescribedStep, Problem> {
        func fail(_ s: String) -> Result<DescribedStep, Problem> { .failure(Problem(text: s)) }
        func ok(_ change: (inout DescribedStep) -> Void) -> Result<DescribedStep, Problem> {
            var s = DescribedStep(kind: kind)
            change(&s)
            return .success(s)
        }
        func named(_ list: [String]) -> String? { list.first { $0.caseInsensitiveCompare(value) == .orderedSame } }

        switch kind {
        case .unsupported: return fail("Switchboard has no step for this.")
        case .hideOthers, .joinMeeting: return ok { _ in }
        case .openApp, .quitApp, .hideApp:
            let name = app.isEmpty ? value : app
            guard let path = findApp(name, catalog.apps) else { return fail(name.isEmpty ? "no app was named." : "no app called “\(name)” was found on this Mac.") }
            return ok { $0.appPath = path }
        case .openURL:
            guard let link = link(value, schemes: catalog.schemes) else { return fail("“\(value)” isn’t a link Switchboard can open safely.") }
            return ok { $0.value = link }
        case .openPath:
            guard value.hasPrefix("/") || value.hasPrefix("~") else { return fail("“\(value)” isn’t a file or folder path.") }
            return ok { $0.value = value }
        case .setting:
            guard let s = catalog.settings.first(where: { $0.name.caseInsensitiveCompare(value) == .orderedSame || $0.id.caseInsensitiveCompare(value) == .orderedSame }) else {
                return fail("there is no setting called “\(value)”.")
            }
            // "mute Slack" must not become "mute the whole Mac".
            if let a = catalog.apps.first(where: { mentions($0.name, in: part) && !mentions($0.name, in: s.name) }) {
                return fail("“\(s.name)” works for the whole Mac, not for \(a.name) alone.")
            }
            return ok { $0.value = s.id; $0.mode = ["on", "off"].contains(mode) ? mode : "toggle" }
        case .keys:
            guard let k = keys(value) else { return fail("“\(value)” isn’t a keyboard shortcut.") }
            var path = ""
            if !app.isEmpty {
                guard let p = findApp(app, catalog.apps) else { return fail("no app called “\(app)” was found on this Mac.") }
                path = p
            }
            return ok { $0.keyName = k.key; $0.modifiers = k.modifiers; $0.appPath = path }
        case .typeText, .copyText, .notify:
            return value.isEmpty ? fail("the text is missing.") : ok { $0.value = value }
        case .wait:
            guard let n = Double(value.filter { $0.isNumber || $0 == "." }), n > 0 else { return fail("the waiting time is missing.") }
            return n > 600 ? fail("Switchboard can wait at most 10 minutes in an action.") : ok { $0.seconds = max(0.1, n) }
        case .shortcut:
            guard let n = named(catalog.shortcuts) else { return fail("there is no Apple Shortcut called “\(value)”.") }
            return ok { $0.value = n }
        case .layout:
            guard let n = named(catalog.layouts) else { return fail("there is no window layout called “\(value)”.") }
            return ok { $0.value = n }
        case .profile:
            guard let p = catalog.profiles.first(where: { $0.name.caseInsensitiveCompare(value) == .orderedSame }) else { return fail("there is no profile called “\(value)”.") }
            return ok { $0.value = p.id }
        case .shell, .appleScript:
            return value.isEmpty ? fail("the script is missing.") : ok { $0.value = value }
        }
    }

    /// Exact name first, then a single app whose name contains the words ("chrome" → "Google Chrome").
    static func findApp(_ raw: String, _ apps: [(name: String, path: String)]) -> String? {
        var name = raw.trimmingCharacters(in: .whitespaces)
        if name.lowercased().hasSuffix(".app") { name = String(name.dropLast(4)) }
        if name.isEmpty { return nil }
        if let a = apps.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return a.path }
        let near = apps.filter { mentions(name, in: $0.name) }
        return near.count == 1 ? near[0].path : nil
    }

    private static func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    /// Whole words only: "Note" isn't mentioned in "Notes".
    static func mentions(_ name: String, in text: String) -> Bool {
        let n = words(name), t = words(text)
        guard !n.isEmpty, t.count >= n.count else { return false }
        return (0...(t.count - n.count)).contains { Array(t[$0..<($0 + n.count)]) == n }
    }

    static func link(_ raw: String, schemes: Set<String>) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || s.contains(where: { $0.isWhitespace && $0 != " " }) { return nil }
        if !s.contains(":"), s.range(of: "^[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+([/?].*)?$", options: .regularExpression) != nil { s = "https://" + s }
        // Placeholders aren't valid in an address; check the rest.
        let probe = s.replacingOccurrences(of: "\\{[^{}]*\\}", with: "x", options: .regularExpression)
        guard let u = URL(string: probe), let scheme = u.scheme?.lowercased() else { return nil }
        if scheme == "http" || scheme == "https" { return (u.host ?? "").contains(".") || u.host == "localhost" ? s : nil }
        return schemes.contains(scheme) ? s : nil
    }

    static func keys(_ raw: String) -> (modifiers: Set<String>, key: String)? {
        let names = ["cmd": "command", "command": "command", "⌘": "command", "opt": "option", "option": "option", "alt": "option", "⌥": "option",
                     "ctrl": "control", "control": "control", "⌃": "control", "shift": "shift", "⇧": "shift"]
        let special = ["space": "Space", "return": "↩", "enter": "↩", "tab": "⇥", "esc": "⎋", "escape": "⎋", "delete": "⌫", "backspace": "⌫",
                       "left": "←", "right": "→", "up": "↑", "down": "↓", "plus": "=", "minus": "-", "comma": ",", "period": "."]
        var text = raw.lowercased()
        for g in ["⌘", "⌥", "⌃", "⇧"] { text = text.replacingOccurrences(of: g, with: g + "+") }
        let parts = text.split { $0 == "+" || $0 == " " }.map(String.init)
        guard let last = parts.last, names[last] == nil else { return nil }
        var mods = Set<String>()
        for p in parts.dropLast() {
            guard let m = names[p] else { return nil }
            mods.insert(m)
        }
        if let s = special[last] { return (mods, s) }
        if last.count == 1, let c = last.first, c.isASCII, c.isLetter || c.isNumber || "=-[];',./`\\".contains(c) { return (mods, last.uppercased()) }
        if last.range(of: "^f([1-9]|1[0-9]|20)$", options: .regularExpression) != nil { return (mods, last.uppercased()) }
        return nil
    }

    /// Parts of the request ("open Zoom, mute Slack and start a timer") that no step quoted.
    static func uncovered(_ request: String, quoted: [String]) -> [String] {
        let marked = request.replacingOccurrences(of: "\\s*(,|;|\\.\\s|\\n|\\band then\\b|\\bthen\\b|\\band\\b)\\s*", with: "\u{1}", options: [.regularExpression, .caseInsensitive])
        let filler: Set<String> = ["please", "also", "the", "a", "an", "my", "to", "me", "it", "for", "with", "of", "in", "on"]
        let seen = Set(quoted.flatMap { words($0) })
        return marked.split(separator: "\u{1}").map { $0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)) }.filter { piece in
            let w = words(piece).filter { !filler.contains($0) }
            // Enough of the piece has to be quoted: a shared verb alone doesn't cover it.
            return !w.isEmpty && Double(w.filter { seen.contains($0) }.count) < Double(w.count) * 0.6
        }
    }
}
