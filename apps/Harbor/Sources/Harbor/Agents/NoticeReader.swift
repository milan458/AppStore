import AppKit
import ApplicationServices

/// Notices the notifications that come up on screen, through the Accessibility permission, and
/// hands on the ones that may be from Claude. Nothing is read of the others but who sent them.
@MainActor
final class NoticeReader {
    var onNotice: (_ app: String, _ texts: [String], _ element: AXUIElement?) -> Void = { _, _, _ in }

    static let host = "com.apple.notificationcenterui"
    private static let kinds = ["AXNotificationCenterBanner", "AXNotificationCenterAlert"]

    private var observer: AXObserver?
    private var pid: pid_t = 0
    private var due = false
    /// Every notification has an identifier of its own, so each is told once, newest last.
    private var told: [String] = []

    #if DEBUG
    var debugAnyApp = false
    var debugEvents = 0
    var debugState: String {
        let list = NoticeReader.children(AXUIElementCreateApplication(pid))
        return "listening \(observer != nil), \(debugEvents) events, \(told.count) told, \(WindowAX.windows(pid: pid).count) windows, \(list.count) children, up now: "
            + banners().map { WindowAX.string($0.element, kAXDescriptionAttribute) }.joined(separator: " | ")
    }
    #endif

    /// Called again and again: Notification Center can start late or start over.
    func run(_ on: Bool) {
        guard on, let app = NSRunningApplication.runningApplications(withBundleIdentifier: NoticeReader.host).first else { return stop() }
        if observer != nil && app.processIdentifier == pid { return }
        stop()
        var made: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon = refcon else { return }
            let reader = Unmanaged<NoticeReader>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated { reader.changed() }
        }
        guard AXObserverCreate(app.processIdentifier, callback, &made) == .success, let observer = made else { return }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.5)
        let me = Unmanaged.passUnretained(self).toOpaque()
        for name in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXLayoutChangedNotification] {
            AXObserverAddNotification(observer, element, name as CFString, me)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        self.observer = observer
        pid = app.processIdentifier
        // What is up already is old news.
        told = banners().map(\.id)
    }

    private func stop() {
        if let observer = observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        pid = 0
        told = []
    }

    /// One banner sets off many of these, and its words come a moment after its window.
    private func changed() {
        #if DEBUG
        debugEvents += 1
        #endif
        guard !due else { return }
        due = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.look() }
    }

    private func look() {
        due = false
        guard observer != nil else { return }
        let new = banners().filter { !told.contains($0.id) }
        told += new.map(\.id)
        if told.count > 300 { told.removeFirst(told.count - 300) }
        // Opening Notification Center brings up everything from today at once.
        guard new.count <= 2 else { return }
        for banner in new {
            #if DEBUG
            if debugAnyApp {
                onNotice(ChatReader.claude, NoticeReader.texts(banner.element), banner.element)
                continue
            }
            #endif
            guard let app = ChatReader.sender(WindowAX.string(banner.element, kAXDescriptionAttribute)) else { continue }
            onNotice(app, NoticeReader.texts(banner.element), banner.element)
        }
    }

    // MARK: Looking

    private struct Banner {
        let element: AXUIElement
        let id: String
    }

    private func banners() -> [Banner] {
        var found: [Banner] = []
        var budget = 400
        func walk(_ element: AXUIElement, _ depth: Int) {
            guard budget > 0, depth < 14 else { return }
            budget -= 1
            if NoticeReader.kinds.contains(WindowAX.string(element, kAXSubroleAttribute)) {
                let id = WindowAX.string(element, "AXIdentifier")
                found.append(Banner(element: element, id: id.isEmpty ? WindowAX.string(element, kAXDescriptionAttribute) : id))
                return
            }
            for child in NoticeReader.children(element) { walk(child, depth + 1) }
        }
        // Its list of windows can leave out the one with the banners; its children don't.
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        for window in NoticeReader.children(app) where WindowAX.string(window, kAXRoleAttribute) != kAXMenuBarRole { walk(window, 0) }
        return found
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return (value as? [AXUIElement]) ?? []
    }

    /// Title, subtitle and body, without the time.
    private static func texts(_ banner: AXUIElement) -> [String] {
        var parts: [(String, String)] = []
        func walk(_ element: AXUIElement, _ depth: Int) {
            guard depth < 5, parts.count < 12 else { return }
            if WindowAX.string(element, kAXRoleAttribute) == kAXStaticTextRole {
                parts.append((WindowAX.string(element, "AXIdentifier"), WindowAX.string(element, kAXValueAttribute)))
            }
            for child in children(element) { walk(child, depth + 1) }
        }
        walk(banner, 0)
        let order = ["title", "subtitle", "body"]
        let named = order.compactMap { name in parts.first { $0.0 == name }?.1 }
        return named.isEmpty ? parts.filter { $0.0 != "date" }.map(\.1) : named
    }
}
