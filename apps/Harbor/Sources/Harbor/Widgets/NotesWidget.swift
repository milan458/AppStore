import SwiftUI

struct QuickNote: Codable, Identifiable, Equatable {
    var id = UUID()
    var text = ""
    var updatedAt = Date()

    var title: String {
        let first = text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        return first.isEmpty ? "New note" : first
    }
}

@MainActor
final class NotesStore: ObservableObject {
    static let shared = NotesStore()
    static let fileName = "notes.json"

    @Published var notes: [QuickNote] {
        didSet { saver.schedule { Persistence.save(NotesStore.shared.notes, to: NotesStore.fileName) } }
    }
    @Published var selectedID: UUID?
    private let saver = Debouncer(delay: 0.8)

    private init() {
        let loaded = Persistence.load([QuickNote].self, from: NotesStore.fileName) ?? []
        notes = loaded.isEmpty ? [QuickNote(text: "Welcome to Harbor Notes\nJot anything here. Notes save automatically.")] : loaded
        selectedID = notes.first?.id
    }

    func add() {
        let note = QuickNote()
        notes.insert(note, at: 0)
        selectedID = note.id
    }

    func delete(_ id: UUID) {
        notes.removeAll { $0.id == id }
        if notes.isEmpty { notes = [QuickNote()] }
        if selectedID == id || selectedID == nil { selectedID = notes.first?.id }
    }

    func binding(for id: UUID) -> Binding<String> {
        Binding(
            get: { NotesStore.shared.notes.first { $0.id == id }?.text ?? "" },
            set: { newValue in
                if let i = NotesStore.shared.notes.firstIndex(where: { $0.id == id }) {
                    NotesStore.shared.notes[i].text = newValue
                    NotesStore.shared.notes[i].updatedAt = Date()
                }
            }
        )
    }
}

struct NotesTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var store = NotesStore.shared

    var body: some View {
        if wide {
            VStack(alignment: .leading, spacing: 2) {
                Label("Notes", systemImage: "note.text")
                    .font(.system(size: tile * 0.15, weight: .bold))
                    .opacity(0.85)
                Text(store.notes.first?.title ?? "")
                    .font(.system(size: tile * 0.17, weight: .medium))
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 3)
        } else {
            Image(systemName: "note.text")
                .font(.system(size: tile * 0.38, weight: .semibold))
        }
    }
}

struct NotesDetail: View {
    @ObservedObject private var store = NotesStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .notes) {
                Button {
                    store.add()
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .buttonStyle(.borderless)
                .help("New note")
            }
            HStack(spacing: 8) {
                List(selection: $store.selectedID) {
                    ForEach(store.notes) { note in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(note.title).lineLimit(1).font(.system(size: 12, weight: .medium))
                            Text(note.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                        .tag(note.id)
                        .contextMenu {
                            Button("Copy") { Clipboard.copy(note.text) }
                            Button("Delete", role: .destructive) { store.delete(note.id) }
                        }
                    }
                }
                .listStyle(.sidebar)
                .frame(width: 130)
                if let id = store.selectedID {
                    TextEditor(text: store.binding(for: id))
                        .font(.system(size: 13))
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                } else {
                    Text("Select a note").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .padding(14)
    }
}
