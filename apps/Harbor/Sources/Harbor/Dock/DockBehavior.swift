import AppKit
import SwiftUI

// v1.2 dock behaviour: notch geometry, the notch-hang background, the macOS Dock swap,
// and real full-screen detection.

// MARK: - Notch geometry

extension NSScreen {
    /// The camera housing in AppKit screen coordinates, or nil on displays without one.
    var notchRect: NSRect? {
        let inset = safeAreaInsets.top
        guard inset > 0, let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea else { return nil }
        let width = frame.width - left.width - right.width
        guard width > 1 else { return nil }
        return NSRect(x: frame.minX + left.width, y: frame.maxY - inset, width: width, height: inset)
    }

    /// Height of the menu bar strip at the top of this screen (the notch height on notched displays).
    var menuBarHeight: CGFloat {
        let fromVisible = frame.maxY - visibleFrame.maxY
        let fromSafeArea = safeAreaInsets.top
        let height = max(fromVisible, fromSafeArea)
        return height > 1 ? height : 24
    }
}

// MARK: - Notch-hang background

/// A top dock hanging from the notch: square top with small inward "ears" like the notch's own,
/// solid black through the notch band so it reads as a wider camera housing, rounded at the bottom.
struct NotchHangBackground: View {
    let config: DockConfig
    let targeted: Bool
    /// Height of the notch band at the top of the dock.
    let hangInset: CGFloat
    /// v1.7: takes the colour of the widget panel it is one surface with.
    var joined = false
    /// Size of the inward curve at each top corner (drawn outside the band's width).
    static let ear: CGFloat = 8

    var body: some View {
        let ear = NotchHangBackground.ear
        let theme = HarborStore.shared.state.widgets.theme
        let radius = max(4, config.effectiveCornerRadius(theme))
        let shape = NotchHangShape(ear: ear, bottomRadius: radius)
        GeometryReader { geo in
            let bodyWidth = max(0, geo.size.width - ear * 2)
            ZStack(alignment: .topLeading) {
                // The configured background, below the notch band.
                Group {
                    switch config.drawsBar ? config.background : .invisible {
                    case .theme:
                        ZStack {
                            VisualEffectBlur(material: .hudWindow, cornerRadius: 0, light: theme.isLight)
                            HarborTheme.dockTint(theme)
                        }
                    case .glass:
                        ZStack {
                            VisualEffectBlur(material: .hudWindow, cornerRadius: 0, light: config.glassIsLight)
                            if config.glass == .tinted { Color(hex: config.tintHex).opacity(config.tintOpacity * 0.7) }
                        }
                    case .tinted:
                        ColorFill(hex: config.tintHex, hex2: config.tintHex2)
                            .overlay {
                                if let tone = config.surfaceTone, tone.finish != .plain {
                                    DockFinish(tone: tone, light: config.lightBackdrop ?? false, moving: config.movingLight)
                                }
                            }
                            .opacity(config.tintOpacity)
                    case .image:
                        PictureFill(path: config.imagePath, dim: config.imageDim)
                    case .invisible:
                        Color.black.opacity(0.001)
                    }
                }
                .overlay {
                    HarborTheme.panelBackground(theme)
                        .opacity(joined ? 1 : 0)
                        .animation(.easeOut(duration: 0.14), value: joined)
                }
                .frame(width: bodyWidth, height: geo.size.height)
                .offset(x: ear)
                // Solid black through the notch, fading into the background just below the notch line.
                VStack(spacing: 0) {
                    Color.black.frame(height: hangInset)
                    LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: min(10, max(0, geo.size.height - hangInset)))
                    Spacer(minLength: 0)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipShape(shape)
            .overlay {
                if targeted {
                    shape.stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                }
            }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(config.showShadow ? 0.3 : 0), radius: 8, y: 2)
    }
}

/// Square top edge with concave ears at both top corners, rounded bottom corners.
/// The rect includes the ears: the body spans `ear ... width - ear`.
struct NotchHangShape: Shape {
    var ear: CGFloat
    var bottomRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let e = min(ear, rect.width / 4, rect.height / 2)
        let left = rect.minX + e
        let right = rect.maxX - e
        let r = min(bottomRadius, (right - left) / 2, (rect.height - e) / 2)
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: left, y: rect.minY + e), control: CGPoint(x: left, y: rect.minY))
        p.addLine(to: CGPoint(x: left, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: left + r, y: rect.maxY), control: CGPoint(x: left, y: rect.maxY))
        p.addLine(to: CGPoint(x: right - r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: right, y: rect.maxY - r), control: CGPoint(x: right, y: rect.maxY))
        p.addLine(to: CGPoint(x: right, y: rect.minY + e))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: right, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Swap with the macOS Dock

