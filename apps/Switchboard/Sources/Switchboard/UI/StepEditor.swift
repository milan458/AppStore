import AppKit
import SwiftUI
import Combine

struct StepEditor: View {
    @Binding var step: Step

    var body: some View {
        switch step.type {
        case .openURL:
            TextField("URL", text: $step.target, prompt: Text("https://… or app://… — {query} asks at run time"))
            HStack {
                DeepLinkLibraryMenu { t in
                    step.target = t.url
                    let app = t.installedAppPath
                    if !app.isEmpty { step.appPath = app }
                }
                PasteLinkButton(step: $step)
                if !step.target.contains("{"), let p = DeepLinkLibrary.parameterize(step.target) {
                    Button("Make Parameters") { step.target = p }
                        .help("Turn the link's query values into questions asked when the action runs")
                }
                Spacer()
            }
            .controlSize(.small)
            if !urlQuestions.isEmpty {
                HelpText("Asks for: " + urlQuestions.map { Placeholders.prettify($0.name) + ($0.defaultValue.isEmpty ? "" : " (default “\($0.defaultValue)”)") }.joined(separator: ", ") + ". Empty answers stay empty.")
            }
            AppPickerField(label: "Open with", path: $step.appPath, emptyLabel: "Default app")
            HelpText("Deep links work with any app that has a URL scheme (zoommtg://, slack://, obsidian://, things:///…). Values are URL-encoded automatically.")

        case .openApp:
            AppPickerField(label: "App", path: $step.appPath, emptyLabel: "Choose an app")

        case .openFile:
            PathField(label: "File or folder", path: $step.target)

        case .revealInFinder:
            PathField(label: "Item", path: $step.target)

        case .openInTerminal:
            PathField(label: "Folder", path: $step.target, directories: true, files: false, placeholder: "~/Developer/project")
            AppPickerField(label: "Terminal app", path: $step.appPath, emptyLabel: "Terminal")

        case .openWith:
            PathField(label: "File or folder", path: $step.target)
            AppPickerField(label: "Open with", path: $step.appPath, emptyLabel: "Choose an app")

        case .shellScript:
            Picker("Language", selection: $step.interpreter) {
                ForEach(ScriptInterpreter.allCases) { i in
                    Text(ScriptRunner.isInterpreterInstalled(i) ? i.label : i.label + " (not installed)").tag(i)
                }
            }
            Picker("Environment", selection: $step.shellEnvironment) {
                ForEach(ShellEnvironment.allCases) { e in Text(e.label).tag(e) }
            }
            ScriptSourceEditor(step: $step)
            ArgumentsEditor(arguments: $step.arguments)
            OutputPicker(output: $step.output)

        case .appleScript, .jxa:
            ScriptSourceEditor(step: $step)
            OutputPicker(output: $step.output)
            HelpText("The first time a script controls another app, macOS asks you to allow it (Privacy & Security → Automation).")

        case .shortcut:
            ShortcutNameField(name: $step.target)
            TextField("Input", text: $step.text, prompt: Text("Optional text input, e.g. {clipboard}"))
            OutputPicker(output: $step.output)

        case .httpRequest:
            Picker("Method", selection: $step.method) {
                ForEach(["GET", "POST", "PUT", "PATCH", "DELETE"], id: \.self) { m in Text(m).tag(m) }
            }
            TextField("URL", text: $step.target, prompt: Text("https://api.example.com/…"))
            VStack(alignment: .leading, spacing: 4) {
                Text("Headers (one per line, Name: Value)").font(.caption).foregroundStyle(.secondary)
                CodeEditor(text: $step.headers).frame(height: 54)
            }
            if step.method != "GET" {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Body").font(.caption).foregroundStyle(.secondary)
                    CodeEditor(text: $step.text).frame(height: 90)
                }
            }
            OutputPicker(output: $step.output)

        case .keystroke:
            LabeledContent("Keys") {
                ShortcutField(combo: $step.keyCombo, requireModifier: false, placeholder: "Record Keys")
            }
            AppPickerField(label: "Send to", path: $step.appPath, emptyLabel: "Frontmost app")
            Toggle("Return to the previous app afterwards", isOn: $step.restoreFocus)
            AccessibilityHint()

        case .typeText:
            VStack(alignment: .leading, spacing: 4) {
                Text("Text to type").font(.caption).foregroundStyle(.secondary)
                CodeEditor(text: $step.text, monospaced: false).frame(height: 90)
            }
            AppPickerField(label: "Type into", path: $step.appPath, emptyLabel: "Frontmost app")
            HelpText("Pasted into the target app; your clipboard is restored afterwards.")
            AccessibilityHint()

        case .copyText:
            VStack(alignment: .leading, spacing: 4) {
                Text("Text to copy").font(.caption).foregroundStyle(.secondary)
                CodeEditor(text: $step.text, monospaced: false).frame(height: 70)
            }

        case .quitApp, .forceQuitApp, .hideApp:
            AppPickerField(label: "App", path: $step.appPath, emptyLabel: "Frontmost app")

        case .hideOthers:
            Text("Hides every app except the one you're using.").foregroundStyle(.secondary)

        case .appAction:
            Picker("Command", selection: $step.appAction) {
                ForEach(AppActionKind.allCases) { k in
                    Label(k.label, systemImage: k.symbol).tag(k)
                }
            }
            AppPickerField(label: "App", path: $step.appPath, emptyLabel: "Frontmost app")
            if step.appAction.needsAccessibility {
                HelpText("Uses the app's own menu or window buttons through Accessibility; falls back to ⌘N / ⌥⌘W.")
                AccessibilityHint()
            }

        case .systemToggle:
            Picker("Setting", selection: $step.toggle) {
                ForEach(SystemToggle.allCases) { t in
                    Label(t.label, systemImage: t.symbol).tag(t)
                }
            }
            if step.toggle.isStateful {
                Picker("Do", selection: $step.toggleMode) {
                    ForEach(ToggleMode.allCases) { m in Text(m.label).tag(m) }
                }
                .pickerStyle(.segmented)
            }
            toggleHint

        case .notify:
            TextField("Message", text: $step.text, prompt: Text("Done! Output: {output}"))

        case .delay:
            HStack {
                Slider(value: $step.delaySeconds, in: 0.1...10, step: 0.1)
                Text(String(format: "%.1f s", step.delaySeconds)).monospacedDigit().frame(width: 50, alignment: .trailing)
            }

        case .joinMeeting:
            HelpText("Opens the call link of the current or next meeting in your calendar. Needs “Next Meeting” (sidebar) to be on.")

        case .clipboardHistory:
            HelpText("Opens the search panel with what you copied. Needs “Clipboard History” (sidebar) to be on.")

        case .dogearCollection:
            DogearCollectionPicker(collectionID: $step.target)
            Picker("Do", selection: $step.openAll) {
                Text("Open all its bookmarks").tag(true)
                Text("Show it in Dogear").tag(false)
            }
            HelpText("Needs a Dogear version newer than 1.1.")

        case .switchProfile:
            Picker("Profile", selection: $step.target) {
                Text("All Items").tag("")
                ForEach(ConfigStore.shared.config.profiles) { p in Text(p.name).tag(p.id.uuidString) }
            }

        case .saveLayout, .restoreLayout:
            HStack {
                TextField("Layout name", text: $step.target, prompt: Text("Work"))
                Menu("Saved") {
                    ForEach(WindowLayouts.shared.layouts) { l in Button(l.name) { step.target = l.name } }
                    if WindowLayouts.shared.layouts.isEmpty { Text("None yet") }
                }
                .fixedSize()
            }
            if step.type == .restoreLayout {
                Toggle("Also open apps that aren’t running", isOn: $step.opensApps)
            } else {
                HelpText("Replaces the layout with this name by the windows as they are when the action runs.")
            }
            AccessibilityHint()

        case .aiText:
            if let p = AITextService.availabilityProblem {
                Label(p, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            Picker("Do", selection: $step.aiTask) {
                ForEach(AITextTask.allCases) { t in Text(t.label).tag(t) }
            }
            if step.aiTask == .translate {
                Picker("Into", selection: $step.aiLanguage) {
                    ForEach(AITextService.languages, id: \.self) { l in Text(l).tag(l) }
                    if !AITextService.languages.contains(step.aiLanguage) { Text(step.aiLanguage).tag(step.aiLanguage) }
                }
            }
            if step.aiTask == .custom {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Instruction").font(.caption).foregroundStyle(.secondary)
                    CodeEditor(text: $step.text, monospaced: false).frame(height: 60)
                }
            }
            Picker("Then", selection: $step.aiResult) {
                ForEach(AITextResult.allCases) { r in Text(r.label).tag(r) }
            }
            HelpText("Works on the text selected in the app in front, with Apple’s on-device model. Nothing leaves this Mac. The model can make mistakes, so check the result; ⌘Z undoes a replacement in most apps.")
            AccessibilityHint()
        }
    }

