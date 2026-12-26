import AppKit
import Combine
import Security

/// One-time licences, sold and checked by Dodo Payments.
///
/// No trial: running actions, live items, shortcuts and automations need a licence, and a 7-day refund
/// covers trying it. The editor always opens, so nobody is locked out of their own setup.
/// A key works on 2, 4 or 6 Macs. It is checked again about monthly, and keeps working offline for
/// 30 days after a check is due. A Mac can be freed on the Licence page.
/// State changes happen on the main thread.
final class LicenseCenter: ObservableObject {
    static let shared = LicenseCenter()

    enum State: Equatable {
        case unlicensed
        case licensed(maskedKey: String)
        /// A build for testing, which runs without a licence unless asked to need one.
        case testBuild
    }

    @Published private(set) var state: State = .unlicensed
    @Published private(set) var isUnlocked = false
    @Published private(set) var isWorking = false
    @Published var message: String?
    /// A key that arrived through lagoonbar://activate; the person still presses Activate.
    @Published var draftKey = ""

    static let recheckDays = 30.0
    static let offlineDays = 30.0
    private static let needsLicenseKey = "testBuildNeedsLicence"

    /// Test builds use Dodo's test mode. The release workflow removes LicenseTesting from Info.plist.
    static var isTestBuild: Bool {
        #if DEBUG
        return true
        #else
        return Bundle.main.object(forInfoDictionaryKey: "LicenseTesting") as? Bool ?? false
        #endif
    }

    private let server: LicenseServer
    private let store: LicenseStore
    private let testBuild: Bool
    private let now: () -> Date
    private var timer: Timer?

    init(server: LicenseServer = DodoLicenseServer(), store: LicenseStore = KeychainLicenseStore(),
         testBuild: Bool = LicenseCenter.isTestBuild, now: @escaping () -> Date = Date.init) {
        self.server = server
        self.store = store
        self.testBuild = testBuild
        self.now = now
        recompute()
    }

    var testBuildNeedsLicence: Bool {
        get { UserDefaults.standard.bool(forKey: Self.needsLicenseKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.needsLicenseKey)
            message = nil
            recompute()
        }
    }

    /// Call once at launch: checks now if a check is due, then looks again every day.
    func start() {
        Task { @MainActor in await self.refreshIfDue() }
        let t = Timer(timeInterval: 86_400, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshIfDue() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @MainActor func activate(_ rawKey: String) async {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isWorking else { return }
        guard !key.isEmpty else {
            message = "Paste the licence key from your receipt email."
            return
        }
        isWorking = true
        message = nil
        defer { isWorking = false }
        do {
            let result = try await server.activate(key: key, device: Host.current().localizedName ?? "Mac")
            if let product = result.product, !product.hasPrefix("LagoonBar") {
                try? await server.deactivate(key: key, instance: result.instance)
                message = "That key is for \(product), not LagoonBar."
                return
            }
            let saved = store.save(LicenseRecord(key: key, instance: result.instance, checked: now()))
            guard saved else {
                try? await server.deactivate(key: key, instance: result.instance)
                message = "LagoonBar couldn't save the licence in your Keychain. Unlock your login keychain and try again."
                return
            }
            draftKey = ""
            recompute()
        } catch {
            message = (error as? LicenseError)?.text ?? error.localizedDescription
        }
    }

    /// Frees this Mac's place, so the key can be used on another one.
    @MainActor func deactivate() async {
        guard !isWorking, let record = store.load() else { return }
        isWorking = true
        message = nil
        defer { isWorking = false }
        do {
            try await server.deactivate(key: record.key, instance: record.instance)
            store.remove()
            recompute()
        } catch {
            // Keep the licence: removing it here would leave its place taken with no way to free it.
            message = "This Mac wasn't deactivated. " + ((error as? LicenseError)?.text ?? error.localizedDescription)
        }
    }

    @MainActor func refreshIfDue() async {
        guard !isWorking, needsStore, var record = store.load() else { return }
        guard now().timeIntervalSince(record.checked) > Self.recheckDays * 86_400 else { return }
        if let valid = try? await server.validate(key: record.key, instance: record.instance) {
            if valid {
                record.checked = now()
                _ = store.save(record)
            } else {
                store.remove()
                message = "Your licence is no longer active on this Mac. If that's a mistake, reply to your receipt email."
            }
        }
        // No answer: offline, or the server is down. The offline days cover it.
        recompute()
    }

    /// A test build that runs without a licence never touches the Keychain.
    private var needsStore: Bool { !testBuild || testBuildNeedsLicence }

    private func recompute() {
        if !needsStore {
            state = .testBuild
        } else if let record = store.load(), Self.isCurrent(record, now: now()) {
            state = .licensed(maskedKey: Self.mask(record.key))
        } else {
            state = .unlicensed
        }
        let unlocked = state != .unlicensed
        if unlocked != isUnlocked { isUnlocked = unlocked }
    }

    static func isCurrent(_ record: LicenseRecord, now: Date) -> Bool {
        now.timeIntervalSince(record.checked) <= (recheckDays + offlineDays) * 86_400
    }

    static func mask(_ key: String) -> String {
        key.count > 4 ? "••••" + String(key.suffix(4)) : "••••"
    }
}

// MARK: - Plans

struct LicensePlan: Identifiable {
    let macs: Int
    let launch: String
    let regular: String
    /// Product IDs in Dodo Payments. A release is refused while a live one is missing.
    let liveProduct: String
    let testProduct: String

    var id: Int { macs }

    /// While the launch offer runs, `price` is what Dodo charges and `regular` is shown crossed out.
    /// When it ends: change the prices in Dodo, then set `launchOffer` to false here.
    static let launchOffer = true

    static let all = [
        LicensePlan(macs: 2, launch: "$9.99", regular: "$14.99", liveProduct: "", testProduct: "pdt_0NuuDfZAfCIEbdDS1s4DY"),
        LicensePlan(macs: 4, launch: "$19.99", regular: "$24.99", liveProduct: "", testProduct: "pdt_0NuuDffxSkhlFa32VcomG"),
        LicensePlan(macs: 6, launch: "$24.99", regular: "$29.99", liveProduct: "", testProduct: "pdt_0NuuDfn69Rhd5BiR0h3Pj")
    ]

    var price: String { LicensePlan.launchOffer ? launch : regular }

    var checkout: URL? {
        let product = LicenseCenter.isTestBuild ? testProduct : liveProduct
        guard !product.isEmpty else { return nil }
        let host = LicenseCenter.isTestBuild ? "test.checkout.dodopayments.com" : "checkout.dodopayments.com"
        return URL(string: "https://\(host)/buy/\(product)?quantity=1")
    }
}

// MARK: - Storage

struct LicenseRecord: Codable, Equatable {
    var key: String
    var instance: String
    /// Last time the server said the key is fine.
    var checked: Date
}

protocol LicenseStore {
    func load() -> LicenseRecord?
    func save(_ record: LicenseRecord) -> Bool
    func remove()
}

/// Kept in the login keychain, so it survives deleting and reinstalling the app.
struct KeychainLicenseStore: LicenseStore {
    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.inertiaprojects.lagoonbar.licence" + (LicenseCenter.isTestBuild ? ".test" : ""),
            kSecAttrAccount as String: "licence"
        ]
    }

