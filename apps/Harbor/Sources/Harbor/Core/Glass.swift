import AppKit
import SwiftUI

// v1.13: Apple's glass for docks, their widgets and their panels, and docks that follow Light and
// Dark Mode. macOS 14 and 15 don't have the material, so they get the system's blur instead.

enum GlassKind: String, Codable, CaseIterable, Identifiable {
    case clear, frosted, tinted
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Which side of a look a dock wears. `designed` is the look as it was drawn, and the default, so
/// docks from before v1.13 stay as they are.
enum DockLight: String, Codable, CaseIterable, Identifiable {
    case designed, automatic, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum SystemLook {
    @MainActor static var isDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua]) == .darkAqua
    }
}

/// A ready-made glass dock.
struct GlassLook: Identifiable, Equatable {
    let name: String
    let blurb: String
    let kind: GlassKind
    let light: DockLight

    var id: String { name }

    static let all = [
        GlassLook(name: "Clear", blurb: "See-through, for photos", kind: .clear, light: .automatic),
        GlassLook(name: "Frosted Dark", blurb: "Blurred, light text", kind: .frosted, light: .dark),
        GlassLook(name: "Frosted Light", blurb: "Blurred, dark text", kind: .frosted, light: .light),
        GlassLook(name: "Tinted", blurb: "Your colour, still glass", kind: .tinted, light: .automatic)
    ]

    func apply(to config: inout DockConfig) {
        if config.background != .glass {
            config.tintHex = "#14808C"
            config.tintOpacity = 0.6
            config.cornerRadius = 26
        }
        config.background = .glass
        config.glass = kind
        config.light = light
        config.plate.mode = .glass
        var tone = config.tone ?? DockTone()
        // The colours come from the glass; what the owner likes about type and accents stays.
        tone.name = ""
        tone.glow = ""
        tone.finish = .plain
        if config.tone == nil { tone.mode = .vivid }
        config.tone = tone
    }

    @MainActor
    func isUsed(by config: DockConfig) -> Bool {
        guard config.background == .glass, config.plate.mode == .glass, config.glass == kind else { return false }
        return kind != .frosted || config.resolved(dark: SystemLook.isDark).glassIsLight == (light == .light)
    }
}

extension DockConfig {
    /// Dark text on this dock's glass. Read after `resolved`; anything unresolved counts as dark.
    var glassIsLight: Bool {
        if background == .glass && glass == .tinted { return RGB.prefersDarkText([RGB(hex: tintHex)]) }
        return light == .light
    }

    /// The other side of the look this dock wears, if it is one.
    var wornLook: Look? { Look.all.first { $0.isUsed(by: self) } }

    /// Whether choosing between light and dark changes anything here.
    var hasLightAndDark: Bool { (background == .glass && glass != .tinted) || wornLook != nil }

    /// This dock as it should be drawn now. What is saved stays as chosen.
    func resolved(dark: Bool) -> DockConfig {
        if let live = liveSide { return live }
        guard light != .designed else { return self }
        let night = light == .automatic ? dark : light == .dark
        var c = self
        if let look = wornLook, look.isDark != night, let other = look.opposite {
            c.tintHex = other.dock
            c.tintHex2 = other.dock2
            c.plate.hex = other.tile
            c.tone?.ink = other.tone.ink
            c.tone?.soft = other.tone.soft
            c.tone?.accent = other.tone.accent
            if !night { c.tone?.glow = "" }
        }
        c.light = night ? .dark : .light
        return c
    }

    /// Roughly the colour behind text on this dock's glass, for choosing readable colours.
    var glassSurface: String {
        if background == .glass && glass == .tinted { return RGB.mix(RGB(hex: tintHex), glassIsLight ? .white : RGB(hex: "#101418"), 0.25).hex }
        return glassIsLight ? "#EDF1F5" : "#2B323B"
    }

    var glassTone: DockTone {
        var result = tone ?? DockTone()
        result.ink = glassIsLight ? "#11161C" : "#FFFFFF"
        result.soft = glassIsLight ? "#3F4853" : "#E2E8EF"
        result.accent = result.ink
        return result
    }
}

extension Look {
    var isDark: Bool { !RGB.prefersDarkText([RGB(hex: dock), RGB(hex: dock2)]) }

