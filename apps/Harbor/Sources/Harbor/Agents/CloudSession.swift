import Foundation
#if canImport(Glibc)
import Glibc
#endif

// v1.24 Chats in Claude's cloud. Claude Code lists them with /list-agents, but only in a session
// that is connected to Remote Control, and only an interactive one can be. So LagoonDock keeps one
// going without a window: with no tools and no connectors, in an empty folder of its own. All it
// ever types there is /list-agents, which starts no conversation and uses none of the plan. The
// answer is read from the session's own file, not from its screen.
// No interface code here, so it can be tested anywhere.

struct CloudChat: Equatable {
    enum State: Equatable { case working, waiting, idle }
    let name: String
    let state: State
    /// Claude Code's own word for it.
    let word: String
}

enum CloudList {
    /// Rows look like "[running]  ·  Fix the login test  ·  cloud". Chats on a computer have no "cloud".
    static func parse(_ text: String) -> [CloudChat] {
        // The answer sits between two marks, on the first and the last line.
        text.replacingOccurrences(of: "</?local-command-stdout>", with: "", options: .regularExpression).split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.components(separatedBy: "·").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count >= 3, let first = parts.first, first.hasPrefix("["), first.hasSuffix("]"),
                  let mark = parts.lastIndex(of: "cloud"), mark >= 2 else { return nil }
            let word = String(first.dropFirst().dropLast()).lowercased()
            var name = parts[1..<mark].joined(separator: " · ")
            // Chats that share a name can carry a short mark: "Pages [73388c]".
            if let mark = name.range(of: #"\s\[[0-9a-f]{4,8}\]$"#, options: .regularExpression) { name.removeSubrange(mark) }
            return CloudChat(name: name, state: state(word), word: word)
        }
    }

    static func state(_ word: String) -> CloudChat.State {
        if ["wait", "need", "input", "block", "action", "attention", "permission"].contains(where: { word.contains($0) }) { return .waiting }
        if ["running", "busy", "working"].contains(where: { word.contains($0) }) { return .working }
        return .idle
    }

    /// Chats that stopped working between two looks. The list has names and no ids, and names repeat,
    /// so it counts how many of each name are at work.
    static func finished(_ old: [CloudChat]?, _ new: [CloudChat]) -> [String] {
        guard let old = old else { return [] }
        let before = tally(old), now = tally(new)
        var names: [String] = []
        var gone: [String] = []
        for (name, was) in before where was.busy > 0 {
            guard let has = now[name], has.all >= was.all else {
                gone.append(name)
                continue
            }
            if has.busy < was.busy { names.append(name) }
        }
        // A new chat gets its real name while it works, so the old name goes and another one comes.
        let come = now.filter { $0.value.all > (before[$0.key]?.all ?? 0) }
        if gone.count == 1, come.count == 1, let one = come.first, one.value.busy <= (before[one.key]?.busy ?? 0) { names.append(one.key) }
        return names.sorted()
    }

    private static func tally(_ list: [CloudChat]) -> [String: (all: Int, busy: Int)] {
        var counts: [String: (all: Int, busy: Int)] = [:]
        for chat in list {
            let count = counts[chat.name] ?? (0, 0)
            counts[chat.name] = (count.all + 1, count.busy + (chat.state == .idle ? 0 : 1))
        }
        return counts
    }
}

/// One Claude Code session without a window. Everything happens on its own queue; the callbacks come from there.
final class CloudSession {
    /// The text /list-agents gave.
    var onList: ((String) -> Void)?
    /// It ended, or doesn't answer.
    var onStuck: (() -> Void)?

    private let path: String
    private let searchPath: String
    private let folder: URL
    private let id = UUID().uuidString.lowercased()
    private let remote: Bool
    private let queue = DispatchQueue(label: "lagoondock.cloud")
    private let process = Process()
    private var master: Int32 = -1
    private var source: DispatchSourceRead?
    /// What the screen showed since the last thing typed.
    private var screen = Data()
    private var trusted = false
    /// When the first thing showed on screen.
    private var awake: Date?
    private var asleep = 0
    private var tries = 0
    private var looking = false
    private var over = false
    private var file: URL?
    private var offset: UInt64 = 0

