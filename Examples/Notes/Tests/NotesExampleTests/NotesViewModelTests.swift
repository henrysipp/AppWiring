import AppWiring
@testable import NotesExample
import SwiftUI
import Testing

@MainActor
struct NotesViewModelTests {
    let router = RecordingRouter()
    let store = MockNoteStore()

    /// A test toolbox holds only the overrides you give it; reading anything else stops the test.
    func makeViewModel() -> NotesView.ViewModel {
        NotesView.ViewModel(tools: .test(.override(\.noteStore) { store }), router: router)
    }

    @Test func loadsNotes() async {
        let viewModel = makeViewModel()
        await viewModel.load()
        #expect(viewModel.notes.map(\.title) == ["First"])
    }

    @Test func selectingANotePushesIt() async {
        let viewModel = makeViewModel()
        await viewModel.load()
        viewModel.didSelect(store.storage[0])
        #expect(router.opened == [AnyRouteIntent(OpenNote(id: store.storage[0].id))])
        #expect(router.events.map(\.style) == [.push])
    }

    @Test func deletedNotesAreUnavailable() async throws {
        let board = try Plugboard.assemble([NotesModule(), AboutModule()])
        let resolution = await board.resolve(AnyRouteIntent(OpenNote(id: UUID())), router: router)
        #expect(resolution.unavailableReason == "This note was deleted.")
    }

    @Test func wiring() throws {
        try Plugboard.verify([NotesModule(), AboutModule()])
    }

    @Test func everyMenuItemOpensSomething() throws {
        let board = try Plugboard.assemble([NotesModule(), AboutModule()])
        for item in board.read(\.menuItems).current {
            #expect(board.canOpen(item.intent))
        }
    }
}

@MainActor
final class MockNoteStore: NoteStore {
    var storage = [Note(id: .init(), title: "First")]
    func notes() async throws -> [Note] { storage }
    func note(id: Note.ID) async throws -> Note? { storage.first { $0.id == id } }
    func add(title: String) async throws -> Note { Note(id: .init(), title: title) }
}
