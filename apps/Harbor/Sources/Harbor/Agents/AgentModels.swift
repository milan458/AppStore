import Foundation

// v1.17 Agents: tasks run by the Claude Code or Codex already on this Mac.
// These types and the two readers know nothing about processes, so checks can feed them recorded lines.

enum AgentKind: String, Codable, CaseIterable, Identifiable {
    case claude, codex

    var id: String { rawValue }
    var title: String { self == .claude ? "Claude" : "Codex" }
    /// The command LagoonDock looks for.
    var program: String { rawValue }
    /// What has to be installed, in plain text.
    var needs: String { self == .claude ? "Claude Code" : "Codex" }
    var site: URL? { URL(string: self == .claude ? "https://claude.com/product/claude-code" : "https://developers.openai.com/codex") }
}

/// How much an agent may do before it asks.
enum AgentMode: String, Codable, CaseIterable, Identifiable {
    case ask, edit, plan

    var id: String { rawValue }
    var title: String {
        switch self {
        case .ask: return "Ask Me First"
        case .edit: return "Edit Files Freely"
        case .plan: return "Plan Only"
        }
    }
    var explanation: String {
        switch self {
        case .ask: return "Asks before it changes a file or runs a command"
        case .edit: return "Changes files in the folder, asks before other commands"
        case .plan: return "Reads and suggests, changes nothing"
        }
    }
    var symbol: String {
        switch self {
        case .ask: return "hand.raised"
        case .edit: return "pencil"
        case .plan: return "list.bullet.clipboard"
        }
    }
    var claudeMode: String {
        switch self {
        case .ask: return "default"
        case .edit: return "acceptEdits"
        case .plan: return "plan"
        }
    }
    /// Codex: when it asks, and what its sandbox lets it touch.
    var codexPolicy: (approval: String, sandbox: String) {
        switch self {
        case .ask: return ("untrusted", "workspace-write")
        case .edit: return ("on-request", "workspace-write")
        case .plan: return ("never", "read-only")
        }
    }
}

struct AgentStep: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case tool, text, you, note }
    var id = UUID()
    var kind: Kind
    var text: String
}

struct AgentTask: Codable, Identifiable, Equatable {
    enum State: String, Codable { case working, done, failed, stopped }

    var id = UUID()
    var agent: AgentKind
    var mode: AgentMode
    var prompt: String
    var folder: String
    /// The agent's own name for the conversation, used to reply and to open it in Terminal.
    var session: String?
    var state = State.working
    var steps: [AgentStep] = []
    var result = ""
    var needsSignIn = false
    var started = Date()
    var ended: Date?

    var folderName: String { URL(fileURLWithPath: folder).lastPathComponent }
    /// The prompt's first line.
    var title: String {
        prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Task"
    }
    var lastStep: String {
        guard let step = steps.last else { return "Starting…" }
        return step.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? step.text
    }

    mutating func add(_ kind: AgentStep.Kind, _ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        steps.append(AgentStep(kind: kind, text: String(text.prefix(6000))))
        if steps.count > 80 { steps.removeFirst(steps.count - 80) }
    }
}

/// Something an agent wants to do that needs a yes.
struct AgentQuestion: Identifiable, Equatable {
    let id: String
    let task: UUID
    let agent: AgentKind
    /// "run a command", "change Tile.swift"
    let wants: String
    /// The whole command or change, never shortened.
    let detail: String
    let reason: String
    /// True for file changes, which can be allowed for the rest of the task.
    let isEdit: Bool
}

enum AgentAnswer { case allow, allowEdits, deny }

enum AgentEvent: Equatable {
    case session(String)
    case step(String)
    case say(String)
    case finished(ok: Bool, text: String)
}

/// A session LagoonDock did not start, as `claude agents --json` lists it.
struct OtherSession: Identifiable, Equatable {
    /// `over`: a background session whose program has ended.
    enum State: Equatable { case working, waiting, idle, over }
    let id: String
    let name: String
    let folder: String
    let state: State
    let waitingFor: String
    let pid: Int32?
    /// Short id of a background session, for `claude attach`.
    let attach: String?

    var folderName: String { URL(fileURLWithPath: folder).lastPathComponent }

    static func parse(_ data: Data) -> [OtherSession]? {
        guard let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        return list.compactMap { entry in
            guard let folder = entry["cwd"] as? String else { return nil }
            let status = entry["status"] as? String ?? ""
            let phase = entry["state"] as? String ?? ""
            let state: State
            if status == "waiting" || phase == "blocked" {
                state = .waiting
            } else if status == "busy" || phase == "working" {
                state = .working
            } else if phase == "stopped" {
                return nil // You stopped it yourself.
            } else if entry["pid"] == nil, ["done", "failed"].contains(phase) {
                state = .over
            } else {
                state = .idle
            }
            let pid = (entry["pid"] as? NSNumber)?.int32Value
            let short = entry["id"] as? String
            guard let id = entry["sessionId"] as? String ?? short ?? pid.map({ "\($0)" }) else { return nil }
            return OtherSession(id: id, name: entry["name"] as? String ?? "", folder: folder, state: state,
                                waitingFor: entry["waitingFor"] as? String ?? "", pid: pid, attach: short)
        }
    }
}