    /// The same look at the other end of the day.
    var opposite: Look? {
        guard let c = Look.opposites[name], c.count == 6 else { return nil }
        return Look(name, blurb, c[0], c[1], c[2], ink: c[3], soft: c[4], accent: c[5],
                    font: tone.font, finish: tone.finish, glow: isDark ? "" : tone.glow, radius: tone.radius, corner: corner)
    }

    /// Dock, its second colour, tile, text, soft text, accent.
    private static let opposites: [String: [String]] = [
        "Lagoon": ["#BFE9E8", "#97D6D9", "#EFFBFA", "#073A42", "#3F747B", "#00796A"],
        "Night Swim": ["#DDE3FB", "#C2CBF5", "#F4F6FF", "#151B44", "#5D659A", "#3F55D1"],
        "Driftwood": ["#EAD7BC", "#D9BE9A", "#FBF3E6", "#3A2616", "#7A5F48", "#A4550F"],
        "Kelp": ["#D9EBCB", "#BDD9AE", "#F5FBEF", "#18331F", "#55735A", "#4C7A12"],
        "Lava Tube": ["#FFD9C7", "#FFBE9F", "#FFF2EB", "#3F140B", "#8E5544", "#C93A0C"],
        "Terminal": ["#E6ECE8", "#D3DCD6", "#F8FBF9", "#101A14", "#5B6B62", "#0E7F3B"],
        "Shell": ["#2B231B", "#3D3226", "#4A3D2F", "#FBF1E2", "#CDB9A0", "#F0A268"],
        "Sea Glass": ["#0E2E29", "#17453D", "#205549", "#E9FBF5", "#A3CBBF", "#6FE3C8"],
        "Coral": ["#2A1014", "#451C20", "#58282B", "#FFECE6", "#DBA89E", "#FF9480"],
        "Salt Flat": ["#15181D", "#20252C", "#2C323B", "#F3F6FA", "#A8B1BD", "#7FB0FF"],
        "Northern Lights": ["#DDF0EE", "#C3DFE6", "#F3FBFA", "#10293A", "#4F707C", "#0B7F62"],
        "Monsoon": ["#DCE5EB", "#C2D0D9", "#F3F7FA", "#1D2A34", "#5B6C79", "#1F6FA5"],
        "Obsidian": ["#F2EEE4", "#E2DBCB", "#FCFAF4", "#221E16", "#736A58", "#8E6A14"],
        "Copper": ["#F3D9C8", "#E3BBA1", "#FDF1E9", "#3F2015", "#84584A", "#0F7A5F"],
        "Blackberry": ["#F6DDF1", "#E8C2E2", "#FDF3FB", "#3B1240", "#83598A", "#B7257A"],
        "Neon Pier": ["#E9E2FA", "#D3C8F4", "#F8F5FF", "#23143F", "#6A5A8E", "#0A7C94"],
        "Quarry": ["#1A1D20", "#2A2E32", "#363B40", "#F4F5F5", "#AEB5BB", "#9CC3E6"],
        "Linen": ["#232B34", "#303B46", "#3C4854", "#F3EFE6", "#B9BBB8", "#F09A8C"],
        "Citrus": ["#33270A", "#4D3A0E", "#5E4918", "#FFF5D6", "#D9C48E", "#FFC933"],
        "Lilac Fog": ["#211A38", "#322851", "#413566", "#F3EEFF", "#BDB1DC", "#B99CFF"],
        "Sea Chart": ["#16242F", "#20343F", "#2A414E", "#F4ECD8", "#B6BFB8", "#F0907F"],
        "Boat Deck": ["#2A3340", "#4A5767", "#3A475A", "#F5F8FC", "#BCC8D6", "#9AD0FF"],
        "Record Sleeve": ["#F8D9CF", "#F3B9AE", "#FFF5F0", "#431328", "#8A5260", "#B23A3A"],
        "Reef": ["#8FDDE8", "#C9F1F0", "#F2FCFC", "#0B3B4F", "#44707F", "#C2410C"],
        "Weatherglass": ["#0B1638", "#22356B", "#24365F", "#EEF5FF", "#B4C4DE", "#FFD97A"],
        "Pixel Pier": ["#E4DFFF", "#CFC6FA", "#F8F6FF", "#1E1650", "#5F5690", "#B02472"]
    ]
}

