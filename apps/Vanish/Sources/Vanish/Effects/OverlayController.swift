import AppKit
import QuartzCore

/// Borderless, transparent, click-through, non-activating panel that hosts one effect.
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class OverlayController {
    static let shared = OverlayController()

    private var active: [NSPanel] = []

    var activeCount: Int { active.count }

    /// Plays `style` for an image occupying `frame` (Cocoa global coordinates).
    /// `target` (Cocoa global) is where the genie effect pours into.
    func play(_ style: RenderStyle, image: CGImage, frame: CGRect, target: CGPoint?, duration: Double) {
        guard frame.width >= 4, frame.height >= 4 else { return }
        guard let screen = ScreenGeometry.screen(for: frame) else { return }
        let screenFrame = screen.frame
        let panel = OverlayPanel(contentRect: screenFrame,
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered,
                                 defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.setFrame(screenFrame, display: false)

        let view = NSView(frame: NSRect(origin: .zero, size: screenFrame.size))
        view.wantsLayer = true
        panel.contentView = view

        let canvas = CALayer()
        canvas.frame = view.bounds
        canvas.isGeometryFlipped = true
        canvas.contentsScale = screen.backingScaleFactor
        view.layer?.addSublayer(canvas)

        let local = CGRect(x: frame.minX - screenFrame.minX,
                           y: screenFrame.maxY - frame.maxY,
                           width: frame.width,
                           height: frame.height)
        var localTarget = CGPoint(x: local.midX, y: view.bounds.maxY + 20)
        if let target = target {
            // v1.1: the overlay only covers the window's screen. If the Dock (target) is on
            // another display, pour into the bottom centre of this one instead of flying off.
            if screenFrame.insetBy(dx: -2, dy: -2).contains(target) {
                localTarget = CGPoint(x: target.x - screenFrame.minX, y: screenFrame.maxY - target.y)
            } else {
                localTarget = CGPoint(x: local.midX, y: view.bounds.maxY - 8)
            }
        }
        // Put the still image up immediately so there is no gap while the
        // (possibly thousands of) effect layers are built on the next turn.
        let cover = CALayer()
        cover.frame = local
        cover.contents = image
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        canvas.addSublayer(cover)
        CATransaction.commit()
        panel.orderFrontRegardless()
        active.append(panel)
        let scale = screen.backingScaleFactor
        let bounds = view.bounds

        mainAsync {
            let context = EffectContext(canvas: canvas,
                                        image: image,
                                        rect: local,
                                        duration: duration,
                                        target: localTarget,
                                        scale: scale,
                                        bounds: bounds,
                                        now: CACurrentMediaTime() + 0.01)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let total = EffectRenderer.run(style, context)
            cover.removeFromSuperlayer()
            CATransaction.commit()
            mainAfter(min(max(total, 0.2), 6) + 0.1) {
                panel.orderOut(nil)
                panel.contentView = nil
                OverlayController.shared.active.removeAll { $0 === panel }
            }
        }
    }
}