/// Turns macOS Dock auto-hide on while any LagoonDock dock swaps with it, and puts the user's own
/// setting back when the last such dock goes away or LagoonDock quits. A flag in UserDefaults makes this
/// crash-safe: if LagoonDock dies while the swap is on, the next launch still knows the original value.
@MainActor
final class SystemDockSwap {
    static let shared = SystemDockSwap()

    private let activeKey = "v12.swap.active"
    private let previousKey = "v12.swap.previousAutohide"
    private(set) var isActive = false
    private var previousAutohide = false
    private var signalSources: [DispatchSourceSignal] = []

    // Cached macOS Dock preferences (reading CFPreferences 30 times a second would be wasteful).
    private var cachedAt = Date.distantPast
    private var cachedTileSize: CGFloat = 48
    private var cachedMagnified = false
    private var cachedOrientation = "bottom"

    /// Call once at launch, before docks are created.
    func recoverOnLaunch() {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: activeKey) {
            // LagoonDock quit without restoring (crash, force quit). Adopt the stored state; the first
            // dock sync either keeps the swap or restores the original auto-hide value.
            isActive = true
            previousAutohide = defaults.bool(forKey: previousKey)
            installSignalHandlers()
        }
    }

    /// Called whenever the set of docks changes.
    func update(wanted: Bool) {
        if wanted && !isActive {
            previousAutohide = SystemDock.autohide
            let defaults = UserDefaults.standard
            defaults.set(previousAutohide, forKey: previousKey)
            defaults.set(true, forKey: activeKey)
            defaults.synchronize()
            isActive = true
            installSignalHandlers()
            if !previousAutohide {
                SystemDock.setAutohide(true)
            }
        } else if !wanted && isActive {
            isActive = false
            if !previousAutohide && SystemDock.autohide {
                SystemDock.setAutohide(false)
            }
            clearFlag()
        }
    }

    /// Synchronous restore for app termination: the coalesced restart would never run after exit.
    func restoreForQuit() {
        guard isActive else { return }
        isActive = false
        if !previousAutohide && SystemDock.autohide {
            SystemDock.setValue("autohide", NSNumber(value: false))
            CFPreferencesAppSynchronize(SystemDock.domain)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            process.arguments = ["Dock"]
            try? process.run()
            process.waitUntilExit()
        }
        clearFlag()
    }

    private func clearFlag() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: activeKey)
        defaults.removeObject(forKey: previousKey)
        defaults.synchronize()
    }

    /// `kill` and logout send SIGTERM; route it through a normal quit so the Dock is restored.
    private func installSignalHandlers() {
        guard signalSources.isEmpty else { return }
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated {
                    NSApp.terminate(nil)
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private func refreshPrefs() {
        guard Date().timeIntervalSince(cachedAt) > 2 else { return }
        cachedAt = Date()
        cachedTileSize = CGFloat(SystemDock.tileSize)
        cachedMagnified = SystemDock.magnification
        cachedOrientation = SystemDock.orientation
    }

    /// True when the macOS Dock lives on the bottom edge (swap only makes sense there).
    var systemDockIsAtBottom: Bool {
        refreshPrefs()
        return cachedOrientation == "bottom"
    }

    /// Where the macOS Dock shows on `screen` when it rises (AppKit coordinates).
    /// Uses the Dock's real frame through Accessibility when it is on this screen; otherwise
    /// the Dock's icon size from its preferences, across the whole width.
    func systemDockRegion(on screen: NSRect) -> NSRect {
        refreshPrefs()
        let tile = max(16, cachedTileSize)
        let estimate = tile + 24 + (cachedMagnified ? tile * 0.6 : 0)
        if let f = SystemDockGeometry.frame, f.width > f.height,
           f.midX >= screen.minX, f.midX <= screen.maxX {
            let height = max(f.height + 12, estimate)
            return NSRect(x: f.minX - 12, y: screen.minY, width: f.width + 24, height: height)
        }
        return NSRect(x: screen.minX, y: screen.minY, width: screen.width, height: estimate)
    }
}

// MARK: - A visible macOS Dock (v1.3)

/// Where the macOS Dock sits while it is always visible (auto-hide off), so LagoonDock docks on the
/// same edge can stay out from under it.
@MainActor
enum SystemDockPresence {
    private static var cachedAt = Date.distantPast
    private static var cachedAutohide = false
    private static var cachedOrientation = "bottom"
    private static var cachedTileSize: Double = 48
    private static var cachedMagnification = false

    static func invalidate() {
        cachedAt = .distantPast
        SystemDockGeometry.invalidate()
    }

    private static func refresh() {
        guard Date().timeIntervalSince(cachedAt) > 1 else { return }
        cachedAt = Date()
        cachedAutohide = SystemDock.autohide
        cachedOrientation = SystemDock.orientation
        cachedTileSize = SystemDock.tileSize
        cachedMagnification = SystemDock.magnification
    }

    static var autohide: Bool {
        refresh()
        return cachedAutohide
    }

    /// "bottom", "left" or "right".
    static var orientation: String {
        refresh()
        return cachedOrientation
    }

    /// Everything a relayout depends on; the slow tick compares it to spot changes.
    static var signature: String {
        refresh()
        var parts = ["\(cachedAutohide)", cachedOrientation, "\(Int(cachedTileSize))", "\(cachedMagnification)"]
        if let f = SystemDockGeometry.frame {
            parts.append("\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height))")
        }
        for screen in NSScreen.screens {
            let v = screen.visibleFrame
            parts.append("\(Int(v.minX)),\(Int(v.minY)),\(Int(v.width)),\(Int(v.height))")
        }
        return parts.joined(separator: "|")
    }

    /// The strip the visible Dock covers on this screen, and whether its extent along the edge
    /// is exact (from Accessibility) or the whole edge (from the screen's visible frame).
    /// nil when the Dock auto-hides or is not on this screen.
    static func occupied(screenFrame: NSRect, visibleFrame: NSRect) -> (rect: NSRect, exact: Bool)? {
        refresh()
        guard !cachedAutohide else { return nil }
        let pad: CGFloat = 6
        if let f = SystemDockGeometry.frame, f.intersects(screenFrame) {
            switch cachedOrientation {
            case "left":
                if f.height >= f.width {
                    return (NSRect(x: screenFrame.minX, y: f.minY - pad, width: f.maxX + pad - screenFrame.minX, height: f.height + pad * 2), true)
                }
            case "right":
                if f.height >= f.width {
                    return (NSRect(x: f.minX - pad, y: f.minY - pad, width: screenFrame.maxX - f.minX + pad, height: f.height + pad * 2), true)
                }
            default:
                if f.width >= f.height {
                    return (NSRect(x: f.minX - pad, y: screenFrame.minY, width: f.width + pad * 2, height: f.maxY + pad - screenFrame.minY), true)
                }
            }
        }
        // No Accessibility: the Dock's strip is the gap between the screen and its visible frame.
        switch cachedOrientation {
        case "left":
            let width = visibleFrame.minX - screenFrame.minX
            guard width > 4 else { return nil }
            return (NSRect(x: screenFrame.minX, y: screenFrame.minY, width: width, height: screenFrame.height), false)
        case "right":
            let width = screenFrame.maxX - visibleFrame.maxX
            guard width > 4 else { return nil }
            return (NSRect(x: visibleFrame.maxX, y: screenFrame.minY, width: width, height: screenFrame.height), false)
        default:
            let height = visibleFrame.minY - screenFrame.minY
            guard height > 4 else { return nil }
            return (NSRect(x: screenFrame.minX, y: screenFrame.minY, width: screenFrame.width, height: height), false)
        }
    }
}

// MARK: - Full-screen detection

@MainActor
enum FullScreenDetector {
    /// Screens (by LagoonDock ID) currently showing a real full-screen window on the current Space.
    /// With Accessibility: a window that covers the display and reports `AXFullScreen`.
    /// Without it: the frontmost app's window covers the display AND that display's menu bar is
    /// not on screen (big or zoomed windows leave the menu bar showing).
    static func screenIDs() -> Set<String> {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let screens = NSScreen.screens
        guard let primaryHeight = screens.first?.frame.height else { return [] }
        let trusted = AXIsProcessTrusted()
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))

        // CG (top-left origin) frames of each screen.
        var cgFrames: [(screen: NSScreen, rect: CGRect)] = []
        for screen in screens {
            let f = screen.frame
            cgFrames.append((screen, CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)))
        }

        var menuBarShown = Set<String>()
        var candidates: [(pid: pid_t, screen: NSScreen)] = []
        for info in list {
            let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
            let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0
            if layer == menuLevel || layer == statusLevel {
                // The menu bar, or a status item, sitting inside the top strip of a display means that
                // display's menu bar is showing. In a full-screen Space they slide up off the display.
                for (screen, cg) in cgFrames where rect.height >= 10 && rect.minY >= cg.minY - 1
                    && rect.maxY <= cg.minY + 60 && rect.midX >= cg.minX && rect.midX <= cg.maxX
                    && (layer == statusLevel || rect.width >= cg.width * 0.5) {
                    menuBarShown.insert(screen.harborID)
                }
                continue
            }
            guard layer == 0, pid != ownPID else { continue }
            for (screen, cg) in cgFrames {
                // Full width, reaching the bottom, and starting at the top or just below the notch.
                let notch = screen.safeAreaInsets.top
                if abs(rect.minX - cg.minX) < 2 && abs(rect.width - cg.width) < 2
                    && abs(rect.maxY - cg.maxY) < 2
                    && rect.minY >= cg.minY - 1 && rect.minY <= cg.minY + max(1, notch) + 1 {
                    candidates.append((pid, screen))
                }
            }
        }

        var result = Set<String>()
        var axCache: [pid_t: [CGRect]] = [:]
        for (pid, screen) in candidates {
            let id = screen.harborID
            if result.contains(id) { continue }
            if trusted {
                let fullScreenFrames: [CGRect]
                if let cached = axCache[pid] {
                    fullScreenFrames = cached
                } else {
                    fullScreenFrames = WindowAX.windows(pid: pid)
                        .filter { WindowAX.bool($0, "AXFullScreen") }
                        .map { WindowAX.frame($0) }
                    axCache[pid] = fullScreenFrames
                }
                let cg = cgFrames.first { $0.screen.harborID == id }?.rect ?? .zero
                if fullScreenFrames.contains(where: { cg.contains(CGPoint(x: $0.midX, y: $0.midY)) }) {
                    result.insert(id)
                }
            } else if pid == frontPID && !menuBarShown.contains(id) {
                result.insert(id)
            }
        }
        return result
    }
}