enum AgentText {
    static func object(_ line: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: line)) as? [String: Any]
    }

    static func file(_ path: Any?) -> String {
        guard let path = path as? String, !path.isEmpty else { return "a file" }
        return URL(fileURLWithPath: path).lastPathComponent
    }

    static func pretty(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func needsSignIn(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["/login", "not logged in", "sign in to codex", "failed to authenticate", "oauth session expired", "oauth token",
                "login expired", "auth login", "invalid authentication"].contains { t.contains($0) }
    }

    /// Said in place of the program's own words, which don't say what to do.
    static func signInHelp(_ agent: AgentKind) -> String {
        "\(agent.needs) isn't signed in on this Mac, or its sign-in has run out. It has its own sign-in, separate from the \(agent.title) app and website. Sign in, then press Try Again."
    }
}

// MARK: - Claude Code's stream

enum ClaudeReader {
    static func events(_ line: Data) -> [AgentEvent] {
        guard let object = AgentText.object(line) else { return [] }
        switch object["type"] as? String {
        case "system":
            guard object["subtype"] as? String == "init", let id = object["session_id"] as? String else { return [] }
            return [.session(id)]
        case "assistant":
            guard let message = object["message"] as? [String: Any], let content = message["content"] as? [[String: Any]] else { return [] }
            // A helper the agent started talks to the agent, not to you.
            let fromHelper = object["parent_tool_use_id"] is String
            return content.compactMap { block in
                switch block["type"] as? String {
                case "text":
                    guard !fromHelper, let text = block["text"] as? String, !text.isEmpty else { return nil }
                    return .say(text)
                case "tool_use":
                    return step(block["name"] as? String ?? "", block["input"] as? [String: Any] ?? [:]).map { .step($0) }
                default:
                    return nil
                }
            }
        case "result":
            let failed = object["is_error"] as? Bool ?? false
            var text = object["result"] as? String ?? ""
            if text.isEmpty, let errors = object["errors"] as? [String] { text = errors.joined(separator: "\n") }
            return [.finished(ok: !failed, text: text)]
        default:
            return []
        }
    }

    static func step(_ tool: String, _ input: [String: Any]) -> String? {
        switch tool {
        case "Bash": return input["description"] as? String ?? input["command"] as? String ?? "Ran a command"
        case "Read": return "Read \(AgentText.file(input["file_path"]))"
        case "Edit", "MultiEdit": return "Changed \(AgentText.file(input["file_path"]))"
        case "Write": return "Wrote \(AgentText.file(input["file_path"]))"
        case "NotebookEdit": return "Changed \(AgentText.file(input["notebook_path"]))"
        case "Glob", "Grep": return "Searched for \(input["pattern"] as? String ?? "files")"
        case "WebSearch": return "Searched the web for \(input["query"] as? String ?? "an answer")"
        case "WebFetch": return "Read \(URL(string: input["url"] as? String ?? "")?.host ?? "a web page")"
        case "Agent", "Task": return "Started a helper: \(input["description"] as? String ?? "part of the task")"
        case "Skill": return "Used the \(input["skill"] as? String ?? "") skill"
        case "TodoWrite", "TaskCreate", "TaskUpdate", "TaskList", "TaskGet", "ToolSearch", "": return nil
        default:
            let parts = tool.components(separatedBy: "__")
            return parts.count >= 3 && parts[0] == "mcp" ? "Used \(parts[2]) (\(parts[1]))" : "Used \(tool)"
        }
    }

    /// The question in what a PermissionRequest hook receives.
    static func question(_ data: Data, id: String, task: UUID) -> AgentQuestion? {
        guard let object = AgentText.object(data), let tool = object["tool_name"] as? String else { return nil }
        let input = object["tool_input"] as? [String: Any] ?? [:]
        var wants = "use \(tool)"
        var detail = AgentText.pretty(input)
        var isEdit = false
        switch tool {
        case "Bash":
            wants = "run a command"
            detail = input["command"] as? String ?? detail
        case "Edit":
            wants = "change \(AgentText.file(input["file_path"]))"
            detail = "\(input["file_path"] as? String ?? "")\n\n" + diff(input["old_string"] as? String, input["new_string"] as? String)
            isEdit = true
        case "Write":
            wants = "write \(AgentText.file(input["file_path"]))"
            detail = "\(input["file_path"] as? String ?? "")\n\n\(input["content"] as? String ?? "")"
            isEdit = true
        case "MultiEdit", "NotebookEdit":
            wants = "change \(AgentText.file(input["file_path"] ?? input["notebook_path"]))"
            isEdit = true
        case "WebFetch":
            wants = "open a web page"
            detail = input["url"] as? String ?? detail
        case "WebSearch":
            wants = "search the web"
            detail = input["query"] as? String ?? detail
        case "ExitPlanMode":
            wants = "go ahead with this plan"
            detail = input["plan"] as? String ?? detail
        default:
            let parts = tool.components(separatedBy: "__")
            if parts.count >= 3, parts[0] == "mcp" { wants = "use \(parts[2]) in \(parts[1])" }
        }
        return AgentQuestion(id: id, task: task, agent: .claude, wants: wants, detail: detail,
                             reason: tool == "Bash" ? (input["description"] as? String ?? "") : "", isEdit: isEdit)
    }

