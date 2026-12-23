import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    #if DEBUG
    if SnapshotRenderer.startIfRequested() {
        app.setActivationPolicy(.accessory)
        app.run()
        return
    }
    #endif
    FormerName.carryOver() // before anything reads the settings
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) {
        app.run()
    }
}