    init(path: String, searchPath: String, folder: URL, remote: Bool = true) {
        self.path = path
        self.searchPath = searchPath
        self.folder = folder
        self.remote = remote
    }

    struct Failure: Error {}

    func start() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        master = posix_openpt(O_RDWR | O_NOCTTY)
        guard master >= 0, grantpt(master) == 0, unlockpt(master) == 0, let name = ptsname(master) else { throw close() }
        let slave = open(String(cString: name), O_RDWR | O_NOCTTY)
        guard slave >= 0 else { throw close() }
        // Other programs LagoonDock starts must not hold on to this end.
        _ = fcntl(master, F_SETFD, FD_CLOEXEC)
        var size = winsize(ws_row: 40, ws_col: 160, ws_xpixel: 0, ws_ypixel: 0)
        _ = ioctl(master, UInt(TIOCSWINSZ), &size)

        // What is typed must only show once Claude Code itself shows it: that is how it is known to listen.
        var mode = termios()
        if tcgetattr(slave, &mode) == 0 {
            mode.c_lflag &= ~tcflag_t(ECHO)
            _ = tcsetattr(slave, TCSANOW, &mode)
        }

        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["--session-id", id, "--strict-mcp-config", "--tools", ""] + (remote ? ["--remote-control", "LagoonDock"] : [])
        process.currentDirectoryURL = folder
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = searchPath
        environment["TERM"] = "xterm-256color"
        process.environment = environment
        let end = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        process.standardInput = end
        process.standardOutput = end
        process.standardError = end
        process.terminationHandler = { [weak self] _ in
            guard let self = self else { return }
            self.queue.async { self.stuck() }
        }
        do { try process.run() } catch { throw close() }
        try? end.close()

