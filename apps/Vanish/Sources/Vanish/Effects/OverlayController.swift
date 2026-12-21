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
    func play(_ style: RenderStyle, image: CGImage, frame: CGRect, target: CGPoint?, duration: Double,
              preferMetal: Bool = true) {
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

        // v1.1: a plain container with two siblings, the Core Animation canvas host and (for
        // GPU effects) an MTKView on top, so their stacking order is well defined.
        let view = NSView(frame: NSRect(origin: .zero, size: screenFrame.size))
        view.wantsLayer = true
        panel.contentView = view
        let host = NSView(frame: view.bounds)
        host.wantsLayer = true
        view.addSubview(host)

        let canvas = CALayer()
        canvas.frame = host.bounds
        canvas.isGeometryFlipped = true
        canvas.contentsScale = screen.backingScaleFactor
        host.layer?.addSublayer(canvas)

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

        if preferMetal, let effect = OverlayController.metalEffect(for: style), MetalRenderer.shared.isReady,
           let metalView = MetalRenderer.makeView(effect, image: image, rect: local, bounds: view.bounds,
                                                  duration: duration, scale: scale) {
            view.addSubview(metalView)
            metalView.onFirstFrame = {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                cover.removeFromSuperlayer()
                CATransaction.commit()
            }
            metalView.begin(at: CACurrentMediaTime())
            let total = MetalRenderer.totalDuration(effect, duration: duration)
            mainAfter(min(max(total, 0.2), 6) + 0.15) {
                metalView.stop()
                metalView.removeFromSuperview()
                panel.orderOut(nil)
                panel.contentView = nil
                OverlayController.shared.active.removeAll { $0 === panel }
            }
            return
        }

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

    /// v1.1: a fresh transparent, click-through overlay panel covering `screenFrame`, with a
    /// plain container view (same settings as `play`). Used by open animations.
    func makeOverlayPanel(_ screenFrame: CGRect) -> OverlayPanel? {
        guard screenFrame.width >= 4, screenFrame.height >= 4 else { return nil }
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
        return panel
    }

    func registerActive(_ panel: NSPanel) {
        active.append(panel)
    }

    func unregisterActive(_ panel: NSPanel) {
        active.removeAll { $0 === panel }
    }

    /// The GPU version of a style, if there is one.
    static func metalEffect(for style: RenderStyle) -> MetalEffect? {
        switch style {
        case .effect(let kind):
            switch kind {
            case .dust: return .dust
            case .melt: return .melt
            default: return nil
            }
        default:
            return nil
        }
    }
}
