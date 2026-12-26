import Foundation

/// A set of menus for one kind of work, installed together.
struct ActionPack: Identifiable {
    let id: String
    let name: String
    let symbol: String
    let summary: String
    let contents: [String]
    let make: () -> [BarItem]

    /// True when every menu of the pack is there already (by name).
    func isInstalled(in config: Config) -> Bool {
        let names = Set(config.bars.map { $0.name })
        return make().allSatisfy { names.contains($0.name) }
    }

    /// Adds the menus that aren't there yet and shows them in the active profile. Returns the new ones.
    @discardableResult
    func install(into store: ConfigStore) -> [BarItem] {
        let names = Set(store.config.bars.map { $0.name })
        let fresh = make().filter { !names.contains($0.name) }
        var c = store.config
        c.bars += fresh
        if let active = c.activeProfileID, let i = c.profiles.firstIndex(where: { $0.id == active }) { c.profiles[i].barIDs += fresh.map { $0.id } }
        store.config = c
        return fresh
    }
}

enum ActionPacks {
    private static func shell(_ script: String, _ output: OutputMode) -> Step {
        Templates.step(.shellScript) { $0.text = script; $0.output = output }
    }
    private static func link(_ title: String, _ symbol: String, _ url: String) -> MenuNode {
        Templates.action(title, symbol, [Templates.step(.openURL) { $0.target = url }])
    }
    private static func note(_ text: String) -> Step { Templates.step(.notify) { $0.text = text } }

    static func devTools() -> BarItem {
        var bar = BarItem(name: "Dev Servers", symbol: "terminal.fill")
        bar.nodes = [
            .header("Local servers"),
            Templates.action("What Is Listening on My Ports", "network", [shell("lsof -nP -iTCP -sTCP:LISTEN | awk 'NR==1 || !seen[$1$9]++ {printf \"%-22s %-8s %s\\n\", $1, $2, $9}'", .window)]),
            link("Open localhost…", "globe", "http://localhost:{port=3000}"),
            Templates.action("Stop the Server on Port 3000", "xmark.octagon", [
                shell("pids=$(lsof -tiTCP:3000 -sTCP:LISTEN)\n[ -z \"$pids\" ] && { echo \"Nothing is listening on port 3000\"; exit 0; }\nkill $pids && echo \"Stopped port 3000\"", .notification)
            ], confirm: true),
            .separator(),
            .header("Clipboard"),
            Templates.action("Decode Base64", "lock.open", [shell("pbpaste | base64 --decode", .window)]),
            Templates.action("Read a JWT", "key.horizontal", [shell("pbpaste | python3 -c 'import sys,base64,json\nfor p in sys.stdin.read().strip().split(\".\")[:2]:\n    print(json.dumps(json.loads(base64.urlsafe_b64decode(p+\"=\"*(-len(p)%4))),indent=2))'", .window)]),
            Templates.action("Timestamp to Date", "calendar.badge.clock", [shell("t=$(pbpaste | tr -dc 0-9 | cut -c1-10)\ndate -r \"${t:-0}\"", .notification)]),
            .separator(),
            .header("Look up"),
            link("Search MDN…", "book", "https://developer.mozilla.org/search?q={query}"),
            link("Search Apple Developer…", "book", "https://developer.apple.com/search/?q={query}"),
            link("Search Stack Overflow…", "questionmark.bubble", "https://stackoverflow.com/search?q={query}")
        ]
        return bar
    }

    static func design() -> BarItem {
        var bar = BarItem(name: "Design", symbol: "paintbrush.pointed.fill")
        let exportWeb = """
        f=$(osascript -e 'POSIX path of (choose file with prompt "Choose an image" of type {"public.image"})') || exit 0
        out="${f%.*}-1600.jpg"
        sips -s format jpeg -s formatOptions 80 -Z 1600 "$f" --out "$out" >/dev/null && open -R "$out" && echo "Saved $(basename "$out")"
        """
        bar.nodes = [
            .header("Capture"),
            Templates.action("Capture Area to Clipboard", "rectangle.dashed", [shell("screencapture -ic", .none)]),
            Templates.action("Capture Window without Shadow", "macwindow", [shell("screencapture -iocW", .none)]),
            Templates.action("Record the Screen…", "record.circle", [Templates.step(.openApp) { $0.appPath = "/System/Applications/Utilities/Screenshot.app" }]),
            .separator(),
            .header("Colors & images"),
            Templates.action("Pick a Color, Copy as Hex", "eyedropper", [
                Templates.step(.appleScript) {
                    $0.text = "set c to choose color\nset h to \"#\"\nrepeat with v in c\n    set n to (v div 257)\n    set h to h & (character ((n div 16) + 1) of \"0123456789ABCDEF\") & (character ((n mod 16) + 1) of \"0123456789ABCDEF\")\nend repeat\nreturn h"
                    $0.output = .clipboard
                },
                note("Copied {output}")
            ]),
            Templates.action("Image Size for the Web…", "photo", [shell(exportWeb, .notification)]),
            .separator(),
            .header("Start something"),
            link("New Figma File", "plus.square", "https://figma.new"),
            link("New FigJam Board", "scribble", "https://figjam.new"),
            link("Check Contrast", "circle.lefthalf.filled", "https://webaim.org/resources/contrastchecker/"),
            .separator(),
            Templates.toggleAction(.darkMode),
            Templates.toggleAction(.desktopIcons)
        ]
        return bar
    }

