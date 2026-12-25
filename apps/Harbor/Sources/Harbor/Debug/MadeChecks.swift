#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only: made styles. Reads good and bad answers, runs the maker against a stand-in for
/// `claude`, and draws real answers on several looks.
extension SnapshotRenderer {
    private static let designer = #"""
    #!/usr/bin/env python3
    import json, os, sys, time
    a = sys.argv
    prompt = sys.stdin.read()
    def answer(text, bad=False):
        print(json.dumps({"type": "result", "subtype": "success", "is_error": bad, "result": text})); sys.exit(1 if bad else 0)
    def drawing(y, size=30):
        return {"ground": ["#102A43", "#0B1D2E"], "layers": [{"draw": "water", "path": "R 0 0 500 100", "by": "dayPart", "fill": "#2F80ED"},
                {"draw": "text", "text": "{time}", "x": 50, "y": 40, "size": 30}, {"draw": "text", "text": "{weekdayShort}", "x": 50, "y": y, "size": size}]}
    def style(y, name="Tide"): return json.dumps({"name": name, "small": drawing(y), "medium": drawing(y), "wide": drawing(y)})
    asked = prompt.split("ASKED FOR\n")[-1]
    if "--tools" not in a or a[a.index("--tools") + 1] != "" or "--strict-mcp-config" not in a or os.listdir("."): answer("tools were on, or the folder had files", True)
    if "signed out" in asked: answer("Not logged in · Please run /login", True)
    if "too old" in asked: print("error: unknown option '--tools'", file=sys.stderr); sys.exit(1)
    if "nonsense" in asked: answer("I would rather talk about ships.")
    if "hang" in asked: time.sleep(60)
    if "MEASURED ON THE REAL TILE" in prompt: answer(style(72, "Tide Again"))
    if "THE STYLE SO FAR" in prompt: answer(style(74, "Other Name"))
    if "overlap" in asked: answer(style(42))
    answer("Here it is:\n```json\n" + style(72) + "\n```")
    """#

    static func madeChecks() async {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print("made-check \(ok ? "ok  " : "FAIL") \(name)")
            if !ok { failures += 1 }
        }
        let store = HarborStore.shared, before = store.state
        let maker = StyleMaker.shared, made = MadeStyles.shared, center = AgentCenter.shared
        defer {
            store.state = before
            center.useFound(AgentFinder.Found())
        }

        // Reading
        check("every widget on the list has values", StyleMaker.kinds.count == MadeCatalog.widgets.count && StyleMaker.kinds.allSatisfy { MadeCatalog.shelf($0.rawValue) != nil })
        // Everything promised to Claude has to be there on the real widget.
        for kind in StyleMaker.kinds {
            guard let shelf = MadeCatalog.shelf(kind.rawValue), let live = MadeValues.live(kind, now: Date()) else {
                print("made-check info \(kind.rawValue) has nothing to show here")
                continue
            }
            let missing = shelf.texts.filter { live.texts[$0.name] == nil }.map(\.name) + shelf.parts.filter { live.parts[$0.name] == nil }.map(\.name)
                + shelf.series.filter { live.series[$0.name] == nil }.map(\.name)
            // Claude lays words out by the examples, so real ones must not be much longer.
            for value in shelf.texts {
                let real = live.texts[value.name] ?? ""
                if real.count > max(value.long.count, value.example.count) { print("made-check info \(kind.rawValue).\(value.name) is longer than its example: \(real)") }
            }
            check("\(kind.rawValue): gives every value it offers \(missing)", missing.isEmpty)
        }
        var ids: [WidgetKind: String] = [:]
        for sample in MadeSamples.all {
            guard let kind = WidgetKind(rawValue: sample.widget) else { continue }
            let read = MadeReader.read(sample.answer, widget: sample.widget, spans: kind.madeSpans, ask: "")
            check("\(sample.widget): a real answer reads in all three sizes", read.style?.drawings.count == 3)
            if let style = read.style {
                made.save(style)
                ids[kind] = style.id
                let again = MadeReader.read(MadeBrief.json(style), widget: style.widget, spans: kind.madeSpans, ask: "", id: style.id).style
                check("\(sample.widget): copied and pasted, it is the same", again?.drawings == style.drawings && again?.name == style.name)
            }
        }

        // In the menus
        if let id = ids[.clock], let cpu = ids[.cpu] {
            check("it is offered with the clock's own styles", WidgetKind.clock.styleOptions(for: .small).last?.id == id && WidgetKind.weather.styleOptions(for: .medium).count == 5)
            check("where there was one drawing, that one can still be chosen", WidgetKind.clock.styleOptions(for: .wide).map(\.id) == ["standard", id]
                  && WidgetKind.clock.styleInUse("", size: .wide) == "standard" && WidgetKind.cpu.styleOptions(for: .wide).last?.id == cpu)
            check("the clock's own styles are untouched", WidgetKind.clock.styleOptions.count == 5 && WidgetKind.clock.styleInUse("flip", size: .small) == "flip")
        }

        await madePictures(ids)

        // Making
        let files = FileManager.default
        let bin = files.temporaryDirectory.appendingPathComponent("designer \(ProcessInfo.processInfo.processIdentifier)")
        try? files.createDirectory(at: bin, withIntermediateDirectories: true)
        try? designer.write(to: bin.appendingPathComponent("claude"), atomically: true, encoding: .utf8)
        try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appendingPathComponent("claude").path)
        defer { try? files.removeItem(at: bin) }
        center.useFound(AgentFinder.Found())
        maker.choose(.battery)
        maker.choose(.clock)
        maker.show(nil)
        maker.ask = "a tide"
        maker.make(changing: false)
        check("without Claude Code it says so", !maker.isWorking && maker.problem?.contains("isn't on this Mac") == true && maker.ask == "a tide")
        center.useFound(AgentFinder.look(in: [bin.path, "/usr/bin", "/bin", "/usr/local/bin", "/opt/homebrew/bin"]))
        func run(_ ask: String, changing: Bool = false) async {
            maker.ask = ask
            maker.make(changing: changing)
            _ = await until(20) { !maker.isWorking }
        }
        let count = made.all.count
        await run("a tide")
        check("a style is made, kept and shown \(maker.problem ?? "")", made.all.count == count + 1 && maker.shown?.name == "Tide" && maker.shown?.ask == "a tide" && maker.ask.isEmpty)
        let first = maker.shown
        await run("lower the day", changing: true)
        check("a change keeps its name and place", made.all.count == count + 1 && maker.shown?.id == first?.id && maker.shown?.name == "Tide" && maker.shown?.drawings != first?.drawings)
        maker.undo()
        check("and can be undone", maker.shown == first && maker.before == nil)
        maker.show(nil)
        await run("overlap")
        check("words on top of each other are sent back to be put right", maker.shown?.name == "Tide Again")
        let kept = made.all.count
        maker.show(nil)
        for (ask, says) in [("signed out", "sign in"), ("too old", "claude update"), ("nonsense", "not a drawing")] {
            await run(ask)
            check("\(ask): \(maker.problem ?? "nothing said")", maker.problem?.contains(says) == true && made.all.count == kept && maker.ask == ask)
        }
        maker.ask = "hang"
        maker.make(changing: false)
        check("it can be stopped", maker.isWorking)
        maker.stop()
        await wait(0.5)
        check("and then nothing is left running", !maker.isWorking && maker.problem == nil && made.all.count == kept)
        maker.take("hello")
        check("pasting something else says so", maker.problem != nil && made.all.count == kept)
        if let id = ids[.weather], let style = made.style(id) {
            maker.take(MadeBrief.json(style))
            check("a pasted style knows its widget", made.all.count == kept + 1 && maker.kind == .weather && maker.shown?.id != id)
        }

        // Wearing and deleting
        if let id = first?.id, let dock = store.state.docks.first {
            WidgetActions.insert(.clock, size: .small, style: id, toDock: dock.id, near: nil)
            func worn() -> Int { store.state.docks.flatMap(\.items).filter { $0.widgetStyle == id }.count }
            check("a dock can wear it", worn() == 1)
            maker.forget(id)
            check("deleting it gives the widget its own style back", worn() == 0 && made.style(id) == nil)
        }
        let saved = Persistence.load([MadeStyle].self, from: MadeStyles.fileName) ?? []
        check("they are on disk", saved.map(\.id) == made.all.map(\.id))

        // The page
        let model = SettingsModel()
        model.section = .maker
        maker.show(ids[.clock])
        for dark in [false, true] {
            await shoot("settings-maker-\(dark ? "dark" : "light")", SettingsView(model: model).frame(width: 1000, height: 1250), look: NSAppearance(named: dark ? .darkAqua : .aqua))
        }
        maker.choose(.battery)
        maker.show(nil)
        maker.ask = "hang"
        maker.make(changing: false)
        await wait(1.2)
        await shoot("settings-maker-working", SettingsView(model: model).frame(width: 1000, height: 720), look: NSAppearance(named: .darkAqua))
        maker.stop()
        await run("signed out")
        await shoot("settings-maker-problem", SettingsView(model: model).frame(width: 1000, height: 720), look: NSAppearance(named: .aqua))
        maker.show(nil)
        for style in made.all { made.remove(style.id) }
        check("and all can go", made.all.isEmpty && WidgetKind.clock.styleOptions(for: .wide).isEmpty)
        print("made-check failures: \(failures)")
    }

    private static func madePictures(_ ids: [WidgetKind: String]) async {
        let looks = ["Lagoon", "Coral", "Salt Flat", "Terminal"]
        for name in looks {
            var dock = DockConfig()
            Look.named(name).apply(to: &dock)
            await shoot("made-\(name.lowercased().replacingOccurrences(of: " ", with: "-"))", MadeSheet(config: dock, ids: ids, framed: true), look: nil)
        }
        var bare = DockConfig()
        Look.named("Coral").apply(to: &bare)
        await shoot("made-no-tiles", MadeSheet(config: bare, ids: ids, framed: false), look: nil)
        for theme in [HarborThemeID.darkGlass, .clearGlass, .contrast] {
            await shoot("made-theme-\(theme.rawValue)", MadeSheet(config: DockConfig(), ids: ids, framed: true, theme: theme), look: HarborTheme.appearance(theme))
        }
        // The water moves.
        if let id = ids[.clock], let drawing = MadeStyles.shared.drawing(id, .clock, .wide), let shelf = MadeCatalog.shelf("clock") {
            let started = Date()
            var scene = MadeScene()
            for i in 0..<200 { scene = MadeScene.make(drawing, width: 430, values: shelf.sample(), palette: .dark, time: Double(i) / 30) }
            print("made-check info working out one frame: \(Int(Date().timeIntervalSince(started) * 1_000_000 / 200)) microseconds, \(scene.pieces.count) pieces")
        }
    }
}

private struct MadeSheet: View {
    let config: DockConfig
    let ids: [WidgetKind: String]
    let framed: Bool
    var theme: HarborThemeID? = nil
    private let kinds: [WidgetKind] = [.clock, .weather, .nowPlaying, .cpu, .calendar]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(kinds) { kind in
                HStack(spacing: 10) {
                    ForEach(WidgetSize.allCases) { size in
                        let span = CGFloat(kind.span(for: size))
                        WidgetTile(kind: kind, size: size, style: ids[kind] ?? "", tile: 60, isPreview: true, framed: framed, themeOverride: theme)
                            .frame(width: 60 * span + 6 * (span - 1), height: 60)
                    }
                }
            }
        }
        .environment(\.dockLook, config.look)
        .padding(16)
        .background(ColorFill(hex: config.tintHex, hex2: config.tintHex2))
    }
}
#endif