    func load() -> LicenseRecord? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(LicenseRecord.self, from: data)
    }

    func save(_ record: LicenseRecord) -> Bool {
        guard let data = try? JSONEncoder().encode(record) else { return false }
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        _ = SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrLabel as String] = "LagoonBar licence"
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    func remove() {
        _ = SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Server

struct LicenseError: Error {
    let text: String
}

struct LicenseActivation {
    var instance: String
    var product: String?
}

protocol LicenseServer {
    func activate(key: String, device: String) async throws -> LicenseActivation
    func validate(key: String, instance: String) async throws -> Bool
    func deactivate(key: String, instance: String) async throws
}

/// Dodo Payments' public licence endpoints. They need no API key, so there is none in the app.
struct DodoLicenseServer: LicenseServer {
    func activate(key: String, device: String) async throws -> LicenseActivation {
        let (data, status) = try await post("activate", ["license_key": key, "name": device])
        return try Self.activation(data, status: status)
    }

    static func activation(_ data: Data, status: Int) throws -> LicenseActivation {
        switch status {
        case 200..<300:
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = object["id"] as? String else {
                throw LicenseError(text: "The licence server sent an unexpected reply. Try again in a minute.")
            }
            return LicenseActivation(instance: id, product: (object["product"] as? [String: Any])?["name"] as? String)
        case 403:
            throw LicenseError(text: "This licence key isn't active any more. If that's a mistake, reply to your receipt email.")
        case 404:
            throw LicenseError(text: "That licence key wasn't found. Copy it again from your receipt email.")
        case 422:
            throw LicenseError(text: "This key is already used on all of its Macs. Deactivate one you no longer use (open LagoonBar there, then Licence), or buy a licence for more Macs.")
        default:
            throw LicenseError(text: "The licence server had a problem (\(status)). Try again in a minute.")
        }
    }

    func validate(key: String, instance: String) async throws -> Bool {
        let (data, status) = try await post("validate", ["license_key": key, "license_key_instance_id": instance])
        guard (200..<300).contains(status),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let valid = object["valid"] as? Bool else {
            throw LicenseError(text: "The licence server had a problem (\(status)).")
        }
        return valid
    }

    func deactivate(key: String, instance: String) async throws {
        let (_, status) = try await post("deactivate", ["license_key": key, "license_key_instance_id": instance])
        // 403 and 404: the key or this Mac's place is already gone, so there is nothing left to free.
        guard (200..<300).contains(status) || status == 403 || status == 404 else {
            throw LicenseError(text: "The licence server had a problem (\(status)). Try again in a minute.")
        }
    }

    private func post(_ path: String, _ body: [String: String]) async throws -> (Data, Int) {
        let host = LicenseCenter.isTestBuild ? "test.dodopayments.com" : "live.dodopayments.com"
        guard let url = URL(string: "https://\(host)/licenses/\(path)") else { throw LicenseError(text: "The licence server's address is wrong.") }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            throw LicenseError(text: "LagoonBar couldn't reach the licence server. Check your internet connection and try again.")
        }
    }
}

// MARK: - What works without a licence

extension LicenseCenter {
    /// The configuration to act on: without a licence nothing is shown, registered or watched.
    /// The saved configuration is never changed by this.
    static func gate(_ config: Config) -> Config {
        gate(config, unlocked: shared.isUnlocked)
    }

    static func gate(_ config: Config, unlocked: Bool) -> Config {
        if unlocked { return config }
        var c = config
        c.bars = []
        c.profiles = []
        c.activeProfileID = nil
        c.settings.showControlItem = true
        c.settings.displayMode = .menuBar
        c.settings.launcherHotkey = nil
        c.settings.displayModeHotkey = nil
        c.settings.collapseHotkey = nil
        c.settings.focusBarHotkey = nil
        c.settings.leaderKey = nil
        c.settings.meetings.enabled = false
        c.settings.clipboard.enabled = false
        c.settings.assistant.enabled = false
        c.settings.sync.enabled = false
        return c
    }

    static func showPage() {
        EditorWindowController.shared.state.selection = .license
        EditorWindowController.shared.show(selecting: nil)
    }
}
