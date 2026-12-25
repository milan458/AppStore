import AppKit

/// The tools offered to AI assistants. All run on the main thread.
enum AssistantTools {
    private static let string: [String: Any] = ["type": "string"]
    private static func schema(_ properties: [String: Any], required: [String] = []) -> [String: Any] {
        ["type": "object", "properties": properties, "required": required, "additionalProperties": false]
    }

    private static var stepSchema: [String: Any] {
        ["type": "array", "minItems": 1, "items": ["type": "object", "required": ["type"], "properties": [
            "type": ["type": "string", "enum": StepType.offered.map { $0.rawValue }],
            "target": ["type": "string", "description": "URL, file or folder path, Shortcut name, layout name, or id, depending on type. URLs and paths may contain {placeholders}."],
            "appPath": ["type": "string", "description": "Path of an app bundle, for app steps or as the app to send keys or text to"],
            "text": ["type": "string", "description": "Script source, text to type or copy, notification text or HTTP body"],
            "interpreter": ["type": "string", "enum": ScriptInterpreter.allCases.map { $0.rawValue }],
            "arguments": ["type": "array", "items": ["type": "string"]],
            "output": ["type": "string", "enum": OutputMode.allCases.map { $0.rawValue }],
            "method": string, "headers": string,
            "toggle": ["type": "string", "enum": SystemToggle.allCases.map { $0.rawValue }],
            "toggleMode": ["type": "string", "enum": ToggleMode.allCases.map { $0.rawValue }],
            "appAction": ["type": "string", "enum": AppActionKind.allCases.map { $0.rawValue }],
            "delaySeconds": ["type": "number"]
        ] as [String: Any]] as [String: Any]]
    }

    private static var triggerSchema: [String: Any] {
        ["type": "array", "description": "Ways to run the action automatically. Leave out unless the user asked for it.", "items": ["type": "object", "required": ["kind"], "properties": [
            "kind": ["type": "string", "enum": TriggerKind.allCases.filter { !$0.isKeyboard }.map { $0.rawValue }],
            "hour": ["type": "integer"], "minute": ["type": "integer"],
            "weekdays": ["type": "array", "items": ["type": "integer"], "description": "1 = Sunday … 7 = Saturday"],
            "intervalMinutes": ["type": "number"], "bundleID": string,
            "value": ["type": "string", "description": "Wi-Fi network or display name (empty = any), or the watched path"]
        ] as [String: Any]] as [String: Any]]
    }

    static var all: [MCPTool] {
        [
            MCPTool(name: "list_actions", description: "Lists the user's Switchboard menus and the actions in them, with ids.", schema: schema([:]), readOnly: true),
            MCPTool(name: "get_action", description: "Returns one action with its steps and triggers. HTTP headers are hidden.", schema: schema(["id": string], required: ["id"]), readOnly: true),
            MCPTool(name: "run_action", description: "Runs an action and returns its output. Actions marked for confirmation, or that ask for values, wait for the user.",
                    schema: schema(["id": string], required: ["id"]), readOnly: false),
            MCPTool(name: "create_action", description: "Adds an action to a menu after the user approves it.",
                    schema: schema(["menu_id": ["type": "string", "description": "Id of a menu or submenu from list_actions"], "title": string,
                                    "symbol": ["type": "string", "description": "SF Symbol name"], "confirm": ["type": "boolean", "description": "Ask before every run"],
                                    "steps": stepSchema, "triggers": triggerSchema], required: ["menu_id", "title", "steps"]), readOnly: false),
            MCPTool(name: "update_action", description: "Changes an action after the user approves it. Only the given fields change; steps and triggers are replaced as a whole. Keep a step's id to keep its hidden HTTP headers.",
                    schema: schema(["id": string, "title": string, "symbol": string, "confirm": ["type": "boolean"], "steps": stepSchema, "triggers": triggerSchema], required: ["id"]), readOnly: false),
            MCPTool(name: "delete_action", description: "Deletes an action after the user approves it.", schema: schema(["id": string], required: ["id"]), readOnly: false)
        ]
    }

    private struct Refused: Error { let text: String }
    static let hiddenHeaders = "(hidden)"

    static func call(_ name: String, _ args: [String: Any], client: String, done: @escaping (MCPToolResult) -> Void) {
        do {
            switch name {
            case "list_actions": done(MCPToolResult(text: json(list())))
            case "get_action": done(MCPToolResult(text: json(describe(try action(args)))))
            case "run_action": run(try action(args), client: client, done: done)
            case "create_action": done(MCPToolResult(text: try create(args, client: client)))
            case "update_action": done(MCPToolResult(text: try update(args, client: client)))
            case "delete_action": done(MCPToolResult(text: try delete(args, client: client)))
            default: throw Refused(text: "Unknown tool.")
            }
        } catch {
            done(MCPToolResult(text: (error as? Refused)?.text ?? error.localizedDescription, isError: true))
        }
    }

