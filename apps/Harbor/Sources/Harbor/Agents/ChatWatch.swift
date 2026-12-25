import AppKit
import ApplicationServices
import Combine

// v1.23 Chats LagoonDock did not start. Those on this Mac are listed by Claude Code itself
// (AgentCenter.refreshOthers), those in the cloud too once that is turned on (CloudWatch). It can also
// notice the notifications the Claude app shows. What it reads stays on this Mac and is not saved.

@MainActor
final class ChatWatch: ObservableObject {
    static let shared = ChatWatch()

    /// Newest first.
    @Published private(set) var news: [ChatNews] = []
    /// Finished chats the spider has yet to come out for.
    private(set) var cheers: Date?
    /// Notifications to press while they are still on screen: that opens the very chat.
    private var banners: [UUID: AXUIElement] = [:]
    private let reader = NoticeReader()

    private init() {
        reader.onNotice = { [weak self] app, texts, element in self?.noticed(app, texts, element) }
    }

    var settings: AppSettings { HarborStore.shared.settings }
    /// Chats in the cloud that need an answer. Those on this Mac are in `AgentCenter.others`.
    var asking: [ChatNews] {
        // One the cloud list already shows as asking counts once.
        let listed = CloudWatch.shared.waiting.map(\.name)
        return news.filter { item in
            item.kind == .asks && !item.seen && item.date.timeIntervalSinceNow > -1800 && !listed.contains { (item.title + item.text).contains($0) }
        }
    }
    var unseen: [ChatNews] { news.filter { !$0.seen } }

    // MARK: Hearing

    /// Called every few seconds while an Agents widget is on screen.
    func listen() {
        reader.run(settings.readsClaudeNotices && WindowAX.isTrusted)
        // A question from half an hour ago has been answered somewhere else, or never will be.
        if news.contains(where: { $0.kind == .asks && !$0.seen && $0.date.timeIntervalSinceNow <= -1800 }) {
            news = news.map { item in
                var item = item
                if item.date.timeIntervalSinceNow <= -1800 { item.seen = true }
                return item
            }
        }
    }

    func stopListening() { reader.run(false) }

    /// After a look at the chats on this Mac.
    func heard(_ finished: [OtherSession], now: [OtherSession]) {
        // At work again means you have been there.
        let busy = Set(now.filter { $0.state != .idle }.map(\.id))
        if news.contains(where: { $0.session.map { busy.contains($0.id) } ?? false }) {
            news.removeAll { $0.session.map { busy.contains($0.id) } ?? false }
        }
        for session in finished {
            let name = session.name.isEmpty ? session.folderName : session.name
            // The Claude app also announces chats that run on this Mac.
            if news.contains(where: { $0.app != nil && $0.date.timeIntervalSinceNow > -20 && ($0.title + $0.text).contains(name) }) { continue }
            news.removeAll { $0.session?.id == session.id }
            add(ChatNews(kind: .news, title: name, text: "Ready for you in \(session.folderName)", session: session))
        }
    }

    func noticed(_ app: String, _ texts: [String], _ element: AXUIElement?) {
        guard let item = ChatReader.news(app: app, texts: texts) else { return }
        if let same = news.first(where: { $0.session != nil && $0.date.timeIntervalSinceNow > -20 && (item.title + item.text).contains($0.title) }) {
            news.removeAll { $0.id == same.id }
        }
        // The cloud list told the same thing a moment ago. The notification says more, and leads to the chat.
        news.removeAll { $0.isListed && $0.date.timeIntervalSinceNow > -60 && (item.title + item.text).contains($0.title) }
        if let element = element { banners[item.id] = element }
        add(item)
    }

    /// Chats the cloud list saw stop working.
    func cloudFinished(_ names: [String]) {
        for name in names {
            if news.contains(where: { $0.app != nil && !$0.isListed && $0.date.timeIntervalSinceNow > -60 && ($0.title + $0.text).contains(name) }) { continue }
            news.removeAll { $0.isListed && $0.title == name }
            var item = ChatNews(kind: .news, title: name, text: "Ready for you in the cloud", app: ChatReader.claude)
            item.isListed = true
            add(item)
        }
    }

    private func add(_ item: ChatNews) {
        var item = item
        item.seen = AgentCenter.shared.isLookedAt
        if item.kind == .news && !item.seen { cheers = Date() }
        news.insert(item, at: 0)
        if news.count > 8 { news.removeLast(news.count - 8) }
        banners = banners.filter { entry in news.contains { $0.id == entry.key } }
    }

    // MARK: The spider

    /// It waits a while for a dock it can stand on, then lets it be.
    var wantsCheer: Bool { cheers.map { $0.timeIntervalSinceNow > -60 } ?? false }
    func cheered() { cheers = nil }

    // MARK: You

    func markSeen() {
        guard news.contains(where: { !$0.seen }) else { return }
        news = news.map { item in
            var item = item
            item.seen = true
            return item
        }
        cheers = nil
    }

    func remove(_ id: UUID) {
        news.removeAll { $0.id == id }
        banners[id] = nil
    }

    func clear() {
        news = []
        banners = [:]
        cheers = nil
    }

    func open(_ item: ChatNews) {
        let banner = banners[item.id]
        remove(item.id)
        if let session = item.session {
            AgentCenter.shared.show(session)
            return
        }
        PopoverController.shared.close()
        if let banner = banner, AXUIElementPerformAction(banner, kAXPressAction as CFString) == .success { return }
        if item.app == ChatReader.claude { openCloud() } else { openSite() }
    }

    var claudeApp: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: ChatReader.claudeID) }

    /// The Claude app where there is one, else the website.
    func openCloud() {
        PopoverController.shared.close()
        guard let app = claudeApp else { return openSite() }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard error != nil else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { ChatWatch.shared.openSite() } }
        }
    }

    private func openSite() {
        if let url = URL(string: "https://claude.ai/code") { NSWorkspace.shared.open(url) }
    }

    /// Turned on from the panel or Settings.
    func turnOnNotices() {
        HarborStore.shared.state.settings.readsClaudeNotices = true
        if !WindowAX.isTrusted {
            PopoverController.shared.close()
            PermissionCenter.shared.request(.accessibility)
        }
        listen()
    }

    #if DEBUG
    /// Treats every app's notifications as Claude's.
    var debugAnyApp: Bool {
        get { reader.debugAnyApp }
        set { reader.debugAnyApp = newValue }
    }

    var debugState: String { reader.debugState }

    func showSample(_ list: [ChatNews]) {
        news = list
        cheers = nil
    }
    #endif
}
