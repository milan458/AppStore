#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only: runs real tasks through stand-ins for `claude` and `codex` that print what the
/// real programs print (recorded from Claude Code 2.1.358 and Codex 0.180), then draws the panel.
extension SnapshotRenderer {
    private static let claudeStandIn = #"""
    #!/usr/bin/env python3
    import json, os, subprocess, sys, time
    def out(o): print(json.dumps(o), flush=True)
    a = sys.argv
    if a[1:2] == ["agents"]:
        flag = os.path.join(os.path.dirname(os.path.abspath(a[0])), "chat-status")
        status = open(flag).read() if os.path.exists(flag) else "waiting"
        if status == "broken": sys.exit(1)
        out([{"pid": 1, "cwd": "/tmp/site", "kind": "interactive", "startedAt": 1, "sessionId": "other-1", "name": "site-b3", "status": status, "waitingFor": "permission prompt"}])
        sys.exit(0)
    if "--remote-control" in a:
        import termios
        here = os.path.dirname(os.path.abspath(a[0]))
        time.sleep(9)
        if not sys.stdin.isatty() or a[a.index("--tools") + 1] != "": sys.exit(4)
        print("Trust this folder?\n > No, exit\n   Yes, I trust this folder", flush=True)
        if "[B" not in sys.stdin.readline(): sys.exit(5)
        mode = termios.tcgetattr(0)
        if mode[3] & termios.ECHO: sys.exit(6)
        mode[3] |= termios.ECHO
        termios.tcsetattr(0, termios.TCSANOW, mode)
        print("\x1b[2J> ", flush=True)
        place = os.path.join(os.environ["CLAUDE_CONFIG_DIR"], "projects", "x-cloud-chats")
        os.makedirs(place, exist_ok=True)
        for line in sys.stdin:
            if line.strip() != "/list-agents": continue
            text = open(os.path.join(here, "cloud-list")).read()
            with open(os.path.join(place, a[a.index("--session-id") + 1] + ".jsonl"), "a") as f:
                f.write(json.dumps({"type": "system", "subtype": "local_command", "content": "<local-command-stdout>" + text + "</local-command-stdout>"}) + "\n")
        sys.exit(0)
    prompt = sys.stdin.read()
    sid = a[a.index("--resume") + 1] if "--resume" in a else "11111111-2222-3333-4444-555555555555"
    if prompt == "signed out":
        out({"type": "result", "subtype": "success", "is_error": True, "result": "Not logged in · Please run /login", "session_id": sid})
        sys.exit(1)
    if prompt == "expired" and not os.path.exists("signed-in"):
        out({"type": "system", "subtype": "init", "session_id": sid, "cwd": "/tmp"})
        out({"type": "result", "subtype": "success", "is_error": True, "result": "Failed to authenticate: OAuth session expired and could not be refreshed", "session_id": sid})
        sys.exit(1)
    if prompt == "crash":
        print("it broke", file=sys.stderr); sys.exit(3)
    out({"type": "active_goal", "value": None})
    out({"type": "system", "subtype": "init", "session_id": sid, "cwd": "/tmp"})
    if prompt == "hang":
        time.sleep(60)
    if "--resume" in a:
        out({"type": "assistant", "parent_tool_use_id": None, "message": {"content": [{"type": "text", "text": "You said: " + prompt}]}})
        out({"type": "result", "subtype": "success", "is_error": False, "result": "You said: " + prompt, "session_id": sid})
        sys.exit(0)
    command = {"command": "touch made.txt", "description": "Create made.txt"}
    out({"type": "assistant", "parent_tool_use_id": None, "message": {"content": [{"type": "tool_use", "name": "Bash", "input": command}]}})
    hook = json.load(open(a[a.index("--settings") + 1]))["hooks"]["PermissionRequest"][0]["hooks"][0]["command"]
    r = subprocess.run(hook, shell=True, capture_output=True, text=True, input=json.dumps({"hook_event_name": "PermissionRequest", "tool_name": "Bash", "tool_input": command}))
    d = json.loads(r.stdout)["hookSpecificOutput"]["decision"]
    if d["behavior"] == "allow":
        subprocess.run(command["command"], shell=True); text = "Made the file."
    else:
        text = "You said no, so I left it."
    out({"type": "assistant", "parent_tool_use_id": None, "message": {"content": [{"type": "text", "text": text}]}})
    out({"type": "result", "subtype": "success", "is_error": False, "result": text, "session_id": sid})
    """#

    private static let codexStandIn = #"""
    #!/usr/bin/env python3
    import json, sys
    def out(o): print(json.dumps(o), flush=True)
    def item(kind, i): out({"method": kind, "params": {"threadId": "t1", "turnId": "u1", "item": i}})
    change = {"type": "fileChange", "id": "c1", "status": "inProgress", "changes": [{"path": "/tmp/p/a.txt", "kind": {"type": "update"}, "diff": "@@ -1 +1 @@\n-hi\n+hello\n"}]}
    for line in sys.stdin:
        m = json.loads(line)
        method = m.get("method")
        if method == "initialize": out({"id": m["id"], "result": {"userAgent": "x"}})
        elif method == "account/read": out({"id": m["id"], "result": {"account": {"type": "chatgpt"}, "requiresOpenaiAuth": True}})
        elif method == "thread/start":
            ok = m["params"]["approvalPolicy"] == "untrusted" and m["params"]["sandbox"] == "workspace-write"
            out({"id": m["id"], "result": {"thread": {"id": "t1"}}} if ok else {"id": m["id"], "error": {"code": 1, "message": "wrong policy"}})
        elif method == "turn/start":
            out({"id": m["id"], "result": {"turn": {"id": "u1"}}})
            item("item/started", change)
            out({"method": "item/fileChange/requestApproval", "id": 0, "params": {"threadId": "t1", "turnId": "u1", "itemId": "c1", "reason": None}})
        elif m.get("id") == 0 and "result" in m:
            yes = m["result"]["decision"] == "accept"
            item("item/completed", dict(change, status="completed" if yes else "declined"))
            item("item/completed", {"type": "agentMessage", "id": "m1", "text": "Changed it." if yes else "Left it."})
            out({"method": "turn/completed", "params": {"threadId": "t1", "turn": {"id": "u1", "status": "completed", "error": None}}})
    """#

    static func until(_ seconds: Double = 12, _ done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if done() { return true }
            await wait(0.1)
        }
        return done()
    }

    static func agentChecks() async {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print("agent-check \(ok ? "ok  " : "FAIL") \(name)")
            if !ok { failures += 1 }
        }
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent("agents it's \(ProcessInfo.processInfo.processIdentifier)")
        let bin = base.appendingPathComponent("bin"), work = base.appendingPathComponent("My Project")
        try? files.createDirectory(at: bin, withIntermediateDirectories: true)
        try? files.createDirectory(at: work, withIntermediateDirectories: true)
        for (name, text) in [("claude", claudeStandIn), ("codex", codexStandIn)] {
            let file = bin.appendingPathComponent(name)
            try? text.write(to: file, atomically: true, encoding: .utf8)
            try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        let center = AgentCenter.shared
        center.notify = false
        center.useFound(AgentFinder.look(in: [bin.path, "/usr/bin", "/bin", "/usr/local/bin", "/opt/homebrew/bin"]))
        check("finds both programs", center.path(.claude) != nil && center.path(.codex) != nil)
        check("ignores folders without a full path", AgentFinder.look(in: ["bin", "."]).paths.isEmpty)
        print("agent-check info this Mac: \(await Task.detached { AgentFinder.find().searchPath.split(separator: ":").count }.value) folders searched")

        func state(_ id: UUID?) -> AgentTask? { center.tasks.first { $0.id == id } }
        func start(_ prompt: String, _ agent: AgentKind = .claude) -> UUID? {
            center.agent = agent
            center.mode = .ask
            center.draft = prompt
            return center.start()
        }

        // The menu bar spider follows the same tasks, when it is chosen.
        check("menu bar: a plain dock symbol to begin with", AppSettings().menuBarIcon == .dock)
        HarborStore.shared.state.settings.menuBarIcon = .spider
        defer { HarborStore.shared.state.settings.menuBarIcon = .dock }
        let spider = MenuSpider()
        spider.start()
        defer { spider.stop() }
        let drawings = [SpiderMood.resting, .working, .asking, .done].flatMap { mood in (0..<4).map { SpiderArt.rows(mood, step: $0) } }
        check("spider: every drawing is the right size", drawings.allSatisfy { $0.count == SpiderArt.height && $0.allSatisfy { $0.count == SpiderArt.width } })
        check("spider: rests with no tasks", spider.mood == .resting && spider.waiting == 0)

        center.folder = ""
        check("needs a folder", start("make a file") == nil && center.problem != nil && center.draft == "make a file")
        center.folder = work.path

        // Yes
        let first = start("make a file")
        check("a task starts and the box clears", state(first)?.state == .working && center.draft.isEmpty)
        check("spider: walks while it works", spider.mood == .working)
        check("the question arrives", await until { center.questions.contains { $0.task == first } })
        check("it shows the whole command", center.questions.first?.wants == "run a command" && center.questions.first?.detail == "touch made.txt")
        check("spider: jumps and counts the question", spider.mood == .asking && spider.waiting == 1)
        check("nothing has happened yet", !files.fileExists(atPath: work.appendingPathComponent("made.txt").path))
        if let question = center.questions.first { center.answer(question, .allow) }
        check("yes: it finishes", await until { state(first)?.state == .done })
        check("spider: shows a tick when it is done", spider.waiting == 0 && spider.mood == .done)
        check("spider: then rests", await until { spider.mood == .resting })
        check("yes: the file is there", files.fileExists(atPath: work.appendingPathComponent("made.txt").path))
        check("the result shows once", state(first)?.result == "Made the file." && state(first)?.steps.map(\.text) == ["Create made.txt"])
        try? files.removeItem(at: work.appendingPathComponent("made.txt"))

        // Reply in the same conversation; the text starts like an option.
        let reply = "--help 'me'"
        check("a reply is sent", first.map { center.reply($0, reply) } ?? false)
        check("the reply is answered", await until { state(first)?.state == .done })
        check("the reply arrives as written", state(first)?.result == "You said: \(reply)" && state(first)?.steps.contains { $0.kind == .you } == true)

        // No
        let second = start("make a file")
        _ = await until { !center.questions.isEmpty }
        if let question = center.questions.first { center.answer(question, .deny) }
        check("no: it finishes", await until { state(second)?.state == .done })
        check("no: nothing was made", !files.fileExists(atPath: work.appendingPathComponent("made.txt").path) && state(second)?.result == "You said no, so I left it.")

        // Stopping, also while it waits for an answer
        let third = start("make a file")
        _ = await until { !center.questions.isEmpty }
        if let third = third { center.stop(third) }
        check("stopping takes its question away", state(third)?.state == .stopped && center.questions.isEmpty)
        let fourth = start("hang")
        _ = await until { state(fourth)?.session != nil }
        if let fourth = fourth { center.stop(fourth) }
        await wait(4)
        let left = Shell.run("/usr/bin/pgrep", ["-f", bin.appendingPathComponent("claude").path]).output
        check("stopped tasks leave nothing running", state(fourth)?.state == .stopped && left.isEmpty)
        check("nor any question files", ((try? files.contentsOfDirectory(atPath: ClaudeRun.runsFolder.path)) ?? []).isEmpty)

        // Things going wrong
        let expired = start("expired")
        check("sign-in ran out: offers to sign in", await until { state(expired)?.state == .failed } && state(expired)?.needsSignIn == true)
        if let id = expired {
            try? Data().write(to: work.appendingPathComponent("signed-in"))
            check("try again: starts afresh", center.retry(id) && state(id)?.state == .working && state(id)?.needsSignIn == false)
            check("try again: gets as far as a question", await until { center.questions.contains { $0.task == id } })
            if let question = center.questions.first(where: { $0.task == id }) { center.answer(question, .deny) }
            _ = await until { state(id)?.state == .done }
            check("try again: finishes", state(id)?.state == .done)
            try? files.removeItem(at: work.appendingPathComponent("signed-in"))
        }

        // The cloud
        check("repositories: understands what people paste", ["you/app", "https://github.com/you/app.git", "git@github.com:you/app.git", " github.com/you/app/pull/3?x=1 "].allSatisfy { AgentCloud.slug($0) == "you/app" })
        check("repositories: refuses the rest", ["app", "", "https://example.com/you/app", "you/a b", "you/app&prompt=x", "../..", "git@gitlab.com:you/app"].allSatisfy { AgentCloud.slug($0) == nil })
        check("cloud: the task is filled in", AgentCloud.page(repo: "you/app", task: "Fix A & B + 50%?\nThanks")?.url.absoluteString
              == "https://claude.ai/code?repositories=you/app&prompt=Fix%20A%20%26%20B%20%2B%2050%25%3F%0AThanks")
        let copy = work.appendingPathComponent(".git")
        try? files.createDirectory(at: copy, withIntermediateDirectories: true)
        try? "[core]\n\tbare = false\n[remote \"up\"]\n\turl = https://github.com/them/app\n[remote \"origin\"]\n\turl = git@github.com:you/app.git\n".write(to: copy.appendingPathComponent("config"), atomically: true, encoding: .utf8)
        center.loadRepos()
        check("cloud: knows the repository of a folder", AgentCloud.repo(inFolder: work.path) == "you/app" && center.nearRepos == ["you/app"])
        var opened: URL?
        center.choose(repo: "you/app")
        center.draft = "Fix the tests"
        let before = center.tasks.count
        check("cloud: opens the page and clears the box", center.openInCloud { opened = $0; return true } && opened?.host == "claude.ai" && center.draft.isEmpty
              && center.sent != nil && center.tasks.count == before && center.recentRepos == ["you/app"])
        center.draft = String(repeating: "long ", count: 3000)
        check("cloud: a long task goes over the clipboard", center.openInCloud { opened = $0; return true } && opened?.query?.contains("prompt") == false
              && NSPasteboard.general.string(forType: .string)?.hasPrefix("long long") == true)
        center.choose(folder: work.path)
        check("cloud: choosing a folder comes back to this Mac", center.repo.isEmpty && center.sent == nil)
        try? files.removeItem(at: copy)

        let fifth = start("signed out")
        check("signed out: says so and offers to sign in", await until { state(fifth)?.state == .failed } && state(fifth)?.needsSignIn == true)
        let sixth = start("crash")
        check("a crash shows its message", await until { state(sixth)?.state == .failed } && state(sixth)?.result.contains("it broke") == true)

        // Codex
        let seventh = start("change a", .codex)
        check("Codex: asks before a change", await until { center.questions.first?.wants == "change a.txt" })
        check("Codex: shows the change", center.questions.first?.detail.contains("+hello") == true)
        if let question = center.questions.first { center.answer(question, .allow) }
        check("Codex: finishes", await until { state(seventh)?.state == .done })
        check("Codex: result and step", state(seventh)?.result == "Changed it." && state(seventh)?.steps.map(\.text) == ["Changed a.txt"])

        // Sessions started elsewhere
        center.refreshOthers()
        check("lists other sessions that need you", await until { center.others.first?.state == .waiting && center.others.first?.folderName == "site" })
        // v1.23: what those chats do next.
        let chats = ChatWatch.shared
        func now(_ status: String) { try? status.write(to: bin.appendingPathComponent("chat-status"), atomically: true, encoding: .utf8) }
        func looked(_ test: @escaping () -> Bool) async -> Bool {
            for _ in 0..<12 {
                center.refreshOthers()
                if await until(1, test) { return true }
            }
            return false
        }
        chats.clear()
        now("busy")
        check("chats: sees one working", await looked { center.others.first?.state == .working } && chats.news.isEmpty)
        now("broken")
        center.refreshOthers()
        await wait(1)
        now("idle")
        check("chats: a failed look doesn't end the looking", await looked { center.others.first?.state == .idle })
        check("chats: tells when one finishes", chats.news.first?.title == "site-b3" && chats.wantsCheer)
        now("busy")
        check("chats: forgets it once you are back there", await looked { center.others.first?.state == .working } && chats.news.isEmpty)
        chats.noticed("Messages", ["claude.ai", "hello"], nil)
        check("chats: other apps' notifications are left alone", chats.news.isEmpty)
        chats.noticed(ChatReader.claude, ["Fix the login test", "Claude needs your permission to push"], nil)
        check("chats: a cloud chat's question counts", center.waitingCount == 1 && chats.asking.count == 1)
        chats.markSeen()
        check("chats: until you have seen it", center.waitingCount == 0 && chats.news.count == 1)
        chats.clear()

        // v1.24: the list of cloud chats, through a stand-in for the hidden session.
        let cloudWatch = CloudWatch.shared
        func cloudList(_ first: String) {
            let text = "Other Claude sessions (3):\n  [idle]  ·  my-mac  ·  Claude Desktop session\n  [\(first)]  ·  Fix the login test  ·  cloud\n  [idle]  ·  Pages  ·  cloud"
            try? text.write(to: bin.appendingPathComponent("cloud-list"), atomically: true, encoding: .utf8)
        }
        func cloudLooked(_ seconds: Int, _ test: @escaping () -> Bool) async -> Bool {
            for _ in 0..<seconds {
                cloudWatch.tick()
                if await until(1, test) { return true }
            }
            return false
        }
        setenv("CLAUDE_CONFIG_DIR", base.appendingPathComponent("claude-home").path, 1)
        cloudList("running")
        cloudWatch.turnOn()
        check("cloud list: says it is looking", cloudWatch.state == .connecting)
        let cloudBegan = Date()
        check("cloud list: names the ones at work", await cloudLooked(45) { cloudWatch.state == .on } && cloudWatch.working.map(\.name) == ["Fix the login test"]
              && cloudWatch.chats.count == 2 && chats.news.isEmpty)
        print("agent-check info cloud list: \(cloudWatch.state), \(cloudWatch.chats.map(\.name)), \(chats.news.count) news after \(Int(-cloudBegan.timeIntervalSinceNow)) s")
        cloudList("needs input")
        check("cloud list: one that asks counts", await cloudLooked(30) { cloudWatch.waiting.count == 1 } && center.waitingCount == 1)
        cloudList("idle")
        check("cloud list: tells when it is ready", await cloudLooked(30) { chats.news.first?.title == "Fix the login test" } && chats.wantsCheer)
        chats.noticed(ChatReader.claude, ["Fix the login test", "Finished. The pull request is ready."], nil)
        check("cloud list: a notification about the same chat replaces it", chats.news.count == 1 && chats.news.first?.isListed == false)
        cloudWatch.turnOff()
        check("cloud list: off is off", cloudWatch.state == .off && cloudWatch.chats.isEmpty && !HarborStore.shared.settings.listsCloudChats)
        unsetenv("CLAUDE_CONFIG_DIR")
        chats.clear()

        for task in center.tasks { center.remove(task.id) }
        check("spider: rests at the end", await until { spider.mood == .resting })
        await agentPictures()
        let hexes = SpiderLook.colors.map { $0.1 } + ["#000000", "#FFFFFF", "#0000FF", "#FFFF00"]
        check("spider: every colour shows on light and dark menu bars", hexes.allSatisfy {
            RGB.contrast(SpiderLook.shown($0, dark: false), .white) >= 3 && RGB.contrast(SpiderLook.shown($0, dark: true), .ink) >= 5
        })
        await shoot("spider", SpiderSheet(), look: nil)
        for (name, ink, dark) in [("mood", SpiderInk.mood, false), ("mood-dark", .mood, true), ("lagoon", .picked, false)] {
            HarborStore.shared.state.settings.menuBarInk = ink
            await shoot("spider-settings-\(name)", GeneralSettingsView().frame(width: 620, height: 420), look: NSAppearance(named: dark ? .darkAqua : .aqua))
        }
        HarborStore.shared.state.settings.menuBarInk = .automatic
        try? files.removeItem(at: base)
        print("agent-check failures: \(failures)")
    }

    private static func agentPictures() async {
        let center = AgentCenter.shared
        func ago(_ minutes: Double) -> Date { Date().addingTimeInterval(-minutes * 60) }
        var one = AgentTask(agent: .claude, mode: .ask, prompt: "Fix the failing login test and tell me what was wrong", folder: "/Users/you/Projects/storefront", session: "a")
        one.started = ago(3)
        for text in ["Run the login tests", "Read LoginTests.swift", "Read SessionStore.swift", "Changed SessionStore.swift"] { one.add(.tool, text) }
        var two = AgentTask(agent: .codex, mode: .edit, prompt: "Add a dark mode to the settings page", folder: "/Users/you/Projects/website", session: "b")
        two.started = ago(6)
        for text in ["npm run lint", "Changed settings.css"] { two.add(.tool, text) }
        var three = AgentTask(agent: .claude, mode: .plan, prompt: "How would you split up the checkout page?", folder: "/Users/you/Projects/storefront", session: "c")
        three.state = .done
        three.started = ago(30)
        three.ended = ago(27)
        three.add(.tool, "Read Checkout.tsx")
        three.add(.tool, "Searched for useCart")
        three.result = "I'd make **three parts**: the basket, the address form and the payment step. `useCart` moves up one level so all three share it.\n\nThe tests keep working without changes."
        let ask = AgentQuestion(id: "q", task: one.id, agent: .claude, wants: "run a command", detail: "swift test --filter LoginTests", reason: "Run the login tests again", isEdit: false)
        let edit = AgentQuestion(id: "r", task: two.id, agent: .codex, wants: "change settings.css",
                                 detail: "/Users/you/Projects/website/settings.css\n\n@@ -1,2 +1,5 @@\n :root { --page: #fff; }\n+@media (prefers-color-scheme: dark) {\n+  :root { --page: #14171c; }\n+}", reason: "", isEdit: true)
        let elsewhere = [OtherSession(id: "x", name: "docs-site", folder: "/Users/you/Projects/docs", state: .waiting, waitingFor: "permission prompt", pid: nil, attach: nil),
                         OtherSession(id: "y", name: "", folder: "/Users/you/Projects/api", state: .working, waitingFor: "", pid: nil, attach: nil)]
        center.folder = "/Users/you/Projects/storefront"
        center.agent = .claude
        center.mode = .ask

        center.showSample(tasks: [], questions: [], others: [], open: nil)
        await agentShot("empty", .darkGlass)
        center.showSample(tasks: [one, two, three], questions: [], others: elsewhere, open: one.id)
        await agentShot("working", .darkGlass)
        center.showSample(tasks: [one, two, three], questions: [], others: [], open: one.id)
        await agentTiles("working")
        center.showSample(tasks: [one, two, three], questions: [ask, edit], others: [], open: one.id)
        await agentShot("asking", .darkGlass)
        await agentShot("asking", .clearGlass)
        await agentTiles("asking")
        center.showSample(tasks: [three, two], questions: [], others: elsewhere, open: three.id)
        await agentShot("done", .darkGlass)
        await agentShot("done", .clearGlass)
        await agentTiles("done")
        // v1.23: news from other chats.
        let chats = ChatWatch.shared
        let cloud = [ChatNews(kind: .asks, title: "Fix the login test", text: "Claude needs your permission to push the branch", date: ago(1), app: ChatReader.claude),
                     ChatNews(kind: .news, title: "Add a dark mode", text: "Finished. The pull request is ready to look at.", date: ago(9), app: ChatReader.claude)]
        HarborStore.shared.state.settings.readsClaudeNotices = true
        chats.showSample(cloud)
        center.showSample(tasks: [], questions: [], others: elsewhere, open: nil)
        await agentShot("chats", .darkGlass)
        await agentShot("chats", .clearGlass)
        center.showSample(tasks: [], questions: [], others: [], open: nil)
        chats.showSample(cloud) // The panel above counted as seeing it.
        await agentTiles("chats-ask")
        chats.showSample([cloud[1]])
        await agentTiles("chats-done")
        chats.clear()
        HarborStore.shared.state.settings.readsClaudeNotices = false
        // v1.24: the list of cloud chats.
        let many = [CloudChat(name: "Fix the login test", state: .working, word: "running"), CloudChat(name: "Plan the next release", state: .waiting, word: "needs input")]
            + (0..<12).map { CloudChat(name: "Chat \($0)", state: .idle, word: "idle") }
        HarborStore.shared.state.settings.listsCloudChats = true
        CloudWatch.shared.showSample(many, .on)
        chats.showSample([cloud[1]])
        center.showSample(tasks: [three], questions: [], others: [elsewhere[1]], open: nil)
        await agentShot("cloudlist", .darkGlass)
        await agentShot("cloudlist", .clearGlass)
        chats.clear()
        center.showSample(tasks: [], questions: [], others: [], open: nil)
        CloudWatch.shared.showSample([many[0]] + many.dropFirst(2), .on)
        await agentTiles("cloudlist")
        CloudWatch.shared.showSample([], .failed)
        await agentShot("cloudlist-failed", .darkGlass)
        HarborStore.shared.state.settings.listsCloudChats = false
        CloudWatch.shared.showSample([], .off)
        // v1.21: a sign-in that ran out, and a task for the cloud.
        var lapsed = AgentTask(agent: .claude, mode: .ask, prompt: "Find all of my repos", folder: "/Users/you/Projects/dev", session: "d")
        lapsed.state = .failed
        lapsed.ended = Date()
        lapsed.needsSignIn = true
        lapsed.result = "Failed to authenticate: OAuth session expired and could not be refreshed"
        center.useRepos(["you/storefront", "you/website"], recent: ["you/storefront"])
        center.choose(repo: "you/storefront")
        center.draft = "Fix the failing login test and open a pull request"
        center.showSample(tasks: [lapsed], questions: [], others: [], open: lapsed.id)
        await agentShot("cloud", .darkGlass)
        await agentShot("cloud", .clearGlass)
        center.choose(folder: "/Users/you/Projects/storefront")
        center.draft = ""
        center.useRepos([], recent: [])
        center.useFound(AgentFinder.Found())
        center.showSample(tasks: [], questions: [], others: [], open: nil)
        await agentShot("missing", .darkGlass)
        await agentTiles("idle")
        for dark in [false, true] {
            await shoot("agents-settings-\(dark ? "dark" : "light")", Form { AgentsSettings() }.formStyle(.grouped).frame(width: 620, height: 1080),
                        look: NSAppearance(named: dark ? .darkAqua : .aqua))
        }
        center.folder = ""
    }

    private static func agentShot(_ name: String, _ theme: HarborThemeID) async {
        // Shown once first, so that it can say how tall it is.
        let probe = NSWindow(contentRect: NSRect(x: 0, y: 0, width: PanelFit.width, height: PanelFit.tallest), styleMask: [.borderless], backing: .buffered, defer: false)
        probe.isReleasedWhenClosed = false
        probe.contentView = NSHostingView(rootView: AgentsDetail().frame(width: PanelFit.width, height: PanelFit.tallest))
        probe.orderFrontRegardless()
        await wait(0.4)
        probe.orderOut(nil)
        print("agent-check info \(name): the panel is \(Int(PanelFit.shared.height)) points tall")
        let size = WidgetKind.agents.popoverSize
        await shoot("agents-\(name)-\(theme.isLight ? "light" : "dark")", PopoverController.themed(AgentsDetail(), size: size, theme: theme), look: HarborTheme.appearance(theme))
    }

    private static func agentTiles(_ name: String) async {
        await shoot("agents-tiles-\(name)", AgentTileSheet(), look: nil)
    }
}

private struct SpiderSheet: View {
    private let frames: [(String, SpiderMood, Int)] = [("Resting", .resting, 0), ("Resting", .resting, 1), ("Walking", .working, 0), ("Walking", .working, 1),
                                                       ("Needs you", .asking, 0), ("Needs you", .asking, 1), ("Done", .done, 0), ("Done", .done, 1)]
    var body: some View {
        VStack(spacing: 0) {
            row(.black, Color(white: 0.93))
            row(.white, Color(white: 0.14))
            ForEach(SpiderLook.colors, id: \.1) { name, hex in
                HStack(spacing: 0) {
                    colored(name, hex, dark: false)
                    colored(name, hex, dark: true)
                }
            }
        }
    }

    private func colored(_ name: String, _ hex: String, dark: Bool) -> some View {
        HStack(spacing: 14) {
            Text(name).font(.caption).foregroundStyle(dark ? .white : .black).frame(width: 50, alignment: .leading)
            ForEach([0, 2, 4, 6], id: \.self) { i in
                Image(nsImage: SpiderArt.image(frames[i].1, color: hex, dark: dark)).resizable().interpolation(.none).frame(width: 46, height: 36)
                Image(nsImage: SpiderArt.image(frames[i].1, color: hex, dark: dark))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(Color(white: dark ? 0.14 : 0.93))
    }

    private func row(_ ink: Color, _ back: Color) -> some View {
        HStack(spacing: 18) {
            ForEach(frames.indices, id: \.self) { i in
                VStack(spacing: 10) {
                    Image(nsImage: SpiderArt.image(frames[i].1, step: frames[i].2)).resizable().interpolation(.none).renderingMode(.template)
                        .frame(width: 92, height: 72)
                    Image(nsImage: SpiderArt.image(frames[i].1, step: frames[i].2)).renderingMode(.template)
                    Text(frames[i].0).font(.caption)
                }
            }
        }
        .foregroundStyle(ink)
        .padding(18)
        .background(back)
    }
}

private struct AgentTileSheet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach([HarborThemeID.darkGlass, .contrast, .frostedBlue, .clearGlass], id: \.self) { theme in
                HStack(spacing: 10) {
                    WidgetTile(kind: .agents, size: .small, tile: 64, slot: 0, themeOverride: theme).frame(width: 64, height: 64)
                    WidgetTile(kind: .agents, size: .medium, tile: 64, slot: 0, themeOverride: theme).frame(width: 134, height: 64)
                    WidgetTile(kind: .agents, size: .wide, tile: 64, slot: 0, themeOverride: theme).frame(width: 204, height: 64)
                }
            }
            HStack(spacing: 10) {
                ForEach([PetBubble.Mode.asleep, .busy, .asking, .empty], id: \.self) { PetBubble(mode: $0, side: 100) }
                ForEach([18, 24, 36, 48], id: \.self) { WidgetArt(kind: .agents, side: CGFloat($0)) }
            }
        }
        .padding(16)
        .background(Color(white: 0.45))
    }
}
#endif
