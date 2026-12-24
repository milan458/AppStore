import AppKit
import SwiftUI

// v1.17 Agents: the tile and the panel.

// MARK: - Tile

/// A light that goes round while an agent works.
private struct WorkingRing: View {
    let tint: Color
    let track: Color
    let width: CGFloat
    @State private var turning = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: width)
            Circle().trim(from: 0, to: 0.28)
                .stroke(tint, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(turning ? 270 : -90))
                .animation(still ? nil : Animation.linear(duration: 1.6).repeatForever(autoreverses: false), value: turning)
        }
        .padding(width / 2)
        .onAppear { turning = true }
    }
}

struct AgentsTile: View {
    let ctx: TileContext
    @ObservedObject private var center = AgentCenter.shared

    var body: some View {
        Group {
            switch ctx.size {
            case .small: small
            case .medium: HStack(spacing: ctx.pad) { figure(ctx.inner * 0.92); words }
            case .wide:
                HStack(spacing: ctx.pad) {
                    figure(ctx.inner * 0.92)
                    words.layoutPriority(1)
                    if rest.isEmpty == false {
                        TileDivider()
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(rest) { task in
                                HStack(spacing: 4) {
                                    Circle().fill(color(task)).frame(width: 5, height: 5)
                                    Text(task.title).font(ctx.caption).lineLimit(1)
                                }
                            }
                        }
                        .frame(width: ctx.tile * 1.25, alignment: .leading)
                    }
                }
            }
        }
        .onAppear { if !ctx.isPreview { center.watch(true) } }
        .onDisappear { if !ctx.isPreview { center.watch(false) } }
    }

    private var waiting: Int { ctx.isPreview ? 0 : center.waitingCount }
    private var working: Int { ctx.isPreview ? 0 : center.workingCount }
    private var tasks: [AgentTask] { ctx.isPreview ? [] : center.tasks }
    /// The task the tile talks about: one that asks, then one that works, then the newest.
    private var current: AgentTask? {
        tasks.first { center.isWaiting($0) } ?? tasks.first { $0.state == .working } ?? tasks.first
    }
    private var rest: [AgentTask] { Array(tasks.filter { $0.id != current?.id }.prefix(3)) }

    private func color(_ task: AgentTask) -> Color {
        if center.isWaiting(task) { return ctx.ink.warn }
        switch task.state {
        case .working: return ctx.accent
        case .done: return ctx.ink.ok
        case .failed: return ctx.ink.danger
        case .stopped: return ctx.ink.tertiary
        }
    }

    private func figure(_ side: CGFloat) -> some View {
        ZStack {
            if waiting == 0 && working > 0 {
                WorkingRing(tint: ctx.accent, track: ctx.ink.track, width: max(2, ctx.tile * 0.05))
                WidgetArt(kind: .agents, side: side * 0.68)
            } else {
                WidgetArt(kind: .agents, side: side * 0.94)
            }
        }
        .frame(width: side, height: side)
        .overlay(alignment: .topTrailing) {
            if waiting > 0 {
                Text("\(min(waiting, 9))")
                    .font(.system(size: max(8, ctx.tile * 0.17), weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.85))
                    .frame(width: ctx.tile * 0.27, height: ctx.tile * 0.27)
                    .background(Circle().fill(ctx.ink.warn))
            }
        }
    }

    private var small: some View {
        VStack(spacing: 0) {
            figure(ctx.tile * 0.56)
            Text(waiting > 0 ? "Asks you" : (working > 0 ? "Working" : "Agents"))
                .font(ctx.caption)
                .foregroundStyle(waiting > 0 ? ctx.ink.primary : ctx.ink.secondary)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .tileFill()
    }

    @ViewBuilder
    private var words: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let session = center.others.first(where: { $0.state == .waiting }), center.questions.isEmpty, !ctx.isPreview {
                line("Claude asks you", session.name.isEmpty ? session.folderName : session.name)
            } else if let task = current {
                if let question = center.questions.first(where: { $0.task == task.id }) {
                    line("\(task.agent.title) asks", "To \(question.wants)")
                } else {
                    switch task.state {
                    case .working: line(task.title, task.lastStep)
                    case .done: line("Done", task.title)
                    case .failed: line("Stopped early", task.title)
                    case .stopped: line("Stopped", task.title)
                    }
                }
            } else {
                line("Agents", working > 0 ? "\(working) working" : "Give one a task")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func line(_ first: String, _ second: String) -> some View {
        Text(first).font(ctx.title).lineLimit(1).minimumScaleFactor(0.75)
        Text(second).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(2).minimumScaleFactor(0.85)
    }
}

// MARK: - Panel

struct AgentsDetail: View {
    @ObservedObject private var center = AgentCenter.shared
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .agents) {
                Menu {
                    Toggle("Notify Me", isOn: $center.notify)
                    Button("Clear Finished Tasks") { center.clearFinished() }
                    Button("Look for Claude and Codex Again") { center.find(again: true) }
                    Divider()
                    Button("Agent Settings…") {
                        PopoverController.shared.close()
                        AppDelegate.shared?.settingsModel.widget = .agents
                        AppDelegate.shared?.showSettings(section: .widgets, dockID: nil)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More")
            }
            if let found = center.found, found.paths.isEmpty {
                AgentsMissing()
            } else {
                compose
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(center.questions) { question in
                        AgentQuestionCard(question: question, task: center.tasks.first { $0.id == question.task })
                    }
                    ForEach(center.tasks) { task in
                        AgentTaskRow(task: task, waiting: center.isWaiting(task), open: center.open == task.id)
                    }
                    others
                    if center.tasks.isEmpty && center.others.isEmpty {
                        Text("Tasks you start show up here. You can watch them, answer their questions and reply, without opening Terminal.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                }
            }
        }
        .padding(14)
        .onAppear {
            center.watch(true)
            if center.questions.isEmpty { typing = true }
        }
        .onDisappear { center.watch(false) }
    }

    // MARK: Compose

    private var ready: Bool {
        !center.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !center.folder.isEmpty && center.path(center.agent) != nil
    }

    private var compose: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("What should \(center.agent.title) do?", text: $center.draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .lineLimit(2...5)
                .focused($typing)
                .onSubmit { center.start() }
            HStack(spacing: 6) {
                Menu {
                    ForEach(AgentKind.allCases) { agent in
                        Button { center.agent = agent } label: {
                            Text(center.found != nil && center.path(agent) == nil ? "\(agent.title) (not installed)" : agent.title)
                        }
                        .disabled(center.found != nil && center.path(agent) == nil)
                    }
                } label: { Text(center.agent.title) }
                Menu {
                    ForEach(center.folders, id: \.self) { path in
                        Button(URL(fileURLWithPath: path).lastPathComponent) { center.folder = path }
                    }
                    if !center.folders.isEmpty { Divider() }
                    Button("Choose Folder…") { center.chooseFolder() }
                } label: {
                    Label(center.folder.isEmpty ? "Choose Folder" : URL(fileURLWithPath: center.folder).lastPathComponent, systemImage: "folder")
                }
                .help(center.folder.isEmpty ? "The folder the agent works in" : center.folder)
                Menu {
                    ForEach(AgentMode.allCases) { mode in
                        Button { center.mode = mode } label: { Label(mode.title, systemImage: mode.symbol) }
                    }
                } label: { Label(center.mode.title, systemImage: center.mode.symbol) }
                .help(center.mode.explanation)
                Spacer(minLength: 0)
                Button("Run") { center.start() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!ready)
            }
            .menuStyle(.borderlessButton)
            .font(.system(size: 11))
            .controlSize(.small)
            Text(center.problem ?? center.mode.explanation)
                .font(.system(size: 10.5))
                .foregroundStyle(center.problem == nil ? Color.secondary : HarborTheme.accentWarn)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
    }

    // MARK: Other sessions

    @ViewBuilder
    private var others: some View {
        if !center.others.isEmpty {
            Text("Also open on this Mac").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 4)
            ForEach(center.others) { session in
                HStack(spacing: 8) {
                    Circle().fill(session.state == .waiting ? HarborTheme.accentWarn : (session.state == .working ? HarborTheme.accentWater : Color.secondary.opacity(0.5)))
                        .frame(width: 7, height: 7)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(session.name.isEmpty ? session.folderName : session.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Text("\(session.folderName) · \(says(session))").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Button("Show") { center.show(session) }.controlSize(.small)
                }
                .rowCard()
            }
        }
    }

    private func says(_ session: OtherSession) -> String {
        switch session.state {
        case .waiting: return session.waitingFor.isEmpty ? "needs you" : "needs you: \(session.waitingFor)"
        case .working: return "working"
        case .idle: return "ready for you"
        }
    }
}

/// Shown when neither program is on this Mac.
struct AgentsMissing: View {
    @ObservedObject private var center = AgentCenter.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Install Claude Code or Codex first").font(.system(size: 13, weight: .semibold))
            Text("LagoonDock starts the one already on your Mac, signed in with your own account. It has no agent of its own.")
                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                ForEach(AgentKind.allCases) { agent in
                    Button("Get \(agent.needs)…") {
                        guard let url = agent.site else { return }
                        PopoverController.shared.close()
                        NSWorkspace.shared.open(url)
                    }
                }
                Button("Look Again") { center.find(again: true) }
            }
            .controlSize(.small)
        }
        .rowCard()
    }
}

