import AppKit
import QuartzCore
import SwiftUI

// v1.11 moving light: some surfaces drift. The picture is drawn once and slid by Core Animation,
// so LagoonDock itself does no work per frame, and the layers ask for a low frame rate.

extension LookFinish {
    var moves: Bool {
        switch self {
        case .water, .stars, .aurora, .rain, .reef, .clouds, .snow: return true
        case .plain, .sheen, .wood, .sand, .pebbles, .marble, .weave, .brushed, .grid, .chart, .shelf, .sleeve, .sky, .pixels: return false
        }
    }
}

/// Whether anything may move for its own sake: not in Low Power Mode, not with Reduce Motion.
@MainActor
final class MotionBudget: ObservableObject {
    static let shared = MotionBudget()
    @Published private(set) var allowed = true
    private var tokens: [NSObjectProtocol] = []

    private init() {
        refresh()
        let update: @Sendable (Notification) -> Void = { _ in
            DispatchQueue.main.async { MotionBudget.shared.refresh() }
        }
        tokens.append(NotificationCenter.default.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil,
                                                             queue: .main, using: update))
        tokens.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main, using: update))
    }

    func refresh() {
        let next = !HarborMotion.reduced && !ProcessInfo.processInfo.isLowPowerModeEnabled
        if next != allowed { allowed = next }
    }
}

/// A dock's surface: moving where the look, the dock and the Mac allow it, still otherwise.
struct DockFinish: View {
    let tone: DockTone
    let light: Bool
    let moving: Bool
    @ObservedObject private var budget = MotionBudget.shared

    var body: some View {
        if moving && tone.finish.moves && budget.allowed {
            MovingFinish(finish: tone.finish, accent: tone.accent)
                .opacity(tone.finish.strength(light: light))
                .background { if tone.finish == .reef { ReefBed(light: light) } }
        } else {
            LookFinishView(finish: tone.finish, accent: tone.accent, light: light)
        }
    }
}

struct MovingFinish: NSViewRepresentable {
    let finish: LookFinish
    let accent: String

    func makeNSView(context: Context) -> MovingFinishView {
        let view = MovingFinishView()
        view.show(finish, accent: accent)
        return view
    }

    func updateNSView(_ view: MovingFinishView, context: Context) {
        view.show(finish, accent: accent)
    }
}

final class MovingFinishView: NSView {
    /// One sheet of the repeated picture and how it travels.
    private struct Sheet {
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        var seconds: Double = 60
        var opacity: Float = 1
        var flipped = false
        /// Facing the other way, but still the right way up.
        var mirrored = false
        /// Fades in and out instead of travelling.
        var breathes = false
    }

    private final class SheetLayer: CALayer {
        let rows = CAReplicatorLayer()
        let columns = CAReplicatorLayer()
        let tile = CALayer()
    }

