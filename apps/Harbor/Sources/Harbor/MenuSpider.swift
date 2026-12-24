import AppKit
import Combine

// v1.18 The menu bar spider: a diving bell spider, drawn by us one pixel at a time.
// It sleeps in its air bubble, walks while an agent works, jumps when one needs an answer
// and shows a tick when a task is done.

enum MenuBarIcon: String, Codable, CaseIterable, Identifiable {
    case spider, stillSpider, dock
    var id: String { rawValue }
    var title: String {
        switch self {
        case .spider: return "Spider"
        case .stillSpider: return "Spider, Holding Still"
        case .dock: return "Dock Symbol"
        }
    }
    var blurb: String {
        switch self {
        case .spider: return "Sleeps in its air bubble. Walks while an agent works, jumps when one needs you and shows a tick when a task is done."
        case .stillSpider: return "Changes its pose with your agents, but never moves by itself."
        case .dock: return "A plain picture of a dock."
        }
    }
}

enum SpiderMood: Equatable { case resting, working, asking, done }

/// The drawings, two for each mood.
/// "#" is ink, "o" is an eye (a hole), "." is nothing.
enum SpiderArt {
    static let width = 23
    static let height = 18

    static let asleep: [String] = [
        ".......................",
        "........#######........",
        "......##.......##......",
        ".....#...........#.....",
        "....#..##.........#....",
        "...#..#............#...",
        "...#.....#####.....#...",
        "..#....#########....#..",
        "..#..#.#########.#..#..",
        "..#.#.###########.#.#..",
        "..#.#.#oo#####oo#.#.#..",
        "..#.#.###########.#.#..",
        "...#.#.#########.#.#...",
        "...#..#.#######.#..#...",
        "....#..#.#...#.#..#....",
        ".....#...........#.....",
        "......##.......##......",
        "........#######........",
    ]

    static let asleepOut: [String] = [
        ".......................",
        "........#######........",
        "......##.......##......",
        ".....#...........#.....",
        "....#..##.........#....",
        "...#..#............#...",
        "...#...............#...",
        "..#......#####......#..",
        "..#....#########....#..",
        "..#..#.#########.#..#..",
        "..#.#.###########.#.#..",
        "..#.#.#oo#####oo#.#.#..",
        "...##.###########.##...",
        "...#.#.#########.#.#...",
        "....#..#.#...#.#..#....",
        ".....#...........#.....",
        "......##.......##......",
        "........#######........",
    ]

    static let walking: [String] = [
        ".......................",
        ".......................",
        ".......................",
        "...#..............#....",
        "...##............##....",
        "..#.#..###.......#.#...",
        "..#..#######....#..#...",
        "..#.#############..#...",
        ".#..#############...#..",
        ".#..##########..#...#..",
        ".#..##########..#...#..",
        ".#...############....#.",
        ".#...#.####.#######..#.",
        "#...#.....#..###..#..#.",
        "#...#.....#..#....#..#.",
        "#..#......#.#.....#...#",
        "#..#......#.#.....#...#",
        "#..#......#.#.....#...#",
    ]

    static let walkingOn: [String] = [
        ".......................",
        ".......................",
        ".......................",
        ".......................",
        "...#..............#....",
        "...##..###.......##....",
        "..#.########.....#.#...",
        "..#.#############..#...",
        ".#..#############...#..",
        ".#..##########..#...#..",
        ".#..##########..#...#..",
        ".#...############...#..",
        ".#...#.####.#######.#..",
        ".#..#.....#..###..#..#.",
        ".#..#....#...#....#..#.",
        ".#...#...#....#..#...#.",
        ".#...#..#.....#..#...#.",
        ".#...#..#.....#..#...#.",
    ]

    static let alarmed: [String] = [
        ".......................",
        ".......................",
        "#...............#...##.",
        "#...............#...##.",
        ".#.............#....##.",
        ".#....#####....#....##.",
        "..#.#########.#.....##.",
        "...###########......##.",
        "....#ooo#ooo#..........",
        "..###ooo#ooo###.....##.",
        ".#..#ooo#ooo#..#....##.",
        ".#..#########..#.......",
        "..#############........",
        ".#..####o####..#.......",
        ".#.#.#######.#.#.......",
        "..#...#####...#........",
        "..#..#.....#..#........",
        ".....#.....#...........",
    ]

    static let alarmedJump: [String] = [
        ".......................",
        ".......................",
        "..#...........#.....##.",
        ".#.............#....##.",
        ".#....#####....#....##.",
        "..#.#########.#.....##.",
        "...###########......##.",
        "....#ooo#ooo#.......##.",
        "..###ooo#ooo###........",
        ".#..#ooo#ooo#..#....##.",
        ".#..#########..#....##.",
        "..#############........",
        ".#..####o####..#.......",
        ".#.#.#######.#.#.......",
        "..#...#####...#........",
        "..#..#.....#..#........",
        ".....#.....#...........",
        ".......................",
    ]

