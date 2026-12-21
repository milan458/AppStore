import SwiftUI

struct WidgetsSettingsView: View {
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        Form {
            Section("Widget gallery") {
                Text("Add any widget to a dock. Click a widget in the dock to open its panel; right-click to make it wide or remove it.")
                    .font(.caption).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(WidgetKind.allCases) { kind in
                        WidgetGalleryCell(kind: kind)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Clock") {
                Toggle("24-hour time", isOn: $store.state.widgets.clock24Hour)
                Text("World clocks: \(store.state.widgets.worldClocks.map { ClockFormat.city(for: $0) }.joined(separator: ", "))")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Pomodoro") {
                Stepper("Focus: \(Int(store.state.widgets.pomodoroWork)) min", value: $store.state.widgets.pomodoroWork, in: 1...120, step: 1)
                Stepper("Short break: \(Int(store.state.widgets.pomodoroShortBreak)) min", value: $store.state.widgets.pomodoroShortBreak, in: 1...60, step: 1)
                Stepper("Long break: \(Int(store.state.widgets.pomodoroLongBreak)) min", value: $store.state.widgets.pomodoroLongBreak, in: 1...90, step: 1)
                Stepper("Long break every \(store.state.widgets.pomodoroRoundsBeforeLong) sessions", value: $store.state.widgets.pomodoroRoundsBeforeLong, in: 2...8)
                Toggle("Start the next phase automatically", isOn: $store.state.widgets.pomodoroAutoStartNext)
                Toggle("Play a sound when a phase ends", isOn: $store.state.widgets.pomodoroSound)
            }

            Section("Clipboard") {
                Stepper("Keep \(store.state.widgets.clipboardMaxItems) items", value: $store.state.widgets.clipboardMaxItems, in: 10...500, step: 10)
                Toggle("Ignore passwords and concealed items", isOn: $store.state.widgets.clipboardIgnoreConcealed)
                Toggle("Paste into the front app on click (needs Accessibility)", isOn: $store.state.widgets.clipboardPasteOnClick)
            }

            WidgetsExtraSettings()
        }
        .formStyle(.grouped)
    }
}

struct WidgetGalleryCell: View {
    let kind: WidgetKind
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: kind.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(WidgetStyle.gradient(for: kind)))
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(kind.category).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Menu {
                ForEach(store.state.docks) { dock in
                    Button("Add to “\(dock.name)”") {
                        store.updateDock(dock.id) { $0.items.append(.widget(kind)) }
                    }
                }
            } label: {
                Image(systemName: "plus.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }
}

/// Settings for widgets added in later batches.
struct WidgetsExtraSettings: View {
    var body: some View {
        EmptyView()
    }
}
