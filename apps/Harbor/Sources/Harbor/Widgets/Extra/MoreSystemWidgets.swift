import AVFoundation
import AppKit
import Darwin
import ImageIO
import SwiftUI

// MARK: - Drives

struct DriveInfo: Identifiable {
    let url: URL
    let name: String
    let total: Double
    let free: Double
    let ejectable: Bool
    var id: String { url.path }
    var used: Double { total > 0 ? 1 - free / total : 0 }
}

@MainActor
final class DrivesModel: ObservableObject {
    static let shared = DrivesModel()
    @Published private(set) var drives: [DriveInfo] = []
    @Published var message = ""

    private init() {
        reload()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            _ = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { DrivesModel.shared.reload() }
            }
        }
    }

    func reload() {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                                      .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                        options: [.skipHiddenVolumes]) ?? []
        var out: [DriveInfo] = []
        for url in urls {
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            let external = v.volumeIsInternal == false
            let ejectable = (v.volumeIsEjectable ?? false) || (v.volumeIsRemovable ?? false) || external
            out.append(DriveInfo(url: url, name: v.volumeName ?? url.lastPathComponent,
                                 total: Double(v.volumeTotalCapacity ?? 0), free: Double(v.volumeAvailableCapacity ?? 0),
                                 ejectable: ejectable && url.path != "/"))
        }
        drives = out
    }

    func eject(_ drive: DriveInfo) {
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: drive.url)
            message = "\(drive.name) is safe to unplug."
        } catch {
            message = error.localizedDescription
        }
        reload()
    }
}

struct DrivesTile: View {
    let ctx: TileContext
    @ObservedObject private var model = DrivesModel.shared

    var body: some View {
        let external = model.drives.filter { $0.ejectable }
        SimpleTile(ctx: ctx, value: "\(external.count)", label: external.count == 1 ? "external" : "externals",
                   detail: external.first?.name ?? "No external drives")
    }
}

struct DrivesDetail: View {
    @ObservedObject private var model = DrivesModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .drives)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(model.drives) { drive in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(drive.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                Spacer()
                                Button("Open") { NSWorkspace.shared.open(drive.url) }.controlSize(.small)
                                if drive.ejectable {
                                    Button("Eject") { model.eject(drive) }.controlSize(.small)
                                }
                            }
                            MeterBar(value: drive.used, tint: drive.used > 0.9 ? HarborTheme.accentDanger : Color.accentColor)
                            Text("\(Format.bytes(drive.free)) free of \(Format.bytes(drive.total))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .rowCard()
                    }
                }
            }
            if !model.message.isEmpty {
                Text(model.message).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .onAppear {
            model.message = ""
            model.reload()
        }
    }
}

// MARK: - About this Mac

enum MacFacts {
    static func sysctl(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return "" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return "" }
        return String(cString: buffer)
    }

    static var bootDate: Date? {
        var tv = timeval()
        var size = MemoryLayout<timeval>.stride
        guard sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(tv.tv_sec))
    }

    static func uptime(_ now: Date) -> String {
        guard let boot = bootDate else { return "–" }
        let seconds = Int(max(0, now.timeIntervalSince(boot)))
        let days = seconds / 86400
        return days > 0 ? "\(days)d \((seconds % 86400) / 3600)h" : Span.short(Double(seconds))
    }

    static var osVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return v.patchVersion > 0 ? "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)" : "\(v.majorVersion).\(v.minorVersion)"
    }
}

struct MacInfoTile: View {
    let ctx: TileContext
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        SimpleTile(ctx: ctx, value: MacFacts.uptime(ticker.now), label: "Uptime", detail: "macOS \(MacFacts.osVersion)")
    }
}

struct MacInfoDetail: View {
    private let chip = MacFacts.sysctl("machdep.cpu.brand_string")
    private let model = MacFacts.sysctl("hw.model")

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(kind: .macInfo)
            CopyRow(label: "Chip", value: chip)
            CopyRow(label: "Model identifier", value: model)
            CopyRow(label: "macOS", value: MacFacts.osVersion)
            CopyRow(label: "Memory", value: "\(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB")
            CopyRow(label: "CPU cores", value: "\(ProcessInfo.processInfo.processorCount)")
            CopyRow(label: "Uptime", value: MacFacts.uptime(Date()))
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Top processes

struct ProcessRow: Identifiable, Sendable {
    let id: Int
    let cpu: Double
    let name: String
}

@MainActor
final class ProcessesModel: ObservableObject {
    static let shared = ProcessesModel()
    @Published private(set) var rows: [ProcessRow] = []
    private var busy = false
    private var last = Date.distantPast

