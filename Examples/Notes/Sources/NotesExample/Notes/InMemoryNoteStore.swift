import Foundation

/// The live `NoteStore`, plugged in by `NotesModule`.
@MainActor
final class InMemoryNoteStore: NoteStore {
    private var storage = [Note(id: UUID(), title: "Welcome"), Note(id: UUID(), title: "Groceries")]

    func notes() async throws -> [Note] { storage }

    func note(id: Note.ID) async throws -> Note? { storage.first { $0.id == id } }

    func add(title: String) async throws -> Note {
        let note = Note(id: UUID(), title: title)
        storage.append(note)
        return note
    }
}