    static let pleased: [String] = [
        ".......................",
        ".......................",
        ".......................",
        "....................##.",
        "...................##..",
        "..................##...",
        "............##...##....",
        ".............##.##.....",
        "......#####...###......",
        "....#########..#.......",
        "...###########.........",
        ".#.##o#####o##.#.......",
        "#.##o#o###o#o##.#......",
        "#.#############.#......",
        "#..###########..#......",
        "..#.#########.#........",
        ".#.#..#####..#.#.......",
        ".#.#.........#.#.......",
    ]

    static let pleasedLow: [String] = [
        ".......................",
        ".......................",
        ".......................",
        "....................##.",
        "...................##..",
        "..................##...",
        "............##...##....",
        ".............##.##.....",
        "..............###......",
        "...............#.......",
        ".....#######...........",
        "...###########.........",
        ".####o#####o####.......",
        "#.##o#o###o#o##.#......",
        "#.#############.#......",
        "#..###########..#......",
        ".##..#######..##.......",
        ".#.#.........#.#.......",
    ]

    /// Each mood has an outline of its own, so they can be told apart at menu bar size.
    static func rows(_ mood: SpiderMood, step: Int) -> [String] {
        let second = step % 2 == 1
        switch mood {
        case .resting: return second ? asleepOut : asleep
        case .working: return second ? walkingOn : walking
        case .asking: return second ? alarmedJump : alarmed
        case .done: return second ? pleasedLow : pleased
        }
    }

    /// One point per pixel, so it stays sharp. A template: macOS colours it for the menu bar.
    static func image(_ mood: SpiderMood, step: Int = 0) -> NSImage {
        let drawing = SpiderArt.rows(mood, step: step)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { _ in
            NSGraphicsContext.current?.shouldAntialias = false
            NSColor.black.setFill()
            for (y, row) in drawing.enumerated() {
                for (x, mark) in row.enumerated() where mark == "#" {
                    NSRect(x: x, y: y, width: 1, height: 1).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    /// How long a drawing stays up.
    static func pause(_ mood: SpiderMood, step: Int) -> TimeInterval {
        switch mood {
        case .resting: return step % 2 == 0 ? 5 : 1.4
        case .working: return 0.24
        case .asking: return 0.4
        case .done: return 0.22
        }
    }
}

/// Follows the agents and says which drawing to show. At rest it only breathes, a few times a minute.
@MainActor
final class MenuSpider {
    private(set) var mood = SpiderMood.resting
    /// Questions waiting for an answer, shown as a number beside the icon.
    private(set) var waiting = 0
    private(set) var step = 0
    var onChange: (() -> Void)?

    private var icon = MenuBarIcon.spider
    private var workingIDs: Set<UUID> = []
    private var isWorking = false
    /// Drawings of the tick still to come.
    private var ticksLeft = 0
    private var timer: Timer?
    private var cancellables: Set<AnyCancellable> = []

    func start() {
        AgentCenter.shared.$tasks.combineLatest(AgentCenter.shared.$questions)
            .sink { [weak self] tasks, questions in self?.follow(tasks, questions.count) }
            .store(in: &cancellables)
        HarborStore.shared.$state.map(\.settings.menuBarIcon).removeDuplicates()
            .sink { [weak self] icon in
                self?.icon = icon
                self?.show()
            }
            .store(in: &cancellables)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.show() }
            .store(in: &cancellables)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        cancellables.removeAll()
    }

    var image: NSImage? {
        guard icon != .dock else {
            let image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: nil)
            image?.isTemplate = true
            return image
        }
        return SpiderArt.image(mood, step: step)
    }

    var words: String {
        if waiting > 0 { return waiting == 1 ? "LagoonDock: an agent needs an answer" : "LagoonDock: \(waiting) questions from your agents" }
        return isWorking ? "LagoonDock: an agent is working" : "LagoonDock"
    }

    /// The spider's "!" already says one; the number is for more.
    var number: String { waiting > (icon == .dock ? 0 : 1) ? "\(waiting)" : "" }

    private var moves: Bool { icon == .spider && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func follow(_ tasks: [AgentTask], _ questions: Int) {
        let now = Set(tasks.filter { $0.state == .working }.map(\.id))
        let finished = tasks.contains { $0.state == .done && workingIDs.contains($0.id) }
        workingIDs = now
        isWorking = !now.isEmpty
        if questions > 0 { ticksLeft = 0 } else if finished { ticksLeft = moves ? 18 : 1 }
        // Tasks change with every step an agent takes. Only a new mood starts the drawings again.
        if questions != waiting || nextMood(questions) != mood {
            waiting = questions
            show()
        }
    }

    private func nextMood(_ questions: Int) -> SpiderMood {
        if questions > 0 { return .asking }
        if ticksLeft > 0 { return .done }
        return isWorking ? .working : .resting
    }

    private func show() {
        mood = nextMood(waiting)
        step = 0
        onChange?()
        wait()
    }

    private func wait() {
        timer?.invalidate()
        timer = nil
        // Holding still, it only has the tick to take away again.
        guard moves || mood == .done else { return }
        let pause = moves ? SpiderArt.pause(mood, step: step) : 4
        let next = Timer(timeInterval: pause, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.advance() }
        }
        next.tolerance = pause * 0.2
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    private func advance() {
        if mood == .done {
            ticksLeft -= 1
            if ticksLeft <= 0 {
                show()
                return
            }
        }
        step += 1
        onChange?()
        wait()
    }
}
