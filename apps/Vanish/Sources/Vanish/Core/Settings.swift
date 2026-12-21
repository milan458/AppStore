import Foundation

/// The concrete animations Vanish can play.
enum EffectKind: String, CaseIterable, Codable, Identifiable {
    case dust
    case shrink
    case genie
    case burn
    case shatter
    case smoke
    case blackHole
    case tvOff
    // v1.1
    case melt
    case iceShatter
    case confetti
    case bubble
    case paperPlane
    case beamUp
    case petals

    /// Effects added in v1.1 (joined to existing users' Random mix once).
    static let addedIn11: [EffectKind] = [.melt, .iceShatter, .confetti, .bubble, .paperPlane, .beamUp, .petals]

    /// Effects that fly to the app's Dock icon.
    var needsDockTarget: Bool {
        return self == .genie || self == .paperPlane
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dust: return "Disintegrate"
        case .shrink: return "Shrink & Fade"
        case .genie: return "Genie"
        case .burn: return "Burn"
        case .shatter: return "Shatter"
        case .smoke: return "Puff of Smoke"
        case .blackHole: return "Black Hole"
        case .tvOff: return "Power Off"
        case .melt: return "Melt"
        case .iceShatter: return "Ice Shatter"
        case .confetti: return "Confetti"
        case .bubble: return "Bubble Pop"
        case .paperPlane: return "Paper Plane"
        case .beamUp: return "Beam Up"
        case .petals: return "Petal Scatter"
        }
    }

    var symbol: String {
        switch self {
        case .dust: return "aqi.medium"
        case .shrink: return "arrow.down.right.and.arrow.up.left"
        case .genie: return "dock.arrow.down.rectangle"
        case .burn: return "flame"
        case .shatter: return "rectangle.split.3x3"
        case .smoke: return "cloud"
        case .blackHole: return "hurricane"
        case .tvOff: return "tv"
        case .melt: return "drop"
        case .iceShatter: return "snowflake"
        case .confetti: return "party.popper"
        case .bubble: return "bubbles.and.sparkles"
        case .paperPlane: return "paperplane"
        case .beamUp: return "rays"
        case .petals: return "leaf"
        }
    }

    var blurb: String {
        switch self {
        case .dust: return "Crumbles into drifting dust, left to right."
        case .shrink: return "A quiet, quick scale-down and fade."
        case .genie: return "Pours itself into its Dock icon."
        case .burn: return "Burns away from the bottom edge, with embers."
        case .shatter: return "Cracks like glass and falls apart."
        case .smoke: return "Vanishes in a cartoon puff."
        case .blackHole: return "Spirals into a tiny singularity."
        case .tvOff: return "Collapses like an old CRT switching off."
        case .melt: return "Drips down the screen, pixel by pixel."
        case .iceShatter: return "Frosts over, then breaks into ice shards."
        case .confetti: return "Pops into confetti in the window’s own colours."
        case .bubble: return "Squashes into a soap bubble that pops."
        case .paperPlane: return "Folds into a paper plane and flies to the Dock."
        case .beamUp: return "Shimmers and beams up off the screen."
        case .petals: return "Breaks into petals that blow away."
        }
    }
}

/// What the user picked for a trigger: a specific effect or "random".
enum EffectChoice: String, CaseIterable, Codable, Identifiable {
    case random
    case dust
    case shrink
    case genie
    case burn
    case shatter
    case smoke
    case blackHole
    case tvOff
    case melt
    case iceShatter
    case confetti
    case bubble
    case paperPlane
    case beamUp
    case petals

    var id: String { rawValue }

    var kind: EffectKind? { EffectKind(rawValue: rawValue) }

    init(kind: EffectKind) {
        self = EffectChoice(rawValue: kind.rawValue) ?? .random
    }

    var title: String { kind?.title ?? "Random" }
    var symbol: String { kind?.symbol ?? "shuffle" }

    func resolve(pool: [EffectKind]) -> EffectKind {
        if let kind = kind { return kind }
        let candidates = pool.isEmpty ? EffectKind.allCases : pool
        return candidates.randomElement() ?? .dust
    }
}

