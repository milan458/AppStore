import AppKit
import EventKit

/// Reads upcoming events from the Mac's calendars and shows the next meeting in the menu bar.
/// Everything stays on the Mac; events are never stored or sent anywhere.
final class MeetingService: NSObject, ObservableObject, NSMenuDelegate {
    static let shared = MeetingService()

    @Published private(set) var meetings: [MeetingInfo] = []
    @Published private(set) var calendars: [(id: String, title: String)] = []
    private var store = EKEventStore()
    private var item: NSStatusItem?
    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private var lastFetch = Date.distantPast
    private var applied: MeetingSettings?
    private let queue = DispatchQueue(label: "com.inertiaprojects.switchboard.meetings", qos: .utility)

    static var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    static var isDenied: Bool {
        let s = EKEventStore.authorizationStatus(for: .event)
        return s == .denied || s == .restricted || s == .writeOnly
    }

    private var settings: MeetingSettings { ConfigStore.shared.config.settings.meetings }

    /// Follows the settings; cheap when nothing changed.
    func sync(_ config: Config) {
        let s = config.settings.meetings
        guard s != applied else { return }
        applied = s
        if s.enabled {
            if observer == nil {
                observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in self?.fetch() }
                let t = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.tick() }
                RunLoop.main.add(t, forMode: .common)
                timer = t
            }
            fetch()
        } else {
            timer?.invalidate()
            timer = nil
            if let o = observer { NotificationCenter.default.removeObserver(o) }
            observer = nil
            meetings = []
            updateItem()
        }
    }

    func requestAccess(_ done: @escaping (Bool) -> Void = { _ in }) {
        NSApp.activate(ignoringOtherApps: true)
        store.requestFullAccessToEvents { [weak self] granted, error in
            if let e = error { NSLog("Switchboard: calendar access: %@", e.localizedDescription) }
            DispatchQueue.main.async {
                self?.store = EKEventStore()   // a store made before access was granted stays empty
                self?.fetch()
                done(granted)
            }
        }
    }

    static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
    }

    private func tick() {
        if Date().timeIntervalSince(lastFetch) > 60 { fetch() } else { updateItem() }
    }

    func fetch() {
        lastFetch = Date()
        guard settings.enabled, MeetingService.hasAccess else {
            meetings = []
            updateItem()
            return
        }
        let store = self.store
        let hidden = Set(settings.hiddenCalendarIDs)
        queue.async {
            let all = store.calendars(for: .event)
            let names = all.map { (id: $0.calendarIdentifier, title: $0.title) }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            let used = all.filter { !hidden.contains($0.calendarIdentifier) }
            var found: [MeetingInfo] = []
            if !used.isEmpty {
                let now = Date()
                let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-12 * 3600), end: now.addingTimeInterval(24 * 3600), calendars: used)
                for e in store.events(matching: predicate) {
                    guard !e.isAllDay, e.status != .canceled, let start = e.startDate, let end = e.endDate, end > now else { continue }
                    if e.attendees?.first(where: { $0.isCurrentUser })?.participantStatus == .declined { continue }
                    let link = MeetingLinks.find(in: [e.url?.absoluteString, e.location, e.notes])
                    let title = (e.title ?? "").isEmpty ? "Untitled event" : (e.title ?? "")
                    found.append(MeetingInfo(id: "\(e.eventIdentifier ?? title)|\(start.timeIntervalSince1970)", title: title, start: start, end: end,
                                             calendarTitle: e.calendar?.title ?? "", link: link))
                }
            }
            let list = found.sorted { $0.start < $1.start }
            DispatchQueue.main.async {
                self.calendars = names
                self.meetings = list
                self.updateItem()
            }
        }
    }

    var featured: MeetingInfo? {
        MeetingLogic.featured(meetings, now: Date(), lookAhead: settings.lookAheadHours * 3600)
    }

    /// The meeting a "join" command means: the featured one if it has a link, else the first with a link.
    var joinable: MeetingInfo? {
        if let f = featured, f.link != nil { return f }
        return MeetingLogic.featured(meetings.filter { $0.link != nil }, now: Date(), lookAhead: settings.lookAheadHours * 3600)
    }

    func join(_ m: MeetingInfo) {
        guard let link = m.link else { return }
        // Zoom links open straight in the Zoom app when it is installed; others go through the browser.
        if link.provider == "Zoom", let d = DeepLinkLibrary.detect(link.url.absoluteString), !d.appPath.isEmpty, let u = URL(string: d.url) {
            NSWorkspace.shared.open(u)
        } else {
            NSWorkspace.shared.open(link.url)
        }
    }

    /// For the "Join Next Meeting" step. Returns an error message, or nil.
    func joinNext() -> String? {
        if !settings.enabled { return "Turn on “Next meeting” in Switchboard’s settings first." }
        if !MeetingService.hasAccess { return "Switchboard has no access to your calendars." }
        guard let m = joinable else { return "No upcoming meeting with a call link." }
        join(m)
        return nil
    }

    // MARK: Menu bar item

    private func updateItem() {
        guard settings.enabled, let m = featured else {
            if let i = item { NSStatusBar.system.removeStatusItem(i); item = nil }
            return
        }
        if item == nil {
            let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            i.autosaveName = "switchboard.meeting"
            i.button?.target = self
            i.button?.action = #selector(clicked(_:))
            i.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            i.button?.imagePosition = .imageLeading
            item = i
        }
        item?.button?.image = SymbolImage.make(m.link == nil ? "calendar" : "video.fill")
        item?.button?.title = " " + MeetingLogic.barTitle(m, now: Date(), maxLength: settings.maxTitleLength)
        let joins = settings.clickJoins && MeetingLogic.isJoinable(m, now: Date())
        item?.button?.toolTip = m.title + (joins ? "\nClick to join. Right-click for the menu." : "")
    }

    @objc private func clicked(_ sender: Any?) {
        let e = NSApp.currentEvent
        let wantsMenu = e?.type == .rightMouseUp || (e?.modifierFlags.intersection([.option, .control]).isEmpty == false)
        if !wantsMenu, settings.clickJoins, let m = featured, MeetingLogic.isJoinable(m, now: Date()) {
            join(m)
            return
        }
        let menu = NSMenu(title: "Meetings")
        menu.autoenablesItems = false
        buildMenu(menu)
        item?.menu = menu
        item?.button?.performClick(nil)
        item?.menu = nil
    }

    private func buildMenu(_ menu: NSMenu) {
        let time = DateFormatter()
        time.timeStyle = .short
        time.dateStyle = .none
        if let m = featured {
            menu.addItem(NSMenuItem.sectionHeader(title: m.title))
            let info = NSMenuItem(title: "\(time.string(from: m.start)) – \(time.string(from: m.end))" + (m.calendarTitle.isEmpty ? "" : "  ·  \(m.calendarTitle)"), action: nil, keyEquivalent: "")
            info.isEnabled = false
            menu.addItem(info)
            if let link = m.link {
                menu.addItem(entry("Join with \(link.provider)", "video", #selector(joinItem(_:)), m.id))
                menu.addItem(entry("Copy Meeting Link", "doc.on.doc", #selector(copyLink(_:)), m.id))
            }
        }
        let others = meetings.filter { $0.id != featured?.id }.prefix(8)
        if !others.isEmpty {
            menu.addItem(NSMenuItem.sectionHeader(title: "Coming Up"))
            for m in others {
                let i = entry("\(time.string(from: m.start))  \(ClipboardRules.preview(m.title, limit: 50))", m.link == nil ? "calendar" : "video", #selector(joinItem(_:)), m.id)
                i.isEnabled = m.link != nil
                i.toolTip = m.link == nil ? "No call link in this event" : "Join with \(m.link?.provider ?? "")"
                menu.addItem(i)
            }
        }
        menu.addItem(.separator())
        menu.addItem(entry("Open Calendar", "calendar", #selector(openCalendar(_:)), ""))
        menu.addItem(entry("Meeting Settings…", "gearshape", #selector(openSettings(_:)), ""))
    }

    private func entry(_ title: String, _ symbol: String, _ action: Selector, _ id: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        i.image = SymbolImage.make(symbol)
        i.representedObject = id
        return i
    }

    private func meeting(_ sender: NSMenuItem) -> MeetingInfo? {
        meetings.first(where: { $0.id == sender.representedObject as? String })
    }

    @objc private func joinItem(_ sender: NSMenuItem) { if let m = meeting(sender) { join(m) } }
    @objc private func copyLink(_ sender: NSMenuItem) { if let l = meeting(sender)?.link { KeySender.copy(l.url.absoluteString) } }
    @objc private func openCalendar(_ sender: Any?) {
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
    }
    @objc private func openSettings(_ sender: Any?) {
        EditorWindowController.shared.state.selection = .meetings
        EditorWindowController.shared.show(selecting: nil)
    }
}
