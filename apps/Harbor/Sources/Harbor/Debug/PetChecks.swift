#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only: the Agents spider on real docks, on every edge of the display.
extension SnapshotRenderer {
    /// A real notification, all the way from Notification Center to the spider.
    private static func noticeChecks(_ check: (String, Bool) -> Void) async {
        let chats = ChatWatch.shared, pet = AgentPet.shared
        guard WindowAX.isTrusted, NSRunningApplication.runningApplications(withBundleIdentifier: NoticeReader.host).first != nil else {
            print("dock-check info notices: no Notification Center here, not checked")
            return
        }
        HarborStore.shared.state.settings.readsClaudeNotices = true
        func post(_ title: String, _ body: String) {
            let post = Process()
            post.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            post.arguments = ["-e", "display notification \"\(body)\" with title \"\(title)\""]
            try? post.run()
        }
        // An app's first one ever can get lost while macOS sets the app up.
        chats.listen()
        post("Warm up", "First")
        await wait(8)
        print("dock-check info notices: \(chats.debugState)")
        chats.debugAnyApp = true
        post("Tidy the checkout page", "The pull request is ready")
        await wait(1.8)
        print("dock-check info notices: \(chats.debugState)")
        await shootScreen("chat-3-banner")
        check("notices: a notification on screen is heard", await until(8) { chats.news.first?.title == "Tidy the checkout page" && chats.news.first?.text == "The pull request is ready" })
        check("notices: and brings out the spider", await until(6) { pet.isOut })
        await wait(1)
        await shootScreen("chat-4-notice")
        check("notices: heard once", chats.news.count == 1)
        chats.debugAnyApp = false
        HarborStore.shared.state.settings.readsClaudeNotices = false
        chats.listen()
        _ = await until(14) { !pet.isOut }
        chats.clear()
    }

