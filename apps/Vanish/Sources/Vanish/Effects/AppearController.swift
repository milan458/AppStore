import AppKit
import QuartzCore

/// v1.1 open animations.
///
/// The real window is never hidden or moved. When a new window appears, Vanish captures it
/// and, in the same moment, what is behind it (from the display, with that window and Vanish's
/// own overlays excluded). It then briefly covers the window's area with that background and
/// plays an appear effect of the snapshot on top, fading the cover out at the end so the real
/// window (identical by then) takes over. If the background capture fails it plays a lighter
/// glow-only variant without a cover.
@MainActor
final class AppearController {
    static let shared = AppearController()

    private var recentByPID: [pid_t: [Date]] = [:]
    private var inFlight = 0

    /// Starts an open animation for a window that was just created.
    func windowAppeared(_ record: WindowRecord, effect: OpenEffect, duration: Double, preferMetal: Bool,
                        capturer: SnapshotCapturer, allowDialogs: Bool) {
        // Apps restoring a stack of windows at launch: animate at most two per second per app.
        let now = Date()
        var recent = (recentByPID[record.pid] ?? []).filter { now.timeIntervalSince($0) < 1.0 }
        guard recent.count < 2, inFlight < 3 else { return }
        recent.append(now)
        recentByPID[record.pid] = recent
        if recentByPID.count > 64 {
            recentByPID = recentByPID.filter { !$0.value.isEmpty && now.timeIntervalSince($0.value.last ?? now) < 5 }
        }
        inFlight += 1
        // Give the app a moment to draw its first frame before capturing it.
        mainAfter(0.12) { [weak self] in
            self?.attempt(record, effect: effect, duration: duration, preferMetal: preferMetal,
                          capturer: capturer, allowDialogs: allowDialogs, started: now, tries: 0)
        }
    }

    private func attempt(_ record: WindowRecord, effect: OpenEffect, duration: Double, preferMetal: Bool,
                         capturer: SnapshotCapturer, allowDialogs: Bool, started: Date, tries: Int) {
        guard let frame = AX.frame(record.element),
              frame.width >= 120, frame.height >= 80,
              !(AX.bool(record.element, kAXMinimizedAttribute) ?? false) else {
            inFlight -= 1
            return
        }
        let subrole = AX.string(record.element, kAXSubroleAttribute) ?? record.subrole
        guard allowDialogs || subrole == kAXStandardWindowSubrole else {
            inFlight -= 1
            return
        }
        if record.windowID == 0 {
            record.windowID = AX.windowID(record.element)
        }
        guard record.windowID != 0, CGPreflightScreenCaptureAccess() else {
            inFlight -= 1
            return
        }
        let cocoa = ScreenGeometry.cocoaRect(fromAX: frame)
        guard let screen = ScreenGeometry.screen(for: cocoa) else {
            inFlight -= 1
            return
        }
        let scale = screen.backingScaleFactor
        let background = frame.insetBy(dx: -40, dy: -40)
        capturer.captureForAppear(windowID: record.windowID, frame: frame, backgroundRect: background,
                                  scale: scale) { [weak self] image, back, backRect in
            guard let self = self else { return }
            guard let image = image else {
                // Not on screen yet: retry a few times, but never start late.
                if tries < 3 && Date().timeIntervalSince(started) < 0.8 {
                    mainAfter(0.08) {
                        self.attempt(record, effect: effect, duration: duration, preferMetal: preferMetal,
                                     capturer: capturer, allowDialogs: allowDialogs, started: started, tries: tries + 1)
                    }
                } else {
                    self.inFlight -= 1
                }
                return
            }
            self.inFlight -= 1
            // Too late (the user has been looking at the window for a while), or the window
            // moved/resized while we were capturing: skip rather than draw a stale picture.
            guard Date().timeIntervalSince(started) < 1.2 else { return }
            guard let now = AX.frame(record.element),
                  abs(now.minX - frame.minX) < 3, abs(now.minY - frame.minY) < 3,
                  abs(now.width - frame.width) < 3, abs(now.height - frame.height) < 3 else { return }
            record.snapshot = image
            record.snapshotDate = Date()
            OverlayController.shared.playAppear(effect.resolve(), image: image, frameAX: frame,
                                                background: back, backgroundAX: backRect,
                                                duration: duration, preferMetal: preferMetal)
        }
    }
}

