import Foundation

// v1.17 Agents: starting the programs, reading what they print, and passing answers back.

/// One program with its input open and its output read line by line. Callbacks arrive on the main queue.
final class AgentProcess {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let errorOutput = Pipe()
    private let queue = DispatchQueue(label: "com.inertiaprojects.lagoondock.agent")
    private let lock = NSLock()
    private var errors = Data()

    init(path: String, arguments: [String], folder: String, searchPath: String) {
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: folder, isDirectory: true)
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = searchPath
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errorOutput
        // Writing to a program that has just ended must be an error, not the end of LagoonDock.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    var isRunning: Bool { process.isRunning }

    func start(onLine: @escaping @MainActor (Data) -> Void, onExit: @escaping @MainActor (Int32, String) -> Void) throws {
        try process.run()
        let group = DispatchGroup()
        DispatchQueue.global(qos: .utility).async(group: group) { [self] in
            let handle = errorOutput.fileHandleForReading
            while true {
                let data = handle.availableData
                if data.isEmpty { break }
                lock.lock()
                errors.append(data)
                if errors.count > 8000 { errors = Data(errors.suffix(8000)) }
                lock.unlock()
            }
        }
        queue.async { [self] in
            let handle = output.fileHandleForReading
            var buffer = Data()
            func send(_ line: Data) {
                guard !line.isEmpty else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { onLine(line) } }
            }
            while true {
                let data = handle.availableData
                if data.isEmpty { break }
                buffer.append(data)
                while let end = buffer.firstIndex(of: 10) {
                    send(Data(buffer[buffer.startIndex..<end]))
                    buffer = Data(buffer[buffer.index(after: end)...])
                }
            }
            send(buffer)
            process.waitUntilExit()
            _ = group.wait(timeout: .now() + 1)
            lock.lock()
            let text = String(decoding: errors, as: UTF8.self)
            lock.unlock()
            let status = process.terminationStatus
            DispatchQueue.main.async { MainActor.assumeIsolated { onExit(status, text) } }
        }
    }

    func write(_ data: Data) {
        try? input.fileHandleForWriting.write(contentsOf: data)
    }

    func closeInput() {
        try? input.fileHandleForWriting.close()
    }

    /// Asks the program to stop, then insists.
    func stop() {
        guard process.isRunning else { return }
        process.interrupt()
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [process] in
            if process.isRunning { process.terminate() }
        }
    }

    /// For quitting: no time to wait.
    func kill() {
        if process.isRunning { process.terminate() }
    }
}

struct AgentLaunch {
    let task: UUID
    let agent: AgentKind
    let mode: AgentMode
    let prompt: String
    let folder: String
    let session: String?
    let path: String
    let searchPath: String
}

/// One turn of one agent. Replying starts a new run that carries on the same session.
@MainActor
class AgentRun {
    let launch: AgentLaunch
    var onEvent: (AgentEvent) -> Void = { _ in }
    var onQuestion: (AgentQuestion) -> Void = { _ in }
    fileprivate(set) var finished = false

    init(_ launch: AgentLaunch) { self.launch = launch }

    func start() throws {}
    func answer(_ id: String, _ answer: AgentAnswer) {}
    func stop() {}
    func kill() {}

    fileprivate func finish(ok: Bool, text: String) {
        guard !finished else { return }
        finished = true
        onEvent(.finished(ok: ok, text: text))
    }
}

/// `claude -p` with its JSON stream. Permission questions come through a PermissionRequest hook that
/// leaves the question in a folder and waits for an answer beside it.
@MainActor
final class ClaudeRun: AgentRun {
    private var process: AgentProcess?
    private var timer: Timer?
    private var asked: [String: Data] = [:]
    private lazy var folder = ClaudeRun.runsFolder.appendingPathComponent(launch.task.uuidString + "-" + String(UUID().uuidString.prefix(4)), isDirectory: true)

    static var runsFolder: URL { Persistence.url("agent-runs") }

    static let script = """
    #!/bin/sh
    # Written by LagoonDock. Leaves one question in the folder $1 and waits for its answer.
    # Prints nothing (so the agent treats it as a no) when the folder goes away.
    umask 077
    id="$(date +%s)-$$"
    cat > "$1/ask-$id.tmp" || exit 0
    mv "$1/ask-$id.tmp" "$1/ask-$id.json"
    while [ ! -f "$1/answer-$id.json" ]; do
      [ -d "$1" ] || exit 0
      sleep 0.3
    done
    cat "$1/answer-$id.json"
    rm -f "$1/ask-$id.json" "$1/answer-$id.json"
    """