    private static func json(_ o: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return "" }
        return String(decoding: d, as: UTF8.self)
    }

    private static func action(_ args: [String: Any]) throws -> MenuNode {
        guard let id = (args["id"] as? String).flatMap({ UUID(uuidString: $0) }), let n = ConfigStore.shared.node(id), n.kind == .action else {
            throw Refused(text: "No action has that id. Use list_actions.")
        }
        return n
    }

    // MARK: Reading

    static func list() -> [String: Any] {
        func entries(_ nodes: [MenuNode]) -> [[String: Any]] {
            nodes.compactMap { n in
                switch n.kind {
                case .action:
                    return ["id": n.id.uuidString, "title": n.title, "asks_before_running": n.confirm,
                            "steps": n.steps.map { $0.type.label }, "runs_by_itself": n.isAutomatic]
                case .submenu: return ["id": n.id.uuidString, "submenu": n.title, "items": entries(n.children)]
                default: return nil
                }
            }
        }
        return ["menus": ConfigStore.shared.config.bars.map { ["id": $0.id.uuidString, "name": $0.name, "items": entries($0.nodes)] as [String: Any] }]
    }

    static func describe(_ n: MenuNode) -> [String: Any] {
        var m = n
        m.steps = n.steps.map { s in
            var t = s
            if !t.headers.isEmpty { t.headers = hiddenHeaders }
            return t
        }
        m.children = []
        let d = (try? JSONEncoder().encode(m)) ?? Data()
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
    }

    private static func run(_ n: MenuNode, client: String, done: @escaping (MCPToolResult) -> Void) {
        let lock = NSLock()
        var answered = false
        func answer(_ r: MCPToolResult) {
            lock.lock()
            let first = !answered
            answered = true
            lock.unlock()
            if first { done(r) }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 100) { answer(MCPToolResult(text: "Still running, or waiting for the user. Don’t start it again.")) }
        let who = client.isEmpty ? "An AI assistant" : "An AI assistant (“\(ClipboardRules.preview(ActionDescription.visible(client), limit: 40))”)"
        ActionRunner.shared.run(node: n, requester: who) { outcome in
            switch outcome {
            case .finished(let out): answer(MCPToolResult(text: out.isEmpty ? "Done." : String(out.prefix(50_000))))
            case .failed(let e): answer(MCPToolResult(text: e, isError: true))
            case .notRun(let e): answer(MCPToolResult(text: "Not run. \(e)", isError: true))
            }
        }
    }

    // MARK: Changing

    /// Decodes steps strictly where the app's own decoder is lenient: an unknown type must be an error here.
    static func steps(_ raw: Any?, keeping old: [Step] = []) throws -> [Step] {
        guard let list = raw as? [[String: Any]], !list.isEmpty else { throw Refused(text: "“steps” must be a list with at least one step.") }
        return try list.map { o in
            guard let t = (o["type"] as? String).flatMap({ StepType(rawValue: $0) }) else { throw Refused(text: "Unknown step type “\(o["type"] ?? "")”.") }
            let previous = (o["id"] as? String).flatMap { id in old.first(where: { $0.id.uuidString == id }) }
            var s = try JSONDecoder().decode(Step.self, from: JSONSerialization.data(withJSONObject: o))
            if o["output"] == nil { s.output = Step(type: t).output }
            if s.headers == hiddenHeaders || (o["headers"] == nil && previous?.type == t) {
                // Hidden headers may only go where they went before, or they could be sent to someone else.
                let sameHost = previous.map { URL(string: $0.target)?.host == URL(string: s.target)?.host && URL(string: s.target)?.scheme == URL(string: $0.target)?.scheme } ?? false
                s.headers = sameHost ? (previous?.headers ?? "") : ""
            }
            s.id = previous?.id ?? UUID()
            return s
        }
    }

    static func triggers(_ raw: Any?) throws -> [Trigger] {
        guard let list = raw as? [[String: Any]] else { throw Refused(text: "“triggers” must be a list.") }
        return try list.map { o in
            guard let k = (o["kind"] as? String).flatMap({ TriggerKind(rawValue: $0) }) else { throw Refused(text: "Unknown trigger kind “\(o["kind"] ?? "")”.") }
            var t = try JSONDecoder().decode(Trigger.self, from: JSONSerialization.data(withJSONObject: o))
            t.kind = k
            t.id = UUID()
            return t
        }
    }

    private static func ask(_ question: String, _ detail: String, _ client: String) throws {
        if !AssistantServer.shared.approve(question, detail: detail, client: client) { throw Refused(text: "The user didn’t allow this. Don’t try again unless they ask.") }
    }

    private static func title(_ args: [String: Any]) throws -> String? {
        guard let raw = args["title"] else { return nil }
        guard let t = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, t.count <= 200 else { throw Refused(text: "The title must be 1 to 200 characters.") }
        return t
    }

    private static func create(_ args: [String: Any], client: String) throws -> String {
        guard let id = (args["menu_id"] as? String).flatMap({ UUID(uuidString: $0) }) else { throw Refused(text: "“menu_id” is missing. Use list_actions.") }
        let store = ConfigStore.shared
        let bar = store.bar(id) ?? store.barContaining(node: id)
        let submenu = store.bar(id) == nil ? store.node(id) : nil
        guard let home = bar, submenu == nil || submenu?.kind == .submenu else { throw Refused(text: "No menu has that id. Use list_actions.") }
        guard let name = try title(args) else { throw Refused(text: "“title” is missing.") }
        var n = MenuNode(kind: .action, title: name, symbol: args["symbol"] as? String ?? "", steps: try steps(args["steps"]))
        n.confirm = args["confirm"] as? Bool ?? false
        if args["triggers"] != nil { n.triggers = try triggers(args["triggers"]) }
        if n.symbol.isEmpty { n.symbol = n.steps.first?.type.symbol ?? "bolt" }
        try ask("Add “\(ClipboardRules.preview(ActionDescription.visible(name), limit: 60))” to \(home.name)?", ActionDescription.text(n), client)
        guard store.bar(home.id) != nil, submenu == nil || store.node(id) != nil else { throw Refused(text: "That menu was removed meanwhile.") }
        store.appendNode(bar: home.id, parent: submenu?.id, n)
        return "Created. id: \(n.id.uuidString)"
    }

    private static func update(_ args: [String: Any], client: String) throws -> String {
        let old = try action(args)
        var n = old
        if let t = try title(args) { n.title = t }
        if let s = args["symbol"] as? String { n.symbol = s }
        if let c = args["confirm"] as? Bool { n.confirm = c }
        if args["steps"] != nil { n.steps = try steps(args["steps"], keeping: old.steps) }
        if args["triggers"] != nil { n.triggers = old.triggers.filter { $0.kind.isKeyboard } + (try triggers(args["triggers"])).filter { !$0.kind.isKeyboard } }
        if n == old { return "Nothing to change." }
        try ask("Change “\(ClipboardRules.preview(ActionDescription.visible(old.title), limit: 60))”?", "NEW\n\n\(ActionDescription.text(n))\n\n──────────\nBEFORE\n\n\(ActionDescription.text(old))", client)
        // What was approved is a change of exactly this version.
        guard ConfigStore.shared.node(old.id) == old else { throw Refused(text: "The action was changed meanwhile. Read it again.") }
        ConfigStore.shared.updateNode(old.id) { $0 = n }
        return "Changed."
    }

    private static func delete(_ args: [String: Any], client: String) throws -> String {
        let n = try action(args)
        try ask("Delete “\(ClipboardRules.preview(ActionDescription.visible(n.title), limit: 60))”?", ActionDescription.text(n), client)
        ConfigStore.shared.removeNode(n.id)
        return "Deleted."
    }
}

