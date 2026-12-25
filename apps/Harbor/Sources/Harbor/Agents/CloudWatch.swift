import Combine
import Foundation

// v1.24 The chats in Claude's cloud, by name, as Claude Code lists them (see CloudSession).
// Off until it is turned on. What it reads is kept in memory only.

@MainActor
final class CloudWatch: ObservableObject {
    static let shared = CloudWatch()

    enum State: Equatable {
        case off, connecting, on
        /// It answers, but knows of no cloud chats.
        case empty
        case failed
    }

    @Published private(set) var state = State.off
    @Published private(set) var chats: [CloudChat] = []

    private var session: CloudSession?
    private var last: (list: [CloudChat], at: Date)?
    private var next = Date.distantPast
    private var looks = 0
    private var blanks = 0
    private var fails = 0
    /// Nobody has looked at an Agents widget since then.
    private var idleSince: Date?

    private init() {}

    var working: [CloudChat] { chats.filter { $0.state == .working } }
    var waiting: [CloudChat] { chats.filter { $0.state == .waiting } }
    private var wanted: Bool { HarborStore.shared.settings.listsCloudChats }

    /// The folder its session runs in. It stays empty.
    static var folder: URL { Persistence.directory.appendingPathComponent("cloud-chats", isDirectory: true) }

    // MARK: Looking

    /// Called every few seconds while an Agents widget is on screen.
    func tick() {
        idleSince = nil
        #if DEBUG
        if isSample { return }
        #endif
        guard wanted else {
            if state != .off { stop() }
            return
        }
        guard next.timeIntervalSinceNow <= 0 else { return }
        if session == nil { begin() } else {
            next = Date().addingTimeInterval(20)
            session?.look()
        }
    }

    /// The Agents panel opened: don't show it an old list.
    func hurry() {
        if session != nil, looks > 0, let last = last, last.at.timeIntervalSinceNow < -5 { next = .distantPast }
    }

    private func begin() {
        guard let found = AgentCenter.shared.found, let path = found.paths[.claude] else { return }
        let session = CloudSession(path: path, searchPath: found.searchPath, folder: CloudWatch.folder)
        session.onList = { [weak session] text in
            let list = CloudList.parse(text)
            DispatchQueue.main.async { MainActor.assumeIsolated { CloudWatch.shared.heard(list, from: session) } }
        }
        session.onStuck = { [weak session] in
            DispatchQueue.main.async { MainActor.assumeIsolated { CloudWatch.shared.lost(session) } }
        }
        if state != .on { state = .connecting }
        looks = 0
        blanks = 0
        // It needs a moment to connect.
        next = Date().addingTimeInterval(3)
        do {
            try session.start()
            self.session = session
        } catch {
            fail()
        }
    }

    private func heard(_ list: [CloudChat], from: CloudSession?) {
        guard let from = from, from === session else { return }
        looks += 1
        if list.isEmpty {
            // Not connected yet, or for a moment. Chats don't all vanish at once.
            blanks += 1
            next = Date().addingTimeInterval(blanks < 5 ? 3 : 30)
            if blanks == 5, state != .on { state = .empty }
            if blanks == 12 { again() }
            return
        }
        blanks = 0
        fails = 0
        let recent = last.flatMap { $0.at.timeIntervalSinceNow > -600 ? $0.list : nil }
        let ended = CloudList.finished(recent, list)
        last = (list, Date())
        if list != chats { chats = list }
        if state != .on { state = .on }
        next = Date().addingTimeInterval(list.contains { $0.state != .idle } ? 11 : 25)
        ChatWatch.shared.cloudFinished(ended)
        // Every look makes the session a little longer, so it starts afresh now and then.
        if looks >= 1200 { again() }
    }

    private func again() {
        session?.stop()
        session = nil
        next = Date().addingTimeInterval(2)
    }

    private func lost(_ from: CloudSession?) {
        guard from == nil || from === session else { return }
        fail()
    }

    private func fail() {
        session?.stop()
        session = nil
        fails += 1
        next = Date().addingTimeInterval(fails < 3 ? 15 : 900)
        guard fails >= 3 else { return }
        state = .failed
        if !chats.isEmpty { chats = [] }
    }

    // MARK: On and off

    func turnOn() {
        HarborStore.shared.state.settings.listsCloudChats = true
        retry()
    }

    func retry() {
        session?.stop()
        session = nil
        fails = 0
        next = .distantPast
        state = .connecting
        tick()
    }

    func turnOff() {
        HarborStore.shared.state.settings.listsCloudChats = false
        stop()
    }

    /// No Agents widget is on screen. Docks come and go, so it waits a while before it lets the session go.
    func rest() {
        guard session != nil, idleSince == nil else { return }
        let since = Date()
        idleSince = since
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) {
            MainActor.assumeIsolated {
                if CloudWatch.shared.idleSince == since { CloudWatch.shared.stop() }
            }
        }
    }

    func stop() {
        session?.stop()
        session = nil
        next = .distantPast
        fails = 0
        if state != .off { state = .off }
        if !chats.isEmpty { chats = [] }
    }

    #if DEBUG
    /// Pictures of a list nobody looked up.
    private var isSample = false

    func showSample(_ list: [CloudChat], _ state: State) {
        isSample = state != .off
        chats = list
        self.state = state
    }
    #endif
}