    static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    override func start() throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let ask = folder.appendingPathComponent("ask.sh")
        try ClaudeRun.script.write(to: ask, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: ask.path)
        let hook: [String: Any] = ["type": "command", "timeout": 43_200,
                                   "command": ClaudeRun.quoted(ask.path) + " " + ClaudeRun.quoted(folder.path)]
        let settings: [String: Any] = ["hooks": ["PermissionRequest": [["hooks": [hook]]]]]
        let settingsFile = folder.appendingPathComponent("settings.json")
        try JSONSerialization.data(withJSONObject: settings).write(to: settingsFile)

        var arguments = ["-p", "--output-format", "stream-json", "--verbose",
                         "--permission-mode", launch.mode.claudeMode, "--settings", settingsFile.path]
        if let session = launch.session { arguments += ["--resume", session] }
        let process = AgentProcess(path: launch.path, arguments: arguments, folder: launch.folder, searchPath: launch.searchPath)
        // Finishing lets go of this run, so each callback holds on to it until it has cleaned up.
        try process.start(onLine: { [weak self] line in
            guard let self = self else { return }
            for event in ClaudeReader.events(line) {
                if case .finished(let ok, let text) = event {
                    self.clean()
                    self.finish(ok: ok, text: text)
                } else if !self.finished {
                    self.onEvent(event)
                }
            }
        }, onExit: { [weak self] status, errors in
            guard let self = self else { return }
            self.clean()
            self.finish(ok: false, text: errors.isEmpty ? "Claude Code stopped before it finished (code \(status))." : errors)
        })
        // The prompt goes in as input, so nothing in it can be read as an option.
        process.write(Data(launch.prompt.utf8))
        process.closeInput()
        self.process = process
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.lookForQuestions() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func lookForQuestions() {
        guard !finished, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names.sorted() where name.hasPrefix("ask-") && name.hasSuffix(".json") {
            let id = String(name.dropFirst(4).dropLast(5))
            guard asked[id] == nil, let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { continue }
            asked[id] = data
            if let question = ClaudeReader.question(data, id: id, task: launch.task) {
                onQuestion(question)
            } else {
                answer(id, .deny)
            }
        }
    }

    override func answer(_ id: String, _ answer: AgentAnswer) {
        guard let data = asked[id] else { return }
        try? ClaudeReader.reply(answer, to: data).write(to: folder.appendingPathComponent("answer-\(id).json"), options: .atomic)
    }

    private func clean() {
        timer?.invalidate()
        timer = nil
        try? FileManager.default.removeItem(at: folder)
    }

    override func stop() {
        finished = true
        clean()
        process?.stop()
    }

    override func kill() {
        finished = true
        clean()
        process?.kill()
    }
}

/// `codex app-server`: JSON messages both ways over its input and output.
@MainActor
final class CodexRun: AgentRun {
    private var process: AgentProcess?
    private var thread: String?
    private var requests: [String: Any] = [:]
    private var changes: [String: [String: Any]] = [:]

