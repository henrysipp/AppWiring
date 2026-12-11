import AppWiring

/// Everything the Notes feature adds to the app, in one place.
struct NotesModule: Feature {
    // What Notes reads: its screens, providers and view models can read these and nothing else.
    let noteStore = Need(\.noteStore)       // Notes provides it too: list what you read, wherever it comes from
    let noteActions = Gather(\.noteActions)

    func wire(_ app: Wiring<Self>) {
        // Opens directly.
        app.screen(OpenNotes.self) { _, tools, router in NotesView(tools: tools, router: router) }
        // Decides first: a progress view while it fetches, so a deleted note says so.
        app.screen(OpenNote.self) { intent, tools, _ async in
            guard let note = try? await tools.noteStore.note(id: intent.id) else {
                return .unavailable("This note was deleted.")
            }
            return .show(NoteView(note: note))
        }
        app.provide(\.noteStore) { _ in InMemoryNoteStore() }
        app.contribute(\.menuItems) { _ in
            MenuItem(id: "notes", title: "Notes", systemImage: "note.text", order: 10, intent: OpenNotes())
        }
    }
}