// MARK: - Drawing

/// Apple's glass, drawn by AppKit so it bends what is behind the dock's window.
@available(macOS 26, *)
struct GlassPane: NSViewRepresentable {
    var kind: GlassKind
    var tint: String
    var strength: Double
    var radius: CGFloat
    var light: Bool
    var regular = false

    private func apply(to view: NSGlassEffectView) {
        // The see-through kind for all of them: the regular one goes nearly solid in a window that is
        // never the active one, which a dock's never is. Frosting and tint are laid on top.
        view.style = regular ? .regular : .clear
        view.cornerRadius = radius
        view.appearance = NSAppearance(named: light || !regular ? NSAppearance.Name.aqua : NSAppearance.Name.darkAqua)
        let c = RGB(hex: tint)
        view.tintColor = kind == .tinted
            ? NSColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: CGFloat(strength)) : nil
    }

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        apply(to: view)
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) { apply(to: view) }
}

/// The glass under a dock.
struct GlassBar: View {
    let config: DockConfig

    var body: some View {
        let radius = CGFloat(config.cornerRadius)
        let light = config.glassIsLight
        if #available(macOS 26, *) {
            GlassPane(kind: config.glass, tint: config.tintHex, strength: config.tintOpacity * 0.6, radius: radius, light: light)
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(GlassBar.rim, lineWidth: 1))
        } else {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            ZStack {
                VisualEffectBlur(material: .hudWindow, cornerRadius: radius, light: light)
                if config.glass == .tinted { shape.fill(Color(hex: config.tintHex).opacity(config.tintOpacity * 0.7)) }
                shape.strokeBorder(GlassBar.rim, lineWidth: 1)
            }
        }
    }

    static var isReal: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    /// Light catching the top and bottom edges.
    static var rim: LinearGradient {
        LinearGradient(stops: [
            Gradient.Stop(color: Color.white.opacity(0.62), location: 0),
            Gradient.Stop(color: Color.white.opacity(0.14), location: 0.45),
            Gradient.Stop(color: Color.white.opacity(0.34), location: 1)
        ], startPoint: .top, endPoint: .bottom)
    }

    /// Clear glass needs a little help to carry text over a busy wallpaper.
    static func veil(_ config: DockConfig) -> Color {
        guard isReal else { return Color.black.opacity(0.001) }
        switch config.glass {
        case .clear: return config.glassIsLight ? Color.white.opacity(0.12) : Color.black.opacity(0.16)
        case .frosted: return config.glassIsLight ? Color.white.opacity(0.42) : Color(hex: "#0B1017").opacity(0.42)
        case .tinted: return Color(hex: config.tintHex).opacity(config.tintOpacity * 0.35)
        }
    }
}

/// A widget on glass. In a dock it is a lighter pane, because glass on glass turns muddy; with no
/// bar behind it, it is a piece of glass itself.
struct GlassTilePlate: View {
    let look: DockLook
    let radius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let light = look.plate.isLight
        // Darker than the dock, not lighter: white text has to hold over a white window too.
        let well = look.clearTiles ? 0.36 : 0.2
        ZStack {
            if !look.onBar {
                if #available(macOS 26, *) {
                    Color.clear.glassEffect(.clear, in: shape).environment(\.colorScheme, .light)
                } else {
                    shape.fill(light ? Color.white.opacity(0.62) : Color.black.opacity(0.5))
                }
                shape.fill(light ? Color.white.opacity(look.clearTiles ? 0.1 : 0.35) : Color.black.opacity(look.clearTiles ? 0.2 : 0.4))
            }
            shape.fill(LinearGradient(colors: light ? [Color.white.opacity(0.5), Color.white.opacity(0.28)]
                                                    : [Color.black.opacity(well - 0.08), Color.black.opacity(well)],
                                      startPoint: .top, endPoint: .bottom))
            shape.strokeBorder(GlassBar.rim, lineWidth: 0.8).opacity(light ? 1 : 0.6)
        }
    }
}

struct OutlineShape: Shape {
    let path: Path
    func path(in rect: CGRect) -> Path { path }
}