/// The window events that can trigger an effect.
enum Trigger: String, CaseIterable, Codable, Identifiable {
    case close
    case minimize
    case quit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .close: return "Close Window"
        case .minimize: return "Minimize"
        case .quit: return "Quit App"
        }
    }

    var symbol: String {
        switch self {
        case .close: return "xmark.circle"
        case .minimize: return "minus.circle"
        case .quit: return "power.circle"
        }
    }

    var detail: String {
        switch self {
        case .close: return "Red button, ⌘W or File ▸ Close"
        case .minimize: return "Yellow button or ⌘M. Plays after macOS’s own minimize animation."
        case .quit: return "⌘Q, Dock ▸ Quit or any app exit"
        }
    }
}

/// v1.1: effects for windows appearing (open animations).
enum OpenEffect: String, CaseIterable, Codable, Identifiable {
    case fadeScale
    case unfold
    case materialise
    case random

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fadeScale: return "Fade & Scale"
        case .unfold: return "Unfold"
        case .materialise: return "Materialise"
        case .random: return "Random"
        }
    }

    var symbol: String {
        switch self {
        case .fadeScale: return "arrow.up.left.and.arrow.down.right"
        case .unfold: return "rectangle.expand.vertical"
        case .materialise: return "sparkles"
        case .random: return "shuffle"
        }
    }

    var blurb: String {
        switch self {
        case .fadeScale: return "Grows in gently from 90 %."
        case .unfold: return "Opens out from a bright line, like a CRT warming up."
        case .materialise: return "Assembles itself from flying pixels."
        case .random: return "A different one each time."
        }
    }

    func resolve() -> OpenEffect {
        if self != .random { return self }
        return [OpenEffect.fadeScale, .unfold, .materialise].randomElement() ?? .fadeScale
    }
}

/// v1.1: effects for one app that replace the global choice (nil = use the global effect).
struct AppEffectOverride: Codable, Equatable, Identifiable {
    var bundleID: String
    var close: EffectChoice?
    var minimize: EffectChoice?
    var quit: EffectChoice?

    var id: String { bundleID }

    init(bundleID: String) {
        self.bundleID = bundleID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try c.decode(String.self, forKey: .bundleID)
        // An effect this version doesn't know falls back to "Default".
        close = try? c.decodeIfPresent(EffectChoice.self, forKey: .close)
        minimize = try? c.decodeIfPresent(EffectChoice.self, forKey: .minimize)
        quit = try? c.decodeIfPresent(EffectChoice.self, forKey: .quit)
    }

    func choice(for trigger: Trigger) -> EffectChoice? {
        switch trigger {
        case .close: return close
        case .minimize: return minimize
        case .quit: return quit
        }
    }

    mutating func setChoice(_ choice: EffectChoice?, for trigger: Trigger) {
        switch trigger {
        case .close: close = choice
        case .minimize: minimize = choice
        case .quit: quit = choice
        }
    }
}

enum SnapshotRefresh: String, CaseIterable, Codable, Identifiable {
    case frequent
    case relaxed
    case eventsOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .frequent: return "Every 2 seconds (most accurate)"
        case .relaxed: return "Every 6 seconds"
        case .eventsOnly: return "Only on focus changes and clicks"
        }
    }

    /// Seconds between periodic refreshes of the focused window, nil = never.
    var interval: Double? {
        switch self {
        case .frequent: return 2
        case .relaxed: return 6
        case .eventsOnly: return nil
        }
    }
}

enum ReduceMotionBehavior: String, CaseIterable, Codable, Identifiable {
    case gentle
    case disable
    case ignore

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gentle: return "Use a gentle fade"
        case .disable: return "Turn effects off"
        case .ignore: return "Play effects anyway"
        }
    }
}

