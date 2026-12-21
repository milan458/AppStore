import Foundation
import AppKit

/// `{name}` / `{name=default}` placeholders. Built-ins are filled automatically; anything else is asked for at run time.
enum Placeholders {
    static let regex: NSRegularExpression = {
        // Names must start with a letter, so shell `${VAR}`, JSON `{"a":1}` and `{}` are left alone.
        return try! NSRegularExpression(pattern: "\\{([A-Za-z][A-Za-z0-9_ ]{0,40})(=[^{}\\n]*)?\\}", options: [])
    }()

    static let builtins: [String] = ["clipboard", "date", "time", "datetime", "timestamp", "uuid", "output", "app"]

    struct Found: Equatable {
        var name: String
        var defaultValue: String
    }

    static func find(in s: String) -> [Found] {
        let ns = s as NSString
        var out: [Found] = []
        for m in regex.matches(in: s, options: [], range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: m.range(at: 1))
            var def = ""
            if m.range(at: 2).location != NSNotFound {
                def = String(ns.substring(with: m.range(at: 2)).dropFirst())
            }
            out.append(Found(name: name, defaultValue: def))
        }
        return out
    }

    static func isBuiltin(_ name: String) -> Bool {
        builtins.contains(name.lowercased())
    }

    static func builtinValue(_ name: String, output: String, appName: String) -> String {
        let now = Date()
        switch name.lowercased() {
        case "clipboard": return NSPasteboard.general.string(forType: .string) ?? ""
        case "date":
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: now)
        case "time":
            let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: now)
        case "datetime":
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"; return f.string(from: now)
        case "timestamp": return String(Int(now.timeIntervalSince1970))
        case "uuid": return UUID().uuidString
        case "output": return output
        case "app": return appName
        default: return ""
        }
    }

    static func urlEncode(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=?+#/:")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// Replaces placeholders. `values` holds user-entered values keyed by name.
    static func expand(_ s: String, values: [String: String], output: String, appName: String, urlEncode encode: Bool) -> String {
        let ns = s as NSString
        let matches = regex.matches(in: s, options: [], range: NSRange(location: 0, length: ns.length))
        if matches.isEmpty { return s }
        let result = NSMutableString(string: s)
        for m in matches.reversed() {
            let name = ns.substring(with: m.range(at: 1))
            var value: String
            if isBuiltin(name) {
                value = builtinValue(name, output: output, appName: appName)
            } else if let v = values[name] {
                value = v
            } else {
                continue
            }
            if encode { value = urlEncode(value) }
            result.replaceCharacters(in: m.range, with: value)
        }
        return result as String
    }

    /// Fields of a step that support placeholders.
    static func templatedFields(of step: Step) -> [String] {
        switch step.type {
        case .openURL: return [step.target]
        case .openFile, .revealInFinder, .openInTerminal, .openWith: return [step.target]
        case .httpRequest: return [step.target, step.text, step.headers]
        case .shortcut, .typeText, .copyText, .notify: return [step.text]
        default: return []
        }
    }

    /// Collects the questions to ask before running steps.
    static func questions(for steps: [Step]) -> [Found] {
        var out: [Found] = []
        for s in steps {
            for field in templatedFields(of: s) {
                for f in find(in: field) where !isBuiltin(f.name) {
                    if !out.contains(where: { $0.name == f.name }) { out.append(f) }
                }
            }
        }
        return out
    }

    /// Shows one dialog with a field per question. Must be called on the main thread. Returns nil when cancelled.
    static func ask(_ questions: [Found], title: String) -> [String: String]? {
        if questions.isEmpty { return [:] }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = questions.count == 1 ? "Enter a value to continue." : "Fill in these values to continue."
        alert.addButton(withTitle: "Run")
        alert.addButton(withTitle: "Cancel")

        let width: CGFloat = 300
        let rowHeight: CGFloat = 48
        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: rowHeight * CGFloat(questions.count)))
        var fields: [NSTextField] = []
        for (i, q) in questions.enumerated() {
            let y = container.frame.height - rowHeight * CGFloat(i + 1)
            let label = NSTextField(labelWithString: prettify(q.name))
            label.font = NSFont.systemFont(ofSize: 11, weight: .medium)
            label.frame = NSRect(x: 0, y: y + 26, width: width, height: 16)
            let field = NSTextField(frame: NSRect(x: 0, y: y + 2, width: width, height: 22))
            field.stringValue = q.defaultValue
            field.placeholderString = prettify(q.name)
            container.addSubview(label)
            container.addSubview(field)
            fields.append(field)
        }
        for i in 0..<fields.count {
            fields[i].nextKeyView = fields[(i + 1) % fields.count]
        }
        alert.accessoryView = container
        alert.window.initialFirstResponder = fields.first
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return nil }
        var values: [String: String] = [:]
        for (i, q) in questions.enumerated() {
            values[q.name] = fields[i].stringValue
        }
        return values
    }

    static func prettify(_ name: String) -> String {
        var out = ""
        var prevLower = false
        for ch in name {
            if ch == "_" { out.append(" "); prevLower = false; continue }
            if ch.isUppercase && prevLower { out.append(" ") }
            out.append(ch)
            prevLower = ch.isLowercase
        }
        return out.prefix(1).uppercased() + out.dropFirst()
    }
}