    var urlQuestions: [Placeholders.Found] {
        Placeholders.find(in: step.target).filter { !Placeholders.isBuiltin($0.name) }
    }

    @ViewBuilder
    var toggleHint: some View {
        switch step.toggle {
        case .darkMode, .dockAutohide:
            HelpText("Uses System Events; macOS asks once for Automation permission.")
        case .hiddenFiles, .desktopIcons:
            HelpText("Finder relaunches to apply the change.")
        case .lockScreen:
            AccessibilityHint()
        case .keepAwake:
            HelpText("Prevents sleep until toggled off or Switchboard quits.")
        case .emptyTrash:
            HelpText("Permanently deletes the Trash. Consider turning on “Ask before running”.")
        case .wifi:
            HelpText("Uses networksetup on your Wi-Fi interface.")
        default:
            EmptyView()
        }
    }
}

struct ScriptSourceEditor: View {
    @Binding var step: Step
    @State private var useFile: Bool = false
    @State private var initialized = false

    var body: some View {
        Group {
            Picker("Source", selection: Binding(get: { currentUseFile }, set: { v in
                useFile = v
                initialized = true
                if !v { step.scriptFile = "" }
            })) {
                Text("Inline").tag(false)
                Text("File").tag(true)
            }
            .pickerStyle(.segmented)
            if currentUseFile {
                PathField(label: "Script file", path: $step.scriptFile, directories: false, files: true, placeholder: "~/scripts/do-thing.sh")
                if !step.scriptFile.isEmpty {
                    Button("Copy File Contents into Inline Editor") {
                        if let s = try? String(contentsOfFile: ScriptRunner.expandPath(step.scriptFile), encoding: .utf8) {
                            step.text = s
                            step.scriptFile = ""
                            useFile = false
                        }
                    }
                    .buttonStyle(.link)
                }
            } else {
                CodeEditor(text: $step.text, language: language)
                    .frame(minHeight: 110, idealHeight: 140)
            }
        }
    }

