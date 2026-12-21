import AppKit
import SwiftUI

/// Plays an effect on a sample window. Needs no permissions, so it works
/// during onboarding and as the "Animation Library" preview.
@MainActor
final class PreviewController {
    static let shared = PreviewController()

    private var window: NSWindow?
    private var busy = false

    func play(_ kind: EffectKind, settings: VanishSettings) {
        guard !busy else { return }
        busy = true
        let size = CGSize(width: 520, height: 360)
        let renderer = ImageRenderer(content: PreviewSampleView().frame(width: size.width, height: size.height))
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        guard let image = renderer.cgImage else {
            busy = false
            return
        }
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = CGRect(x: visible.midX - size.width / 2 + 160,
                           y: visible.midY - size.height / 2 + 40,
                           width: size.width, height: size.height)

        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        let imageView = NSImageView(frame: NSRect(origin: .zero, size: size))
        imageView.image = NSImage(cgImage: image, size: size)
        imageView.imageScaling = .scaleAxesIndependently
        panel.contentView = imageView
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        window = panel
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = 1
        }

        mainAfter(0.65) { [weak self] in
            guard let self = self else { return }
            panel.orderOut(nil)
            self.window = nil
            let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && settings.reduceMotion != .ignore
            let style: RenderStyle = reduce ? .gentleFade : .effect(kind)
            var target: CGPoint? = nil
            if kind.needsDockTarget {
                target = DockLocator.target(forPID: 0, minimize: true) ?? DockLocator.fallback(for: frame)
            }
            OverlayController.shared.play(style, image: image, frame: frame, target: target, duration: settings.duration,
                                          preferMetal: settings.useMetal)
            if settings.soundEnabled && !reduce {
                SoundEngine.shared.play(kind, duration: settings.duration, volume: settings.volume)
            }
            mainAfter(0.4) { [weak self] in
                self?.busy = false
            }
        }
    }
}

extension PreviewController {
    /// v1.1: previews an open animation: the sample window appears with `effect`, stays a
    /// moment, then fades away.
    func playOpen(_ effect: OpenEffect, settings: VanishSettings) {
        let size = CGSize(width: 520, height: 360)
        let renderer = ImageRenderer(content: PreviewSampleView().frame(width: size.width, height: size.height))
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        guard let image = renderer.cgImage else { return }
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let cocoa = CGRect(x: visible.midX - size.width / 2 + 160, y: visible.midY - size.height / 2 + 40,
                           width: size.width, height: size.height)
        let axFrame = CGRect(x: cocoa.minX, y: ScreenGeometry.primaryMaxY - cocoa.maxY,
                             width: cocoa.width, height: cocoa.height)
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && settings.reduceMotion != .ignore
        OverlayController.shared.playAppear(reduce ? .fadeScale : effect.resolve(), image: image, frameAX: axFrame,
                                            background: nil, backgroundAX: .null, duration: settings.duration,
                                            preferMetal: settings.useMetal, standalone: true, holdAfter: 0.7)
    }
}

/// A self-drawn fake window used for previews.
struct PreviewSampleView: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(Color(red: 1, green: 0.37, blue: 0.34)).frame(width: 12, height: 12)
                Circle().fill(Color(red: 1, green: 0.74, blue: 0.18)).frame(width: 12, height: 12)
                Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25)).frame(width: 12, height: 12)
                Spacer()
                Text("Preview.txt")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(white: 0.3))
                Spacer()
                Color.clear.frame(width: 52, height: 12)
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(Color(white: 0.93))

            VStack(alignment: .leading, spacing: 14) {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(colors: [Color(red: 0.42, green: 0.36, blue: 0.95),
                                            Color(red: 0.95, green: 0.4, blue: 0.55),
                                            Color(red: 1.0, green: 0.72, blue: 0.35)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Now you see it…")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                        Text("Close this window to make it vanish.")
                            .font(.system(size: 13, weight: .medium))
                            .opacity(0.9)
                    }
                    .foregroundColor(.white)
                    .padding(18)
                }
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                ForEach(0..<5, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color(white: 0.86))
                        .frame(width: index % 3 == 2 ? 220 : 440, height: 10)
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.white)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.black.opacity(0.12), lineWidth: 1)
        )
    }
}