    static func petChecks(_ check: (String, Bool) -> Void, _ base: DockConfig, _ screen: NSScreen) async {
        let store = HarborStore.shared, pet = AgentPet.shared, center = AgentCenter.shared
        let mouse = DockManager.debugMouse
        let away = NSPoint(x: screen.frame.midX, y: screen.frame.midY + 120)
        DockManager.debugMouse = away
        HarborMotion.debugReduced = false
        store.state.settings.waterEffect = true
        defer {
            HarborMotion.debugReduced = nil
            HarborMotion.speed = 1
            DockManager.debugMouse = mouse
            store.state.settings.spiderComesOut = true
            center.showSample(tasks: [], questions: [], others: [], open: nil)
            store.state.docks = [base]
        }

        var task = AgentTask(agent: .claude, mode: .ask, prompt: "Fix the failing login test", folder: "/Users/you/Projects/storefront", session: "a")
        task.add(.tool, "Run the login tests")
        var finished = task
        finished.state = .done
        finished.result = "Fixed."
        var other = AgentTask(agent: .codex, mode: .edit, prompt: "Add a dark mode", folder: "/Users/you/Projects/website", session: "b")
        other.add(.tool, "Changed settings.css")
        let question = AgentQuestion(id: "q", task: task.id, agent: .claude, wants: "run a command", detail: "swift test", reason: "", isEdit: false)
        func show(_ tasks: [AgentTask], ask: Bool = false) { center.showSample(tasks: tasks, questions: ask ? [question] : [], others: [], open: nil) }

        let app = { (name: String) in DockItem.app(url: URL(fileURLWithPath: "/System/Applications/\(name).app")) }
        func widget(_ kind: WidgetKind, _ size: WidgetSize = .small) -> DockItem {
            var item = DockItem.widget(kind)
            item.widgetSize = size
            return item
        }
        var dock = base
        func put(_ edge: DockEdge, _ size: WidgetSize, _ shape: DockShape = .bar) async -> DockController? {
            dock.edge = edge
            dock.shape = shape
            dock.items = [app("Notes"), app("Music"), widget(.clock, size), widget(.agents, size), widget(.weather, size), widget(.pomodoro), widget(.battery)]
            store.state.docks = [dock]
            _ = await until(5) { DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID)?.screenRect(forItem: dock.items[3].id.uuidString) != nil }
            await wait(0.8)
            return DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID)
        }
        func dry(_ controller: DockController) -> Bool { !controller.model.flyoutJoined && controller.model.water.heights.isEmpty && !pet.debugWet }
        /// On the dock's edge, and not past its ends.
        func stands(_ controller: DockController) -> Bool {
            guard let p = pet.debugSpot else { return false }
            let band = controller.bandOnScreen
            switch controller.model.metrics.anchor {
            case .bottom: return p.y > band.maxY && p.y < band.maxY + 60 && p.x > band.minX && p.x < band.maxX
            case .top: return p.y < band.minY && p.y > band.minY - 60 && p.x > band.minX && p.x < band.maxX
            case .left: return p.x > band.maxX && p.x < band.maxX + 60 && p.y > band.minY && p.y < band.maxY
            case .right: return p.x < band.minX && p.x > band.minX - 60 && p.y > band.minY && p.y < band.maxY
            }
        }

        // The whole story on the bottom edge, filmed.
        guard let controller = await put(.bottom, .medium) else { return check("spider: dock exists", false) }
        check("spider: at home with no tasks", !pet.isOut && dry(controller))
        await shootScreen("pet-0-asleep")
        let film = Process()
        film.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        film.arguments = ["-x", "-V", "26", folder.appendingPathComponent("pet.mov").path]
        try? film.run()
        await wait(2)
        pet.debugFrames = 0
        pet.debugWork = 0
        let began = Date()
        show([task])
        check("spider: comes out for a task", await until(4) { pet.isOut })
        check("spider: the dock turns to water for the splash", await until(3) { pet.debugWet })
        check("spider: lands on the dock", await until(3) { pet.debugWalk?.isJumping == false } && stands(controller))
        check("spider: the dock is itself again", await until(6) { dry(controller) })
        var inside = true, places: [CGFloat] = []
        for _ in 0..<40 {
            await wait(0.1)
            inside = inside && stands(controller)
            places.append(pet.debugSpot?.x ?? 0)
        }
        check("spider: roams (\(Int((places.max() ?? 0) - (places.min() ?? 0))) points) and stays on", inside && (places.max() ?? 0) - (places.min() ?? 0) > 15)
        print("dock-check info spider: \(Int(Double(pet.debugFrames) / Date().timeIntervalSince(began))) frames a second, "
              + "\(Int(pet.debugWork / Double(max(1, pet.debugFrames)) * 10000)) tenths of a ms of work in each")
        if let p = pet.debugSpot { DockManager.debugMouse = p }
        await wait(0.2)
        check("spider: clicks go through it while it works", !pet.debugTakesMouse)
        DockManager.debugMouse = away
        show([task], ask: true)
        check("spider: stops for a question", await until(3) { pet.debugWalk?.act == .asking })
        await wait(1.2)
        await shootScreen("pet-3-asks")
        check("spider: clicks still go past it", !pet.debugTakesMouse)
        if let p = pet.debugSpot { DockManager.debugMouse = p }
        check("spider: it can be clicked", await until(1) { pet.debugTakesMouse })
        if let p = pet.debugSpot, let window = NSApp.windows.first(where: { $0.windowNumber == pet.debugWindow }) {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: type, location: window.convertPoint(fromScreen: p), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
            }
        }
        check("spider: a click opens the question", await until(2) { PopoverController.shared.isShown } && pet.debugClicks == 1)
        await wait(1)
        await shootScreen("pet-4-question")
        DockManager.debugMouse = away
        show([task])
        pet.clearTheWay()
        check("spider: the panel closes once it is answered", await until(2) { !PopoverController.shared.isShown })
        check("spider: back to work", await until(2) { pet.debugWalk?.act == .working })
        await wait(1)
        show([finished])
        check("spider: shows a tick", await until(2) { pet.debugWalk?.act == .done })
        await wait(0.8)
        await shootScreen("pet-5-done")
        check("spider: the result waits to be read", center.unread)
        check("spider: goes home", await until(12) { !pet.isOut })
        check("spider: and the dock is dry", await until(6) { dry(controller) && pet.debugWalk == nil })
        await shootScreen("pet-6-home")
        _ = await finish(film, within: 30)

        // v1.23: chats LagoonDock did not start.
        let chats = ChatWatch.shared
        chats.clear()
        let chat = OtherSession(id: "x", name: "docs-site", folder: "/tmp", state: .waiting, waitingFor: "permission prompt", pid: nil, attach: nil)
        center.showSample(tasks: [], questions: [], others: [chat], open: nil)
        check("chats: the spider comes out when one asks", await until(10) { pet.isOut && pet.debugWalk?.act == .asking })
        await wait(0.8)
        await shootScreen("chat-1-asks")
        center.showSample(tasks: [], questions: [], others: [], open: nil)
        check("chats: and goes home once it is answered", await until(14) { !pet.isOut })
        chats.noticed(ChatReader.claude, ["Fix the login test", "Finished the task"], nil)
        check("chats: comes out for news from the cloud", await until(11) { pet.isOut && pet.debugWalk?.act == .done })
        await wait(0.6)
        await shootScreen("chat-2-done")
        check("chats: goes home and leaves the news", await until(14) { !pet.isOut } && chats.unseen.count == 1)
        await wait(1)
        check("chats: and stays there", !pet.isOut)
        store.state.settings.spiderTellsChats = false
        chats.noticed(ChatReader.claude, ["Another", "Claude needs your permission"], nil)
        await wait(2.5)
        check("chats: stays home when switched off", !pet.isOut)
        chats.clear()
        store.state.settings.spiderTellsChats = true
        // A click on LagoonDock's own notification.
        center.showSample(tasks: [finished], questions: [], others: [], open: nil)
        check("notices: opening the app by hand still counts", !NoticeClicks.isRecent)
        NoticeClicks.clicked(finished.id)
        check("notices: a click opens the task, not the app", await until(3) { PopoverController.shared.isShown } && center.open == finished.id && NoticeClicks.isRecent)
        PopoverController.shared.close()
        center.showSample(tasks: [], questions: [], others: [], open: nil)
        await wait(0.8)
        await noticeChecks(check)

        // The Agents panel is as tall as what is in it, and stays on the dock while that changes.
        let agentsTile = dock.items[3].id.uuidString
        let flyout = DockFlyout.shared
        func fits() -> Bool { flyout.debugTarget.height == PanelFit.shared.height && abs(flyout.debugTarget.minY - controller.bandOnScreen.maxY) < 1.5 }
        center.showSample(tasks: [finished], questions: [], others: [], open: nil)
        _ = controller.openWidget(.agents)
        await wait(1.6)
        let short = flyout.debugTarget
        check("fit: a short list makes a short panel (\(Int(short.height)))", flyout.isShowing(agentsTile, for: controller) && fits() && short.height < 340)
        await shootScreen("fit-1-short")
        center.open = finished.id
        await wait(1.2)
        check("fit: it grows for an open task (\(Int(flyout.debugTarget.height)))", fits() && flyout.debugTarget.height > short.height + 20)
        await shootScreen("fit-2-open")
        center.showSample(tasks: (0..<14).map { i in
            var t = finished
            t.id = UUID()
            t.prompt = "Task number \(i + 1)"
            return t
        }, questions: [], others: [], open: nil)
        await wait(1.2)
        check("fit: a long list stops at the full height", fits() && flyout.debugTarget.height == PanelFit.tallest)
        await shootScreen("fit-3-long")
        center.showSample(tasks: [finished], questions: [], others: [], open: nil)
        await wait(1.2)
        check("fit: and shrinks again", flyout.debugTarget == short && flyout.debugJoined)
        await shootScreen("fit-4-short-again")
        PopoverController.shared.close()
        await wait(1.2)
        store.state.settings.widgetHoverPanels = false
        _ = controller.openWidget(.agents)
        await wait(1)
        center.open = finished.id
        await wait(1)
        check("fit: also with panels that open on a click", PopoverController.shared.isPopoverShown && PanelFit.shared.height > short.height + 20)
        await shootScreen("fit-5-popover")
        PopoverController.shared.close()
        store.state.settings.widgetHoverPanels = true
        // Pulled out: the top edge stays.
        center.open = nil
        var loose = FloatingWidget(item: dock.items[3], dockID: dock.id, displayID: screen.harborID, x: Double(screen.frame.width / 2), y: Double(screen.frame.height / 2))
        loose.expanded = true
        // The test's wallpaper is an ordinary window, so it would hide what rests on the desktop.
        loose.above = true
        store.state.floating = [loose]
        await wait(1.2)
        let up = PulledWidgets.shared.debugFrame(loose.id)
        center.open = finished.id
        await wait(1.2)
        let down = PulledWidgets.shared.debugFrame(loose.id)
        check("fit: on the desktop the top edge stays", PulledWidgets.shared.debugSeen(loose.id) && up != nil && abs((up?.maxY ?? 0) - (down?.maxY ?? 9)) < 1.5 && (down?.height ?? 0) > (up?.height ?? 0) + 20)
        await shootScreen("fit-6-desktop")
        store.state.floating = []
        center.showSample(tasks: [], questions: [], others: [], open: nil)
        await wait(0.8)

        // The jump, slowly.
        HarborMotion.speed = 0.12
        show([task])
        _ = await until(4) { pet.isOut }
        _ = await until(6) { pet.debugWet }
        await wait(0.9)
        await shootScreen("pet-1-splash")
        _ = await until(12) { pet.debugWalk?.isJumping == false }
        await wait(0.4)
        await shootScreen("pet-2-lands")
        HarborMotion.speed = 1
        // Two tasks: a number, and it stays for the second one.
        show([task, other])
        await wait(1.5)
        await shootScreen("pet-7-two")
        show([finished, other])
        let tick = await until(2) { pet.debugWalk?.act == .done }
        let on = await until(4) { pet.debugWalk?.act == .working }
        check("spider: a tick, then on with the other task", tick && on)
        // Stopped: home without a tick.
        var stopped = other
        stopped.state = .stopped
        show([finished, stopped])
        var ticked = false
        let gone = await until(12) {
            if pet.debugWalk?.act == .done { ticked = true }
            return !pet.isOut
        }
        check("spider: stopping sends it home without a tick", gone && !ticked)
        await wait(2)

        // Panels, the switch, Reduce Motion, and docks that go away.
        _ = controller.openWidget(.agents)
        await wait(0.8)
        show([task])
        await wait(1.6)
        check("spider: waits while the panel is open", !pet.isOut && PopoverController.shared.isShown)
        pet.clearTheWay()
        check("spider: comes out when it closes", await until(4) { pet.isOut })
        await wait(1)
        store.state.settings.spiderComesOut = false
        check("spider: the switch sends it home", await until(12) { !pet.isOut })
        await wait(1.5)
        check("spider: and keeps it there", !pet.isOut)
        await shootScreen("pet-8-stays")
        store.state.settings.spiderComesOut = true
        HarborMotion.debugReduced = true
        await wait(1.5)
        check("spider: Reduce Motion keeps it home", !pet.isOut)
        HarborMotion.debugReduced = false
        check("spider: out again", await until(4) { pet.isOut })
        await wait(1)
        store.state.docks = []
        check("spider: leaves with its dock", await until(3) { !pet.isOut && !pet.debugWet })
        show([])

        // The other edges, small tiles, islands.
        for (edge, name) in [(DockEdge.top, "top"), (.left, "left"), (.right, "right")] {
            guard let controller = await put(edge, .small) else { check("spider \(name): dock exists", false); continue }
            show([task], ask: true)
            check("spider \(name): comes out", await until(5) { pet.isOut && pet.debugWalk?.isJumping == false })
            await wait(1.4)
            check("spider \(name): stands on the edge", stands(controller) && pet.debugWalk?.act == .asking)
            await shootScreen("pet-edge-\(name)")
            show([finished])
            check("spider \(name): goes home", await until(12) { !pet.isOut })
            check("spider \(name): leaves the dock dry", await until(6) { dry(controller) })
        }
        if let controller = await put(.bottom, .medium, .islands) {
            show([task])
            check("spider islands: comes out", await until(5) { pet.isOut && pet.debugWalk?.isJumping == false })
            check("spider islands: the islands stay", !controller.model.flyoutJoined)
            await wait(1.5)
            await shootScreen("pet-islands")
            show([])
            check("spider islands: goes home", await until(12) { !pet.isOut })
        }
    }
}
#endif