    private static func diff(_ old: String?, _ new: String?) -> String {
        func lines(_ text: String?, _ mark: String) -> [String] {
            (text ?? "").isEmpty ? [] : (text ?? "").components(separatedBy: "\n").map { mark + " " + $0 }
        }
        return (lines(old, "−") + lines(new, "+")).joined(separator: "\n")
    }

    /// What the hook prints back. `data` is the question as it came in.
    static func reply(_ answer: AgentAnswer, to data: Data) -> Data {
        var decision: [String: Any]
        switch answer {
        case .deny:
            decision = ["behavior": "deny", "message": "The person said no in LagoonDock. Don't try another way to do the same thing; ask them what they'd like instead."]
        case .allow, .allowEdits:
            decision = ["behavior": "allow"]
            if answer == .allowEdits {
                decision["updatedPermissions"] = [["type": "setMode", "mode": "acceptEdits", "destination": "session"]]
            }
            // A plan needs its own input sent back before it counts as approved.
            if let object = AgentText.object(data), object["tool_name"] as? String == "ExitPlanMode" {
                decision["updatedInput"] = object["tool_input"] as? [String: Any] ?? [:]
            }
        }
        let output: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        return (try? JSONSerialization.data(withJSONObject: output)) ?? Data()
    }
}

// MARK: - Codex's app server

enum CodexReader {
    static func events(method: String, params: [String: Any]) -> [AgentEvent] {
        switch method {
        case "item/started":
            guard let item = params["item"] as? [String: Any] else { return [] }
            switch item["type"] as? String {
            case "commandExecution": return [.step(command(item))]
            case "webSearch": return [.step("Searched the web for \(item["query"] as? String ?? "an answer")")]
            case "mcpToolCall": return [.step("Used \(item["tool"] as? String ?? "a tool") (\(item["server"] as? String ?? ""))")]
            default: return []
            }
        case "item/completed":
            guard let item = params["item"] as? [String: Any] else { return [] }
            switch item["type"] as? String {
            case "agentMessage":
                let text = item["text"] as? String ?? ""
                return text.isEmpty ? [] : [.say(text)]
            case "fileChange":
                guard item["status"] as? String == "completed" else { return [] }
                return paths(item).map { .step("Changed \(AgentText.file($0))") }
            default: return []
            }
        case "turn/completed":
            guard let turn = params["turn"] as? [String: Any] else { return [] }
            let status = turn["status"] as? String ?? ""
            let error = (turn["error"] as? [String: Any])?["message"] as? String ?? ""
            return [.finished(ok: status == "completed", text: error)]
        default:
            return []
        }
    }

    private static func command(_ item: [String: Any]) -> String {
        let actions = (item["commandActions"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String }
        return actions.isEmpty ? (item["command"] as? String ?? "Ran a command") : actions.joined(separator: "; ")
    }

    private static func paths(_ item: [String: Any]) -> [String] {
        (item["changes"] as? [[String: Any]] ?? []).compactMap { $0["path"] as? String }
    }

    /// `item` is the file change the request is about, from an earlier `item/started`.
    static func question(method: String, params: [String: Any], item: [String: Any]?, id: String, task: UUID) -> AgentQuestion? {
        let reason = params["reason"] as? String ?? ""
        switch method {
        case "item/commandExecution/requestApproval":
            if let network = params["networkApprovalContext"] as? [String: Any], let host = network["host"] as? String {
                return AgentQuestion(id: id, task: task, agent: .codex, wants: "connect to \(host)",
                                     detail: params["command"] as? String ?? host, reason: reason, isEdit: false)
            }
            return AgentQuestion(id: id, task: task, agent: .codex, wants: "run a command",
                                 detail: params["command"] as? String ?? "(Codex did not say which)", reason: reason, isEdit: false)
        case "item/fileChange/requestApproval":
            let changes = item?["changes"] as? [[String: Any]] ?? []
            let names = changes.map { AgentText.file($0["path"]) }
            var detail = changes.map { "\($0["path"] as? String ?? "")\n\n\($0["diff"] as? String ?? "")" }.joined(separator: "\n\n")
            if let root = params["grantRoot"] as? String { detail = "Allow changes anywhere in \(root)\n\n" + detail }
            return AgentQuestion(id: id, task: task, agent: .codex,
                                 wants: names.count == 1 ? "change \(names[0])" : "change \(names.isEmpty ? "files" : "\(names.count) files")",
                                 detail: detail, reason: reason, isEdit: true)
        default:
            return nil
        }
    }

    static func decision(_ answer: AgentAnswer) -> String {
        switch answer {
        case .allow: return "accept"
        case .allowEdits: return "acceptForSession"
        case .deny: return "decline"
        }
    }
}
