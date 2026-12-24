import AppKit
import SwiftUI

/// Reads Music / Spotify state with AppleScript. Never launches a player that isn't running.
@MainActor
final class NowPlayingService: ObservableObject {
    static let shared = NowPlayingService()

    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var album = ""
    @Published private(set) var isPlaying = false
    @Published private(set) var player = ""
    @Published private(set) var artwork: NSImage?
    @Published private(set) var lastError: String?
    // v1.6 transport details
    @Published private(set) var duration: Double = 0
    @Published private(set) var volume: Double = 0
    @Published private(set) var shuffling = false
    @Published private(set) var repeating = false
    private var position: Double = 0
    private var positionDate = Date()

    /// Playback position at `date`, carried forward between the 3-second polls.
    func position(at date: Date) -> Double {
        let moved = isPlaying ? max(0, date.timeIntervalSince(positionDate)) : 0
        return min(max(duration, 0), position + moved)
    }

    private var timer: Timer?
    private var artworkKey = ""
    private var busy = false

    static let musicID = "com.apple.Music"
    static let spotifyID = "com.spotify.client"

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                if HarborStore.shared.hasWidget(.nowPlaying) || LiveLooks.wearsSleeve {
                    self?.refresh()
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if HarborStore.shared.hasWidget(.nowPlaying) || LiveLooks.wearsSleeve {
            refresh()
        }
    }

    private func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    var hasPlayer: Bool { !player.isEmpty }

    func refresh() {
        #if DEBUG
        if isSample { return }
        #endif
        guard !busy else { return }
        let spotify = isRunning(NowPlayingService.spotifyID)
        let music = isRunning(NowPlayingService.musicID)
        if !spotify && !music {
            clear()
            return
        }
        busy = true
        AppleScriptRunner.queue.async {
            var best: (String, [String])?
            if spotify {
                let script = """
                tell application id "com.spotify.client"
                    if player state is stopped then return ""
                    set t to current track
                    set hbExtra to ""
                    try
                        set hbPos to (player position as integer) as string
                        set hbDur to ((duration of t) as integer) as string
                        set hbExtra to "|||" & hbPos & "|||" & hbDur & "|||" & (sound volume as string) & "|||" & (shuffling as string) & "|||" & (repeating as string)
                    end try
                    return (name of t) & "|||" & (artist of t) & "|||" & (album of t) & "|||" & (player state as string) & "|||" & (artwork url of t) & hbExtra
                end tell
                """
                if let text = AppleScriptRunner.runSync(script)?.stringValue, !text.isEmpty {
                    best = ("Spotify", text.components(separatedBy: "|||"))
                }
            }
            if music {
                let script = """
                tell application id "com.apple.Music"
                    if player state is stopped then return ""
                    set t to current track
                    set hbExtra to ""
                    try
                        set hbPos to (player position as integer) as string
                        set hbDur to ((duration of t) as integer) as string
                        set hbExtra to "|||" & hbPos & "|||" & hbDur & "|||" & (sound volume as string) & "|||" & (shuffle enabled as string) & "|||" & ((song repeat is not off) as string)
                    end try
                    return (name of t) & "|||" & (artist of t) & "|||" & (album of t) & "|||" & (player state as string) & "|||" & hbExtra
                end tell
                """
                if let text = AppleScriptRunner.runSync(script)?.stringValue, !text.isEmpty {
                    let parts = text.components(separatedBy: "|||")
                    let playing = parts.count > 3 && parts[3] == "playing"
                    let bestPlaying = (best?.1.count ?? 0) > 3 && best?.1[3] == "playing"
                    if best == nil || (playing && !bestPlaying) {
                        best = ("Music", parts)
                    }
                }
            }
            let result = best
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    NowPlayingService.shared.apply(result)
                }
            }
        }
    }

    private func apply(_ result: (String, [String])?) {
        busy = false
        guard let r = result, r.1.count >= 4 else {
            clear()
            return
        }
        let name = r.0
        let parts = r.1
        player = name
        title = parts[0]
        artist = parts[1]
        album = parts[2]
        isPlaying = parts[3] == "playing"
        if parts.count >= 10 {
            position = Double(parts[5]) ?? 0
            positionDate = Date()
            // Spotify reports milliseconds, Music seconds.
            duration = (Double(parts[6]) ?? 0) / (name == "Spotify" ? 1000 : 1)
            volume = Double(parts[7]) ?? 0
            shuffling = parts[8] == "true"
            repeating = parts[9] == "true"
        } else {
            position = 0
            duration = 0
        }
        let key = name + title + album
        if key != artworkKey {
            artworkKey = key
            artwork = nil
            if name == "Spotify", parts.count > 4, let url = URL(string: parts[4]) {
                loadArtwork(url: url, key: key)
            } else if name == "Music" {
                loadMusicArtwork(key: key)
            }
        }
    }

    private func clear() {
        if !player.isEmpty || !title.isEmpty {
            player = ""
            title = ""
            artist = ""
            album = ""
            isPlaying = false
            position = 0
            duration = 0
            artwork = nil
            artworkKey = ""
        }
    }

    private func loadArtwork(url: URL, key: String) {
        Task { [weak self] in
            guard let response = try? await URLSession.shared.data(from: url), let image = NSImage(data: response.0) else { return }
            guard let self = self, self.artworkKey == key else { return }
            self.artwork = image
        }
    }

    private func loadMusicArtwork(key: String) {
        AppleScriptRunner.queue.async {
            let script = """
            tell application id "com.apple.Music"
                try
                    return raw data of artwork 1 of current track
                end try
            end tell
            """
            let data = AppleScriptRunner.runSync(script)?.data
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let service = NowPlayingService.shared
                    if service.artworkKey == key, let data = data, let image = NSImage(data: data) {
                        service.artwork = image
                    }
                }
            }
        }
    }

    func command(_ verb: String) {
        let id = player == "Spotify" ? NowPlayingService.spotifyID : NowPlayingService.musicID
        guard isRunning(id) else { return }
        AppleScriptRunner.run("tell application id \"\(id)\" to \(verb)") { _, error in
            NowPlayingService.shared.lastError = error
            NowPlayingService.shared.refresh()
        }
        if verb == "playpause" {
            isPlaying.toggle()
        }
    }

    func seek(to seconds: Double) {
        position = seconds
        positionDate = Date()
        command("set player position to \(Int(seconds))")
    }

    func setVolume(_ value: Double) {
        volume = value
        command("set sound volume to \(Int(value))")
    }

    func toggleShuffle() {
        shuffling.toggle()
        command("set \(player == "Spotify" ? "shuffling" : "shuffle enabled") to \(shuffling)")
    }

    func toggleRepeat() {
        repeating.toggle()
        command(player == "Spotify" ? "set repeating to \(repeating)" : "set song repeat to \(repeating ? "all" : "off")")
    }

    #if DEBUG
    private var isSample = false
    func loadSample() {
        isSample = true
        player = "Music"
        title = "Harbor Lights"
        artist = "The Sample Band"
        album = "Test Pressing"
        isPlaying = true
        position = 47
        positionDate = Date()
        duration = 215
        volume = 60
        shuffling = true
        artwork = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
            NSGradient(starting: .systemTeal, ending: .systemIndigo)?.draw(in: rect, angle: 70)
            return true
        }
    }
    #endif

    func openPlayer() {
        let id = player == "Spotify" ? NowPlayingService.spotifyID : NowPlayingService.musicID
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
    }
}

