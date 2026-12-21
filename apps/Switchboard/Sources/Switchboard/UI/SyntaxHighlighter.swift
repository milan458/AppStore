import AppKit

/// Languages the script editor colors. Basic on purpose: keywords, strings, comments, $variables.
enum CodeLanguage: String {
    case none, shell, python, ruby, perl, javascript, applescript

    init(interpreter: ScriptInterpreter) {
        switch interpreter {
        case .zsh, .bash, .sh: self = .shell
        case .python3: self = .python
        case .node: self = .javascript
        case .ruby: self = .ruby
        case .perl: self = .perl
        }
    }

    var keywords: [String] {
        switch self {
        case .none: return []
        case .shell:
            return ["if", "then", "else", "elif", "fi", "for", "while", "until", "do", "done", "case", "esac", "in",
                    "function", "return", "local", "export", "echo", "exit", "set", "unset", "source", "alias", "read",
                    "printf", "break", "continue", "eval", "exec", "shift", "trap", "test"]
        case .python:
            return ["def", "class", "if", "elif", "else", "for", "while", "in", "return", "import", "from", "as", "with",
                    "try", "except", "finally", "raise", "pass", "break", "continue", "lambda", "yield", "not", "and",
                    "or", "is", "None", "True", "False", "print", "async", "await", "global", "nonlocal", "assert", "del"]
        case .ruby:
            return ["def", "end", "class", "module", "if", "elsif", "else", "unless", "while", "until", "for", "in", "do",
                    "return", "require", "puts", "nil", "true", "false", "self", "begin", "rescue", "ensure", "yield",
                    "then", "case", "when", "and", "or", "not"]
        case .perl:
            return ["my", "our", "sub", "if", "elsif", "else", "unless", "while", "for", "foreach", "return", "use",
                    "print", "local", "die", "last", "next", "package", "require", "and", "or", "not"]
        case .javascript:
            return ["function", "const", "let", "var", "if", "else", "for", "while", "return", "new", "class", "import",
                    "from", "export", "async", "await", "try", "catch", "finally", "throw", "this", "null", "undefined",
                    "true", "false", "typeof", "of", "in", "switch", "case", "break", "continue", "default"]
        case .applescript:
            return ["tell", "end", "on", "to", "set", "get", "if", "then", "else", "repeat", "with", "return", "of", "the",
                    "application", "activate", "do", "shell", "script", "display", "dialog", "notification", "true",
                    "false", "is", "not", "and", "or", "try", "error", "times", "while", "my", "every", "whose", "property"]
        }
    }

    /// Comment patterns; matched together with strings, leftmost first.
    var commentPattern: String {
        switch self {
        case .none: return ""
        case .shell, .python, .ruby, .perl: return "(?:^|(?<=\\s))#[^\\n]*"
        case .javascript: return "//[^\\n]*|/\\*[\\s\\S]*?\\*/"
        case .applescript: return "--[^\\n]*|\\(\\*[\\s\\S]*?\\*\\)|(?:^|(?<=\\s))#[^\\n]*"
        }
    }
}

enum SyntaxHighlighter {
    private static var cache: [String: NSRegularExpression] = [:]

    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        let key = "\(options.rawValue)|\(pattern)"
        if let r = cache[key] { return r }
        let r = try? NSRegularExpression(pattern: pattern, options: options)
        cache[key] = r
        return r
    }

    static func apply(to storage: NSTextStorage, language: CodeLanguage) {
        let ns = storage.string as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard full.length > 0, full.length < 80_000 else { return }
        storage.beginEditing()
        storage.removeAttribute(.foregroundColor, range: full)
        storage.addAttribute(.foregroundColor, value: NSColor.textColor, range: full)
        if language != .none {
            let words = language.keywords.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
            if !words.isEmpty, let kw = regex("\\b(?:" + words + ")\\b") {
                for m in kw.matches(in: storage.string, range: full) {
                    storage.addAttribute(.foregroundColor, value: NSColor.systemPink, range: m.range)
                }
            }
            if language == .shell || language == .perl || language == .ruby,
               let v = regex("\\$(?:\\{[^}\\n]*\\}|[A-Za-z_][A-Za-z0-9_]*|[0-9@#?*$!-])") {
                for m in v.matches(in: storage.string, range: full) {
                    storage.addAttribute(.foregroundColor, value: NSColor.systemTeal, range: m.range)
                }
            }
            if let num = regex("\\b[0-9]+(?:\\.[0-9]+)?\\b") {
                for m in num.matches(in: storage.string, range: full) {
                    storage.addAttribute(.foregroundColor, value: NSColor.systemPurple, range: m.range)
                }
            }
            // Strings and comments in one left-to-right pass, so a # inside a string stays a string.
            let strings = "\"(?:\\\\.|[^\"\\\\\\n])*\"|'(?:\\\\.|[^'\\\\\\n])*'" + (language == .javascript ? "|`(?:\\\\.|[^`\\\\])*`" : "")
            if let sc = regex("(" + language.commentPattern + ")|(" + strings + ")", [.anchorsMatchLines]) {
                for m in sc.matches(in: storage.string, range: full) {
                    if m.range(at: 1).location != NSNotFound {
                        storage.addAttribute(.foregroundColor, value: NSColor.systemGray, range: m.range(at: 1))
                    } else if m.range(at: 2).location != NSNotFound {
                        storage.addAttribute(.foregroundColor, value: NSColor.systemOrange, range: m.range(at: 2))
                    }
                }
            }
        }
        storage.endEditing()
    }
}
