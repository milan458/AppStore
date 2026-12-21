import Foundation
import AppKit

/// Built-in starter templates. Each call returns fresh identifiers.
struct Template: Identifiable {
    let id: String
    let name: String
    let symbol: String
    let summary: String
    let make: () -> BarItem
}

enum Templates {
    static func step(_ type: StepType, _ configure: (inout Step) -> Void) -> Step {
        var s = Step(type: type)
        configure(&s)
        return s
    }

    static func action(_ title: String, _ symbol: String, _ steps: [Step], confirm: Bool = false) -> MenuNode {
        var n = MenuNode(kind: .action, title: title, symbol: symbol, steps: steps)
        n.confirm = confirm
        return n
    }

    static func toggleAction(_ t: SystemToggle, title: String? = nil, confirm: Bool = false) -> MenuNode {
        action(title ?? t.label, t.symbol, [step(.systemToggle) { $0.toggle = t; $0.toggleMode = .toggle }], confirm: confirm)
    }

    static func appPath(_ candidates: [String]) -> String {
        for c in candidates where FileManager.default.fileExists(atPath: c) { return c }
        return candidates.first ?? ""
    }

    // MARK: Templates

    static func systemToggles() -> BarItem {
        var bar = BarItem(name: "System", symbol: "switch.2")
        bar.nodes = [
            .header("Appearance"),
            toggleAction(.darkMode),
            toggleAction(.desktopIcons),
            toggleAction(.dockAutohide),
            .header("Finder"),
            toggleAction(.hiddenFiles),
            toggleAction(.restartFinder),
            .separator(),
            .header("Power & Sound"),
            toggleAction(.keepAwake),
            toggleAction(.mute),
            toggleAction(.sleepDisplay),
            toggleAction(.lockScreen),
            toggleAction(.screenSaver),
            .separator(),
            toggleAction(.emptyTrash, confirm: true)
        ]
        return bar
    }

    static func developer() -> BarItem {
        var bar = BarItem(name: "Developer", symbol: "hammer.fill")
        let terminal = appPath(["/System/Applications/Utilities/Terminal.app", "/Applications/Utilities/Terminal.app"])
        bar.nodes = [
            action("Terminal at Home", "terminal", [step(.openInTerminal) { $0.target = "~"; $0.appPath = terminal }]),
            action("Open Project…", "folder.badge.gearshape", [step(.openFile) { $0.target = "~/{folder=Developer}" }]),
            .separator(),
            action("Copy Local IP", "network", [step(.shellScript) {
                $0.text = "ipconfig getifaddr en0 || ipconfig getifaddr en1"
                $0.output = .clipboard
            }, step(.notify) { $0.text = "Copied {output}" }]),
            action("Copy Public IP", "globe", [step(.httpRequest) {
                $0.target = "https://api.ipify.org"
                $0.output = .clipboard
            }, step(.notify) { $0.text = "Copied {output}" }]),
            action("Flush DNS Cache", "arrow.triangle.2.circlepath", [step(.appleScript) {
                $0.text = "do shell script \"dscacheutil -flushcache; killall -HUP mDNSResponder\" with administrator privileges"
            }]),
            action("Disk Usage of Home", "internaldrive", [step(.shellScript) {
                $0.text = "du -sh ~/* 2>/dev/null | sort -hr | head -20"
                $0.output = .window
            }]),
            .separator(),
            MenuNode(kind: .submenu, title: "Clipboard Tools", symbol: "doc.on.clipboard", children: [
                action("UPPERCASE Clipboard", "textformat.size.larger", [step(.shellScript) {
                    $0.text = "pbpaste | tr '[:lower:]' '[:upper:]' | pbcopy"
                    $0.output = .none
                }]),
                action("lowercase Clipboard", "textformat.size.smaller", [step(.shellScript) {
                    $0.text = "pbpaste | tr '[:upper:]' '[:lower:]' | pbcopy"
                    $0.output = .none
                }]),
                action("Strip Formatting", "textformat", [step(.shellScript) {
                    $0.text = "pbpaste | pbcopy"
                    $0.output = .none
                }]),
                action("Pretty-print JSON", "curlybraces", [step(.shellScript) {
                    $0.text = "pbpaste | python3 -m json.tool | pbcopy"
                    $0.output = .none
                }])
            ]),
            .separator(),
            toggleAction(.hiddenFiles)
        ]
        return bar
    }

