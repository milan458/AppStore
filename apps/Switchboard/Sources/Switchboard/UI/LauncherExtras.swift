import AppKit

/// Installed apps for the search panel, indexed in the background.
final class AppIndex {
    static let shared = AppIndex()
    struct App { let name: String; let path: String }

    private(set) var apps: [App] = []
    private var lastBuilt: Date = .distantPast
    private var building = false

    func refreshIfNeeded(completion: @escaping () -> Void) {
        if building || Date().timeIntervalSince(lastBuilt) < 120 { return }
        building = true
        DispatchQueue.global(qos: .userInitiated).async {
            let list = AppIndex.scan()
            DispatchQueue.main.async {
                self.apps = list
                self.lastBuilt = Date()
                self.building = false
                completion()
            }
        }
    }

    static func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    static func scan() -> [App] {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        let roots = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                     home + "/Applications", "/System/Library/CoreServices/Applications"]
        var seen: Set<String> = []
        var out: [App] = []
        func add(_ path: String) {
            let name = AppInfo.displayName(forPath: path)
            if seen.insert(name.lowercased()).inserted { out.append(App(name: name, path: path)) }
        }
        for root in roots {
            guard let items = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for item in items {
                let path = root + "/" + item
                if item.hasSuffix(".app") {
                    add(path)
                } else if !item.hasPrefix("."), isDirectory(path), let inner = try? fm.contentsOfDirectory(atPath: path) {
                    // One level of folders, e.g. /Applications/Microsoft Office/…
                    for sub in inner where sub.hasSuffix(".app") { add(path + "/" + sub) }
                }
            }
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// A small, safe arithmetic evaluator for the search panel: + − × ÷ % ^ and parentheses.
enum Calculator {
    static func evaluate(_ input: String) -> Double? {
        let s = input.replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard !s.isEmpty, s.contains(where: { $0.isNumber }) else { return nil }
        guard s.contains(where: { "+-*/%^()".contains($0) }) else { return nil }
        guard s.allSatisfy({ $0.isNumber || "+-*/%^().xX".contains($0) }) else { return nil }
        var p = Parser(Array(s.replacingOccurrences(of: "x", with: "*").replacingOccurrences(of: "X", with: "*")))
        guard let v = p.expression(), p.atEnd, v.isFinite else { return nil }
        return v
    }

    static func format(_ v: Double) -> String {
        if v == v.rounded() && abs(v) < 1e15 { return String(Int64(v)) }
        let f = NumberFormatter()
        f.maximumFractionDigits = 10
        f.minimumFractionDigits = 0
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }

    private struct Parser {
        let chars: [Character]
        var i = 0
        var depth = 0
        init(_ c: [Character]) { chars = c }
        var atEnd: Bool { i >= chars.count }
        func peek() -> Character? { i < chars.count ? chars[i] : nil }

        mutating func expression() -> Double? {
            guard var v = term() else { return nil }
            while let c = peek(), c == "+" || c == "-" {
                i += 1
                guard let r = term() else { return nil }
                v = c == "+" ? v + r : v - r
            }
            return v
        }

        mutating func term() -> Double? {
            guard var v = power() else { return nil }
            while let c = peek(), c == "*" || c == "/" || c == "%" {
                i += 1
                guard let r = power() else { return nil }
                if c == "*" { v *= r }
                else if c == "/" { if r == 0 { return nil }; v /= r }
                else { if r == 0 { return nil }; v = v.truncatingRemainder(dividingBy: r) }
            }
            return v
        }

        mutating func power() -> Double? {
            guard let base = unary() else { return nil }
            if peek() == "^" {
                i += 1
                guard let e = power() else { return nil }
                return pow(base, e)
            }
            return base
        }

        mutating func unary() -> Double? {
            if peek() == "-" { i += 1; return unary().map { -$0 } }
            if peek() == "+" { i += 1; return unary() }
            return primary()
        }

        mutating func primary() -> Double? {
            if peek() == "(" {
                depth += 1
                if depth > 64 { return nil }
                i += 1
                let v = expression()
                guard peek() == ")" else { return nil }
                i += 1
                depth -= 1
                return v
            }
            var s = ""
            while let c = peek(), c.isNumber || c == "." {
                s.append(c)
                i += 1
            }
            return Double(s)
        }
    }
}
