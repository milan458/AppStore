import AppKit
import Combine
import SwiftUI

// v1.17 Agents: the tasks, the questions waiting for an answer, and the other sessions on this Mac.

@MainActor
final class AgentCenter: ObservableObject {
    static let shared = AgentCenter()

    @Published private(set) var tasks: [AgentTask] = []
    @Published private(set) var questions: [AgentQuestion] = []
    @Published private(set) var others: [OtherSession] = []
    @Published private(set) var found: AgentFinder.Found?
    /// Why the last start didn't happen.
    @Published var problem: String?

    // The compose box. Kept here so choosing a folder (which closes the panel) loses nothing.
    @Published var draft = ""
    @Published var agent = AgentKind.claude { didSet { save() } }
    @Published var mode = AgentMode.ask { didSet { save() } }
    @Published var folder = "" { didSet { save() } }
    @Published var notify = true { didSet { save() } }
    @Published private(set) var folders: [String] = []
    /// v1.21: "owner/name" when the task goes to Claude's cloud, empty when it runs in `folder`.
    @Published var repo = "" { didSet { save() } }
    /// Used before, newest first.
    @Published private(set) var recentRepos: [String] = []
    /// From GitHub, when the GitHub widget is signed in.
    @Published private(set) var myRepos: [String] = []
    /// What happened with the last cloud task.
    @Published private(set) var sent: String?
    /// The repositories the recent folders are copies of, read when the panel opens.
    @Published private(set) var folderRepos: [String] = []
    private var askedForRepos = false
    @Published var open: UUID?
    /// A task ended and nobody has looked at it yet.
    @Published private(set) var unread = false
    private var lookers = 0
    /// SwiftUI can say late that a closed panel is gone, so this also asks whether one is really open.
    private var isSeen: Bool {
        lookers > 0 && (PopoverController.shared.isShown || HarborStore.shared.state.floating.contains { $0.expanded && $0.item.widget == .agents })
    }

    private var runs: [UUID: AgentRun] = [:]
    private var watchers = 0
    private var poll: Timer?
    private var polling = false
    private var listable = true
    /// The list from last time, with sessions that are over. nil before the first look.
    private var lastList: [OtherSession]?
    /// Looks to leave out: fewer while something is going on, more after a look that failed.
    private var rest = 0
    private var finding = false
    private var loaded = false
    private let saver = Debouncer(delay: 0.6)

    private struct Saved: Codable {
        var tasks: [AgentTask] = []
        var folders: [String] = []
        var agent = AgentKind.claude
        var mode = AgentMode.ask
        var folder = ""
        var notify = true
        var repo: String?
        var recentRepos: [String]?
    }

    private init() {
        // Left behind only if LagoonDock crashed. Removing it also lets any waiting question go.
        try? FileManager.default.removeItem(at: ClaudeRun.runsFolder)
        if let saved = Persistence.load(Saved.self, from: "agents.json") {
            tasks = saved.tasks.map { task in
                var task = task
                if task.state == .failed, AgentText.needsSignIn(task.result) { task.needsSignIn = true }
                guard task.state == .working else { return task }
                task.state = .stopped
                task.ended = task.ended ?? Date()
                task.add(.note, "Stopped when LagoonDock closed")
                return task
            }
            folders = saved.folders
            agent = saved.agent
            mode = saved.mode
            folder = saved.folder
            notify = saved.notify
            repo = saved.repo ?? ""
            recentRepos = saved.recentRepos ?? []
        }
        loaded = true
    }

    private func save() {
        guard loaded else { return }
        saver.schedule { [weak self] in self?.write() }
    }