// MARK: - Dock body helpers used by DockRootView

/// The dock's band background, positioned on the band: the notch-hang shape while a top dock
/// hangs from the notch, the regular background otherwise.
struct DockBandBackground: View {
    let config: DockConfig
    let targeted: Bool
    let metrics: DockMetrics
    var joined = false

    var body: some View {
        let m = metrics
        if m.hangInset > 0 {
            let ear = NotchHangBackground.ear
            NotchHangBackground(config: config, targeted: targeted, hangInset: m.hangInset, joined: joined)
                .frame(width: m.bandRect.width + ear * 2, height: m.bandRect.height)
                .offset(x: m.bandRect.minX - ear, y: m.bandRect.minY)
        } else if !m.islands.isEmpty {
            // One surface again while a panel is open, so the panel has a whole dock to grow from.
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.001)
                    .frame(width: m.bandRect.width, height: m.bandRect.height)
                    .offset(x: m.bandRect.minX, y: m.bandRect.minY)
                ForEach(Array(m.islandRects.enumerated()), id: \.offset) { pair in
                    DockBackgroundView(config: config, targeted: targeted)
                        .frame(width: pair.element.width, height: pair.element.height)
                        .offset(x: pair.element.minX, y: pair.element.minY)
                }
                if joined {
                    DockBackgroundView(config: config, targeted: false, joined: true)
                        .frame(width: m.bandRect.width, height: m.bandRect.height)
                        .offset(x: m.bandRect.minX, y: m.bandRect.minY)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.14), value: joined)
        } else {
            DockBackgroundView(config: config, targeted: targeted, joined: joined)
                .frame(width: m.bandRect.width, height: m.bandRect.height)
                .offset(x: m.bandRect.minX, y: m.bandRect.minY)
        }
    }
}