extension OverlayController {
    /// Plays an open animation over a window that is already on screen (see `AppearController`).
    /// `standalone`: there is no real window underneath (settings preview), so the effect is
    /// drawn as if covered and the result is held for `holdAfter` seconds, then faded out.
    func playAppear(_ effect: OpenEffect, image: CGImage, frameAX: CGRect, background: CGImage?, backgroundAX: CGRect,
                    duration: Double, preferMetal: Bool, standalone: Bool = false, holdAfter: Double = 0) {
        let frame = ScreenGeometry.cocoaRect(fromAX: frameAX)
        guard let screen = ScreenGeometry.screen(for: frame) else { return }
        let screenFrame = screen.frame
        guard let panel = makeOverlayPanel(screenFrame) else { return }
        let view = panel.contentView ?? NSView()
        let host = NSView(frame: view.bounds)
        host.wantsLayer = true
        view.addSubview(host)
        let canvas = CALayer()
        canvas.frame = host.bounds
        canvas.isGeometryFlipped = true
        canvas.contentsScale = screen.backingScaleFactor
        host.layer?.addSublayer(canvas)

        func local(_ ax: CGRect) -> CGRect {
            let cocoa = ScreenGeometry.cocoaRect(fromAX: ax)
            return CGRect(x: cocoa.minX - screenFrame.minX, y: screenFrame.maxY - cocoa.maxY,
                          width: cocoa.width, height: cocoa.height)
        }
        let rect = local(frameAX)
        let d = max(0.3, duration)

        // Cover: the desktop behind the window, so the window seems not to be there yet.
        let cover = CALayer()
        var hasCover = false
        if let back = background, !backgroundAX.isNull {
            cover.frame = local(backgroundAX)
            cover.contents = back
            hasCover = true
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if hasCover {
            canvas.addSublayer(cover)
        }
        CATransaction.commit()
        panel.orderFrontRegardless()
        registerActive(panel)
        let now = CACurrentMediaTime() + 0.01

        let covered = hasCover || standalone
        var total = d
        var metalView: MetalEffectView?
        if effect == .materialise, covered, preferMetal, MetalRenderer.shared.isReady,
           let mv = MetalRenderer.makeView(.materialise, image: image, rect: rect, bounds: view.bounds,
                                           duration: d, scale: screen.backingScaleFactor) {
            view.addSubview(mv)
            mv.begin(at: CACurrentMediaTime())
            metalView = mv
            total = MetalRenderer.totalDuration(.materialise, duration: d)
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            total = AppearRenderer.run(effect, canvas: canvas, image: image, rect: rect, duration: d,
                                       now: now, scale: screen.backingScaleFactor, covered: covered)
            CATransaction.commit()
        }
        if hasCover {
            // Reveal the real window (and its shadow) in the last part of the effect.
            let fade = EffectRenderer.basic("opacity", from: 1, to: 0, begin: now + total * 0.7,
                                            duration: total * 0.3, timing: .easeOut)
            cover.add(fade, forKey: "reveal")
        }
        if holdAfter > 0 {
            mainAfter(min(max(total, 0.2), 4) + holdAfter) {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.25
                    panel.animator().alphaValue = 0
                }
            }
        }
        let teardown = holdAfter > 0 ? holdAfter + 0.3 : 0
        mainAfter(min(max(total, 0.2), 4) + 0.05 + teardown) {
            metalView?.stop()
            metalView?.removeFromSuperview()
            panel.orderOut(nil)
            panel.contentView = nil
            OverlayController.shared.unregisterActive(panel)
        }
    }
}

