import AppKit
import ScreenCaptureKit

/// Takes single-frame snapshots of individual windows with ScreenCaptureKit.
/// Images live only in memory; nothing is written to disk.
@MainActor
final class SnapshotCapturer {
    private var windows: [CGWindowID: SCWindow] = [:]
    /// v1.1: displays and Vanish's own windows from the last refresh (for background captures).
    private(set) var displays: [SCDisplay] = []
    private(set) var ownWindows: [SCWindow] = []
    private var refreshing = false
    private var waiters: [() -> Void] = []
    private var lastRefresh = Date.distantPast

    /// Longest side of a snapshot in pixels (memory cap).
    var maxPixelDimension: CGFloat = 2200

    func refresh(_ done: @escaping @MainActor () -> Void) {
        waiters.append(done)
        if refreshing { return }
        refreshing = true
        SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: true) { content, _ in
            let list = content?.windows ?? []
            let screens = content?.displays ?? []
            let ownPID = ProcessInfo.processInfo.processIdentifier
            mainAsync { [weak self] in
                guard let self = self else { return }
                var map: [CGWindowID: SCWindow] = [:]
                var own: [SCWindow] = []
                for window in list {
                    map[window.windowID] = window
                    if window.owningApplication?.processID == ownPID {
                        own.append(window)
                    }
                }
                self.windows = map
                self.displays = screens
                self.ownWindows = own
                self.lastRefresh = Date()
                self.refreshing = false
                let pending = self.waiters
                self.waiters.removeAll()
                for waiter in pending {
                    waiter()
                }
            }
        }
    }

    func capture(windowID: CGWindowID, pointSize: CGSize, scale: CGFloat,
                 completion: @escaping @MainActor (CGImage?) -> Void) {
        guard windowID != 0, pointSize.width >= 2, pointSize.height >= 2 else {
            completion(nil)
            return
        }
        if let window = windows[windowID] {
            shoot(window, pointSize: pointSize, scale: scale, completion: completion)
            return
        }
        refresh { [weak self] in
            guard let self = self, let window = self.windows[windowID] else {
                completion(nil)
                return
            }
            self.shoot(window, pointSize: pointSize, scale: scale, completion: completion)
        }
    }

    /// v1.1 (open animations): a fresh picture of a just-created window plus what is behind
    /// it (`backgroundRect`, AX/global top-left points), captured from the display with that
    /// window and Vanish's own overlays excluded. Always refreshes the window list first,
    /// because a brand-new window is never in the cache.
    func captureForAppear(windowID: CGWindowID, frame: CGRect, backgroundRect: CGRect, scale: CGFloat,
                          completion: @escaping @MainActor (CGImage?, CGImage?, CGRect) -> Void) {
        refresh { [weak self] in
            guard let self = self, let window = self.windows[windowID] else {
                completion(nil, nil, .null)
                return
            }
            var front: CGImage?
            var back: CGImage?
            var backRect = CGRect.null
            var remaining = 2
            let finish: @MainActor () -> Void = {
                remaining -= 1
                if remaining == 0 {
                    completion(front, back, backRect)
                }
            }
            self.shoot(window, pointSize: frame.size, scale: scale) { image in
                front = image
                finish()
            }
            self.shootBackground(excluding: window, rect: backgroundRect, scale: scale) { image, rect in
                back = image
                backRect = rect
                finish()
            }
        }
    }

    private func shootBackground(excluding window: SCWindow, rect: CGRect, scale: CGFloat,
                                 completion: @escaping @MainActor (CGImage?, CGRect) -> Void) {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard let display = displays.first(where: { $0.frame.contains(center) }) else {
            completion(nil, .null)
            return
        }
        let clipped = rect.intersection(display.frame)
        guard !clipped.isNull, clipped.width >= 2, clipped.height >= 2 else {
            completion(nil, .null)
            return
        }
        let filter = SCContentFilter(display: display, excludingWindows: [window] + ownWindows)
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: clipped.minX - display.frame.minX, y: clipped.minY - display.frame.minY,
                                   width: clipped.width, height: clipped.height)
        var pixelWidth = clipped.width * scale
        var pixelHeight = clipped.height * scale
        let longest = max(pixelWidth, pixelHeight)
        if longest > maxPixelDimension {
            let factor = maxPixelDimension / longest
            pixelWidth *= factor
            pixelHeight *= factor
        }
        config.width = max(1, Int(pixelWidth.rounded()))
        config.height = max(1, Int(pixelHeight.rounded()))
        config.showsCursor = false
        SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { image, _ in
            mainAsync {
                completion(image, clipped)
            }
        }
    }

    private func shoot(_ window: SCWindow, pointSize: CGSize, scale: CGFloat,
                       completion: @escaping @MainActor (CGImage?) -> Void) {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        var pixelWidth = pointSize.width * scale
        var pixelHeight = pointSize.height * scale
        let longest = max(pixelWidth, pixelHeight)
        if longest > maxPixelDimension {
            let factor = maxPixelDimension / longest
            pixelWidth *= factor
            pixelHeight *= factor
        }
        config.width = max(1, Int(pixelWidth.rounded()))
        config.height = max(1, Int(pixelHeight.rounded()))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { image, _ in
            mainAsync {
                completion(image)
            }
        }
    }
}