        let master = self.master
        let source = DispatchSource.makeReadSource(fileDescriptor: master, queue: queue)
        source.setEventHandler { [weak self] in self?.read() }
        source.setCancelHandler { _ = Self.shut(master) }
        self.source = source
        source.resume()
    }

    /// Asks for the list. Does nothing while an earlier look is still going.
    func look() {
        queue.async {
            guard !self.looking, !self.over else { return }
            self.looking = true
            self.tries = 0
            self.type()
        }
    }

    /// Ends the session and removes its file, which holds nothing but these lists.
    func stop() {
        queue.sync {
            onList = nil
            onStuck = nil
        }
        if process.isRunning { process.terminate() }
        let process = self.process
        queue.asyncAfter(deadline: .now() + 3) {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            self.end()
            if let file = self.find() { try? FileManager.default.removeItem(at: file) }
        }
    }

    // MARK: On the queue

    private func type() {
        guard !over else { return }
        // It can take a while to start.
        guard let awake = awake, awake.timeIntervalSinceNow < -3 else {
            asleep += 1
            return asleep < 60 ? after(1) { self.type() } : stuck()
        }
        let shown = text()
        if !trusted, shown.contains("trustthisfolder") {
            // The folder is LagoonDock's own and empty. The answer that is marked first differs by version.
            trusted = true
            let no = shown.range(of: "No,exit"), yes = shown.range(of: "Yes,")
            if let no = no, let yes = yes, no.lowerBound < yes.lowerBound { send("\u{1B}[B") }
            after(0.6) {
                self.send("\r")
                self.after(4) { self.type() }
            }
            return
        }
        // Whatever was left in the box goes first.
        send("\u{15}")
        after(0.3) {
            self.screen.removeAll()
            self.send("/list-agents")
            self.after(1.2) {
                // Only the message box shows what is typed. Anything else is a question for a person, and gets no Return.
                guard self.text().contains("list-agents") else { return self.again() }
                self.mark()
                self.send("\r")
                self.wait(40)
            }
        }
    }

    private func again() {
        tries += 1
        guard tries < 6 else { return stuck() }
        after(3) { self.type() }
    }

    private func wait(_ left: Int) {
        guard !over else { return }
        if let answer = answer() {
            looking = false
            screen.removeAll()
            onList?(answer)
        } else if left > 0 {
            after(0.4) { self.wait(left - 1) }
        } else {
            again()
        }
    }

    /// Looks only at what comes after now.
    private func mark() {
        guard let file = find(), let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber else { return }
        offset = size.uint64Value
    }

    private func answer() -> String? {
        guard let file = find(), let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: offset)) != nil, let data = try? handle.readToEnd() else { return nil }
        for line in data.split(separator: 10).reversed() {
            guard let entry = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                  entry["subtype"] as? String == "local_command", let content = entry["content"] as? String,
                  content.hasPrefix("<local-command-stdout>") else { continue }
            return content
        }
        return nil
    }

    /// Claude Code names the folder after the place it runs in; the file is named after the session.
    private func find() -> URL? {
        if let file = file { return file }
        let home = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory() + "/.claude"
        let root = URL(fileURLWithPath: home).appendingPathComponent("projects")
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        file = folders.map { $0.appendingPathComponent(id + ".jsonl") }.first { FileManager.default.fileExists(atPath: $0.path) }
        if let file = file { sweep(file.deletingLastPathComponent()) }
        return file
    }

    /// Lists left behind when LagoonDock quit. Only its own sessions run in that folder.
    private func sweep(_ place: URL) {
        let mark = folder.lastPathComponent.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }
        guard place.lastPathComponent.hasSuffix("-" + String(mark)) else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for old in files where old.pathExtension == "jsonl" && old != file {
            guard let date = try? old.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  date.timeIntervalSinceNow < -3600 else { continue }
            try? FileManager.default.removeItem(at: old)
        }
    }

    private func stuck() {
        guard !over else { return }
        looking = false
        let tell = onStuck
        end()
        if process.isRunning { process.terminate() }
        tell?()
    }

    private func end() {
        guard !over else { return }
        over = true
        source?.cancel()
        source = nil
        master = -1
    }

    // MARK: The terminal

    private func read() {
        var buffer = [UInt8](repeating: 0, count: 16384)
        let count = Self.take(master, &buffer)
        guard count > 0 else {
            // Its end closed. The program ending is told separately.
            source?.cancel()
            source = nil
            master = -1
            return
        }
        if awake == nil { awake = Date() }
        screen.append(contentsOf: buffer[0..<count])
        if screen.count > 65536 { screen.removeFirst(screen.count - 65536) }
    }

    private func send(_ text: String) {
        guard master >= 0 else { return }
        let bytes = Array(text.utf8)
        _ = bytes.withUnsafeBytes { write(master, $0.baseAddress, $0.count) }
    }

    /// The words on screen without colours, cursor moves and spaces.
    private func text() -> String {
        String(decoding: screen, as: UTF8.self)
            .replacingOccurrences(of: "\u{1B}\\[[0-9;?<>=]*[A-Za-z]", with: "", options: .regularExpression)
            .filter { !$0.isWhitespace }
    }

    private func after(_ seconds: Double, _ work: @escaping () -> Void) {
        queue.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self = self, !self.over else { return }
            work()
        }
    }

    private func close() -> Failure {
        if master >= 0 { _ = Self.shut(master) }
        master = -1
        over = true
        return Failure()
    }

    // The system calls share their names with methods here.
    #if canImport(Darwin)
    private static func shut(_ file: Int32) -> Int32 { Darwin.close(file) }
    private static func take(_ file: Int32, _ buffer: inout [UInt8]) -> Int { Darwin.read(file, &buffer, buffer.count) }
    #else
    private static func shut(_ file: Int32) -> Int32 { Glibc.close(file) }
    private static func take(_ file: Int32, _ buffer: inout [UInt8]) -> Int { Glibc.read(file, &buffer, buffer.count) }
    #endif
}
