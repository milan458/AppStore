import AppKit
import SwiftUI

struct OutputChunk: Identifiable {
    let id = UUID()
    let text: String
    let isError: Bool
}

final class OutputSession: ObservableObject {
    let title: String
    let subtitle: String
    let started = Date()
    @Published var chunks: [OutputChunk] = []
    @Published var running = true
    @Published var exitStatus: Int32? = nil
    @Published var message: String? = nil
    var process: Process?
    /// Characters shown so far; the window stops appending after `maxShown` to stay responsive.
    private var shownCount = 0
    private var truncated = false
    private static let maxShown = 2_000_000

    init(title: String, subtitle: String) {
        self.title = title
        self.subtitle = subtitle
    }

    func append(_ text: String, isError: Bool) {
        DispatchQueue.main.async {
            if self.truncated { return }
            self.shownCount += text.count
            if self.shownCount > OutputSession.maxShown {
                self.truncated = true
                self.chunks.append(OutputChunk(text: "\n[Output truncated — too much to display]\n", isError: true))
                return
            }
            self.chunks.append(OutputChunk(text: text, isError: isError))
        }
    }

    func finish(status: Int32, message: String?) {
        DispatchQueue.main.async {
            self.running = false
            self.exitStatus = status
            self.message = message
            OutputPanelController.shared.sessionFinished(self)
        }
    }

    var fullText: String { chunks.map { $0.text }.joined() }

    func stop() {
        if let p = process, p.isRunning { ProcessTree.terminate(p.processIdentifier) }
    }
}

final class OutputPanelController: NSObject, NSWindowDelegate {
    static let shared = OutputPanelController()
    private var panel: NSPanel?
    private var closeWork: DispatchWorkItem?
    let state = OutputPanelState()

    /// Must be called on main.
    func show(_ session: OutputSession) {
        closeWork?.cancel()
        state.pinned = false
        state.session = session
        if panel == nil {
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 320),
                            styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.title = "Switchboard Output"
            p.level = .floating
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.contentView = NSHostingView(rootView: OutputPanelView(state: state))
            p.delegate = self
            if let screen = NSScreen.main {
                let vf = screen.visibleFrame
                p.setFrameOrigin(NSPoint(x: vf.maxX - 540, y: vf.maxY - 340))
            }
            panel = p
        }
        panel?.orderFrontRegardless()
    }

    func sessionFinished(_ session: OutputSession) {
        guard state.session === session else { return }
        scheduleAutoClose()
    }

    func scheduleAutoClose() {
        closeWork?.cancel()
        let secs = ConfigStore.shared.config.settings.outputAutoCloseSeconds
        guard secs > 0, !state.pinned else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if !self.state.pinned && !(self.state.session?.running ?? false) {
                self.panel?.orderOut(nil)
            }
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + secs, execute: work)
    }

    func pinChanged() {
        if state.pinned { closeWork?.cancel() } else { scheduleAutoClose() }
    }

    func close() {
        closeWork?.cancel()
        panel?.orderOut(nil)
    }
}

final class OutputPanelState: ObservableObject {
    @Published var session: OutputSession?
    @Published var pinned = false
}

struct OutputPanelView: View {
    @ObservedObject var state: OutputPanelState

    var body: some View {
        if let s = state.session {
            OutputSessionView(session: s, state: state)
        } else {
            Text("No output yet").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct OutputSessionView: View {
    @ObservedObject var session: OutputSession
    @ObservedObject var state: OutputPanelState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: statusSymbol)
                    .foregroundStyle(statusColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.title).font(.headline).lineLimit(1)
                    Text(statusText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if session.running {
                    ProgressView().controlSize(.small)
                    Button("Stop") { session.stop() }
                }
                Toggle("Keep Open", isOn: Binding(get: { state.pinned }, set: { v in
                    state.pinned = v
                    OutputPanelController.shared.pinChanged()
                }))
                .toggleStyle(.checkbox)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(session.fullText, forType: .string)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .help("Copy output")
            }
            .padding(10)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(session.chunks) { c in
                            Text(c.text)
                                .font(.system(.body, design: .monospaced))
                                .foregroundStyle(c.isError ? Color.red : Color.primary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(c.id)
                        }
                        if let m = session.message {
                            Text(m)
                                .font(.system(.callout, design: .monospaced))
                                .foregroundStyle(.red)
                                .padding(.top, 6)
                        }
                        if session.chunks.isEmpty && !session.running && session.message == nil {
                            Text("(no output)").foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                }
                .onChange(of: session.chunks.count) { _, _ in
                    if let last = session.chunks.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
        .frame(minWidth: 380, minHeight: 200)
    }

    var statusSymbol: String {
        if session.running { return "play.circle" }
        return (session.exitStatus ?? 0) == 0 && session.message == nil ? "checkmark.circle.fill" : "xmark.octagon.fill"
    }

    var statusColor: Color {
        if session.running { return .accentColor }
        return (session.exitStatus ?? 0) == 0 && session.message == nil ? .green : .red
    }

    var statusText: String {
        if session.running { return "Running · \(session.subtitle)" }
        let secs = Date().timeIntervalSince(session.started)
        return "\(session.subtitle) · exit \(session.exitStatus ?? 0) · \(String(format: "%.1f", secs)) s"
    }
}
