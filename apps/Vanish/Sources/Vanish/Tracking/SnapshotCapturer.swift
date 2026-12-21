import AppKit
import ScreenCaptureKit

/// Takes single-frame snapshots of individual windows with ScreenCaptureKit.
/// Images live only in memory; nothing is written to disk.
@MainActor
final class SnapshotCapturer {
    private var windows: [CGWindowID: SCWindow] = [:]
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
            mainAsync { [weak self] in
                guard let self = self else { return }
                var map: [CGWindowID: SCWindow] = [:]
                for window in list {
                    map[window.windowID] = window
                }
                self.windows = map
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