    func refresh(every seconds: Double) {
        guard !busy, Date().timeIntervalSince(last) >= seconds else { return }
        busy = true
        last = Date()
        DispatchQueue.global(qos: .utility).async {
            let result = ProcessesModel.read()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    ProcessesModel.shared.rows = result
                    ProcessesModel.shared.busy = false
                }
            }
        }
    }

    nonisolated private static func read() -> [ProcessRow] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-Aceo", "pid=,pcpu=,comm=", "-r"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(data: data, encoding: .utf8) ?? ""
        var out: [ProcessRow] = []
        for line in text.split(separator: "\n").prefix(12) {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let pid = Int(parts[0]) else { continue }
            let cpu = Double(parts[1].replacingOccurrences(of: ",", with: ".")) ?? 0
            out.append(ProcessRow(id: pid, cpu: cpu, name: parts[2].trimmingCharacters(in: .whitespaces)))
        }
        return out
    }
}

struct ProcessesTile: View {
    let ctx: TileContext
    @ObservedObject private var model = ProcessesModel.shared

    var body: some View {
        Group {
            if let top = model.rows.first {
                SimpleTile(ctx: ctx, value: "\(Int(top.cpu.rounded()))%", label: top.name,
                           detail: model.rows.dropFirst().prefix(2).map { "\($0.name) \(Int($0.cpu.rounded()))%" }.joined(separator: "\n"))
            } else {
                ToolTile(ctx: ctx)
            }
        }
        .onReceive(Ticker.shared.$now) { _ in
            if !ctx.isPreview { model.refresh(every: 15) }
        }
    }
}

struct ProcessesDetail: View {
    @ObservedObject private var model = ProcessesModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(kind: .processes) {
                Button("Activity Monitor") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                }
                .buttonStyle(.borderless)
            }
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(model.rows) { row in
                        HStack {
                            Text(row.name).font(.system(size: 12)).lineLimit(1)
                            Spacer()
                            Text("\(row.cpu.formatted(.number.precision(.fractionLength(1))))%")
                                .font(.system(size: 12, weight: .medium)).monospacedDigit()
                        }
                        .rowCard()
                    }
                }
            }
            Text("Share of one CPU core, so busy apps can pass 100%.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .onReceive(Ticker.shared.$now) { _ in model.refresh(every: 3) }
    }
}

// MARK: - Photo frame

@MainActor
final class PhotoFrameStore: ObservableObject {
    static let shared = PhotoFrameStore()
    static let fileName = "photo-frame.json"

    @Published private(set) var folder: String
    @Published private(set) var image: NSImage?
    private var urls: [URL] = []
    private var index = 0
    private var last = Date.distantPast

    private init() {
        folder = Persistence.load([String].self, from: PhotoFrameStore.fileName)?.first ?? ""
        scan()
    }

    var count: Int { urls.count }

    func choose() {
        guard let url = FolderPicker.pick(message: "Choose a folder of photos for the frame.") else { return }
        folder = url.path
        Persistence.save([folder], to: PhotoFrameStore.fileName)
        scan()
        next()
    }

    private func scan() {
        guard !folder.isEmpty else { return }
        let types: Set<String> = ["jpg", "jpeg", "png", "heic", "tiff", "webp"]
        let all = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil,
                                                                options: [.skipsHiddenFiles])) ?? []
        urls = Array(all.filter { types.contains($0.pathExtension.lowercased()) }.shuffled().prefix(1000))
        index = 0
    }

    func tick() {
        if !urls.isEmpty, Date().timeIntervalSince(last) >= 30 { next() }
    }

    func next() {
        guard !urls.isEmpty else { return }
        last = Date()
        index = (index + 1) % urls.count
        let url = urls[index]
        DispatchQueue.global(qos: .utility).async {
            let picture = PhotoFrameStore.thumbnail(url)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let picture = picture {
                        PhotoFrameStore.shared.image = NSImage(cgImage: picture, size: .zero)
                    }
                }
            }
        }
    }

    /// Decodes a small copy, so large photos never sit in memory at full size.
    nonisolated private static func thumbnail(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 800]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

