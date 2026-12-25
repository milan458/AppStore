import AppKit
import ApplicationServices
setbuf(stdout, nil)
func post(_ t: String, _ b: String) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-e", "display notification \"\(b)\" with title \"\(t)\" subtitle \"claude.ai\""]; try! p.run(); p.waitUntilExit() }
func s(_ e: AXUIElement, _ a: String) -> String { var v: CFTypeRef?; guard AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success, let v = v else { return "-" }; return "\(v)".prefix(160).description }
func dump(_ e: AXUIElement, _ d: Int) {
    var acts: CFArray?; AXUIElementCopyActionNames(e, &acts)
    print(String(repeating: "  ", count: d), s(e,"AXRole"), s(e,"AXSubrole"), "id=", s(e,"AXIdentifier"), "stack=", s(e,"AXStackingIdentifier"), "desc=", s(e,"AXDescription"), "title=", s(e,"AXTitle"), "value=", s(e,"AXValue"), (acts as? [String]) ?? [])
    var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, "AXChildren" as CFString, &v)
    if d < 12 { for c in (v as? [AXUIElement]) ?? [] { dump(c, d + 1) } }
}
print("trusted", AXIsProcessTrusted(), ProcessInfo.processInfo.operatingSystemVersionString)
post("Warm up", "First")
RunLoop.main.run(until: Date().addingTimeInterval(3))
for a in NSWorkspace.shared.runningApplications { print("APP", a.processIdentifier, a.bundleIdentifier ?? "-", a.localizedName ?? "-") }
let pg = Process(); pg.executableURL = URL(fileURLWithPath: "/bin/sh"); pg.arguments = ["-c", "ps ax | grep -i notif | grep -v grep"]; try! pg.run(); pg.waitUntilExit()
let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first
print("nc", nc?.processIdentifier ?? -1)
guard let pid = nc?.processIdentifier else { print("NO NC"); exit(1) }
let app = AXUIElementCreateApplication(pid)
var obs: AXObserver?
AXObserverCreate(pid, { _, e, n, _ in print("EVENT", n, Date().timeIntervalSince1970, s(e,"AXRole"), s(e,"AXSubrole"), s(e,"AXDescription")) }, &obs)
for n in ["AXWindowCreated", "AXCreated", "AXLayoutChanged", "AXUIElementDestroyed"] { print(n, AXObserverAddNotification(obs!, app, n as CFString, nil).rawValue) }
CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs!), .defaultMode)
for (t, b) in [("Fix the login test", "Claude finished the task"), ("Second chat", "Needs your permission")] {
    print("POST", Date().timeIntervalSince1970); post(t, b)
    RunLoop.main.run(until: Date().addingTimeInterval(2.5))
    dump(app, 0)
    let c = Process(); c.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); c.arguments = ["-x", "probe.png"]; try! c.run(); c.waitUntilExit()
}
RunLoop.main.run(until: Date().addingTimeInterval(6)); print("AFTER"); dump(app, 0)
// Also with Notification Center started by hand.
