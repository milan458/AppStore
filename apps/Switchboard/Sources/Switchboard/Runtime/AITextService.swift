import AppKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Rewrites, translates or summarizes the text selected in any app with Apple's on-device model
/// (macOS 26 with Apple Intelligence on). Text never leaves the Mac. Hidden where it can't run.
enum AITextService {
    static var isSupported: Bool { availabilityProblem == nil }

    /// nil when available; otherwise a short reason for Settings.
    static var availabilityProblem: String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(let reason):
                switch reason {
                case .appleIntelligenceNotEnabled: return "Apple Intelligence is turned off in System Settings."
                case .deviceNotEligible: return "This Mac doesn’t support Apple Intelligence."
                case .modelNotReady: return "Apple Intelligence is still downloading."
                @unknown default: return "Apple Intelligence isn’t available."
                }
            @unknown default: return "Apple Intelligence isn’t available."
            }
        }
        #endif
        return "Needs macOS 26 or later with Apple Intelligence."
    }

    static let languages = ["English", "Spanish", "French", "German", "Italian", "Portuguese", "Dutch", "Hindi", "Japanese", "Korean", "Chinese (Simplified)", "Chinese (Traditional)", "Turkish", "Swedish", "Danish", "Norwegian", "Vietnamese"]

    /// Background queue. Blocks until the model answers.
    static func generate(_ text: String, instructions: String) -> Result<String, Error> {
        var result: Result<String, Error> = .failure(problem("The on-device model isn’t available."))
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let done = DispatchSemaphore(value: 0)
            let task = Task.detached {
                do {
                    // The model is only transforming the user's own text.
                    let model = SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
                    let session = LanguageModelSession(model: model, instructions: instructions)
                    result = .success(try await session.respond(to: text).content)
                } catch {
                    result = .failure(error)
                }
                done.signal()
            }
            if done.wait(timeout: .now() + 90) == .timedOut {
                task.cancel()
                return .failure(problem("The on-device model took too long."))
            }
        }
        #endif
        return result
    }

    /// Asks the model for { title, steps: [{ part, kind, value, app, mode }] } as JSON. The schema limits
    /// `kind` to the given words; everything else still has to be checked. Background queue.
    static func generateSteps(_ request: String, instructions: String, kinds: [String]) -> Result<String, Error> {
        var result: Result<String, Error> = .failure(problem("The on-device model isn’t available."))
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let done = DispatchSemaphore(value: 0)
            let task = Task.detached {
                do {
                    let text = DynamicGenerationSchema(type: String.self)
                    func property(_ name: String, _ about: String, _ schema: DynamicGenerationSchema, optional: Bool = false) -> DynamicGenerationSchema.Property {
                        DynamicGenerationSchema.Property(name: name, description: about, schema: schema, isOptional: optional)
                    }
                    let step = DynamicGenerationSchema(name: "Step", properties: [
                        property("part", "Words of the request this step covers", text),
                        property("kind", "Kind of step", DynamicGenerationSchema(name: "Kind", anyOf: kinds)),
                        property("value", "Link, path, text, name, number or script", text, optional: true),
                        property("app", "App name", text, optional: true),
                        property("mode", "on, off or toggle", text, optional: true)
                    ])
                    let root = DynamicGenerationSchema(name: "Action", properties: [
                        property("title", "Short name for the action, at most five words", text),
                        property("steps", "Steps in order", DynamicGenerationSchema(arrayOf: step, minimumElements: 1, maximumElements: 10))
                    ])
                    let schema = try GenerationSchema(root: root, dependencies: [])
                    let session = LanguageModelSession(instructions: instructions)
                    result = .success(try await session.respond(to: request, schema: schema, options: GenerationOptions(sampling: .greedy)).content.jsonString)
                } catch {
                    result = .failure(error)
                }
                done.signal()
            }
            if done.wait(timeout: .now() + 90) == .timedOut {
                task.cancel()
                return .failure(problem("The on-device model took too long."))
            }
        }
        #endif
        return result
    }

    static func problem(_ text: String) -> NSError { NSError(domain: "Switchboard", code: 3, userInfo: [NSLocalizedDescriptionKey: text]) }

    // MARK: Selection

    struct Selection {
        var text: String
        /// Read through Accessibility, so it can be checked again before replacing.
        var direct: Bool
    }

    private static func focusedElement(_ app: NSRunningApplication) -> AXUIElement? {
        AppCommands.element(AppCommands.attribute(AppCommands.appElement(app), "AXFocusedUIElement"))
    }

    static func directSelection(_ app: NSRunningApplication) -> String? {
        guard let el = focusedElement(app) else { return nil }
        let s = AppCommands.string(el, "AXSelectedText")
        return s.isEmpty ? nil : s
    }

    /// The selected text of the frontmost app: asked for directly, else with ⌘C (the clipboard is put back).
    static func selection(in app: NSRunningApplication) -> Selection? {
        if let el = focusedElement(app), AppCommands.string(el, "AXSubrole") == "AXSecureTextField" { return nil }
        if let s = directSelection(app) { return Selection(text: s, direct: true) }
        let pb = NSPasteboard.general
        var saved: [NSPasteboardItem] = []
        var before = 0
        DispatchQueue.main.sync {
            ClipboardHistory.shared.suspend()
            saved = KeySender.snapshot(pb)
            before = pb.changeCount
        }
        KeySender.send(KeyCombo(keyCode: 8, modifiers: NSEvent.ModifierFlags.command.rawValue))
        for _ in 0..<40 {
            usleep(20_000)
            if pb.changeCount != before { break }
        }
        usleep(30_000)
        var text: String?
        DispatchQueue.main.sync {
            if pb.changeCount != before {
                text = pb.string(forType: .string)
                KeySender.restore(saved, to: pb)
            }
            ClipboardHistory.shared.resume()
        }
        return text.map { Selection(text: $0, direct: false) }
    }

    /// Whether the text to be replaced is still what is selected.
    static func isStillSelected(_ s: Selection, in app: NSRunningApplication) -> Bool {
        guard AppTracker.isFrontmost(app) else { return false }
        return s.direct ? directSelection(app) == s.text : true
    }
}