@MainActor
enum FolderPicker {
    static func pick(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = message
        panel.prompt = "Choose"
        NSApp.activate()
        return panel.runModal() == .OK ? panel.url : nil
    }
}

struct PhotoFrameTile: View {
    let ctx: TileContext
    @ObservedObject private var store = PhotoFrameStore.shared

    var body: some View {
        Group {
            if let image = store.image {
                Color.clear
                    .overlay(Image(nsImage: image).resizable().interpolation(.medium).aspectRatio(contentMode: .fill))
                    .clipped()
                    // Runs to the tile's edge; the tile itself clips the corners.
                    .padding(-ctx.pad)
            } else {
                ToolTile(ctx: ctx)
            }
        }
        .onReceive(Ticker.shared.$now) { _ in store.tick() }
    }
}

struct PhotoFrameDetail: View {
    @ObservedObject private var store = PhotoFrameStore.shared

    var body: some View {
        VStack(spacing: 10) {
            WidgetHeader(kind: .photoFrame)
            if let image = store.image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 8) {
                    HarborIcon(kind: .photoFrame, side: 44).foregroundStyle(.secondary)
                    Text(store.folder.isEmpty ? "Choose a folder of photos" : "No photos in this folder")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                Button("Choose Folder…") { store.choose() }
                Spacer()
                Button("Next Photo") { store.next() }.disabled(store.count == 0)
            }
            Text("Changes every 30 seconds.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
    }
}

// MARK: - Ambient noise

enum NoiseColor: Int, CaseIterable, Identifiable {
    case white, pink, brown
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .white: return "White"
        case .pink: return "Pink"
        case .brown: return "Brown"
        }
    }
}

/// Generates samples on the audio thread. Nothing here allocates or touches the main actor.
final class NoiseGenerator: @unchecked Sendable {
    private let color: NoiseColor
    private var seed: UInt32 = 0x9E37_79B9
    private var b0: Float = 0
    private var b1: Float = 0
    private var b2: Float = 0
    private var brown: Float = 0

    init(color: NoiseColor) { self.color = color }

    private func white() -> Float {
        seed ^= seed << 13
        seed ^= seed >> 17
        seed ^= seed << 5
        return Float(seed) / Float(UInt32.max) * 2 - 1
    }

    private func next() -> Float {
        let w = white()
        switch color {
        case .white:
            return w * 0.25
        case .pink:
            b0 = 0.99765 * b0 + w * 0.0990460
            b1 = 0.96300 * b1 + w * 0.2965164
            b2 = 0.57000 * b2 + w * 1.0526913
            return (b0 + b1 + b2 + w * 0.1848) * 0.08
        case .brown:
            brown = (brown + 0.02 * w) / 1.02
            return brown * 2.2
        }
    }

    func makeNode() -> AVAudioSourceNode {
        AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for frame in 0..<Int(frameCount) {
                let sample = self.next()
                for buffer in buffers {
                    let channel = UnsafeMutableBufferPointer<Float>(buffer)
                    channel[frame] = sample
                }
            }
            return noErr
        }
    }
}

@MainActor
final class AmbientModel: ObservableObject {
    static let shared = AmbientModel()
    @Published private(set) var playing = false
    @Published private(set) var color = NoiseColor.brown
    @Published var volume: Double = 0.5 {
        didSet { engine?.mainMixerNode.outputVolume = Float(volume) }
    }
    private var engine: AVAudioEngine?

    func toggle() { playing ? stop() : play() }

    func select(_ value: NoiseColor) {
        color = value
        if playing {
            stop()
            play()
        }
    }

    private func play() {
        let engine = AVAudioEngine()
        let node = NoiseGenerator(color: color).makeNode()
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = Float(volume)
        do {
            try engine.start()
            self.engine = engine
            playing = true
        } catch {
            NSLog("LagoonDock: ambient sound could not start: \(error)")
        }
    }

    private func stop() {
        engine?.stop()
        engine = nil
        playing = false
    }
}

struct AmbientTile: View {
    let ctx: TileContext
    @ObservedObject private var model = AmbientModel.shared