struct AgentQuestionCard: View {
    let question: AgentQuestion
    let task: AgentTask?

    private var lines: Int { question.detail.split(separator: "\n", omittingEmptySubsequences: false).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "hand.raised.fill").foregroundStyle(HarborTheme.accentWarn)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(question.agent.title) wants to \(question.wants)").font(.system(size: 13, weight: .semibold))
                    if !question.reason.isEmpty {
                        Text(question.reason).font(.system(size: 11)).foregroundStyle(.secondary)
                    } else if let task = task {
                        Text(task.title).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            // All of it, scrolling when long: nobody should say yes to something they can't see.
            ScrollView([.vertical, .horizontal]) {
                Text(question.detail)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize()
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: min(150, CGFloat(lines) * 14 + 18))
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.07)))
            HStack {
                Button("Allow") { AgentCenter.shared.answer(question, .allow) }.buttonStyle(.borderedProminent)
                if question.isEdit {
                    Button("Allow All Edits") { AgentCenter.shared.answer(question, .allowEdits) }
                        .help("For the rest of this run")
                }
                Spacer()
                Button("Don't Allow") { AgentCenter.shared.answer(question, .deny) }
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(HarborTheme.accentWarn.opacity(0.13)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(HarborTheme.accentWarn.opacity(0.45), lineWidth: 1))
    }
}