    override func start() throws {
        let process = AgentProcess(path: launch.path, arguments: ["app-server"], folder: launch.folder, searchPath: launch.searchPath)
        try process.start(onLine: { [weak self] line in self?.read(line) }, onExit: { [weak self] status, errors in
            self?.finish(ok: false, text: errors.isEmpty ? "Codex stopped before it finished (code \(status))." : errors)
        })
        self.process = process
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
        send(["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "lagoondock", "title": "LagoonDock", "version": version]]])
    }

    private func send(_ object: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: object) else { return }
        data.append(10)
        process?.write(data)
    }

    private func read(_ line: Data) {
        guard !finished, let object = AgentText.object(line) else { return }
        let params = object["params"] as? [String: Any] ?? [:]
        if let method = object["method"] as? String {
            if let id = object["id"] {
                asked(method, id: id, params: params)
            } else {
                heard(method, params)
            }
            return
        }
        guard let id = (object["id"] as? NSNumber)?.intValue else { return }
        if let error = object["error"] as? [String: Any] {
            end(ok: false, text: error["message"] as? String ?? "Codex refused the task.")
            return
        }
        answered(id, object["result"] as? [String: Any] ?? [:])
    }

    /// Replies to LagoonDock's own requests, in the order they are sent.
    private func answered(_ id: Int, _ result: [String: Any]) {
        switch id {
        case 1:
            send(["method": "initialized"])
            send(["id": 2, "method": "account/read", "params": [String: Any]()])
        case 2:
            if !(result["account"] is [String: Any]), result["requiresOpenaiAuth"] as? Bool == true {
                end(ok: false, text: "Sign in to Codex first.")
                return
            }
            let policy = launch.mode.codexPolicy
            var params: [String: Any] = ["cwd": launch.folder, "approvalPolicy": policy.approval, "sandbox": policy.sandbox]
            if let session = launch.session { params["threadId"] = session }
            send(["id": 3, "method": launch.session == nil ? "thread/start" : "thread/resume", "params": params])
        case 3:
            guard let id = (result["thread"] as? [String: Any])?["id"] as? String else {
                end(ok: false, text: "Codex did not start the task.")
                return
            }
            thread = id
            onEvent(.session(id))
            send(["id": 4, "method": "turn/start", "params": ["threadId": id, "input": [["type": "text", "text": launch.prompt]]]])
        default:
            break
        }
    }

    private func heard(_ method: String, _ params: [String: Any]) {
        if let from = params["threadId"] as? String, let thread = thread, from != thread { return }
        if method == "item/started", let item = params["item"] as? [String: Any], item["type"] as? String == "fileChange",
           let id = item["id"] as? String {
            changes[id] = item
        }
        for event in CodexReader.events(method: method, params: params) {
            if case .finished(let ok, let text) = event { end(ok: ok, text: text) } else { onEvent(event) }
        }
    }

    private func asked(_ method: String, id: Any, params: [String: Any]) {
        let key = "\(launch.task.uuidString.prefix(8))-\(id)"
        let item = changes[params["itemId"] as? String ?? ""]
        guard let question = CodexReader.question(method: method, params: params, item: item, id: key, task: launch.task) else {
            // Kinds of question LagoonDock can't show: Codex hears so and carries on.
            send(["id": id, "error": ["code": -32601, "message": "LagoonDock can't answer this"]])
            return
        }
        requests[key] = id
        onQuestion(question)
    }

    override func answer(_ id: String, _ answer: AgentAnswer) {
        guard let request = requests.removeValue(forKey: id) else { return }
        send(["id": request, "result": ["decision": CodexReader.decision(answer)]])
    }

    private func end(ok: Bool, text: String) {
        finish(ok: ok, text: text)
        process?.closeInput()
        process?.stop()
    }

    override func stop() {
        finished = true
        process?.stop()
    }

    override func kill() {
        finished = true
        process?.kill()
    }
}

/// Finds `claude` and `codex`. Apps opened from Finder don't get the PATH set in the person's shell,
/// so the shell is asked for it once.
enum AgentFinder {
    struct Found {
        var paths: [AgentKind: String] = [:]
        var searchPath = ""
    }

    /// Slow (it starts a shell): never call this on the main queue.
    static func find() -> Found {
        var folders: [String] = []
        #if DEBUG
        if let test = ProcessInfo.processInfo.environment["HARBOR_AGENT_BIN"] {
            return look(in: [test, "/usr/bin", "/bin", "/usr/local/bin", "/opt/homebrew/bin"])
        }
        #endif
        folders += shellPath().split(separator: ":").map(String.init)
        let home = NSHomeDirectory()
        folders += ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin",
                    "\(home)/.bun/bin", "\(home)/.volta/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        return look(in: folders)
    }

    static func look(in folders: [String]) -> Found {
        var seen = Set<String>()
        // Only full paths: a relative one would depend on the folder a task runs in.
        let folders = folders.filter { $0.hasPrefix("/") && seen.insert($0).inserted }
        var found = Found(searchPath: folders.joined(separator: ":"))
        for agent in AgentKind.allCases {
            found.paths[agent] = folders.map { $0 + "/" + agent.program }.first { FileManager.default.isExecutableFile(atPath: $0) }
        }
        return found
    }

    private static func shellPath() -> String {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        guard FileManager.default.isExecutableFile(atPath: shell) else { return "" }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-lic", "printf '\\n<<PATH>>%s<<END>>\\n' \"$PATH\""]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return "" }
        // A shell set-up that waits for something must not hold this back for good.
        DispatchQueue.global().asyncAfter(deadline: .now() + 8) { if process.isRunning { process.terminate() } }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard let start = text.range(of: "<<PATH>>"), let end = text.range(of: "<<END>>", range: start.upperBound..<text.endIndex) else { return "" }
        return String(text[start.upperBound..<end.lowerBound])
    }
}