    var body: some View {
        HStack(spacing: ctx.pad) {
            IconToggleButton(symbol: model.playing ? "pause.fill" : "play.fill", icon: model.playing ? nil : .ambient,
                             isOn: model.playing, tint: ctx.accent,
                             diameter: ctx.inner * (ctx.size == .small ? 0.86 : 0.72),
                             help: model.playing ? "Stop the noise" : "Play \(model.color.title.lowercased()) noise") {
                model.toggle()
            }
            if ctx.size != .small {
                StatBlock(label: "Ambient", value: model.playing ? model.color.title : "Off", ctx: ctx)
                Spacer(minLength: 0)
            }
        }
        .tileFill()
    }
}

struct AmbientDetail: View {
    @ObservedObject private var model = AmbientModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WidgetHeader(kind: .ambient)
            Picker("", selection: Binding(get: { model.color }, set: { model.select($0) })) {
                ForEach(NoiseColor.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            HStack {
                Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                Slider(value: $model.volume, in: 0...1)
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
            }
            Button(model.playing ? "Stop" : "Play") { model.toggle() }.buttonStyle(.borderedProminent)
            Text("Generated live on your Mac, so it never loops.").font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - File rows

struct FileRow: View {
    let url: URL

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: IconCache.icon(forPath: url.path)).resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(url.lastPathComponent).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Text(url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
            Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless).help("Show in Finder")
        }
        .rowCard()
        .contentShape(Rectangle())
        .onTapGesture { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(object: url as NSURL) }
    }
}

/// Count when small, the first few files as icons otherwise.
struct FileStripTile: View {
    let ctx: TileContext
    let urls: [URL]
    let label: String

    var body: some View {
        if urls.isEmpty {
            ToolTile(ctx: ctx)
        } else if ctx.size == .small {
            CountGlyph(count: "\(urls.count)", label: label, ctx: ctx)
        } else {
            HStack(spacing: ctx.pad * 0.6) {
                ForEach(Array(urls.prefix(ctx.size == .wide ? 5 : 3)), id: \.path) { url in
                    Button { NSWorkspace.shared.open(url) } label: {
                        VStack(spacing: 1) {
                            Image(nsImage: IconCache.icon(forPath: url.path)).resizable().aspectRatio(contentMode: .fit)
                            Text(url.lastPathComponent).font(ctx.text(0.11)).foregroundStyle(ctx.ink.secondary)
                                .lineLimit(1).truncationMode(.middle)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TilePressStyle())
                    .help(url.lastPathComponent)
                    .onDrag { NSItemProvider(object: url as NSURL) }
                }
            }
        }
    }
}

// MARK: - Recent files (Spotlight)

@MainActor
final class RecentFilesModel: ObservableObject {
    static let shared = RecentFilesModel()
    @Published private(set) var files: [URL] = []
    private var query: NSMetadataQuery?
    private var observer: NSObjectProtocol?
    private var last = Date.distantPast

    func refresh(every seconds: Double) {
        guard query == nil, Date().timeIntervalSince(last) >= seconds else { return }
        last = Date()
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(format: "kMDItemLastUsedDate >= %@", DayKey.daysAgo(7) as NSDate)
        q.searchScopes = [NSMetadataQueryUserHomeScope]
        q.sortDescriptors = [NSSortDescriptor(key: "kMDItemLastUsedDate", ascending: false)]
        observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main) { _ in
            MainActor.assumeIsolated { RecentFilesModel.shared.collect() }
        }
        query = q
        if !q.start() { finish() }
    }

    private func collect() {
        guard let q = query else { return }
        q.disableUpdates()
        var out: [URL] = []
        for i in 0..<min(q.resultCount, 200) {
            guard let item = q.result(at: i) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { continue }
            if path.contains("/Library/") || path.hasSuffix(".app") { continue }
            out.append(URL(fileURLWithPath: path))
            if out.count >= 25 { break }
        }
        files = out
        finish()
    }

    private func finish() {
        query?.stop()
        query = nil
        if let o = observer { NotificationCenter.default.removeObserver(o) }
        observer = nil
    }
}

struct RecentFilesTile: View {
    let ctx: TileContext
    @ObservedObject private var model = RecentFilesModel.shared

    var body: some View {
        FileStripTile(ctx: ctx, urls: model.files, label: "recent")
            .onReceive(Ticker.shared.$now) { _ in model.refresh(every: 120) }
    }
}

struct RecentFilesDetail: View {
    @ObservedObject private var model = RecentFilesModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(kind: .recentFiles)
            if model.files.isEmpty {
                Text("Files you open will show up here (from Spotlight, last 7 days).")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(model.files, id: \.path) { FileRow(url: $0) }
                }
            }
        }
        .padding(16)
        .onAppear { model.refresh(every: 5) }
    }
}