    static func meetings() -> BarItem {
        var bar = BarItem(name: "Meetings", symbol: "video.fill")
        let quiet: [Step] = [
            Templates.step(.systemToggle) { $0.toggle = .desktopIcons; $0.toggleMode = .off },
            Templates.step(.systemToggle) { $0.toggle = .keepAwake; $0.toggleMode = .on },
            note("Ready to present: desktop icons hidden, Mac stays awake.")
        ]
        let back: [Step] = [
            Templates.step(.systemToggle) { $0.toggle = .desktopIcons; $0.toggleMode = .on },
            Templates.step(.systemToggle) { $0.toggle = .keepAwake; $0.toggleMode = .off },
            note("Back to normal.")
        ]
        bar.nodes = [
            Templates.action("Join Next Meeting", "video", [Step(type: .joinMeeting)]),
            .header("Start a call"),
            link("New Google Meet", "plus.circle", "https://meet.new"),
            link("New Zoom Meeting", "plus.circle", "https://zoom.us/start/videomeeting"),
            link("New Teams Meeting", "plus.circle", "https://teams.microsoft.com/l/meeting/new"),
            .separator(),
            .header("Sharing your screen"),
            Templates.action("Get Ready to Present", "rectangle.inset.filled.and.person.filled", quiet),
            Templates.action("Done Presenting", "checkmark.circle", back),
            Templates.toggleAction(.mute),
            .separator(),
            .header("Notes"),
            Templates.action("Type Meeting Notes Outline", "list.bullet.rectangle", [Templates.step(.typeText) { $0.text = "{topic=Meeting} – {date}\n\nWho:\n\nDecisions:\n- \n\nNext steps:\n- " }]),
            Templates.action("Type “Running Late”", "figure.run", [Templates.step(.typeText) { $0.text = "I’m running about {minutes=5} minutes late, please start without me." }])
        ]
        return bar
    }

    static func writing() -> BarItem {
        var bar = BarItem(name: "Writing Help", symbol: "wand.and.stars")
        func ai(_ title: String, _ symbol: String, _ task: AITextTask, _ result: AITextResult) -> MenuNode {
            Templates.action(title, symbol, [Templates.step(.aiText) { $0.aiTask = task; $0.aiResult = result }])
        }
        bar.nodes = [
            .header("With the selected text"),
            ai("Fix Spelling and Grammar", "checkmark.seal", .proofread, .replace),
            ai("Rewrite More Clearly", "pencil.line", .rewrite, .replace),
            ai("Make Shorter", "arrow.down.right.and.arrow.up.left", .shorten, .replace),
            ai("Make More Professional", "briefcase", .professional, .replace),
            .separator(),
            ai("Translate to English", "character.bubble", .translate, .show),
            ai("Summarize", "text.alignleft", .summarize, .show)
        ]
        return bar
    }

    static let developer = ActionPack(id: "pack.developer", name: "Developer", symbol: "hammer.fill",
                                      summary: "Ports, local servers, tokens and docs, plus the Developer and System Stats menus.",
                                      contents: ["Developer", "Dev Servers", "System Stats"],
                                      make: { [Templates.developer(), devTools(), Templates.liveSystem()] })
    static let designer = ActionPack(id: "pack.designer", name: "Designer", symbol: "paintbrush.pointed.fill",
                                     summary: "Screen captures, a color picker, web-sized images and new design files.",
                                     contents: ["Design"], make: { [design()] })
    static let meeting = ActionPack(id: "pack.meeting", name: "Meetings", symbol: "video.fill",
                                    summary: "Join the next call, start a new one, prepare the screen for presenting, notes outline and time zones.",
                                    contents: ["Meetings", "World Clock"], make: { [meetings(), Templates.liveClock()] })
    static let write = ActionPack(id: "pack.writing", name: "Writing Help", symbol: "wand.and.stars",
                                  summary: "Correct, rewrite, translate or summarize selected text with the on-device model.",
                                  contents: ["Writing Help"], make: { [writing()] })

    static var all: [ActionPack] { [developer, designer, meeting] + (AITextService.isSupported ? [write] : []) }
}
