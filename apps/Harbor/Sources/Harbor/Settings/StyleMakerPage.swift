import AppKit
import SwiftUI

/// Settings › Style Maker: describe a widget style and have Claude design it.
struct StyleMakerPage: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var maker = StyleMaker.shared
    @ObservedObject private var made = MadeStyles.shared
    @ObservedObject private var store = HarborStore.shared
    @ObservedObject private var center = AgentCenter.shared
    @State private var renaming: String?
    @State private var name = ""
    @State private var deleting: MadeStyle?
    @State private var copied = false

    private var config: DockConfig {
        (store.state.docks.first { $0.id == model.dockID } ?? DockConfig()).resolved(dark: SystemLook.isDark)
    }

    private var places: [DockItem] {
        (store.state.docks.flatMap { $0.items } + store.state.floating.map { $0.item }).filter { $0.kind == .widget && $0.widget == maker.kind }
    }

    var body: some View {
        Form {
            Section {
                Picker("Widget", selection: Binding(get: { maker.kind }, set: { maker.choose($0) })) {
                    ForEach(StyleMaker.kinds) { Text($0.title).tag($0) }
                }
                .disabled(maker.isWorking)
                stage
                if let style = maker.shown { controls(style) }
            }
            Section(maker.shown == nil ? "What should it look like?" : "What should change?") { asking }
            Section("Your styles") {
                if made.all.isEmpty { Text("The styles you make are kept here.").foregroundStyle(.secondary) }
                ForEach(made.all) { row($0) }
            }
            connection
        }
        .formStyle(.grouped)
        .onAppear { center.find() }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) {
                if let style = deleting { maker.forget(style.id) }
                deleting = nil
            }
        } message: {
            Text("Widgets that use it go back to the style of the dock's look.")
        }
    }

    // MARK: The style on show

    private var stage: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                tile(.small)
                tile(.medium)
            }
            tile(.wide)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background(MiniWallpaper())
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            if maker.isWorking {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.45))
                    .overlay(MakerProgress(title: maker.stage.title, since: maker.started ?? Date()))
            }
        }
    }

    private func tile(_ size: WidgetSize) -> some View {
        let side: CGFloat = 72, span = CGFloat(maker.kind.span(for: size)), config = self.config
        return WidgetTile(kind: maker.kind, size: size, style: maker.shown?.id ?? "", tile: side, isPreview: true)
            .frame(width: side * span + 8 * (span - 1), height: side)
            .padding(8)
            .background(DockBackgroundView(config: config, targeted: false))
            .environment(\.dockLook, config.look)
            .environment(\.colorScheme, config.colorScheme(store.state.widgets.theme))
            .allowsHitTesting(false)
            .accessibilityLabel("\(maker.kind.title), \(size.title)")
    }

    private func controls(_ style: MadeStyle) -> some View {
        let on = !places.isEmpty && places.allSatisfy { $0.widgetStyle == style.id }
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(style.name).font(.system(size: 13, weight: .semibold))
                if !style.ask.isEmpty { Text(style.ask).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            }
            Spacer()
            if maker.before != nil { Button("Undo Change") { maker.undo() } }
            Button("Start a New One") { maker.show(nil) }
            if on {
                Label("In use", systemImage: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
            } else if places.isEmpty {
                Menu("Add to a Dock") {
                    ForEach(store.state.docks) { dock in
                        Button(dock.name) { WidgetActions.insert(maker.kind, size: .medium, style: style.id, toDock: dock.id, near: nil) }
                    }
                }
                .fixedSize()
                .disabled(store.state.docks.isEmpty)
            } else {
                Button("Use It") { use(style) }.buttonStyle(.borderedProminent)
            }
        }
        .disabled(maker.isWorking)
    }

    private func use(_ style: MadeStyle) {
        guard let kind = WidgetKind(rawValue: style.widget) else { return }
        WidgetActions.setStyleEverywhere(style.id, kind: kind)
        for i in store.state.floating.indices where store.state.floating[i].item.widget == kind { store.state.floating[i].item.widgetStyle = style.id }
    }

    // MARK: Asking

    @ViewBuilder
    private var asking: some View {
        TextField("", text: $maker.ask, prompt: Text(maker.shown == nil ? StyleMakerPage.idea(maker.kind) : "Make the numbers bigger, and use my dock's colours"), axis: .vertical)
            .labelsHidden()
            .lineLimit(2...5)
            .textFieldStyle(.plain)
            .font(.system(size: 14))
            .disabled(maker.isWorking)
            .accessibilityLabel(maker.shown == nil ? "What should it look like?" : "What should change?")
        if let problem = maker.problem {
            Label {
                Text(problem)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange)
            }
            .font(.callout)
            if problem == StyleMaker.signInProblem {
                Button("Sign In…") { center.signIn(.claude) }
            }
        }
        HStack {
            Text("Takes a minute or two and counts towards your own Claude plan.").font(.caption).foregroundStyle(.secondary)
            Spacer()
            if maker.isWorking {
                Button("Stop") { maker.stop() }
            } else {
                Button(maker.shown == nil ? "Make It" : "Change It") { maker.make(changing: maker.shown != nil) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(maker.ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    static func idea(_ kind: WidgetKind) -> String {
        switch kind {
        case .clock: return "A clock that fills with water as the day goes on"
        case .weather: return "Paper hills with the sun moving across the sky"
        case .calendar: return "A page torn from a desk calendar"
        case .progress, .dateInfo: return "An hourglass with sand for the year"
        case .pomodoro, .timer, .stopwatch: return "A candle that burns down while I work"
        case .countdown: return "A little boat that sails to an island"
        case .nowPlaying: return "A cassette tape with the title on its label"
        case .water: return "A fish bowl that fills up"
        case .habits, .reminders: return "A row of plants that bloom when things are done"
        case .fasting: return "A moon that slowly fills"
        case .moonPhase: return "The moon over a calm sea"
        case .battery: return "The screen of an old handheld game"
        default: return "The dials of an old ship's engine room"
        }
    }

    // MARK: The list

    private func row(_ style: MadeStyle) -> some View {
        let kind = WidgetKind(rawValue: style.widget) ?? .clock, config = self.config
        return HStack(spacing: 12) {
            WidgetTile(kind: kind, size: .small, style: style.id, tile: 44, isPreview: true)
                .frame(width: 44, height: 44)
                .environment(\.dockLook, config.look)
                .environment(\.colorScheme, config.colorScheme(store.state.widgets.theme))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if renaming == style.id {
                TextField("Name", text: $name)
                    .labelsHidden()
                    .frame(maxWidth: 200)
                    .onSubmit { finishRename(style) }
                Button("Done") { finishRename(style) }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(style.name)
                    Text(kind.title).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if maker.shownID != style.id { Button("Show") { maker.show(style.id) } }
            Menu {
                Button("Rename…") {
                    name = style.name
                    renaming = style.id
                }
                Button("Copy, to Share") { copy(MadeBrief.json(style)) }
                Divider()
                Button("Delete…", role: .destructive) { deleting = style }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("More for \(style.name)")
        }
        .disabled(maker.isWorking)
    }

    private func finishRename(_ style: MadeStyle) {
        made.rename(style.id, name)
        renaming = nil
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Claude

    @ViewBuilder
    private var connection: some View {
        Section("Claude") {
            LabeledContent("Claude Code on this Mac") {
                if let path = center.path(.claude) {
                    Text(path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).foregroundStyle(.secondary).textSelection(.enabled)
                } else if center.found == nil {
                    Text("Looking…").foregroundStyle(.secondary)
                } else {
                    HStack {
                        Button("Look Again") { center.find(again: true) }
                        Button("Get Claude Code…") { if let url = AgentKind.claude.site { NSWorkspace.shared.open(url) } }
                    }
                    .controlSize(.small)
                }
            }
            LabeledContent("What Claude is sent") { Text("Your words, and the names of what the widget can show").foregroundStyle(.secondary) }
            LabeledContent("Your notes, events, songs and tokens") { Text("Never sent").foregroundStyle(.secondary) }
            LabeledContent("What comes back") { Text("A drawing. It is never run as code").foregroundStyle(.secondary) }
        }
        Section("Without Claude Code") {
            Text("Copy the question, paste it into any Claude chat, then copy the whole answer and paste it here. Styles that other people copied for you go in the same way.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(copied ? "Copied" : "Copy the Question") {
                    copy(maker.question())
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                }
                Button("Paste a Style") { maker.take(NSPasteboard.general.string(forType: .string) ?? "") }
                    .disabled(maker.isWorking)
            }
        }
    }
}

/// What is going on, and for how long.
private struct MakerProgress: View {
    let title: String
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: since, by: 1)) { timeline in
            VStack(spacing: 8) {
                ProgressView().controlSize(.small).environment(\.colorScheme, .dark)
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(Format.duration(Int(max(0, timeline.date.timeIntervalSince(since))))).font(.system(size: 12)).monospacedDigit().opacity(0.8)
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.82)))
        }
    }
}