// MARK: - Folder peek

@MainActor
final class FolderPeekModel: ObservableObject {
    static let shared = FolderPeekModel()
    static let fileName = "folder-peek.json"
    @Published private(set) var folder: String
    @Published private(set) var files: [URL] = []

    private init() {
        folder = Persistence.load([String].self, from: FolderPeekModel.fileName)?.first ?? ""
        reload()
    }

    var name: String { folder.isEmpty ? "Folder" : URL(fileURLWithPath: folder).lastPathComponent }

    func choose() {
        guard let url = FolderPicker.pick(message: "Choose a folder to keep on your dock.") else { return }
        folder = url.path
        Persistence.save([folder], to: FolderPeekModel.fileName)
        reload()
    }

    func reload() {
        guard !folder.isEmpty else { return }
        let all = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder),
                                                                includingPropertiesForKeys: [.contentModificationDateKey],
                                                                options: [.skipsHiddenFiles])) ?? []
        let dated = all.map { url -> (URL, Date) in
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            return (url, date ?? .distantPast)
        }
        files = Array(dated.sorted { $0.1 > $1.1 }.map { $0.0 }.prefix(100))
    }
}

struct FolderPeekTile: View {
    let ctx: TileContext
    @ObservedObject private var model = FolderPeekModel.shared

    var body: some View {
        FileStripTile(ctx: ctx, urls: model.files, label: model.name)
    }
}

struct FolderPeekDetail: View {
    @ObservedObject private var model = FolderPeekModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(kind: .folderPeek) {
                Button("Choose…") { model.choose() }.controlSize(.small)
            }
            if model.folder.isEmpty {
                Text("Choose a folder to see its newest files here.").font(.callout).foregroundStyle(.secondary)
            } else {
                Text(model.name).font(.system(size: 13, weight: .semibold))
            }
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(model.files, id: \.path) { FileRow(url: $0) }
                }
            }
        }
        .padding(16)
        .onAppear { model.reload() }
    }
}

// MARK: - Quick links

struct QuickLink: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var address: String
}

@MainActor
final class QuickLinkStore: ObservableObject {
    static let shared = QuickLinkStore()
    static let fileName = "quick-links.json"
    @Published private(set) var links: [QuickLink]

    private init() {
        links = Persistence.load([QuickLink].self, from: QuickLinkStore.fileName) ?? []
    }

    func add(_ text: String) {
        let address = text.contains("://") ? text : "https://" + text
        guard let url = URL(string: address), let host = url.host else { return }
        let title = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        links.append(QuickLink(title: title, address: address))
        Persistence.save(links, to: QuickLinkStore.fileName)
    }

    func remove(_ id: UUID) {
        links.removeAll { $0.id == id }
        Persistence.save(links, to: QuickLinkStore.fileName)
    }

    func open(_ link: QuickLink) {
        if let url = URL(string: link.address) { NSWorkspace.shared.open(url) }
    }
}

struct QuickLinksTile: View {
    let ctx: TileContext
    @ObservedObject private var store = QuickLinkStore.shared

    var body: some View {
        if store.links.isEmpty {
            ToolTile(ctx: ctx)
        } else if ctx.size == .small {
            CountGlyph(count: "\(store.links.count)", label: "links", ctx: ctx)
        } else {
            HStack(spacing: ctx.pad * 0.7) {
                ForEach(Array(store.links.prefix(ctx.size == .wide ? 5 : 3))) { link in
                    Button { store.open(link) } label: {
                        Text(String(link.title.prefix(1)).uppercased())
                            .font(ctx.number(0.26))
                            .foregroundStyle(ctx.accent)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(RoundedRectangle(cornerRadius: ctx.tile * 0.14, style: .continuous).fill(ctx.ink.well))
                    }
                    .buttonStyle(TilePressStyle())
                    .help(link.title)
                }
            }
        }
    }
}

struct QuickLinksDetail: View {
    @ObservedObject private var store = QuickLinkStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .quickLinks)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(store.links) { link in
                        HStack {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(link.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                Text(link.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button("Open") { store.open(link) }.controlSize(.small)
                            TrashButton { store.remove(link.id) }
                        }
                        .rowCard()
                    }
                }
            }
            AddField(prompt: "example.com") { store.add($0) }
        }
        .padding(16)
    }
}
