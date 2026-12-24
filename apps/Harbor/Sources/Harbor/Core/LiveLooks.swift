import AppKit
import Combine
import SwiftUI

// v1.16: two looks take their colours from what is going on: Weatherglass from the sky outside and
// Record Sleeve from the album that is playing. Only what is drawn changes; the saved dock stays.

enum SkyKind: String, CaseIterable { case clear, cloudy, rain, storm, snow }

/// What the live looks know now. Read while drawing, on the main thread.
struct LiveNow: Equatable {
    var sky: SkyKind = .clear
    var day = true
    /// Two main colours of the album's cover; empty with nothing playing.
    var album: [RGB] = []

    static var current = LiveNow()

    static func kind(_ code: Int) -> SkyKind {
        switch code {
        case 0, 1, 2: return .clear
        case 71, 73, 75, 77, 85, 86: return .snow
        case 95, 96, 99: return .storm
        case 51...67, 80, 81, 82: return .rain
        default: return .cloudy
        }
    }

    /// The surface that goes with this sky.
    var finish: LookFinish {
        switch sky {
        case .clear: return day ? .clouds : .stars
        case .cloudy: return .clouds
        case .rain, .storm: return .rain
        case .snow: return .snow
        }
    }

    /// The look as it should be drawn now, or nil for a look that never changes.
    func worn(_ look: Look, light: DockLight) -> Look? {
        switch look.tone.finish {
        case .sky:
            let night = light == .light ? false : (light == .dark ? true : !day)
            guard let side = night == look.isDark ? look : look.opposite else { return nil }
            var now = self
            now.day = !night
            let colors = now.skyColors
            return Look(look.name, look.blurb, colors[0], colors[1], side.tile, ink: side.tone.ink, soft: side.tone.soft, accent: side.tone.accent,
                        font: look.tone.font, finish: now.finish, radius: look.tone.radius, corner: look.corner)
        case .sleeve:
            guard let first = album.first else { return nil }
            let a = first.hsb, b = (album.count > 1 ? album[1] : first).hsb
            /// Greys stay grey, everything else keeps some colour.
            func tone(_ c: (h: Double, s: Double, b: Double), _ s: Double, _ v: Double) -> String {
                RGB.hsb(c.h, c.s < 0.08 ? c.s : min(s, c.s * 0.5 + s * 0.6), v).hex
            }
            if light == .light {
                return Look(look.name, look.blurb, tone(a, 0.3, 0.95), tone(b, 0.36, 0.9), tone(a, 0.07, 0.99), ink: tone(a, 0.7, 0.18), soft: tone(a, 0.4, 0.42),
                            accent: tone(b, 0.85, 0.5), finish: .sleeve, radius: look.tone.radius, corner: look.corner)
            }
            return Look(look.name, look.blurb, tone(a, 0.8, 0.3), tone(b, 0.75, 0.48),
                        PaletteMaker.readable(RGB(hex: tone(a, 0.7, 0.36)), dark: true, ratio: 9.5).hex, ink: "#FFFFFF", soft: tone(a, 0.16, 0.85),
                        accent: tone(b, 0.4, 1), finish: .sleeve, radius: look.tone.radius, corner: look.corner)
        default:
            return nil
        }
    }

    private var skyColors: [String] {
        switch (sky, day) {
        case (.clear, true): return ["#5FAEEB", "#C3E5FA"]
        case (.cloudy, true): return ["#AFBFCC", "#DCE5EC"]
        case (.rain, true): return ["#8DA5B8", "#BFCEDA"]
        case (.storm, true): return ["#8593A6", "#B4BFCC"]
        case (.snow, true): return ["#C9D9E8", "#F1F6FA"]
        case (.clear, false): return ["#0B1638", "#22356B"]
        case (.cloudy, false): return ["#1B2433", "#34435A"]
        case (.rain, false): return ["#131D2A", "#2A3B50"]
        case (.storm, false): return ["#15132A", "#302F4F"]
        case (.snow, false): return ["#25324A", "#465A79"]
        }
    }
}

extension DockConfig {
    /// This dock in the colours a live look has now. nil when it doesn't wear one.
    var liveSide: DockConfig? {
        guard let look = wornLook, let now = LiveNow.current.worn(look, light: light) else { return nil }
        var c = self
        c.tintHex = now.dock
        c.tintHex2 = now.dock2
        c.plate.hex = now.tile
        c.tone?.ink = now.tone.ink
        c.tone?.soft = now.tone.soft
        c.tone?.accent = now.tone.accent
        c.tone?.finish = now.tone.finish
        c.light = now.isDark ? .dark : .light
        return c
    }

    /// Drawn as a tilted shelf the icons stand on. Only along the bottom or top; a side dock keeps its bar.
    var isShelf: Bool { background == .tinted && drawsBar && tone?.finish == .shelf && !(placement == .edge && edge.isVertical) }
}

/// Watches the weather and the music, and redraws the docks that wear a live look.
@MainActor
final class LiveLooks: ObservableObject {
    static let shared = LiveLooks()
    @Published private(set) var now = LiveNow.current
    private var parts: Set<AnyCancellable> = []
    private var timer: Timer?
    #if DEBUG
    /// Set by the checks, so the real weather doesn't change the picture.
    var frozen = false
    #endif

