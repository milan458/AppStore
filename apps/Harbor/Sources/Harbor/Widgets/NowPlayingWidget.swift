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

    private var timer: Timer?
    private var artworkKey = ""
    private var busy = false

    static let musicID = "com.apple.Music"
    static let spotifyID = "com.spotify.client"

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                if HarborStore.shared.hasWidget(.nowPlaying) {
                    self?.refresh()
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if HarborStore.shared.hasWidget(.nowPlaying) {
            refresh()
        }
    }

    private func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    var hasPlayer: Bool { !player.isEmpty }

    func refresh() {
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
                    return (name of t) & "|||" & (artist of t) & "|||" & (album of t) & "|||" & (player state as string) & "|||" & (artwork url of t)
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
                    return (name of t) & "|||" & (artist of t) & "|||" & (album of t) & "|||" & (player state as string)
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

    func openPlayer() {
        let id = player == "Spotify" ? NowPlayingService.spotifyID : NowPlayingService.musicID
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
    }
}

struct NowPlayingTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var service = NowPlayingService.shared

    var body: some View {
        if wide {
            HStack(spacing: 6) {
                artworkView
                    .frame(width: tile * 0.8, height: tile * 0.8)
                VStack(alignment: .leading, spacing: 0) {
                    Text(service.hasPlayer ? service.title : "Nothing playing")
                        .font(.system(size: tile * 0.16, weight: .bold))
                        .lineLimit(1)
                    Text(service.hasPlayer ? service.artist : "Music or Spotify")
                        .font(.system(size: tile * 0.14))
                        .lineLimit(1)
                        .opacity(0.8)
                }
                Spacer(minLength: 0)
            }
        } else {
            ZStack {
                artworkView
                if service.hasPlayer {
                    Image(systemName: service.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: tile * 0.2, weight: .bold))
                        .shadow(radius: 2)
                }
            }
        }
    }

    @ViewBuilder
    private var artworkView: some View {
        if let art = service.artwork {
            Image(nsImage: art)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        } else {
            Image(systemName: "music.note")
                .font(.system(size: tile * 0.32, weight: .semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            .frame(width: 170, height: 170)
            VStack(spacing: 2) {
                Text(service.hasPlayer ? service.title : "Nothing playing").font(.headline).lineLimit(1)
                Text(service.hasPlayer ? "\(service.artist) — \(service.album)" : "Start Music or Spotify to control it here.")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack(spacing: 26) {
                Button { service.command("previous track") } label: { Image(systemName: "backward.fill") }
                Button { service.command("playpause") } label: {
                    Image(systemName: service.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 38))
                }
                Button { service.command("next track") } label: { Image(systemName: "forward.fill") }
            }
            .font(.system(size: 20))
            .buttonStyle(.plain)
            .disabled(!service.hasPlayer)
            if let error = service.lastError {
                Text(error.contains("-1743") || error.lowercased().contains("not authorized")
                     ? "Allow Harbor to control \(service.player) in System Settings › Privacy & Security › Automation."
                     : error)
                    .font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
        }
        .padding(16)
        .onAppear { service.refresh() }
    }
}