    static func quickLinks() -> BarItem {
        var bar = BarItem(name: "Quick Links", symbol: "link")
        bar.nodes = [
            action("Search Google", "magnifyingglass", [step(.openURL) { $0.target = "https://www.google.com/search?q={query}" }]),
            action("Search GitHub", "chevron.left.forwardslash.chevron.right", [step(.openURL) { $0.target = "https://github.com/search?q={query}&type=repositories" }]),
            action("Translate Clipboard", "character.bubble", [step(.openURL) { $0.target = "https://translate.google.com/?sl=auto&tl=en&text={clipboard}" }]),
            .separator(),
            .header("Deep Links"),
            action("Join Zoom Meeting", "video", [step(.openURL) { $0.target = "zoommtg://zoom.us/join?confno={meetingId}&pwd={password}" }]),
            action("Slack Channel", "number", [step(.openURL) { $0.target = "slack://channel?team={teamId}&id={channelId}" }]),
            action("New Apple Note", "note.text", [step(.openURL) { $0.target = "mobilenotes://" }]),
            action("System Settings: Accessibility", "accessibility", [step(.openURL) { $0.target = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" }])
        ]
        return bar
    }

    static func snippets() -> BarItem {
        var bar = BarItem(name: "Snippets", symbol: "text.cursor")
        bar.nodes = [
            action("Type Today's Date", "calendar", [step(.typeText) { $0.text = "{date}" }]),
            action("Type Date & Time", "clock", [step(.typeText) { $0.text = "{datetime}" }]),
            action("Email Sign-off", "signature", [step(.typeText) { $0.text = "Best regards,\n{name=Your Name}" }]),
            action("Shrug ¯\\_(ツ)_/¯", "face.smiling", [step(.typeText) { $0.text = "¯\\_(ツ)_/¯" }]),
            .separator(),
            action("Copy a New UUID", "number.square", [step(.copyText) { $0.text = "{uuid}" }, step(.notify) { $0.text = "UUID copied" }])
        ]
        return bar
    }

    static func appControl() -> BarItem {
        var bar = BarItem(name: "Apps", symbol: "square.grid.2x2")
        let safari = appPath(["/Applications/Safari.app", "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"])
        bar.nodes = [
            action("Open Safari", "safari", [step(.openApp) { $0.appPath = safari }]),
            action("Open Notes", "note.text", [step(.openApp) { $0.appPath = "/System/Applications/Notes.app" }]),
            .separator(),
            action("Hide Others", "rectangle.stack.badge.minus", [step(.hideOthers) { _ in }]),
            action("Hide Frontmost App", "eye.slash", [step(.hideApp) { _ in }]),
            action("Quit Frontmost App", "xmark.app", [step(.quitApp) { _ in }], confirm: true),
            .separator(),
            action("Focus Mode: Hide Others + Keep Awake", "scope", [
                step(.hideOthers) { _ in },
                step(.systemToggle) { $0.toggle = .keepAwake; $0.toggleMode = .on },
                step(.notify) { $0.text = "Focus mode on — other apps hidden, Mac will stay awake." }
            ])
        ]
        return bar
    }

    static func liveClock() -> BarItem {
        var bar = BarItem(name: "World Clock", symbol: "")
        bar.live.enabled = true
        bar.live.intervalSeconds = 30
        bar.live.script = """
        # Header lines (before ---) are shown in the menu bar and cycle every few seconds.
        echo "NYC $(TZ=America/New_York date +%H:%M) | sfimage=clock"
        echo "LDN $(TZ=Europe/London date +%H:%M) | sfimage=clock"
        echo "---"
        for z in America/Los_Angeles America/New_York Europe/London Europe/Berlin Asia/Kolkata Asia/Tokyo Australia/Sydney; do
          echo "$(TZ=$z date '+%a %H:%M')  ${z#*/} | font=Menlo"
        done
        echo "---"
        echo "Open Clock app | bash=/usr/bin/open param1=-a param2=Clock terminal=false"
        """
        return bar
    }

    static func liveSystem() -> BarItem {
        var bar = BarItem(name: "System Stats", symbol: "")
        bar.live.enabled = true
        bar.live.intervalSeconds = 20
        bar.live.script = """
        batt=$(pmset -g batt | grep -Eo '[0-9]+%' | head -1)
        load=$(sysctl -n vm.loadavg | awk '{print $2}')
        echo "${batt:-AC} · $load | sfimage=gauge.with.dots.needle.33percent"
        echo "---"
        echo "Load average: $(sysctl -n vm.loadavg)"
        echo "Uptime: $(uptime | sed 's/.*up \\([^,]*\\),.*/\\1/')"
        echo "Battery: ${batt:-n/a}"
        echo "Disk free: $(df -h / | awk 'NR==2{print $4}')"
        echo "---"
        echo "Top CPU processes"
        ps -Ao comm,%cpu -r | sed -n '2,6p' | while read -r line; do echo "--$line | font=Menlo size=12"; done
        echo "Open Activity Monitor | bash=/usr/bin/open param1=-a param2='Activity Monitor' terminal=false"
        """
        return bar
    }

    static let all: [Template] = [
        Template(id: "system", name: "System Toggles", symbol: "switch.2", summary: "Dark Mode, hidden files, desktop icons, Dock, keep awake, mute, lock and more.", make: { systemToggles() }),
        Template(id: "developer", name: "Developer", symbol: "hammer.fill", summary: "Terminal, IP addresses, DNS flush, disk usage and clipboard transforms.", make: { developer() }),
        Template(id: "links", name: "Quick Links & Deep Links", symbol: "link", summary: "Search with prompts, translate clipboard, Zoom and Slack deep links.", make: { quickLinks() }),
        Template(id: "snippets", name: "Text Snippets", symbol: "text.cursor", summary: "Type dates, sign-offs and symbols into any app.", make: { snippets() }),
        Template(id: "apps", name: "App Control", symbol: "square.grid.2x2", summary: "Open, hide and quit apps; a multi-step focus mode chain.", make: { appControl() }),
        Template(id: "clock", name: "Live: World Clock", symbol: "clock", summary: "A live menu-bar clock that cycles time zones (script output).", make: { liveClock() }),
        Template(id: "stats", name: "Live: System Stats", symbol: "gauge.with.dots.needle.33percent", summary: "Battery and load in the bar, top processes in the menu.", make: { liveSystem() })
    ]

    /// What a brand-new user starts with.
    static func defaultBars() -> [BarItem] {
        [systemToggles(), quickLinks()]
    }
}