    var language: CodeLanguage {
        switch step.type {
        case .appleScript: return .applescript
        case .jxa: return .javascript
        case .shellScript: return CodeLanguage(interpreter: step.interpreter)
        default: return .none
        }
    }

    var currentUseFile: Bool {
        initialized ? useFile : !step.scriptFile.isEmpty
    }
}

struct ArgumentsEditor: View {
    @Binding var arguments: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Arguments").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button {
                    arguments.append("")
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help("Add argument ($1, $2, …)")
            }
            ForEach(arguments.indices, id: \.self) { i in
                HStack {
                    Text("$\(i + 1)").font(.caption.monospaced()).foregroundStyle(.secondary).frame(width: 24)
                    TextField("", text: Binding(
                        get: { i < arguments.count ? arguments[i] : "" },
                        set: { v in if i < arguments.count { arguments[i] = v } }
                    ))
                    Button {
                        if i < arguments.count { arguments.remove(at: i) }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }
}

struct OutputPicker: View {
    @Binding var output: OutputMode
    var body: some View {
        Picker("Output", selection: $output) {
            ForEach(OutputMode.allCases) { m in Text(m.label).tag(m) }
        }
    }
}

struct AccessibilityHint: View {
    @State private var granted = Permissions.accessibilityGranted

    var body: some View {
        if !granted {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text("Needs Accessibility permission.").font(.caption)
                Spacer()
                Button("Grant…") {
                    Permissions.promptAccessibility()
                    Permissions.openAccessibilitySettings()
                }
                .controlSize(.small)
            }
            .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
                granted = Permissions.accessibilityGranted
            }
        }
    }
}
