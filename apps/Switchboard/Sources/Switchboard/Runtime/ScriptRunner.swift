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
        if env["TERM"] == nil { env["TERM"] = "dumb" }
        if env["HOME"] == nil { env["HOME"] = NSHomeDirectory() }
        if env["USER"] == nil { env["USER"] = NSUserName() }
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

    /// Mutable state shared between the pipe handlers, the timeout and the waiting thread.
    private final class RunState {
        let lock = NSLock()
        var outData = Data()
        var errData = Data()
        var timedOut = false
        var outDone = false
        var errDone = false
        static let maxCapture = 8 * 1024 * 1024

        func append(_ d: Data, isError: Bool) {
            lock.lock()
            if isError {
                if errData.count < RunState.maxCapture { errData.append(d) }
            } else {
                if outData.count < RunState.maxCapture { outData.append(d) }
            }
            lock.unlock()
        }

        /// Returns true the first time a stream reports end-of-file.
        func markDone(isError: Bool) -> Bool {
            lock.lock(); defer { lock.unlock() }
            if isError {
                if errDone { return false }
                errDone = true
            } else {
                if outDone { return false }
                outDone = true
            }
            return true
        }
    }

    /// Runs synchronously. Call from a background queue.
    ///
    /// Robustness notes (v1.1):
    /// - Output is read until EOF with a short grace period after the process exits, so a
    ///   background child that keeps stdout open (`cmd &`) can no longer hang the caller.
    /// - Timeouts and Stop terminate the whole process tree (SIGTERM, then SIGKILL after 2 s).
    /// - stdin is written on a separate queue and errors (EPIPE) are ignored instead of crashing.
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
        let inPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = inPipe

        let state = RunState()
        let outEOF = DispatchSemaphore(value: 0)
        let errEOF = DispatchSemaphore(value: 0)

        func install(_ pipe: Pipe, isError: Bool, _ eof: DispatchSemaphore) {
            pipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty {
                    h.readabilityHandler = nil
                    if state.markDone(isError: isError) { eof.signal() }
                    return
                }
                state.append(d, isError: isError)
                if let cb = onChunk { cb(String(decoding: d, as: UTF8.self), isError) }
            }
        }
        install(outPipe, isError: false, outEOF)
        install(errPipe, isError: true, errEOF)

        do {
            try process.run()
        } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            return Result(status: -1, stdout: "", stderr: "", launchError: "Could not start \(inv.executable): \(error.localizedDescription)")
        }
        onStart?(process)

        let writer = inPipe.fileHandleForWriting
        if let s = stdinText, let d = s.data(using: .utf8), !d.isEmpty {
            DispatchQueue.global(qos: .utility).async {
                try? writer.write(contentsOf: d)
                try? writer.close()
            }
        } else {
            try? writer.close()
        }

        if let t = timeout {
            let pid = process.processIdentifier
            DispatchQueue.global().asyncAfter(deadline: .now() + t) {
                if process.isRunning {
                    state.lock.lock(); state.timedOut = true; state.lock.unlock()
                    ProcessTree.terminate(pid)
                }
            }
        }

        process.waitUntilExit()

        // Drain the pipes, but don't wait forever for grandchildren that inherited them.
        let graceDeadline = DispatchTime.now() + 2
        let outFinished = outEOF.wait(timeout: graceDeadline) == .success
        let errFinished = errEOF.wait(timeout: graceDeadline) == .success
        // Stop listening; the read ends close when the pipes are released. (Closing them here could
        // race with a handler that is still running and raise an exception.)
        if !outFinished { outPipe.fileHandleForReading.readabilityHandler = nil }
        if !errFinished { errPipe.fileHandleForReading.readabilityHandler = nil }

        state.lock.lock()
        let o = String(decoding: state.outData, as: UTF8.self)
        let e = String(decoding: state.errData, as: UTF8.self)
        let timedOut = state.timedOut
        state.lock.unlock()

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

/// Finds and terminates a process together with everything it spawned.
enum ProcessTree {
    /// (pid, parent pid) for every process visible to this user.
    static func snapshot() -> [(pid: pid_t, ppid: pid_t)] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        let capacity = size / stride + 32
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: capacity)
        size = capacity * stride
        let rc = procs.withUnsafeMutableBytes { buf -> Int32 in
            sysctl(&mib, u_int(mib.count), buf.baseAddress, &size, nil, 0)
        }
        guard rc == 0 else { return [] }
        let n = min(capacity, size / stride)
        var out: [(pid: pid_t, ppid: pid_t)] = []
        out.reserveCapacity(n)
        for i in 0..<n {
            out.append((pid: procs[i].kp_proc.p_pid, ppid: procs[i].kp_eproc.e_ppid))
        }
        return out
    }

    static func descendants(of root: pid_t) -> [pid_t] {
        let all = snapshot()
        var children: [pid_t: [pid_t]] = [:]
        for p in all { children[p.ppid, default: []].append(p.pid) }
        var result: [pid_t] = []
        var queue: [pid_t] = [root]
        var seen: Set<pid_t> = [root]
        while let next = queue.popLast() {
            for c in children[next] ?? [] where !seen.contains(c) {
                seen.insert(c)
                result.append(c)
                queue.append(c)
            }
        }
        return result
    }

    /// SIGTERM to the process, its process group (if it leads one) and all descendants; SIGKILL after 2 s.
    static func terminate(_ pid: pid_t) {
        guard pid > 1, pid != getpid() else { return }
        let kids = descendants(of: pid)
        let ownGroup = getpgrp()
        let group = getpgid(pid)
        let leadsGroup = group == pid && group != ownGroup && group > 1
        if leadsGroup { _ = killpg(group, SIGTERM) }
        _ = kill(pid, SIGTERM)
        for k in kids where k != getpid() { _ = kill(k, SIGTERM) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if leadsGroup { _ = killpg(group, SIGKILL) }
            for p in [pid] + kids where p > 1 && p != getpid() {
                if kill(p, 0) == 0 { _ = kill(p, SIGKILL) }
            }
        }
    }
}
