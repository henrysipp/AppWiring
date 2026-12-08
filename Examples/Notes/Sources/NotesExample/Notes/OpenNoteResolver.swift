import AppWiring

/// Fetches the note before showing it, so a deleted note shows why instead of an empty screen.
/// Resolvers are also where feature flags and redirects (`.redirect(to:)`) go.
struct OpenNoteResolver: RouteResolver {
    func resolve(_ intent: OpenNote, tools: Toolbox) async -> Resolution {
        do {
            guard let note = try await tools.noteStore.note(id: intent.id) else {
                return .unavailable(reason: "This note was deleted.")
            }
            return .show(NoteView(note: note, tools: tools))
        } catch {
            return .unavailable(reason: "Couldn't load the note.")
        }
    }
}