    private func write() {
        Persistence.save(Saved(tasks: tasks, folders: folders, agent: agent, mode: mode, folder: folder, notify: notify,
                               repo: repo, recentRepos: recentRepos), to: "agents.json")
        // Tasks can hold code and file names, so only this account may read them.
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Persistence.url("agents.json").path)
    }

    // MARK: Counts

    var working: [AgentTask] { tasks.filter { $0.state == .working } }
    var workingCount: Int { working.count + others.filter { $0.state == .working }.count + CloudWatch.shared.working.count }
    var waitingCount: Int { questions.count + others.filter { $0.state == .waiting }.count + CloudWatch.shared.waiting.count + ChatWatch.shared.asking.count }
    func isWaiting(_ task: AgentTask) -> Bool { questions.contains { $0.task == task.id } }
    func path(_ agent: AgentKind) -> String? { found?.paths[agent] }

    // MARK: Finding the programs

    func find(again: Bool = false) {
        guard !finding, again || found == nil else { return }
        finding = true
        listable = true
        rest = 0
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AgentFinder.find()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let center = AgentCenter.shared
                    center.finding = false
                    center.found = result
                    if result.paths[center.agent] == nil, let other = AgentKind.allCases.first(where: { result.paths[$0] != nil }) {
                        center.agent = other
                    }
                    center.refreshOthers()
                }
            }
        }
    }

    // MARK: Tasks

    @discardableResult
    func start() -> UUID? {
        let prompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return nil }
        guard !folder.isEmpty, FileManager.default.fileExists(atPath: folder) else {
            problem = "Choose the folder to work in first."
            return nil
        }
        let task = AgentTask(agent: agent, mode: mode, prompt: prompt, folder: folder)
        guard run(task, prompt: prompt) else { return nil }
        tasks.insert(task, at: 0)
        trim()
        draft = ""
        remember(folder)
        save()
        return task.id
    }

    /// Carries on a finished task in the same conversation.
    @discardableResult
    func reply(_ id: UUID, _ text: String, mode: AgentMode? = nil) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, var task = tasks.first(where: { $0.id == id }), task.state != .working else { return false }
        if let mode = mode { task.mode = mode }
        if !task.result.isEmpty, task.steps.last?.text != task.result { task.add(.text, task.result) }
        task.add(.you, text)
        task.result = ""
        task.needsSignIn = false
        task.state = .working
        task.started = Date()
        task.ended = nil
        guard run(task, prompt: text) else { return false }
        change(id) { $0 = task }
        return true
    }

    /// Asks the same thing again, after signing in.
    @discardableResult
    func retry(_ id: UUID) -> Bool {
        guard var task = tasks.first(where: { $0.id == id }), task.state == .failed else { return false }
        let said = task.steps.last(where: { $0.kind == .you })?.text
        // The first message never got through, so there is no conversation to carry on.
        if said == nil {
            task.session = nil
            task.steps = []
        }
        task.result = ""
        task.needsSignIn = false
        task.state = .working
        task.started = Date()
        task.ended = nil
        guard run(task, prompt: said ?? task.prompt) else { return false }
        change(id) { $0 = task }
        return true
    }

    private func run(_ task: AgentTask, prompt: String) -> Bool {
        problem = nil
        guard let found = found, let path = found.paths[task.agent] else {
            problem = "\(task.agent.needs) isn't on this Mac yet."
            find()
            return false
        }
        guard FileManager.default.fileExists(atPath: task.folder) else {
            problem = "The folder “\(task.folderName)” isn't there any more."
            return false
        }
        let launch = AgentLaunch(task: task.id, agent: task.agent, mode: task.mode, prompt: prompt, folder: task.folder,
                                 session: task.session, path: path, searchPath: found.searchPath)
        let run: AgentRun = task.agent == .claude ? ClaudeRun(launch) : CodexRun(launch)
        run.onEvent = { [weak self] event in self?.heard(event, task.id) }
        run.onQuestion = { [weak self] question in self?.asked(question) }
        do {
            try run.start()
        } catch {
            problem = "Couldn't start \(task.agent.title): \(error.localizedDescription)"
            run.kill()
            return false
        }
        runs[task.id] = run
        return true
    }

    private func heard(_ event: AgentEvent, _ id: UUID) {
        change(id) { task in
            switch event {
            case .session(let session): task.session = session
            case .step(let text): task.add(.tool, text)
            case .say(let text): task.add(.text, text)
            case .finished(let ok, let text):
                task.state = ok ? .done : .failed
                task.ended = Date()
                task.needsSignIn = !ok && AgentText.needsSignIn(text)
                if text.isEmpty {
                    task.result = task.steps.last(where: { $0.kind == .text })?.text ?? (ok ? "Finished." : "It stopped before it finished.")
                } else {
                    task.result = text
                }
                // The last thing said is the result: it is shown once, not twice.
                if let last = task.steps.last, last.kind == .text, last.text == task.result.trimmingCharacters(in: .whitespacesAndNewlines) {
                    task.steps.removeLast()
                }
            }
        }
        if case .finished(let ok, _) = event {
            questions.removeAll { $0.task == id }
            runs[id] = nil
            if !isSeen { unread = true }
            if let task = tasks.first(where: { $0.id == id }) {
                tell(ok ? "\(task.agent.title) finished" : "\(task.agent.title) stopped early", "\(task.title)\n\(task.result)", id)
            }
        }
    }

    private func asked(_ question: AgentQuestion) {
        questions.append(question)
        open = question.task
        tell("\(question.agent.title) wants to \(question.wants)", question.detail, question.task)
    }

    func answer(_ question: AgentQuestion, _ answer: AgentAnswer) {
        questions.removeAll { $0.id == question.id && $0.task == question.task }
        runs[question.task]?.answer(question.id, answer)
        if answer == .deny {
            change(question.task) { $0.add(.note, "You said no: \(question.wants)") }
        }
    }

    func stop(_ id: UUID) {
        runs[id]?.stop()
        runs[id] = nil
        questions.removeAll { $0.task == id }
        change(id) { task in
            guard task.state == .working else { return }
            task.state = .stopped
            task.ended = Date()
            task.add(.note, "You stopped it")
        }
    }

    func remove(_ id: UUID) {
        stop(id)
        tasks.removeAll { $0.id == id }
        save()
    }

    func clearFinished() {
        tasks.removeAll { $0.state != .working }
        save()
    }

    /// LagoonDock is quitting: nothing may keep running with nobody to answer it.
    func quit() {
        CloudWatch.shared.stop()
        for run in runs.values { run.kill() }
        for id in runs.keys {
            change(id) { task in
                task.state = .stopped
                task.ended = Date()
                task.add(.note, "Stopped when LagoonDock closed")
            }
        }
        runs.removeAll()
        if !tasks.isEmpty { write() }
    }

    private func change(_ id: UUID, _ edit: (inout AgentTask) -> Void) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        var task = tasks[index]
        edit(&task)
        tasks[index] = task
        save()
    }

    private func trim() {
        while tasks.count > 30, let index = tasks.lastIndex(where: { $0.state != .working }) { tasks.remove(at: index) }
    }

    private func tell(_ title: String, _ body: String, _ task: UUID) {
        guard notify, Bundle.main.bundleURL.pathExtension == "app", !PopoverController.shared.isPopoverShown else { return }
        Notifier.requestAuthorization()
        Notifier.post(title: title, body: String(body.prefix(240)), task: task)
    }

    // MARK: Folders

    private func remember(_ path: String) {
        folders.removeAll { $0 == path }
        folders.insert(path, at: 0)
        if folders.count > 8 { folders.removeLast(folders.count - 8) }
    }

    func chooseFolder() {
        PopoverController.shared.close()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Work Here"
        panel.message = "Choose a folder you trust. The agent can read everything in it, and the project's own agent settings apply."
        if !folder.isEmpty { panel.directoryURL = URL(fileURLWithPath: folder) }
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url {
            choose(folder: url.path)
            remember(url.path)
            save()
        }
        _ = DockManager.shared.openWidget(.agents)
    }

    // MARK: The cloud

    /// Repositories to offer: used before, then those the recent folders are copies of.
    var nearRepos: [String] {
        var seen = Set<String>()
        return (recentRepos + folderRepos).filter { seen.insert($0.lowercased()).inserted }
    }

    func loadRepos(again: Bool = false) {
        folderRepos = folders.compactMap { AgentCloud.repo(inFolder: $0) }
        guard again || !askedForRepos, GitHubService.shared.isConfigured else { return }
        askedForRepos = true
        Task {
            let list = await GitHubService.shared.repositories()
            if let list = list { self.myRepos = list } else { self.askedForRepos = false }
        }
    }

    /// Opens Claude's own form for a cloud task, filled in. Nothing starts until the person sends it there.
    @discardableResult
    func openInCloud(_ open: (URL) -> Bool = { NSWorkspace.shared.open($0) }) -> Bool {
        let task = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.isEmpty, let slug = AgentCloud.slug(repo), let page = AgentCloud.page(repo: slug, task: task) else { return false }
        problem = nil
        if !page.whole { Clipboard.copy(task) }
        guard open(page.url) else {
            problem = "Couldn't open your browser."
            return false
        }
        sent = page.whole ? "Opened in your browser. Choose the environment there and send it."
            : "Opened in your browser. The task was too long to go with it, so it's on your clipboard: paste it there."
        recentRepos.removeAll { $0.lowercased() == slug.lowercased() }
        recentRepos.insert(slug, at: 0)
        if recentRepos.count > 8 { recentRepos.removeLast(recentRepos.count - 8) }
        draft = ""
        save()
        return true
    }

    func choose(repo slug: String) {
        repo = slug
        agent = .claude
        problem = nil
        sent = nil
    }

    func choose(folder path: String) {
        folder = path
        repo = ""
        problem = nil
        sent = nil
    }

    func askForRepo() {
        PopoverController.shared.close()
        let alert = NSAlert()
        alert.messageText = "Which GitHub repository?"
        alert.informativeText = "Type owner/name, or paste its address. Claude needs access to it: you give that at claude.ai/code."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.placeholderString = "owner/name"
        alert.accessoryView = field
        alert.addButton(withTitle: "Choose")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            if let slug = AgentCloud.slug(field.stringValue) {
                choose(repo: slug)
            } else {
                problem = "“\(field.stringValue)” isn't a GitHub repository. It looks like owner/name."
            }
        }
        _ = DockManager.shared.openWidget(.agents)
    }

    // MARK: Terminal

    func openInTerminal(_ task: AgentTask) {
        guard let path = path(task.agent), let session = task.session else { return }
        let resume = task.agent == .claude ? "--resume" : "resume"
        terminal(folder: task.folder, "\(ClaudeRun.quoted(path)) \(resume) \(ClaudeRun.quoted(session))")
    }

    func signIn(_ agent: AgentKind) {
        guard let path = path(agent) else { return }
        terminal(folder: NSHomeDirectory(), ClaudeRun.quoted(path) + (agent == .claude ? " auth login" : " login"))
    }

    /// Claude Code's own questions about Remote Control can only be answered there.
    func connectInTerminal() {
        guard let path = path(.claude) else { return }
        terminal(folder: NSHomeDirectory(), ClaudeRun.quoted(path) + " --remote-control")
    }

    /// Opens the person's terminal app through a small script, which needs no Automation permission.
    private func terminal(folder: String, _ command: String) {
        PopoverController.shared.close()
        let file = Persistence.url("agent-open.command")
        let text = "#!/bin/zsh -l\ncd \(ClaudeRun.quoted(folder)) || exit 1\nexec \(command)\n"
        do {
            try text.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            NSWorkspace.shared.open(file)
        } catch {
            problem = "Couldn't open Terminal: \(error.localizedDescription)"
        }
    }

    // MARK: Other sessions

    /// Tiles and panels call this while they are on screen, so nothing runs for a widget nobody has.
    func watch(_ on: Bool) {
        watchers = max(0, watchers + (on ? 1 : -1))
        if watchers > 0 {
            find()
            refreshOthers()
            if poll == nil {
                let timer = Timer(timeInterval: 4, repeats: true) { _ in
                    MainActor.assumeIsolated { AgentCenter.shared.tick() }
                }
                timer.tolerance = 1
                RunLoop.main.add(timer, forMode: .common)
                poll = timer
            }
        } else {
            poll?.invalidate()
            poll = nil
            ChatWatch.shared.stopListening()
            CloudWatch.shared.rest()
        }
    }

    /// The Agents panel opened or closed.
    func look(_ on: Bool) {
        lookers = max(0, lookers + (on ? 1 : -1))
        if on && unread { unread = false }
        if on {
            ChatWatch.shared.markSeen()
            CloudWatch.shared.hurry()
        }
    }

    /// The panel is open on screen, so news needs no spider.
    var isLookedAt: Bool { isSeen }

    private func tick() {
        ChatWatch.shared.listen()
        CloudWatch.shared.tick()
        if rest > 0 {
            rest -= 1
            return
        }
        refreshOthers()
    }

    func refreshOthers() {
        guard !polling, listable, let found = found, let path = found.paths[.claude] else { return }
        polling = true
        let searchPath = found.searchPath
        DispatchQueue.global(qos: .utility).async {
            let list = AgentCenter.list(path, searchPath)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let center = AgentCenter.shared
                    center.polling = false
                    guard let list = list else {
                        // Busy, being updated, or too old for the list: worth another look later.
                        center.rest = 7
                        return
                    }
                    let mine = Set(center.tasks.compactMap { $0.state == .working ? $0.session : nil })
                    let known = Set(center.tasks.compactMap(\.session))
                    // The session that lists the cloud chats is LagoonDock's own.
                    let own = CloudWatch.folder.lastPathComponent
                    let all = list.filter { !mine.contains($0.id) && !($0.folderName == own && $0.folder.contains(Persistence.directory.lastPathComponent)) }
                    let ended = ChatReader.finished(center.lastList, all).filter { !known.contains($0.id) }
                    center.lastList = all
                    let next = all.filter { $0.state != .over }
                    center.rest = next.contains { $0.state != .idle } ? 0 : 2
                    if next != center.others { center.others = next }
                    ChatWatch.shared.heard(ended, now: next)
                }
            }
        }
    }

    nonisolated private static func list(_ path: String, _ searchPath: String) -> [OtherSession]? {
        // Older versions don't know --all.
        ask(path, searchPath, ["agents", "--json", "--all"]) ?? ask(path, searchPath, ["agents", "--json"])
    }

    nonisolated private static func ask(_ path: String, _ searchPath: String, _ arguments: [String]) -> [OtherSession]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = searchPath
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10) { if process.isRunning { process.terminate() } }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return OtherSession.parse(data)
    }

    /// Brings the window a session runs in to the front, or opens a background one in Terminal.
    func show(_ session: OtherSession) {
        if let attach = session.attach, let path = path(.claude) {
            terminal(folder: session.folder, "\(ClaudeRun.quoted(path)) attach \(ClaudeRun.quoted(attach))")
            return
        }
        guard var pid = session.pid else { return }
        for _ in 0..<12 {
            if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular {
                PopoverController.shared.close()
                app.activate()
                return
            }
            let parent = Shell.run("/bin/ps", ["-o", "ppid=", "-p", "\(pid)"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let next = Int32(parent), next > 1 else { break }
            pid = next
        }
        NSSound.beep()
    }

    #if DEBUG
    /// Sample content for pictures. Nothing runs.
    func showSample(tasks: [AgentTask], questions: [AgentQuestion], others: [OtherSession], open: UUID?) {
        self.tasks = tasks
        self.questions = questions
        self.others = others
        self.open = open
        unread = questions.isEmpty && tasks.first.map { $0.state != .working } ?? false
        listable = false
    }

    func useRepos(_ list: [String], recent: [String]) {
        myRepos = list
        recentRepos = recent
    }

    func useFound(_ found: AgentFinder.Found) { self.found = found }
    #endif
}
