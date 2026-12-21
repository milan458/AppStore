import AppKit
import Combine

/// Runs automation rules: switch presets or profiles on app launch/activation,
/// display changes, or a time of day.
@MainActor
final class AutomationEngine {
    static let shared = AutomationEngine()

    private var cancellables = Set<AnyCancellable>()
    private var timer: Timer?
    private var lastExternalCount = 0
    private var firedToday: [UUID: String] = [:]
    private var screenObserver: NSObjectProtocol?

    func start() {
        lastExternalCount = externalDisplayCount()
        RunningAppsMonitor.shared.launched
            .sink { [weak self] bundleID in self?.handleApp(bundleID, trigger: .appLaunched) }
            .store(in: &cancellables)
        RunningAppsMonitor.shared.activated
            .sink { [weak self] bundleID in self?.handleApp(bundleID, trigger: .appActivated) }
            .store(in: &cancellables)
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleScreens()
            }
        }
        let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkTimeRules()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private var rules: [AutomationRule] {
        HarborStore.shared.state.rules.filter { $0.enabled }
    }

    private func externalDisplayCount() -> Int {
        NSScreen.screens.filter { !$0.isBuiltIn }.count
    }

    private func handleApp(_ bundleID: String, trigger: RuleTrigger) {
        guard !bundleID.isEmpty else { return }
        for rule in rules where rule.trigger == trigger && rule.appBundleID == bundleID {
            run(rule)
        }
    }

    private func handleScreens() {
        let count = externalDisplayCount()
        defer { lastExternalCount = count }
        if count > lastExternalCount {
            for rule in rules where rule.trigger == .externalDisplayConnected { run(rule) }
        } else if count == 0 && lastExternalCount > 0 {
            for rule in rules where rule.trigger == .externalDisplayDisconnected { run(rule) }
        }
    }

    private func checkTimeRules() {
        let now = Date()
        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        let minute = cal.component(.minute, from: now)
        let weekday = cal.component(.weekday, from: now)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let today = f.string(from: now)
        for rule in rules where rule.trigger == .time {
            guard rule.weekdays.isEmpty || rule.weekdays.contains(weekday) else { continue }
            let ruleMinutes = rule.hour * 60 + rule.minute
            let nowMinutes = hour * 60 + minute
            // Fire within a 2-minute window, once per day.
            if nowMinutes >= ruleMinutes && nowMinutes - ruleMinutes < 2 && firedToday[rule.id] != today {
                firedToday[rule.id] = today
                run(rule)
            }
        }
    }

    func run(_ rule: AutomationRule) {
        if let profile = rule.profileID {
            HarborStore.shared.applyProfile(profile)
        }
        if let preset = rule.presetID {
            PresetManager.shared.apply(id: preset, automatic: true)
        }
    }
}