struct AgentTaskRow: View {
    let task: AgentTask
    let waiting: Bool
    let open: Bool
    @State private var reply = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                AgentCenter.shared.open = open ? nil : task.id
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    mark.frame(width: 16, height: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(task.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(open ? 4 : 1).multilineTextAlignment(.leading)
                        Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open { details }
        }
        .rowCard()
        .contextMenu {
            if task.state == .working {
                Button("Stop") { AgentCenter.shared.stop(task.id) }
            } else {
                Button("Remove") { AgentCenter.shared.remove(task.id) }
            }
        }
    }

    @ViewBuilder
    private var mark: some View {
        if waiting {
            Image(systemName: "hand.raised.fill").foregroundStyle(HarborTheme.accentWarn)
        } else {
            switch task.state {
            case .working: WorkingRing(tint: HarborTheme.accentWater, track: Color.primary.opacity(0.12), width: 2)
            case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(HarborTheme.accentOK)
            case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(HarborTheme.accentDanger)
            case .stopped: Image(systemName: "stop.circle").foregroundStyle(.secondary)
            }
        }
    }

    private var subtitle: String {
        let place = "\(task.agent.title) · \(task.folderName)"
        if waiting { return "\(place) · waiting for you" }
        switch task.state {
        case .working: return open ? place : "\(task.folderName) · \(task.lastStep)"
        case .done, .failed, .stopped:
            guard let ended = task.ended else { return place }
            return "\(place) · took \(Span.short(ended.timeIntervalSince(task.started)))"
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            let steps = Array(task.steps.suffix(12))
            if !steps.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(steps) { step in AgentStepLine(step: step) }
                }
            }
            if !task.result.isEmpty {
                Text(AgentTaskRow.formatted(task.result))
                    .font(.system(size: 12))
                    .foregroundStyle(task.state == .failed ? HarborTheme.accentWarn : Color.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if task.state == .working {
                HStack {
                    Spacer()
                    Button("Stop") { AgentCenter.shared.stop(task.id) }
                }
                .controlSize(.small)
            } else {
                if task.needsSignIn {
                    Button("Sign In in Terminal…") { AgentCenter.shared.signIn(task.agent) }.controlSize(.small)
                }
                if task.session != nil {
                    HStack(spacing: 6) {
                        TextField("Reply to \(task.agent.title)", text: $reply)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                            .onSubmit(send)
                        Button("Send", action: send).disabled(reply.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .controlSize(.small)
                }
                HStack(spacing: 6) {
                    if task.mode == .plan, task.state == .done {
                        Button("Do It") { AgentCenter.shared.reply(task.id, "Go ahead with the plan.", mode: .ask) }
                            .help("Carries the plan out, and asks before each change")
                    }
                    if task.session != nil {
                        Button("Open in Terminal") { AgentCenter.shared.openInTerminal(task) }
                    }
                    if !task.result.isEmpty {
                        Button("Copy") { Clipboard.copy(task.result) }
                    }
                    Spacer()
                    Button("Remove") { AgentCenter.shared.remove(task.id) }
                }
                .controlSize(.small)
            }
        }
    }

    private func send() {
        if AgentCenter.shared.reply(task.id, reply) { reply = "" }
    }

    /// Bold, code and links; line breaks stay as they were written.
    static func formatted(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

private struct AgentStepLine: View {
    let step: AgentStep

    var body: some View {
        switch step.kind {
        case .tool, .note:
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: step.kind == .tool ? "circle.fill" : "minus").font(.system(size: 4)).foregroundStyle(.secondary).frame(width: 8)
                Text(step.text).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
            }
        case .text:
            Text(AgentTaskRow.formatted(step.text)).font(.system(size: 12)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        case .you:
            Text(step.text).font(.system(size: 12))
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(HarborTheme.accentWater.opacity(0.22)))
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

// MARK: - Settings

struct AgentsSettings: View {
    @ObservedObject private var center = AgentCenter.shared

    var body: some View {
        Section("On This Mac") {
            ForEach(AgentKind.allCases) { agent in
                LabeledContent(agent.needs) {
                    if let path = center.path(agent) {
                        Text(path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).foregroundStyle(.secondary).textSelection(.enabled)
                    } else if center.found == nil {
                        Text("Looking…").foregroundStyle(.secondary)
                    } else {
                        Button("Get \(agent.needs)…") { if let url = agent.site { NSWorkspace.shared.open(url) } }.controlSize(.small)
                    }
                }
            }
            Button("Look Again") { center.find(again: true) }.controlSize(.small)
            Text("LagoonDock starts the Claude Code or Codex you installed, signed in as you, and never sees your sign-in. Tasks count towards your own plan.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { center.find() }
        Section("New Tasks") {
            Picker("Start with", selection: $center.mode) {
                ForEach(AgentMode.allCases) { Text($0.title).tag($0) }
            }
            Text(center.mode.explanation + ".").font(.caption).foregroundStyle(.secondary)
            Toggle("Notify me when an agent asks or finishes", isOn: $center.notify)
            Text("Tasks stop when LagoonDock quits. Your own Claude Code or Codex settings apply too, including anything you already allowed there.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