struct NowPlayingDetail: View {
    @ObservedObject private var service = NowPlayingService.shared

    var body: some View {
        VStack(spacing: 12) {
            WidgetHeader(kind: .nowPlaying) {
                if service.hasPlayer {
                    Button("Open \(service.player)") { service.openPlayer() }.controlSize(.small)
                }
            }
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                if let art = service.artwork {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    Image(systemName: "music.note").font(.system(size: 54)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 164, height: 164)
            VStack(spacing: 2) {
                Text(service.hasPlayer ? service.title : "Nothing playing").font(.headline).lineLimit(1)
                Text(service.hasPlayer ? "\(service.artist) — \(service.album)" : "Start Music or Spotify to control it here.")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            if service.duration > 0 { PlaybackScrubber(service: service) }
            HStack(spacing: 24) {
                modeButton("shuffle", on: service.shuffling, help: "Shuffle") { service.toggleShuffle() }
                Button { service.command("previous track") } label: { Image(systemName: "backward.fill") }
                Button { service.command("playpause") } label: {
                    Image(systemName: service.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 38))
                }
                Button { service.command("next track") } label: { Image(systemName: "forward.fill") }
                modeButton("repeat", on: service.repeating, help: "Repeat") { service.toggleRepeat() }
            }
            .font(.system(size: 20))
            .buttonStyle(.plain)
            .disabled(!service.hasPlayer)
            if service.duration > 0 { PlayerVolume(service: service) }
            if let error = service.lastError {
                Text(error.contains("-1743") || error.lowercased().contains("not authorized")
                     ? "Allow LagoonDock to control \(service.player) in System Settings › Privacy & Security › Automation."
                     : error)
                    .font(.caption).foregroundStyle(HarborTheme.accentWarn).multilineTextAlignment(.center)
            }
        }
        .padding(16)
        .onAppear { service.refresh() }
    }

    private func modeButton(_ symbol: String, on: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(on ? AnyShapeStyle(WidgetKind.nowPlaying.accent) : AnyShapeStyle(.secondary))
        }
        .help(on ? "\(help) is on" : "\(help) is off")
        .accessibilityLabel(help)
        .accessibilityValue(on ? "On" : "Off")
    }
}

/// Elapsed time, a draggable position and the track length.
private struct PlaybackScrubber: View {
    @ObservedObject var service: NowPlayingService
    @State private var dragged: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = dragged ?? service.position(at: context.date)
            HStack(spacing: 8) {
                Text(PlaybackScrubber.text(now)).frame(width: 38, alignment: .leading)
                Slider(value: Binding(get: { now }, set: { dragged = $0 }), in: 0...max(1, service.duration)) { editing in
                    if !editing, let target = dragged {
                        service.seek(to: target)
                        dragged = nil
                    }
                }
                .controlSize(.mini)
                .accessibilityLabel("Position")
                Text(PlaybackScrubber.text(service.duration)).frame(width: 38, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
        }
    }

    static func text(_ seconds: Double) -> String {
        let s = Int(max(0, seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// The player's own volume, not the Mac's.
private struct PlayerVolume: View {
    @ObservedObject var service: NowPlayingService
    @State private var dragged: Double?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.fill")
            Slider(value: Binding(get: { dragged ?? service.volume }, set: { dragged = $0 }), in: 0...100) { editing in
                if !editing, let target = dragged {
                    service.setVolume(target)
                    dragged = nil
                }
            }
            .controlSize(.mini)
            .accessibilityLabel("\(service.player) volume")
            Image(systemName: "speaker.wave.3.fill")
        }
        .font(.system(size: 10))
        .foregroundStyle(.secondary)
    }
}