    func start() {
        guard timer == nil else { return }
        WeatherService.shared.$forecast.receive(on: RunLoop.main).sink { [weak self] _ in self?.update() }.store(in: &parts)
        NowPlayingService.shared.$artwork.receive(on: RunLoop.main).sink { [weak self] _ in self?.update() }.store(in: &parts)
        let t = Timer(timeInterval: 300, repeats: true) { _ in
            MainActor.assumeIsolated { LiveLooks.shared.update() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        update()
    }

    /// Something shown needs to know which album is playing.
    static var wearsSleeve: Bool {
        let state = HarborStore.shared.state
        return !state.settings.docksHidden && state.docks.contains { $0.enabled && $0.tone?.finish == .sleeve }
    }

    private func update() {
        #if DEBUG
        if frozen { return }
        #endif
        var next = LiveNow()
        let hour = Calendar.current.component(.hour, from: Date())
        next.day = (7..<19).contains(hour)
        if let current = WeatherService.shared.forecast?.current {
            next.sky = LiveNow.kind(current.weather_code)
            if let day = current.is_day { next.day = day == 1 }
        }
        if let cover = NowPlayingService.shared.artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            next.album = PaletteMaker.mainColors(cover)
        }
        show(next)
    }

    func show(_ next: LiveNow) {
        guard next != LiveNow.current else { return }
        LiveNow.current = next
        now = next
        if HarborStore.shared.state.docks.contains(where: { [.sky, .sleeve].contains($0.tone?.finish) }) {
            DockManager.shared.screensChanged(clearIcons: false)
        }
    }
}

// MARK: - Styles a look brings

extension Look {
    /// The widget styles that suit a look. A style somebody chose always wins.
    private static let styles: [String: [WidgetKind: String]] = [
        "Lagoon": [.pomodoro: "fill"],
        "Night Swim": [.moonPhase: "nights", .clock: "words", .weather: "sun"],
        "Driftwood": [.notes: "paper", .calendar: "page"],
        "Terminal": [.cpu: "cells", .memory: "cells", .disk: "cells", .clock: "digital", .battery: "cells", .pomodoro: "ring"],
        "Shell": [.notes: "paper", .calendar: "page", .clock: "words"],
        "Coral": [.pomodoro: "fill"],
        "Salt Flat": [.clock: "digital", .pomodoro: "ring"],
        "Northern Lights": [.weather: "sun"],
        "Obsidian": [.clock: "stacked", .nowPlaying: "record"],
        "Copper": [.cpu: "dial", .memory: "dial", .disk: "dial", .clock: "flip"],
        "Neon Pier": [.clock: "flip", .battery: "cells", .nowPlaying: "record"],
        "Quarry": [.countdown: "big", .dateInfo: "big", .clock: "stacked", .calendar: "page"],
        "Linen": [.quote: "book", .notes: "paper", .calendar: "page"],
        "Sea Chart": [.quote: "book", .moonPhase: "nights", .clock: "words", .notes: "paper", .weather: "sun", .pomodoro: "ring"],
        "Boat Deck": [.cpu: "dial", .memory: "dial", .disk: "dial", .timer: "dial", .clock: "flip", .battery: "cells", .calendar: "page", .nowPlaying: "cover"],
        "Record Sleeve": [.nowPlaying: "record", .clock: "stacked", .pomodoro: "ring"],
        "Reef": [.timer: "fill", .habits: "fill", .clock: "digital", .pomodoro: "fill"],
        "Weatherglass": [.weather: "sun", .clock: "digital"],
        "Pixel Pier": [.cpu: "cells", .memory: "cells", .disk: "cells", .clock: "digital", .battery: "cells", .pomodoro: "ring"]
    ]

    /// Empty when the look has no opinion on this widget at this size.
    static func style(_ look: String?, _ kind: WidgetKind, _ size: WidgetSize) -> String {
        guard let look = look, let style = styles[look]?[kind], kind.styleOptions(for: size).contains(where: { $0.id == style }) else { return "" }
        return style
    }
}

// MARK: - Drawing

/// The bottom of the sea under the Reef look. Stands still; the fish swim above it.
struct ReefBed: View {
    let light: Bool

