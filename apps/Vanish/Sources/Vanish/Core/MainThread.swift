import Foundation

/// Runs `block` on the main actor after `delay` seconds.
func mainAfter(_ delay: Double, _ block: @escaping @MainActor () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
        MainActor.assumeIsolated {
            block()
        }
    }
}

/// Runs `block` on the main actor on the next run-loop turn.
func mainAsync(_ block: @escaping @MainActor () -> Void) {
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            block()
        }
    }
}
