import AppKit
import SwiftUI
import UserNotifications

/// Publishes the current time once a second for clock-like widgets.
@MainActor
final class Ticker: ObservableObject {
    static let shared = Ticker()
    @Published private(set) var now = Date()
    private var timer: Timer?

    private init() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.now = Date()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}

enum WidgetStyle {
    static func gradient(for kind: WidgetKind) -> LinearGradient {
        let colors: [Color]
        switch kind.category {
        case "Time & Planning":
            colors = [Color(red: 0.25, green: 0.42, blue: 0.95), Color(red: 0.16, green: 0.26, blue: 0.72)]
        case "Mac Controls":
            colors = [Color(red: 0.22, green: 0.24, blue: 0.30), Color(red: 0.12, green: 0.13, blue: 0.17)]
        case "Focus & Health":
            colors = [Color(red: 0.82, green: 0.29, blue: 0.26), Color(red: 0.66, green: 0.18, blue: 0.24)]
        case "Files & Clipboard":
            colors = [Color(red: 0.08, green: 0.49, blue: 0.47), Color(red: 0.05, green: 0.35, blue: 0.38)]
        case "Developer":
            colors = [Color(red: 0.76, green: 0.37, blue: 0.06), Color(red: 0.60, green: 0.25, blue: 0.05)]
        default:
            colors = [Color(red: 0.54, green: 0.32, blue: 0.88), Color(red: 0.42, green: 0.22, blue: 0.78)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Rounded "squircle" background shared by all widget tiles.
struct WidgetChrome<Content: View>: View {
    let kind: WidgetKind
    let content: Content

    init(kind: WidgetKind, @ViewBuilder content: () -> Content) {
        self.kind = kind
        self.content = content()
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(WidgetStyle.gradient(for: kind))
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
            content
                .foregroundStyle(.white)
                .padding(5)
        }
        .padding(1)
    }
}

/// Standard header for widget popovers.
struct WidgetHeader<Trailing: View>: View {
    let kind: WidgetKind
    let trailing: Trailing

    init(kind: WidgetKind, @ViewBuilder trailing: () -> Trailing) {
        self.kind = kind
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 8) {
            GlyphWell(kind: kind, tint: kind.accent, side: 24)
            Text(kind.title).font(.headline)
            Spacer()
            trailing
        }
    }
}

extension WidgetHeader where Trailing == EmptyView {
    init(kind: WidgetKind) {
        self.init(kind: kind) { EmptyView() }
    }
}

/// Simple horizontal meter.
struct MeterBar: View {
    let value: Double
    var tint: Color = .accentColor
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(tint).frame(width: max(0, min(1, value)) * geo.size.width)
            }
        }
        .frame(height: height)
    }
}

/// Circular progress ring.
struct RingView: View {
    let progress: Double
    var lineWidth: CGFloat = 4
    var tint: Color = .white

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

enum Notifier {
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// `task` is the agent task it is about: a click opens that one.
    static func post(title: String, body: String, sound: Bool = true, task: UUID? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if sound { content.sound = .default }
        if let task = task { content.userInfo = ["task": task.uuidString] }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }
}

/// Clicks on LagoonDock's own notifications. Without this macOS treats a click like opening the
/// app again, which brings up Settings.
final class NoticeClicks: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NoticeClicks()
    @MainActor private static var last = Date.distantPast
    /// The app is only being opened because a notification was clicked.
    @MainActor static var isRecent: Bool { last.timeIntervalSinceNow > -2 }

    func start() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        UNUserNotificationCenter.current().delegate = self
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let task = (response.notification.request.content.userInfo["task"] as? String).flatMap { UUID(uuidString: $0) }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { NoticeClicks.clicked(task) }
            completionHandler()
        }
    }

    /// An agent's notification opens the Agents panel at its task. The others have said it all.
    @MainActor static func clicked(_ task: UUID?) {
        last = Date()
        if let task = task {
            AgentCenter.shared.open = task
            _ = DockManager.shared.openWidget(.agents)
        } else {
            NSApp.deactivate()
        }
    }
}

/// Copies a string to the clipboard and remembers that LagoonDock did it.
@MainActor
enum Clipboard {
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ClipboardStore.shared.ignoreNextChange()
    }
}