/// Clips the item row to the band along the main axis when the dock scrolls, with a short fade
/// at each end that still has items beyond it. Leaves the cross axis open for magnification and labels.
struct DockScrollMask: View {
    let metrics: DockMetrics

    var body: some View {
        let m = metrics
        if m.scrollRange > 0.5 {
            let vertical = m.anchor.isVertical
            let inset: CGFloat = 3
            let rect: CGRect = vertical
                ? CGRect(x: 0, y: m.bandRect.minY + inset, width: m.panelSize.width, height: max(1, m.bandRect.height - inset * 2))
                : CGRect(x: m.bandRect.minX + inset, y: 0, width: max(1, m.bandRect.width - inset * 2), height: m.panelSize.height)
            let length = vertical ? rect.height : rect.width
            let fade = min(0.2, min(18, m.tile * 0.4) / max(1, length))
            let startColor: Color = m.scrollOffset < 1 ? .black : .clear
            let endColor: Color = m.scrollOffset > m.scrollRange - 1 ? .black : .clear
            LinearGradient(stops: [
                .init(color: startColor, location: 0),
                .init(color: .black, location: fade),
                .init(color: .black, location: 1 - fade),
                .init(color: endColor, location: 1)
            ], startPoint: vertical ? .top : .leading, endPoint: vertical ? .bottom : .trailing)
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
                .frame(width: m.panelSize.width, height: m.panelSize.height, alignment: .topLeading)
        } else {
            Color.black
                .frame(width: m.panelSize.width, height: m.panelSize.height)
        }
    }
}

enum DockSlide {
    /// How far a collapsed dock's body sits toward its edge, so it slides out when it expands.
    static func collapseOffset(_ m: DockMetrics) -> CGSize {
        let d = m.thickness + m.edgeMargin
        switch m.anchor {
        case .bottom: return CGSize(width: 0, height: d)
        case .top: return CGSize(width: 0, height: -d)
        case .left: return CGSize(width: -d, height: 0)
        case .right: return CGSize(width: d, height: 0)
        }
    }
}
