import AppWiring
import SwiftUI

struct NotesView: View {
    @State private var viewModel: ViewModel

    init(tools: Toolbox) {
        _viewModel = State(initialValue: ViewModel(tools: tools))
    }

    var body: some View {
        List(viewModel.notes) { note in
            Button(note.title) { viewModel.didSelect(note) }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Open in New Window") { viewModel.didTapOpenInWindow(note) }
                }
        }
        .navigationTitle("Notes")
        .toolbar {
            Button("Add", systemImage: "plus") { Task { await viewModel.didTapAdd() } }
            Button("About", systemImage: "info.circle") { viewModel.didTapAbout() }
        }
        .task { await viewModel.load() }
    }
}

extension NotesView {
    /// Gets everything it needs from the `Toolbox` in `init`: no globals, no property wrappers.
    @MainActor
    @Observable
    final class ViewModel {
        private(set) var notes: [Note] = []

        @ObservationIgnored private let store: any NoteStore
        @ObservationIgnored private let router: any Routing

        init(tools: Toolbox) {
            store = tools.noteStore
            router = tools.router
        }

        func load() async {
            notes = (try? await store.notes()) ?? []
        }

        func didTapAdd() async {
            guard let note = try? await store.add(title: "Note \(notes.count + 1)") else { return }
            notes.append(note)
        }

        func didSelect(_ note: Note) {
            router.open(OpenNote(id: note.id))
        }

        func didTapOpenInWindow(_ note: Note) {
            router.open(OpenNote(id: note.id), style: .window)
        }

        /// Another feature's screen, reached through its intent: Notes never imports About.
        func didTapAbout() {
            router.open(OpenAbout(), style: .sheet)
        }
    }
}
