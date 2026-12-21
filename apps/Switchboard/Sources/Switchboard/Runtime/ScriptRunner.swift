import Foundation

/// Runs external processes, streaming output, with optional timeout.
final class ScriptRunner {
    struct Result {
        var status: Int32
        var stdout: String
        var stderr: String
        var launchError: String?
        var ok: Bool { launchError == nil && status == 0 }
        var errorMessage: String {
            if let e = launchError { return e }
            let err = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if !err.isEmpty { return String(err.prefix(300)) }
            return "Exited with status \(status)"
        }
    }

    struct Invocation {
        var executable: String
        var arguments: [String]
        var cleanup: [URL] = []
    }

    static let extraPath = "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin"

    static func environment(extra: [String: String] = [:]) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let current = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = extraPath + ":" + current
        if env["LANG"] == nil { env["LANG"] = "en_US.UTF-8" }
        env["SWITCHBOARD"] = "1"
        for (k, v) in extra { env[k] = v }
        return env
    }

    static func writeTemp(_ text: String, ext: String) -> URL? {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("switchboard-\(UUID().uuidString).\(ext)")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            return url
        } catch {
            return nil
        }
    }

    static func expandPath(_ p: String) -> String {
        (p.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
    }

    /// Builds the command for a shell/interpreter script given inline text or a file.
    static func scriptInvocation(text: String, file: String, interpreter: ScriptInterpreter, environment: ShellEnvironment, arguments: [String]) -> Invocation? {
        var cleanup: [URL] = []
        let path: String
        if !file.trimmingCharacters(in: .whitespaces).isEmpty {
            path = expandPath(file)
        } else {
            guard let u = writeTemp(text, ext: interpreter.fileExtension) else { return nil }
            cleanup.append(u)
            path = u.path
        }
        switch interpreter {
        case .zsh, .bash:
            let exe = interpreter == .zsh ? "/bin/zsh" : "/bin/bash"
            var args: [String] = []
            switch environment {
            case .minimal: break
            case .loginProfile: args.append("-l")
            case .interactive: args.append("-i")
            }
            args.append(path)
            args.append(contentsOf: arguments)
            return Invocation(executable: exe, arguments: args, cleanup: cleanup)
        case .sh:
            return Invocation(executable: "/bin/sh", arguments: [path] + arguments, cleanup: cleanup)
        case .python3, .node, .ruby, .perl:
            let name = interpreter.rawValue
            switch environment {
            case .minimal:
                return Invocation(executable: "/usr/bin/env", arguments: [name, path] + arguments, cleanup: cleanup)
            case .loginProfile, .interactive:
                let flag = environment == .interactive ? "-i" : "-l"
                return Invocation(executable: "/bin/zsh", arguments: [flag, "-c", "exec \(name) \"$0\" \"$@\"", path] + arguments, cleanup: cleanup)
            }
        }
    }

    static func osascriptInvocation(text: String, file: String, javascript: Bool, arguments: [String]) -> Invocation? {
        var cleanup: [URL] = []
        let path: String
        if !file.trimmingCharacters(in: .whitespaces).isEmpty {
            path = expandPath(file)
        } else {
            guard let u = writeTemp(text, ext: javascript ? "js" : "applescript") else { return nil }
            cleanup.append(u)
            path = u.path
        }
        var args: [String] = []
        if javascript { args += ["-l", "JavaScript"] }
        args.append(path)
        args += arguments
        return Invocation(executable: "/usr/bin/osascript", arguments: args, cleanup: cleanup)
    }

    /// Runs synchronously. Call from a background queue.
    @discardableResult
    static func run(_ inv: Invocation,
                    extraEnvironment: [String: String] = [:],
                    stdinText: String? = nil,
                    timeout: TimeInterval? = nil,
                    onStart: ((Process) -> Void)? = nil,
                    onChunk: ((String, Bool) -> Void)? = nil) -> Result {
        defer {
            for u in inv.cleanup { try? FileManager.default.removeItem(at: u) }
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: inv.executable)
        process.arguments = inv.arguments
        process.environment = environment(extra: extraEnvironment)
        process.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        let inPipe = Pipe()
        process.standardInput = inPipe

        let lock = NSLock()
        var outData = Data()
        var errData = Data()

        outPipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { return }
            lock.lock(); outData.append(d); lock.unlock()
            if let cb = onChunk, let s = String(data: d, encoding: .utf8) { cb(s, false) }
        }
        errPipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { return }
            lock.lock(); errData.append(d); lock.unlock()
            if let cb = onChunk, let s = String(data: d, encoding: .utf8) { cb(s, true) }
        }

        do {
            try process.run()
        } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            return Result(status: -1, stdout: "", stderr: "", launchError: "Could not start \(inv.executable): \(error.localizedDescription)")
        }
        onStart?(process)

        if let s = stdinText, let d = s.data(using: .utf8) {
            inPipe.fileHandleForWriting.write(d)
        }
        try? inPipe.fileHandleForWriting.close()

        var timedOut = false
        if let t = timeout {
            DispatchQueue.global().asyncAfter(deadline: .now() + t) {
                if process.isRunning {
                    timedOut = true
                    process.terminate()
                }
            }
        }

        process.waitUntilExit()

        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        let restOut = (try? outPipe.fileHandleForReading.readToEnd()) ?? nil
        let restErr = (try? errPipe.fileHandleForReading.readToEnd()) ?? nil
        lock.lock()
        if let r = restOut, !r.isEmpty {
            outData.append(r)
            if let cb = onChunk, let s = String(data: r, encoding: .utf8) { cb(s, false) }
        }
        if let r = restErr, !r.isEmpty {
            errData.append(r)
            if let cb = onChunk, let s = String(data: r, encoding: .utf8) { cb(s, true) }
        }
        let o = String(data: outData, encoding: .utf8) ?? ""
        let e = String(data: errData, encoding: .utf8) ?? ""
        lock.unlock()

        var result = Result(status: process.terminationStatus, stdout: o, stderr: e, launchError: nil)
        if timedOut { result.launchError = "Timed out after \(Int(timeout ?? 0)) seconds" }
        return result
    }

    /// Convenience for quick commands.
    @discardableResult
    static func shell(_ command: String, timeout: TimeInterval = 15) -> Result {
        run(Invocation(executable: "/bin/zsh", arguments: ["-c", command]), timeout: timeout)
    }

    @discardableResult
    static func osascript(_ source: String, timeout: TimeInterval = 30) -> Result {
        run(Invocation(executable: "/usr/bin/osascript", arguments: ["-e", source]), timeout: timeout)
    }

    static func listShortcuts() -> [String] {
        let r = run(Invocation(executable: "/usr/bin/shortcuts", arguments: ["list"]), timeout: 15)
        return r.stdout.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    static func isInterpreterInstalled(_ i: ScriptInterpreter) -> Bool {
        if i.isShell { return true }
        for dir in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"] {
            if FileManager.default.isExecutableFile(atPath: dir + "/" + i.rawValue) { return true }
        }
        return false
    }
}