    var body: some View {
        Canvas { context, size in
            var rays = Path()
            for x in stride(from: CGFloat(30), to: size.width, by: 150) {
                rays.move(to: CGPoint(x: x, y: 0))
                rays.addLine(to: CGPoint(x: x + 26, y: 0))
                rays.addLine(to: CGPoint(x: x + 4, y: size.height))
                rays.addLine(to: CGPoint(x: x - 52, y: size.height))
                rays.closeSubpath()
            }
            context.fill(rays, with: .color(.white.opacity(light ? 0.22 : 0.06)))
            var weed = Path()
            var fans = Path()
            var index = 0
            for x in stride(from: CGFloat(18), to: size.width, by: 74) {
                let tall = CGFloat(18 + (index * 7) % 14)
                for blade in [CGFloat(-5), 1, 7] {
                    weed.move(to: CGPoint(x: x + blade, y: size.height))
                    weed.addQuadCurve(to: CGPoint(x: x + blade * 1.5, y: size.height - tall), control: CGPoint(x: x + blade + (index % 2 == 0 ? 6 : -6), y: size.height - tall / 2))
                }
                let fan = CGPoint(x: x + 38, y: size.height - 3)
                for turn in -2...2 {
                    let a = CGFloat(turn) * 0.45
                    fans.move(to: fan)
                    fans.addLine(to: CGPoint(x: fan.x + sin(a) * 15, y: fan.y - cos(a) * 15))
                }
                index += 1
            }
            context.stroke(weed, with: .color(Color(hex: light ? "#2E9B72" : "#2FA36B")), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            context.stroke(fans, with: .color(Color(hex: light ? "#F08A78" : "#E8705F")), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            var sand = Path()
            sand.move(to: CGPoint(x: 0, y: size.height))
            for x in stride(from: CGFloat(0), through: size.width + 8, by: 8) {
                sand.addLine(to: CGPoint(x: x, y: size.height - 6 - 2.5 * sin(x / 34)))
            }
            sand.addLine(to: CGPoint(x: size.width + 8, y: size.height))
            sand.closeSubpath()
            context.fill(sand, with: .color(Color(hex: light ? "#F3DDB0" : "#D9BE8A")))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The Boat Deck: a glossy shelf seen from slightly above, with a front edge.
struct ShelfBar: View {
    let config: DockConfig
    static let lip: CGFloat = 4

    var body: some View {
        Canvas { context, size in
            let top = size.height * 0.44, front = size.height - ShelfBar.lip
            let lean = min(26, size.width * 0.12)
            let far = RGB(hex: config.tintHex), near = RGB(hex: config.tintHex2.isEmpty ? config.tintHex : config.tintHex2)
            let deck = Path { p in
                p.move(to: CGPoint(x: lean, y: top))
                p.addLine(to: CGPoint(x: size.width - lean, y: top))
                p.addLine(to: CGPoint(x: size.width, y: front))
                p.addLine(to: CGPoint(x: 0, y: front))
                p.closeSubpath()
            }
            context.fill(deck, with: .linearGradient(Gradient(colors: [far.color.opacity(0.82), near.color.opacity(0.96)]),
                                                     startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: front)))
            var planks = Path()
            for i in 1..<max(2, Int(size.width / 58)) {
                let t = CGFloat(i) / CGFloat(max(2, Int(size.width / 58)))
                planks.move(to: CGPoint(x: lean + (size.width - lean * 2) * t, y: top))
                planks.addLine(to: CGPoint(x: size.width * t, y: front))
            }
            context.stroke(planks, with: .color(.black.opacity(0.07)), lineWidth: 1)
            var edge = Path()
            edge.move(to: CGPoint(x: lean, y: top))
            edge.addLine(to: CGPoint(x: size.width - lean, y: top))
            context.stroke(edge, with: .color(.white.opacity(0.65)), lineWidth: 1)
            let lip = Path(roundedRect: CGRect(x: 0, y: front, width: size.width, height: ShelfBar.lip), cornerRadius: 1.5)
            context.fill(lip, with: .color(RGB.mix(far, RGB(hex: "#1B2735"), 0.45).color))
            context.fill(Path(CGRect(x: 0, y: front, width: size.width, height: 1)), with: .color(.white.opacity(0.55)))
        }
        .allowsHitTesting(false)
    }
}

/// The start of an icon's mirror image on the shelf below it.
struct ShelfReflection: View {
    /// nil for a widget, which mirrors as a strip of its tile's colour.
    let picture: NSImage?
    let hex: String
    let tile: CGFloat
    /// From the bottom of the tile to the front edge.
    let depth: CGFloat
    /// An app's picture has an empty rim, so its mirror image starts a little higher.
    private var rim: CGFloat { picture == nil ? 0 : tile * 0.09 }

    /// The colour along the bottom of a widget, where it isn't the dock's own tile colour.
    static func hex(_ item: DockItem, plate: String, style: String) -> String {
        switch item.widget {
        case .weather: return "#2F72D6"
        case .calendar: return style == "page" ? "#FFFFFF" : plate
        case .notes: return item.widgetSize == .small ? "#FFD95A" : plate
        case .moonPhase: return "#141B3C"
        case .water: return "#1C6E9C"
        default: return plate
        }
    }

    var body: some View {
        Group {
            if let picture = picture {
                Image(nsImage: picture).resizable().aspectRatio(contentMode: .fit).frame(width: tile, height: tile).scaleEffect(x: 1, y: -1).offset(y: -tile * 0.09)
            } else {
                RoundedRectangle(cornerRadius: tile * 0.25, style: .continuous).fill(Color(hex: hex)).frame(height: tile)
            }
        }
        .frame(height: depth + rim, alignment: .top)
        .clipped()
        .mask(LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom))
        .offset(y: depth)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
