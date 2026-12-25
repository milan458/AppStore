import AppKit
import SwiftUI

// v1.17 Agents: the tile and the panel.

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

// MARK: - Tile

struct AgentsTile: View {
    let ctx: TileContext
    @ObservedObject private var center = AgentCenter.shared
    @ObservedObject private var chats = ChatWatch.shared
    @ObservedObject private var cloud = CloudWatch.shared
    @ObservedObject private var pet = AgentPet.shared

    /// The bubble's room on the tile. The spider on the dock starts from the same place.
    static func figureSide(_ size: WidgetSize, tile: CGFloat) -> CGFloat {
        size == .small ? tile * 0.56 : (tile - max(4, tile * 0.12) * 2) * 0.98
    }

    var body: some View {
        Group {
            switch ctx.size {
            case .small: small
            case .medium, .wide: HStack(spacing: ctx.pad) { figure; words }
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
        tasks.first { center.isWaiting($0) } ?? tasks.first { $0.state == .working } ?? (center.unread ? tasks.first : nil)
    }

    /// Dark digits on a light badge, white ones on a dark badge.
    private var badgeInk: Color {
        guard let c = NSColor(ctx.ink.warn).usingColorSpace(.sRGB) else { return .black }
        let light = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
        return light > 0.55 ? Color.black.opacity(0.85) : Color.white
    }

    private var unread: Bool { !ctx.isPreview && (center.unread || !chats.unseen.isEmpty) && waiting == 0 }
    private var mode: PetBubble.Mode {
        if ctx.isPreview { return .asleep }
        if pet.isOut { return .empty }
        return waiting > 0 ? .asking : (working > 0 ? .busy : .asleep)
    }

    private var figure: some View {
        let side = AgentsTile.figureSide(ctx.size, tile: ctx.tile)
        return PetBubble(mode: mode, side: side, moving: !ctx.isPreview)
        .frame(width: side, height: side)
        .overlay(alignment: .topTrailing) {
            if waiting > 0 {
                Text("\(min(waiting, 9))")
                    .font(.system(size: max(8, ctx.tile * 0.17), weight: .bold))
                    .foregroundStyle(badgeInk)
                    .frame(width: ctx.tile * 0.27, height: ctx.tile * 0.27)
                    .background(Circle().fill(ctx.ink.warn))
            } else if unread && working == 0 {
                Image(systemName: "checkmark")
                    .font(.system(size: max(7, ctx.tile * 0.13), weight: .heavy))
                    .foregroundStyle(Color.black.opacity(0.8))
                    .frame(width: ctx.tile * 0.25, height: ctx.tile * 0.25)
                    .background(Circle().fill(Color(hex: "#6FE07A")))
            }
        }
    }

    private var small: some View {
        VStack(spacing: 0) {
            figure
            Text(waiting > 0 ? "Asks you" : (working > 0 ? "Working" : (unread ? "Done" : "Agents")))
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
            } else if let chat = cloud.waiting.first, center.questions.isEmpty, !ctx.isPreview {
                line("Claude asks you", chat.name)
            } else if let item = chats.asking.first ?? (current == nil ? chats.unseen.first : nil), center.questions.isEmpty, !ctx.isPreview {
                line(item.title, item.text)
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
                line("Agents", working > 0 ? (working == 1 ? cloud.working.first?.name ?? "1 working" : "\(working) working") : "Give it a task")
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
    @ObservedObject private var chats = ChatWatch.shared
    @ObservedObject private var cloud = CloudWatch.shared
    @ObservedObject private var store = HarborStore.shared
    @FocusState private var typing: Bool
    /// How tall the two parts would like to be.
    @State private var top: CGFloat = 0
    @State private var list: CGFloat = 0

    private func fit() {
        guard top > 0, list > 0 else { return }
        PanelFit.shared.ask(top + list + 10 + 14 * 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                WidgetHeader(kind: .agents) {
                    Menu {
                        Toggle("Notify Me", isOn: $center.notify)
                        Button("Clear Finished Tasks") {
                            center.clearFinished()
                            chats.clear()
                        }
                        Button(chats.claudeApp == nil ? "Open claude.ai/code" : "Open Claude App") { chats.openCloud() }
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
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                top = height
                fit()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(center.questions) { question in
                        AgentQuestionCard(question: question, task: center.tasks.first { $0.id == question.task })
                    }
                    ForEach(center.tasks) { task in
                        AgentTaskRow(task: task, waiting: center.isWaiting(task), open: center.open == task.id)
                    }
                    news
                    inTheCloud
                    others
                    if center.tasks.isEmpty && center.others.isEmpty && chats.news.isEmpty && cloud.chats.isEmpty {
                        Text("Tasks you start show up here. You can watch them, answer their questions and reply, without opening Terminal.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                }
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                    list = height
                    fit()
                }
            }
        }
        .padding(14)
        .onAppear {
            center.watch(true)
            center.look(true)
            center.loadRepos()
            if center.questions.isEmpty { typing = true }
        }
        .onDisappear {
            center.watch(false)
            center.look(false)
        }
    }

    // MARK: Compose

    /// Off it goes: the panel closes so the spider can come out.
    private func run() {
        if inCloud {
            if center.openInCloud() { PopoverController.shared.close() }
            return
        }
        if center.start() != nil { AgentPet.shared.clearTheWay() }
    }

    private var inCloud: Bool { !center.repo.isEmpty }

    private var ready: Bool {
        if inCloud { return !center.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return onThisMac
    }

    private var onThisMac: Bool {
        !center.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !center.folder.isEmpty && center.path(center.agent) != nil
    }

    private var compose: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("What should \(center.agent.title) do?", text: $center.draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .lineLimit(2...5)
                .focused($typing)
                .onSubmit { run() }
            HStack(spacing: 6) {
                Menu {
                    ForEach(AgentKind.allCases) { agent in
                        Button {
                            center.agent = agent
                            if agent == .codex { center.repo = "" }
                        } label: {
                            Text(center.found != nil && center.path(agent) == nil ? "\(agent.title) (not installed)" : agent.title)
                        }
                        .disabled(center.found != nil && center.path(agent) == nil)
                    }
                } label: { Text(center.agent.title) }
                place
                if !inCloud {
                    Menu {
                        ForEach(AgentMode.allCases) { mode in
                            Button { center.mode = mode } label: { Label(mode.title, systemImage: mode.symbol) }
                        }
                    } label: { Label(center.mode.title, systemImage: center.mode.symbol) }
                    .help(center.mode.explanation)
                }
                Spacer(minLength: 0)
                Button(inCloud ? "Open in Claude" : "Run") { run() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!ready)
            }
            .menuStyle(.borderlessButton)
            .font(.system(size: 11))
            .controlSize(.small)
            Text(center.problem ?? center.sent ?? (inCloud ? "Runs in Claude's cloud. You choose the environment on the page that opens." : center.mode.explanation))
                .font(.system(size: 10.5))
                .foregroundStyle(center.problem == nil ? Color.secondary : HarborTheme.accentWarn)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
    }

    /// Where the task runs: a folder here, or a GitHub repository in Claude's cloud.
    private var place: some View {
        Menu {
            Section("On This Mac") {
                ForEach(center.folders, id: \.self) { path in
                    Button(URL(fileURLWithPath: path).lastPathComponent) { center.choose(folder: path) }
                }
                Button("Choose Folder…") { center.chooseFolder() }
            }
            Section("In Claude's Cloud") {
                ForEach(center.nearRepos.prefix(8), id: \.self) { repo in
                    Button(repo) { center.choose(repo: repo) }
                }
                if !center.myRepos.isEmpty {
                    Menu("My GitHub Repositories") {
                        ForEach(center.myRepos, id: \.self) { repo in
                            Button(repo) { center.choose(repo: repo) }
                        }
                    }
                } else if !GitHubService.shared.isConfigured {
                    Button("Connect GitHub to List Yours…") {
                        PopoverController.shared.close()
                        AppDelegate.shared?.settingsModel.widget = .github
                        AppDelegate.shared?.showSettings(section: .widgets, dockID: nil)
                    }
                }
                Button("Other Repository…") { center.askForRepo() }
            }
        } label: {
            if inCloud {
                Label(center.repo.split(separator: "/").last.map(String.init) ?? center.repo, systemImage: "cloud")
            } else {
                Label(center.folder.isEmpty ? "Choose Where" : URL(fileURLWithPath: center.folder).lastPathComponent, systemImage: "folder")
            }
        }
        .help(inCloud ? center.repo : (center.folder.isEmpty ? "Where the agent works" : center.folder))
    }

    // MARK: Other sessions

    @ViewBuilder
    private var news: some View {
        if !chats.news.isEmpty {
            Text("From your chats").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 4)
            ForEach(chats.news) { item in
                HStack(spacing: 8) {
                    Image(systemName: item.kind == .asks ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(item.kind == .asks ? HarborTheme.accentWarn : HarborTheme.accentWater)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        if !item.text.isEmpty { Text(item.text).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2) }
                    }
                    Spacer(minLength: 0)
                    Text(item.date, style: .time).font(.system(size: 10)).foregroundStyle(.secondary)
                    Button("Open") { chats.open(item) }.controlSize(.small)
                    Button { chats.remove(item.id) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Remove").accessibilityLabel("Remove")
                }
                .rowCard()
            }
        }
        if store.state.settings.readsClaudeNotices && !WindowAX.isTrusted {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(HarborTheme.accentWarn)
                Text("Claude's notifications need the Accessibility permission").font(.system(size: 12, weight: .medium)).lineLimit(2)
                Spacer(minLength: 0)
                Button("Allow…") { chats.turnOnNotices() }.controlSize(.small)
            }
            .rowCard()
        }
    }

    /// Chats in Claude's cloud: the ones that ask, then the ones at work.
    @ViewBuilder
    private var inTheCloud: some View {
        switch cloud.state {
        case .off where !store.state.settings.listsCloudChats:
            if center.path(.claude) != nil {
                cloudRow("cloud", "See your cloud chats here", "Which ones are running, and when they finish") {
                    Button("Turn On") { cloud.turnOn() }
                }
                .help("Keeps one Claude Code session called LagoonDock connected to your account. It uses none of your plan.")
            }
        case .off, .connecting:
            if store.state.settings.listsCloudChats {
                cloudRow("cloud", "Finding your cloud chats…", "This takes about 15 seconds") { ProgressView().controlSize(.small) }
            }
        case .empty:
            cloudRow("cloud", "No cloud chats found", "If you have some, Claude Code may need you to turn on Remote Control") {
                Button("Open Terminal") { center.connectInTerminal() }
            }
        case .failed:
            cloudRow("exclamationmark.triangle", "Couldn't list your cloud chats", "Claude Code may have a question for you in Terminal") {
                Button("Open Terminal") { center.connectInTerminal() }
                Button("Try Again") { cloud.retry() }
            }
        case .on:
            let busy = cloud.waiting + cloud.working
            HStack {
                Text("In Claude's cloud").font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
                Text(busy.isEmpty ? "None running" : "\(cloud.chats.count - busy.count) idle").font(.system(size: 11))
            }
            .foregroundStyle(.secondary).padding(.top, 4)
            ForEach(Array(busy.prefix(8).enumerated()), id: \.offset) { _, chat in
                HStack(spacing: 8) {
                    Circle().fill(chat.state == .waiting ? HarborTheme.accentWarn : HarborTheme.accentWater).frame(width: 7, height: 7)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(chat.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Text(chat.state == .waiting ? "needs you" : "working").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button("Open") { chats.openCloud() }.controlSize(.small)
                }
                .rowCard()
            }
        }
    }

    private func cloudRow<Buttons: View>(_ symbol: String, _ title: String, _ text: String, @ViewBuilder buttons: () -> Buttons) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(HarborTheme.accentWater)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(text).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            buttons().controlSize(.small)
        }
        .rowCard()
    }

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
        case .idle, .over: return "ready for you"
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

    private func answer(_ answer: AgentAnswer) {
        AgentCenter.shared.answer(question, answer)
        if AgentCenter.shared.questions.isEmpty { AgentPet.shared.clearTheWay() }
    }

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
                    .frame(minWidth: 336, alignment: .leading)
            }
            .frame(height: min(150, CGFloat(lines) * 14 + 18))
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.07)))
            HStack {
                Button("Allow") { answer(.allow) }.buttonStyle(.borderedProminent)
                if question.isEdit {
                    Button("Allow All Edits") { answer(.allowEdits) }
                        .help("For the rest of this run")
                }
                Spacer()
                Button("Don't Allow") { answer(.deny) }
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
            if task.needsSignIn {
                Text(AgentText.signInHelp(task.agent))
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(task.result)
            } else if !task.result.isEmpty {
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
                    HStack(spacing: 6) {
                        Button("Sign In…") { AgentCenter.shared.signIn(task.agent) }.buttonStyle(.borderedProminent)
                            .help("Opens Terminal, which opens the sign-in page in your browser")
                        Button("Try Again") { AgentCenter.shared.retry(task.id) }
                    }
                    .controlSize(.small)
                } else if task.session != nil {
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
                    if task.session != nil, !task.needsSignIn {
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
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        Section("The Spider") {
            Toggle("Let it out on the dock", isOn: $store.state.settings.spiderComesOut)
            Text(store.state.settings.spiderComesOut
                 ? "It comes out while an agent works, stops when one needs you and goes home when the last task is done. Clicks go through it to your icons and windows, except when it has a question."
                 : "It stays in its bubble on the widget and still shows what your agents are doing.")
                .font(.caption).foregroundStyle(.secondary)
            LabeledContent("Colour") { SpiderColors(hex: $store.state.settings.spiderHex) }
            HStack(spacing: 14) {
                ForEach([PetBubble.Mode.asleep, .busy, .asking, .empty], id: \.self) { mode in PetBubble(mode: mode, side: 50, moving: true) }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
        }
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
            HStack {
                Button("Look Again") { center.find(again: true) }
                if center.path(.claude) != nil { Button("Sign In to Claude Code…") { center.signIn(.claude) } }
            }
            .controlSize(.small)
            Text("LagoonDock starts the Claude Code or Codex you installed, signed in as you, and never sees your sign-in. Tasks count towards your own plan.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { center.find() }
        Section("Your Other Claude Chats") {
            Toggle("The spider tells you when a chat asks or finishes", isOn: $store.state.settings.spiderTellsChats)
            Text("Chats in Claude Code on this Mac are found by themselves.").font(.caption).foregroundStyle(.secondary)
            Toggle("Show my cloud chats", isOn: Binding(get: { store.state.settings.listsCloudChats }, set: { on in
                if on { CloudWatch.shared.turnOn() } else { CloudWatch.shared.turnOff() }
            }))
            Text("LagoonDock keeps one Claude Code session open without a window, connected to your account through Claude Code's Remote Control, and asks it only for the list. It appears among your chats as “LagoonDock”, has no tools, works in an empty folder and uses none of your plan. The list has names but no links, so Open brings up the Claude app.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Also notice the Claude app's notifications", isOn: Binding(get: { store.state.settings.readsClaudeNotices }, set: { on in
                if on { ChatWatch.shared.turnOnNotices() } else { store.state.settings.readsClaudeNotices = false }
            }))
            if store.state.settings.readsClaudeNotices && !WindowAX.isTrusted {
                HStack {
                    Label("Needs the Accessibility permission", systemImage: "exclamationmark.triangle").foregroundStyle(HarborTheme.accentWarn)
                    Spacer()
                    Button("Allow…") { PermissionCenter.shared.request(.accessibility) }.controlSize(.small)
                }
            }
            Text("LagoonDock notices the notifications the Claude app shows on this Mac. Keep the Claude app open and its notifications on in System Settings, shown as banners or alerts. A Focus that hides them hides them here too. LagoonDock looks only at notifications from Claude, and at a browser's to see if they are from claude.ai. What it reads stays on this Mac.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section("In Claude's Cloud") {
            Text("In the panel, choose a GitHub repository instead of a folder. LagoonDock opens claude.ai/code with the repository and your task filled in; you choose the environment and send it there. Follow it there or in the Claude app. With “Show my cloud chats” on, the panel lists it while it runs.")
                .font(.caption).foregroundStyle(.secondary)
        }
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
