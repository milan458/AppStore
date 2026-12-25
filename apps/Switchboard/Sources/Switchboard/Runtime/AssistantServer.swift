import AppKit
import Network

/// Local MCP server, off by default. Listens on 127.0.0.1 only and wants the access key on every request.
/// Creating, changing or deleting an action always needs the user's approval in a dialog that shows
/// everything the action would do.
final class AssistantServer: ObservableObject {
    static let shared = AssistantServer()

    @Published private(set) var status = "Off"
    @Published private(set) var isRunning = false
    private var listener: NWListener?
    private var applied: AssistantSettings?
    private var proto: MCPProtocol?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var asking = false
    private let queue = DispatchQueue(label: "com.inertiaprojects.switchboard.assistant")

    // MARK: Access key

    static var tokenURL: URL { ConfigStore.supportDirectory.appendingPathComponent("assistant-key") }

    static func token() -> String {
        if let t = try? String(contentsOf: tokenURL, encoding: .utf8), t.count >= 32 { return t }
        return newToken()
    }

    @discardableResult
    static func newToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return "" }
        let t = bytes.map { String(format: "%02x", $0) }.joined()
        return PrivateFile.write(Data(t.utf8), to: tokenURL) ? t : ""
    }

    func replaceToken() {
        AssistantServer.newToken()
        applied = nil
        sync(ConfigStore.shared.config)
    }

    // MARK: Lifecycle

    func sync(_ config: Config) {
        let s = config.settings.assistant
        guard s != applied else { return }
        applied = s
        listener?.cancel()
        listener = nil
        queue.async {
            for c in self.connections.values { c.cancel() }
            self.connections = [:]
        }
        isRunning = false
        guard s.enabled else { status = "Off"; return }
        start(port: s.port)
    }

    private func start(port: Int) {
        let token = AssistantServer.token()
        guard !token.isEmpty, let p = NWEndpoint.Port(rawValue: UInt16(port)) else { status = "Couldn’t create the access key"; return }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        proto = MCPProtocol(token: token, port: port, serverVersion: version, tools: AssistantTools.all) { name, args, client, done in
            DispatchQueue.main.async { AssistantTools.call(name, args, client: client, done: done) }
        }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: p)
        params.allowLocalEndpointReuse = true
        do {
            let l = try NWListener(using: params)
            l.stateUpdateHandler = { [weak self, weak l] state in
                DispatchQueue.main.async {
                    guard let self = self, l === self.listener else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        self.status = "Running on this Mac only (port \(port))"
                    case .failed(let e):
                        self.isRunning = false
                        self.status = "Couldn’t start: \(e.localizedDescription). Try another port."
                    default: break
                    }
                }
            }
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            listener = l
            status = "Starting…"
            l.start(queue: queue)
        } catch {
            status = "Couldn’t start: \(error.localizedDescription)"
        }
    }

    private func accept(_ c: NWConnection) {
        guard connections.count < 24 else { c.cancel(); return }
        let id = ObjectIdentifier(c)
        connections[id] = c
        c.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.connections[id] = nil
            default: break
            }
        }
        c.start(queue: queue)
        var complete = false
        // A client that connects and never sends a whole request is dropped.
        queue.asyncAfter(deadline: .now() + 15) { if !complete { c.cancel() } }
        receive(c, Data()) { complete = true }
    }

    private func receive(_ c: NWConnection, _ buffer: Data, complete: @escaping () -> Void) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, end, error in
            guard let self = self, let proto = self.proto else { c.cancel(); return }
            let all = buffer + (data ?? Data())
            func send(_ r: HTTPResponse) {
                self.queue.async { c.send(content: r.serialized(), completion: .contentProcessed { _ in c.cancel() }) }
            }
            switch HTTPParser.parse(all) {
            case .request(let r):
                complete()
                proto.handle(r, reply: send)
            case .failure(let code):
                complete()
                send(HTTPResponse(status: code))
            case .incomplete:
                if end || error != nil { c.cancel() } else { self.receive(c, all, complete: complete) }
            }
        }
    }

    // MARK: Approval

    /// Main thread. Shows the complete content; Return and Esc both mean no.
    func approve(_ question: String, detail: String, client: String) -> Bool {
        if asking { return false }
        asking = true
        defer { asking = false }
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = question
        let who = client.isEmpty ? "An AI assistant connected to Switchboard" : "An AI assistant (“\(ClipboardRules.preview(ActionDescription.visible(client), limit: 40))”)"
        a.informativeText = "\(who) asked for this. Actions can run scripts with your rights, so check the content below."
        let no = a.addButton(withTitle: "Don’t Allow")
        no.keyEquivalent = "\r"
        let yes = a.addButton(withTitle: "Allow")
        yes.keyEquivalent = ""
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 520, height: 260)
        scroll.borderType = .bezelBorder
        if let t = scroll.documentView as? NSTextView {
            t.isEditable = false
            t.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
            t.string = detail
        }
        a.accessoryView = scroll
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertSecondButtonReturn
    }
}

/// Describes an action completely, for approval dialogs. Built from the encoded data rather than a list of
/// known fields, so a field added later can't be missing here.
enum ActionDescription {
    /// Makes control and direction-changing characters visible, so that text can't hide or reorder itself.
    static func visible(_ s: String) -> String {
        var out = ""
        for u in s.unicodeScalars {
            let format = u.properties.generalCategory == .format || (u.properties.generalCategory == .control && u != "\n" && u != "\t")
            out += format ? String(format: "⟨U+%04X⟩", u.value) : String(u)
        }
        return out
    }

    private static func object<T: Encodable>(_ v: T) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: (try? JSONEncoder().encode(v)) ?? Data())) as? [String: Any] ?? [:]
    }

    /// Fields that differ from `base`, one per line.
    private static func fields(_ o: [String: Any], base: [String: Any]) -> String {
        o.keys.sorted().filter { !["id", "type", "kind"].contains($0) }.compactMap { k -> String? in
            guard let v = o[k] else { return nil }
            if let b = base[k], (b as AnyObject).isEqual(v) { return nil }
            var text = v as? String ?? SyncMerge.canonical(["v": v]).dropFirst(5).dropLast().description
            if text.contains("\n") { text = "\n" + text.components(separatedBy: "\n").map { "        " + $0 }.joined(separator: "\n") }
            return "    \(k): \(text)"
        }.joined(separator: "\n")
    }

    static func text(_ n: MenuNode) -> String {
        var lines = ["Title: \(n.title)", "Ask before running: \(n.confirm ? "yes" : "no")"]
        if let k = n.hotkey { lines.append("Shortcut: \(k.displayString)") }
        for (i, s) in n.steps.enumerated() {
            lines.append("\nStep \(i + 1): \(s.type.label)")
            let f = fields(object(s), base: object(Step(type: .notify)))
            if !f.isEmpty { lines.append(f) }
        }
        if !n.triggers.isEmpty { lines.append("\nRuns by itself:") }
        for t in n.triggers { lines.append("  \(t.enabled ? "" : "(off) ")\(t.summary)" + (t.value.isEmpty ? "" : "  [\(t.value)]")) }
        return visible(lines.joined(separator: "\n"))
    }
}