/// `Switchboard --mcp-stdio`: for assistants that start their servers themselves. Reads JSON-RPC lines and
/// passes them to the running app over the same authenticated local port.
enum AssistantBridge {
    static func run() -> Never {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/com.inertiaprojects.switchboard")
        let lock = NSLock()
        let group = DispatchGroup()
        func emit(_ d: Data) {
            lock.lock()
            FileHandle.standardOutput.write(d + Data("\n".utf8))
            lock.unlock()
        }
        while let line = readLine(strippingNewline: true) {
            let body = Data(line.utf8)
            guard let msg = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { continue }
            let id = msg["id"]
            func fail(_ text: String) {
                guard let id = id else { return }
                emit((try? JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "error": ["code": -32000, "message": text] as [String: Any]])) ?? Data())
            }
            // Read each time: the user may change the port or the key while the assistant runs.
            var port = AssistantSettings.defaultPort
            if let d = try? Data(contentsOf: dir.appendingPathComponent("config.json")), let c = try? JSONDecoder().decode(Config.self, from: d) { port = c.settings.assistant.port }
            guard let key = try? String(contentsOf: dir.appendingPathComponent("assistant-key"), encoding: .utf8), let url = URL(string: "http://127.0.0.1:\(port)/mcp") else {
                fail("Turn on “AI assistants” in Switchboard first.")
                continue
            }
            var req = URLRequest(url: url, timeoutInterval: 130)
            req.httpMethod = "POST"
            req.httpBody = body
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            for (k, v) in MCPProtocol.bridgeHeaders(for: body) { req.setValue(v, forHTTPHeaderField: k) }
            group.enter()
            let done = DispatchSemaphore(value: 0)
            URLSession.shared.dataTask(with: req) { data, response, error in
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if error != nil { fail("Switchboard isn’t running, or “AI assistants” is off.") }
                else if let d = data, !d.isEmpty { emit(d) }
                else if status >= 400 { fail("Switchboard refused the request (\(status)).") }
                done.signal()
                group.leave()
            }.resume()
            // Handshake messages stay in order; tool calls may take long and run side by side.
            if msg["method"] as? String != "tools/call" { done.wait() }
        }
        group.wait()
        exit(0)
    }
}
