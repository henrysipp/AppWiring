import AppWiring

/// Everything the Notes feature adds to the app, in one place.
struct NotesModule: FeatureModule {
    func register(in app: AppRegistry) {
        // Opens directly.
        app.register(OpenNotes.self) { _, tools in NotesView(tools: tools) }
        // Needs a decision first: shows a progress view while the resolver runs.
        app.register(OpenNote.self, resolver: OpenNoteResolver())
    }

    func contribute(to registrar: inout Registrar) {
        registrar.plug(\.noteStore) { InMemoryNoteStore() }
        registrar.plug(\.menuItems) {
            MenuItem(id: "notes", title: "Notes", systemImage: "note.text", order: 10, intent: OpenNotes())
        }
    }
}