/// Core Animation open effects. Canvas conventions as in `EffectRenderer`.
enum AppearRenderer {
    static func run(_ effect: OpenEffect, canvas: CALayer, image: CGImage, rect: CGRect, duration: Double,
                    now: CFTimeInterval, scale: CGFloat, covered: Bool) -> Double {
        let layer = CALayer()
        layer.frame = rect
        layer.contents = image
        canvas.addSublayer(layer)
        let e = EffectRenderer.self

        if !covered {
            // No background cover: the window is already visible underneath, so just add a
            // soft glow that fades off it.
            let glow = CALayer()
            glow.frame = rect.insetBy(dx: -6, dy: -6)
            glow.cornerRadius = 14
            glow.backgroundColor = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
            glow.opacity = 0
            canvas.addSublayer(glow)
            layer.opacity = 0
            let d = min(0.45, duration * 0.6)
            glow.add(e.keyframes("opacity", values: [0.55, 0.25, 0], times: [0, 0.4, 1], begin: now, duration: d), forKey: "glow")
            return d + 0.05
        }

        switch effect {
        case .fadeScale, .random:
            let d = max(0.25, duration * 0.45)
            layer.add(e.group([e.keyframes("transform.scale", values: [0.9, 1.012, 1], times: [0, 0.7, 1], duration: d,
                                           timing: .easeOut),
                               e.basic("opacity", from: 0, to: 1, begin: 0, duration: d * 0.6, timing: .easeOut)],
                              begin: now, duration: d), forKey: "appear")
            return d + 0.05
        case .unfold:
            let d = max(0.3, duration * 0.55)
            let times: [NSNumber] = [0, 0.35, 0.8, 1]
            let sy = e.keyframes("transform.scale.y", values: [0.01, 0.01, 1.03, 1], times: times, duration: d)
            let sx = e.keyframes("transform.scale.x", values: [0.05, 1, 1, 1], times: times, duration: d)
            sx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(e.group([sy, sx, e.basic("opacity", from: 0.6, to: 1, begin: 0, duration: d * 0.3, timing: .easeOut)],
                              begin: now, duration: d), forKey: "unfold")
            let flash = CALayer()
            flash.frame = layer.bounds
            flash.backgroundColor = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
            flash.opacity = 0
            layer.addSublayer(flash)
            flash.add(e.keyframes("opacity", values: [1, 1, 0.6, 0], times: [0, 0.35, 0.6, 1], begin: now, duration: d),
                      forKey: "flash")
            return d + 0.05
        case .materialise:
            return materialiseCA(layer: layer, canvas: canvas, image: image, rect: rect, duration: duration, now: now)
        }
    }

    /// Tiles fly in from scattered positions and settle into the window.
    static func materialiseCA(layer: CALayer, canvas: CALayer, image: CGImage, rect: CGRect,
                              duration: Double, now: CFTimeInterval) -> Double {
        layer.removeFromSuperlayer()
        let e = EffectRenderer.self
        let d = max(0.35, duration * 0.8)
        let area = max(rect.width * rect.height, 1)
        let tile = max(10, (area / 900).squareRoot().rounded(.up))
        let cols = Int((rect.width / tile).rounded(.up))
        let rows = Int((rect.height / tile).rounded(.up))
        let life = d * 0.6
        var longest = 0.0
        for row in 0..<rows {
            for col in 0..<cols {
                let cell = CGRect(x: rect.minX + CGFloat(col) * tile, y: rect.minY + CGFloat(row) * tile,
                                  width: tile, height: tile).intersection(rect)
                if cell.isNull || cell.width < 1 || cell.height < 1 { continue }
                guard let piece = EffectRenderer.cropImage(image, covering: rect, cell) else { continue }
                let tileLayer = CALayer()
                tileLayer.frame = cell
                tileLayer.contents = piece
                canvas.addSublayer(tileLayer)
                let nx = Double((cell.midX - rect.minX) / max(rect.width, 1))
                let delay = nx * d * 0.3 + e.randD(0, d * 0.1)
                let p1 = CGPoint(x: cell.midX, y: cell.midY)
                let p0 = CGPoint(x: p1.x + e.rand(-160, 160), y: p1.y + e.rand(-130, 130))
                let move = e.basic("position", from: e.point(p0), to: e.point(p1), begin: 0, duration: life, timing: .easeOut)
                let grow = e.basic("transform.scale", from: 0.2, to: 1, begin: 0, duration: life, timing: .easeOut)
                let show = e.basic("opacity", from: 0, to: 1, begin: 0, duration: life * 0.7, timing: .easeOut)
                tileLayer.add(e.group([move, grow, show], begin: now + delay, duration: life), forKey: "in")
                longest = max(longest, delay + life)
            }
        }
        return longest + 0.05
    }
}