struct VanishSettings: Codable, Equatable {
    var enabled: Bool = true
    var closeEnabled: Bool = true
    var minimizeEnabled: Bool = false
    var quitEnabled: Bool = true
    var closeEffect: EffectChoice = .dust
    var minimizeEffect: EffectChoice = .genie
    var quitEffect: EffectChoice = .smoke
    var randomPool: [EffectKind] = EffectKind.allCases
    var duration: Double = 0.9
    var soundEnabled: Bool = true
    var volume: Double = 0.5
    var excludedBundleIDs: [String] = []
    var reduceMotion: ReduceMotionBehavior = .gentle
    var animateDialogs: Bool = false
    var snapshotRefresh: SnapshotRefresh = .frequent
    var showMenuBarIcon: Bool = true
    var hasCompletedOnboarding: Bool = false
    // v1.1
    /// Draw Disintegrate / Melt / Materialise per pixel on the GPU (falls back to Core Animation).
    var useMetal: Bool = true
    /// Bumped when new effects ship so they join an existing Random mix once.
    var effectsVersion: Int = 2
    /// Play an effect when a window appears (off by default).
    var openEnabled: Bool = false
    var openEffect: OpenEffect = .fadeScale
    /// Per-app effect overrides.
    var appOverrides: [AppEffectOverride] = []
    /// Hold ⌘W for up to ~80 ms while a fresh snapshot is taken (off by default).
    var preciseCloseCapture: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = VanishSettings()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            if let v = try? c.decodeIfPresent(T.self, forKey: key) {
                return v
            }
            return fallback
        }
        enabled = value(.enabled, d.enabled)
        closeEnabled = value(.closeEnabled, d.closeEnabled)
        minimizeEnabled = value(.minimizeEnabled, d.minimizeEnabled)
        quitEnabled = value(.quitEnabled, d.quitEnabled)
        closeEffect = value(.closeEffect, d.closeEffect)
        minimizeEffect = value(.minimizeEffect, d.minimizeEffect)
        quitEffect = value(.quitEffect, d.quitEffect)
        // Decoded as strings so an effect unknown to this version (settings written by a newer
        // build) is skipped instead of throwing away the whole pool.
        let rawPool: [String] = value(.randomPool, d.randomPool.map { $0.rawValue })
        let pool = rawPool.compactMap { EffectKind(rawValue: $0) }
        randomPool = pool.isEmpty ? d.randomPool : pool
        let storedEffectsVersion: Int = value(.effectsVersion, 1)
        if storedEffectsVersion < 2 {
            for kind in EffectKind.addedIn11 where !randomPool.contains(kind) {
                randomPool.append(kind)
            }
        }
        effectsVersion = 2
        openEnabled = value(.openEnabled, d.openEnabled)
        openEffect = value(.openEffect, d.openEffect)
        appOverrides = value(.appOverrides, d.appOverrides)
        preciseCloseCapture = value(.preciseCloseCapture, d.preciseCloseCapture)
        duration = value(.duration, d.duration)
        soundEnabled = value(.soundEnabled, d.soundEnabled)
        volume = value(.volume, d.volume)
        excludedBundleIDs = value(.excludedBundleIDs, d.excludedBundleIDs)
        reduceMotion = value(.reduceMotion, d.reduceMotion)
        animateDialogs = value(.animateDialogs, d.animateDialogs)
        snapshotRefresh = value(.snapshotRefresh, d.snapshotRefresh)
        showMenuBarIcon = value(.showMenuBarIcon, d.showMenuBarIcon)
        hasCompletedOnboarding = value(.hasCompletedOnboarding, d.hasCompletedOnboarding)
        useMetal = value(.useMetal, d.useMetal)
        duration = min(max(duration, 0.3), 3.0)
    }

    /// The effect for `trigger` in the app `bundleID`: its override, else the global choice.
    func choice(for trigger: Trigger, bundleID: String?) -> EffectChoice {
        if let id = bundleID, let entry = appOverrides.first(where: { $0.bundleID == id }),
           let choice = entry.choice(for: trigger) {
            return choice
        }
        return choice(for: trigger)
    }

    func choice(for trigger: Trigger) -> EffectChoice {
        switch trigger {
        case .close: return closeEffect
        case .minimize: return minimizeEffect
        case .quit: return quitEffect
        }
    }

    mutating func setChoice(_ choice: EffectChoice, for trigger: Trigger) {
        switch trigger {
        case .close: closeEffect = choice
        case .minimize: minimizeEffect = choice
        case .quit: quitEffect = choice
        }
    }

    func isEnabled(_ trigger: Trigger) -> Bool {
        switch trigger {
        case .close: return closeEnabled
        case .minimize: return minimizeEnabled
        case .quit: return quitEnabled
        }
    }

    mutating func setEnabled(_ on: Bool, for trigger: Trigger) {
        switch trigger {
        case .close: closeEnabled = on
        case .minimize: minimizeEnabled = on
        case .quit: quitEnabled = on
        }
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    @Published var settings: VanishSettings {
        didSet {
            if settings != oldValue {
                save()
                onChange?()
            }
        }
    }

    var onChange: (() -> Void)?

    private let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("com.inertiaprojects.vanish", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("settings.json")
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(VanishSettings.self, from: data) {
            settings = decoded
        } else {
            settings = VanishSettings()
        }
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(settings) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