    private var shown = ""
    private var sheets: [(Sheet, SheetLayer)] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ finish: LookFinish, accent: String) {
        let key = finish.rawValue + accent
        guard key != shown else { return }
        shown = key
        sheets.forEach { $0.1.removeFromSuperlayer() }
        sheets = []
        guard let picture = FinishPictures.image(finish, accent: accent) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for sheet in MovingFinishView.plan(finish) {
            let made = SheetLayer()
            made.anchorPoint = .zero
            made.opacity = sheet.opacity
            made.tile.contents = picture
            made.tile.contentsGravity = .resize
            let w = CGFloat(FinishPictures.width), h = CGFloat(FinishPictures.height)
            // One spare picture on the left and above, for the sheet to slide in from.
            made.tile.frame = CGRect(x: -w, y: 0, width: w, height: h)
            if sheet.flipped { made.tile.transform = CATransform3DMakeScale(-1, -1, 1) }
            if sheet.mirrored { made.tile.transform = CATransform3DMakeScale(-1, 1, 1) }
            made.columns.instanceTransform = CATransform3DMakeTranslation(w, 0, 0)
            made.rows.instanceTransform = CATransform3DMakeTranslation(0, -h, 0)
            made.columns.addSublayer(made.tile)
            made.rows.addSublayer(made.columns)
            made.addSublayer(made.rows)
            layer?.addSublayer(made)
            sheets.append((sheet, made))
        }
        CATransaction.commit()
        place()
        start()
    }

    private static func plan(_ finish: LookFinish) -> [Sheet] {
        let w = CGFloat(FinishPictures.width), h = CGFloat(FinishPictures.height)
        switch finish {
        case .water:
            // Two nets of light crossing each other, as on the floor of a pool.
            return [Sheet(dx: w, dy: 0, seconds: 34, opacity: 0.72), Sheet(dx: -w, dy: -h, seconds: 47, opacity: 0.5, flipped: true)]
        case .stars:
            return [Sheet(dx: w, seconds: 420, opacity: 0.9), Sheet(seconds: 5.5, opacity: 0.75, flipped: true, breathes: true)]
        case .aurora:
            return [Sheet(dx: w, seconds: 52, opacity: 0.85), Sheet(dx: -w, seconds: 71, opacity: 0.6, flipped: true)]
        case .rain:
            return [Sheet(dy: -h, seconds: 2.6, opacity: 0.85), Sheet(dy: -h, seconds: 4.2, opacity: 0.5, flipped: true)]
        case .reef:
            return [Sheet(dx: w, seconds: 46), Sheet(dx: -w, seconds: 67, opacity: 0.6, mirrored: true)]
        case .clouds:
            return [Sheet(dx: w, seconds: 95, opacity: 0.9), Sheet(dx: w, seconds: 150, opacity: 0.45, mirrored: true)]
        case .snow:
            return [Sheet(dy: -h, seconds: 13, opacity: 0.95), Sheet(dy: -h, seconds: 21, opacity: 0.6, mirrored: true)]
        default:
            return []
        }
    }

    override func layout() {
        super.layout()
        place()
    }

    /// Hangs the sheets from the top edge and covers the bounds.
    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let across = Int(ceil(bounds.width / CGFloat(FinishPictures.width))) + 2
        let down = Int(ceil(bounds.height / CGFloat(FinishPictures.height))) + 2
        for (_, made) in sheets {
            made.position = CGPoint(x: 0, y: bounds.height)
            if made.columns.instanceCount != across { made.columns.instanceCount = across }
            if made.rows.instanceCount != down { made.rows.instanceCount = down }
        }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        restart()
        // Core Animation can drop what was added while the layers were still joining the window,
        // and the water then stood still. Adding it again once they have joined costs nothing.
        for wait in [0.1, 0.6] {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                MainActor.assumeIsolated { self?.restart() }
            }
        }
    }

    private func restart() {
        guard window != nil else { return }
        for (_, made) in sheets { made.rows.removeAnimation(forKey: "drift") }
        start()
    }

    private func start() {
        guard window != nil else { return }
        for (sheet, made) in sheets where made.rows.animation(forKey: "drift") == nil {
            let animation: CABasicAnimation
            if sheet.breathes {
                animation = CABasicAnimation(keyPath: "opacity")
                animation.fromValue = 1
                animation.toValue = 0.15
                animation.autoreverses = true
                animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            } else {
                animation = CABasicAnimation(keyPath: "transform.translation")
                // Always between one picture back and none, so an edge never shows.
                let from = CGSize(width: sheet.dx < 0 ? -sheet.dx : 0, height: 0)
                let to = CGSize(width: sheet.dx < 0 ? 0 : sheet.dx, height: sheet.dy)
                animation.fromValue = NSValue(size: from)
                animation.toValue = NSValue(size: to)
            }
            animation.duration = sheet.seconds
            animation.repeatCount = .infinity
            // Where it would be had it always been running, so starting again never shows as a jump.
            animation.timeOffset = CACurrentMediaTime().truncatingRemainder(dividingBy: sheet.seconds * (sheet.breathes ? 2 : 1))
            animation.isRemovedOnCompletion = false
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 30, preferred: 20)
            made.rows.add(animation, forKey: "drift")
        }
    }
}
