import Foundation
import AppKit

/// Executes the steps of a menu node (an action chain).
final class ActionRunner {
    static let shared = ActionRunner()

    private final class Context {
        var values: [String: String] = [:]
        var lastOutput: String = ""
        var title: String = ""
        var targetApp: NSRunningApplication?
        var appName: String { targetApp?.localizedName ?? "" }
    }

    /// Entry point. Call on the main thread.
    func run(node: MenuNode) {
        guard node.kind == .action else { return }
        run(steps: node.steps, title: node.title.isEmpty ? "Action" : node.title, confirm: node.confirm)
    }

    func run(nodeID: UUID) {
        if let n = ConfigStore.shared.node(nodeID) { run(node: n) }
    }

    func run(steps: [Step], title: String, confirm: Bool = false) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { self.run(steps: steps, title: title, confirm: confirm) }
            return
        }
        if steps.isEmpty {
            Notifier.shared.show(title: title, body: "This action has no steps yet. Add some in the Switchboard editor.")
            return
        }
        let ctx = Context()
        ctx.title = title
        ctx.targetApp = AppTracker.shared.targetApp

        if confirm {
            let a = NSAlert()
            a.messageText = "Run “\(title)”?"
            a.informativeText = steps.map { "• " + $0.type.label + ": " + $0.summary }.joined(separator: "\n")
            a.addButton(withTitle: "Run")
            a.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            if a.runModal() != .alertFirstButtonReturn { return }
        }

        let questions = Placeholders.questions(for: steps)
        if !questions.isEmpty {
            guard let values = Placeholders.ask(questions, title: title) else { return }
            ctx.values = values
        }

        if steps.contains(where: { $0.type.needsAccessibility }) && !Permissions.accessibilityGranted {
            let a = NSAlert()
            a.messageText = "Accessibility permission needed"
            a.informativeText = "“\(title)” sends keystrokes, which macOS only allows after you enable Switchboard in System Settings → Privacy & Security → Accessibility."
            a.addButton(withTitle: "Open System Settings")
            a.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            if a.runModal() == .alertFirstButtonReturn {
                Permissions.promptAccessibility()
                Permissions.openAccessibilitySettings()
            }
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            // Give menus/launcher a moment to close so keystrokes land in the right app.
            usleep(120_000)
            for (index, step) in steps.enumerated() {
                if let error = self.execute(step, ctx: ctx) {
                    let label = steps.count > 1 ? "Step \(index + 1) (\(step.type.label)) failed" : "\(step.type.label) failed"
                    if ConfigStore.shared.config.settings.notifyOnFailure {
                        Notifier.shared.show(title: "“\(title)” — \(label)", body: error)
                    }
                    NSLog("Switchboard: %@ — %@: %@", title, label, error)
                    return
                }
            }
        }
    }

    // MARK: - Step execution (background thread)

    private func expand(_ s: String, _ ctx: Context, url: Bool = false) -> String {
        Placeholders.expand(s, values: ctx.values, output: ctx.lastOutput, appName: ctx.appName, urlEncode: url)
    }

    private func appURL(_ path: String) -> URL? {
        let p = ScriptRunner.expandPath(path)
        if p.isEmpty { return nil }
        return URL(fileURLWithPath: p)
    }

    private func waitOpen(_ block: (@escaping (Error?) -> Void) -> Void) -> String? {
        let sem = DispatchSemaphore(value: 0)
        var err: String?
        block { e in
            if let e = e { err = e.localizedDescription }
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 20)
        return err
    }

    private func resolvedApp(_ step: Step, _ ctx: Context) -> NSRunningApplication? {
        if !step.appPath.isEmpty { return AppTracker.runningApp(forPath: ScriptRunner.expandPath(step.appPath)) }
        return ctx.targetApp
    }

    /// Makes sure keystrokes land in the intended app. Returns an error if it can't be focused.
    @discardableResult
    private func activateTarget(_ step: Step, _ ctx: Context) -> String? {
        if !step.appPath.isEmpty, let url = appURL(step.appPath) {
            if let running = AppTracker.runningApp(forPath: url.path) {
                if !AppTracker.bringToFront(running) {
                    return "Couldn't bring \(running.localizedName ?? "the app") to the front."
                }
                usleep(80_000)
            } else {
                let err = waitOpen { done in
                    let cfg = NSWorkspace.OpenConfiguration()
                    cfg.activates = true
                    NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, e in done(e) }
                }
                if let e = err { return e }
                // Give a freshly launched app time to open its first window.
                usleep(900_000)
                if let running = AppTracker.runningApp(forPath: url.path) { AppTracker.bringToFront(running) }
            }
        } else if let target = ctx.targetApp, !target.isTerminated {
            if !AppTracker.isFrontmost(target) {
                AppTracker.bringToFront(target)
                usleep(80_000)
            }
        }
        return nil
    }

    private func handleOutput(_ step: Step, _ ctx: Context, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        ctx.lastOutput = trimmed
        switch step.output {
        case .notification:
            Notifier.shared.show(title: ctx.title, body: trimmed.isEmpty ? "Done (no output)" : trimmed)
        case .clipboard:
            KeySender.copy(trimmed)
        case .none, .window:
            break
        }
    }

    private func runProcess(_ inv: ScriptRunner.Invocation, step: Step, ctx: Context, subtitle: String, stdin: String? = nil) -> ScriptRunner.Result {
        var session: OutputSession?
        if step.output == .window {
            let s = OutputSession(title: ctx.title, subtitle: subtitle)
            session = s
            DispatchQueue.main.async { OutputPanelController.shared.show(s) }
        }
        let env: [String: String] = [
            "SB_OUTPUT": ctx.lastOutput,
            "SB_APP": ctx.appName,
            "SB_APP_BUNDLE_ID": ctx.targetApp?.bundleIdentifier ?? "",
            "SB_ACTION": ctx.title
        ]
        let result = ScriptRunner.run(inv, extraEnvironment: env, stdinText: stdin, timeout: nil, onStart: { p in
            session?.process = p
        }, onChunk: { text, isErr in
            session?.append(text, isError: isErr)
        })
        session?.finish(status: result.status, message: result.launchError)
        return result
    }

    /// Returns an error message, or nil on success.
    private func execute(_ step: Step, ctx: Context) -> String? {
        switch step.type {
        case .openURL:
            var raw = expand(step.target, ctx, url: true).trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty { return "No URL set." }
            if !raw.contains(":") { raw = "https://" + raw }
            var url = URL(string: raw)
            if url == nil, let enc = raw.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) {
                url = URL(string: enc)
            }
            guard let u = url else { return "Invalid URL: \(raw)" }
            if let app = appURL(step.appPath) {
                return waitOpen { done in
                    NSWorkspace.shared.open([u], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, e in done(e) }
                }
            }
            return NSWorkspace.shared.open(u) ? nil : "No app can open \(raw)"

        case .openApp:
            guard let app = appURL(step.appPath) else { return "No app chosen." }
            return waitOpen { done in
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = true
                NSWorkspace.shared.openApplication(at: app, configuration: cfg) { _, e in done(e) }
            }

        case .openFile:
            let p = ScriptRunner.expandPath(expand(step.target, ctx))
            if p.isEmpty { return "No path set." }
            guard FileManager.default.fileExists(atPath: p) else { return "Not found: \(p)" }
            return NSWorkspace.shared.open(URL(fileURLWithPath: p)) ? nil : "Could not open \(p)"

        case .openWith:
            let p = ScriptRunner.expandPath(expand(step.target, ctx))
            guard !p.isEmpty, FileManager.default.fileExists(atPath: p) else { return "File not found: \(p)" }
            guard let app = appURL(step.appPath) else { return "No app chosen." }
            return waitOpen { done in
                NSWorkspace.shared.open([URL(fileURLWithPath: p)], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, e in done(e) }
            }

        case .revealInFinder:
            let p = ScriptRunner.expandPath(expand(step.target, ctx))
            guard FileManager.default.fileExists(atPath: p) else { return "Not found: \(p)" }
            DispatchQueue.main.async {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)])
            }
            return nil

        case .openInTerminal:
            var p = ScriptRunner.expandPath(expand(step.target, ctx))
            if p.isEmpty { p = NSHomeDirectory() }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: p, isDirectory: &isDir) else { return "Not found: \(p)" }
            if !isDir.boolValue { p = (p as NSString).deletingLastPathComponent }
            let terminal = appURL(step.appPath) ?? URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
            return waitOpen { done in
                NSWorkspace.shared.open([URL(fileURLWithPath: p)], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration()) { _, e in done(e) }
            }

        case .shellScript:
            if step.scriptFile.isEmpty && step.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "The script is empty." }
            if !ScriptRunner.isInterpreterInstalled(step.interpreter) { return "\(step.interpreter.label) is not installed." }
            guard let inv = ScriptRunner.scriptInvocation(text: step.text, file: step.scriptFile, interpreter: step.interpreter, environment: step.shellEnvironment, arguments: step.arguments) else {
                return "Could not prepare the script."
            }
            let r = runProcess(inv, step: step, ctx: ctx, subtitle: step.interpreter.label)
            if !r.ok { return r.errorMessage }
            handleOutput(step, ctx, text: r.stdout)
            return nil

        case .appleScript, .jxa:
            if step.scriptFile.isEmpty && step.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "The script is empty." }
            guard let inv = ScriptRunner.osascriptInvocation(text: step.text, file: step.scriptFile, javascript: step.type == .jxa, arguments: step.arguments) else {
                return "Could not prepare the script."
            }
            let r = runProcess(inv, step: step, ctx: ctx, subtitle: step.type == .jxa ? "JavaScript for Automation" : "AppleScript")
            if !r.ok { return r.errorMessage }
            handleOutput(step, ctx, text: r.stdout)
            return nil

        case .shortcut:
            let name = step.target.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { return "No shortcut chosen." }
            var args = ["run", name]
            var cleanup: [URL] = []
            let input = expand(step.text, ctx)
            if !input.isEmpty, let u = ScriptRunner.writeTemp(input, ext: "txt") {
                args += ["--input-path", u.path]
                cleanup.append(u)
            }
            let outURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("switchboard-out-\(UUID().uuidString).txt")
            if step.output != .none {
                args += ["--output-path", outURL.path]
            }
            let inv = ScriptRunner.Invocation(executable: "/usr/bin/shortcuts", arguments: args, cleanup: cleanup)
            let r = runProcess(inv, step: step, ctx: ctx, subtitle: "Shortcut")
            var output = r.stdout
            if let d = try? Data(contentsOf: outURL), let s = String(data: d, encoding: .utf8) {
                output = s
                try? FileManager.default.removeItem(at: outURL)
                if step.output == .window, let session = OutputPanelController.shared.state.session {
                    session.append(s, isError: false)
                }
            }
            if !r.ok { return r.errorMessage }
            handleOutput(step, ctx, text: output)
            return nil

        case .httpRequest:
            let urlString = expand(step.target, ctx, url: true).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: urlString), url.scheme != nil else { return "Invalid URL: \(urlString)" }
            var req = URLRequest(url: url)
            req.httpMethod = step.method.uppercased()
            req.timeoutInterval = 30
            for line in expand(step.headers, ctx).components(separatedBy: "\n") {
                let parts = line.split(separator: ":", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
                if parts.count == 2 && !parts[0].isEmpty { req.setValue(parts[1], forHTTPHeaderField: parts[0]) }
            }
            let body = expand(step.text, ctx)
            if !body.isEmpty && req.httpMethod != "GET" {
                req.httpBody = body.data(using: .utf8)
                if req.value(forHTTPHeaderField: "Content-Type") == nil {
                    let t = body.trimmingCharacters(in: .whitespaces)
                    req.setValue(t.hasPrefix("{") || t.hasPrefix("[") ? "application/json" : "text/plain", forHTTPHeaderField: "Content-Type")
                }
            }
            var session: OutputSession?
            if step.output == .window {
                let s = OutputSession(title: ctx.title, subtitle: "\(req.httpMethod ?? "GET") \(url.host ?? "")")
                session = s
                DispatchQueue.main.async { OutputPanelController.shared.show(s) }
            }
            let sem = DispatchSemaphore(value: 0)
            var status = 0
            var text = ""
            var errMsg: String?
            URLSession.shared.dataTask(with: req) { data, response, error in
                if let e = error { errMsg = e.localizedDescription }
                status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if let d = data { text = String(data: d, encoding: .utf8) ?? "<\(d.count) bytes>" }
                sem.signal()
            }.resume()
            _ = sem.wait(timeout: .now() + 35)
            session?.append(text, isError: false)
            let failed = errMsg != nil || !(200..<300).contains(status)
            session?.finish(status: Int32(status), message: errMsg ?? (failed ? "HTTP \(status)" : nil))
            if let e = errMsg { return e }
            if failed { return "HTTP \(status): \(String(text.prefix(200)))" }
            handleOutput(step, ctx, text: text)
            return nil

        case .keystroke:
            guard let combo = step.keyCombo else { return "No keyboard shortcut recorded." }
            if !Permissions.accessibilityGranted { return "Sending keystrokes needs Accessibility permission." }
            KeySender.waitForModifierRelease()
            let previous = NSWorkspace.shared.frontmostApplication
            if let e = activateTarget(step, ctx) { return e }
            KeySender.send(combo)
            if step.restoreFocus, let prev = previous, prev.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                usleep(200_000)
                AppTracker.bringToFront(prev)
            }
            return nil

        case .typeText:
            let text = expand(step.text, ctx)
            if text.isEmpty { return "Nothing to type." }
            if !Permissions.accessibilityGranted { return "Typing text needs Accessibility permission." }
            KeySender.waitForModifierRelease()
            if let e = activateTarget(step, ctx) { return e }
            KeySender.paste(text)
            return nil

        case .copyText:
            KeySender.copy(expand(step.text, ctx))
            return nil

        case .quitApp, .forceQuitApp, .hideApp:
            guard let app = resolvedApp(step, ctx) else {
                return step.appPath.isEmpty ? "No frontmost app found." : "\(AppInfo.displayName(forPath: step.appPath)) isn't running."
            }
            if app.processIdentifier == ProcessInfo.processInfo.processIdentifier { return "Switchboard won't quit or hide itself from an action." }
            if app.bundleIdentifier == "com.apple.finder" && step.type != .hideApp {
                _ = ScriptRunner.shell("killall Finder")
                return nil
            }
            switch step.type {
            case .quitApp: _ = app.terminate()
            case .forceQuitApp: _ = app.forceTerminate()
            default: _ = app.hide()
            }
            return nil

        case .hideOthers:
            let keep = ctx.targetApp?.processIdentifier
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                if app.processIdentifier != keep && app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                    _ = app.hide()
                }
            }
            return nil

        case .appAction:
            return AppCommands.perform(step.appAction, appPath: step.appPath, fallbackApp: ctx.targetApp)

        case .systemToggle:
            return SystemToggles.perform(step.toggle, mode: step.toggleMode)

        case .notify:
            Notifier.shared.show(title: ctx.title, body: expand(step.text, ctx))
            return nil

        case .delay:
            let secs = max(0, min(step.delaySeconds, 600))
            usleep(useconds_t(secs * 1_000_000))
            return nil
        }
    }
}
