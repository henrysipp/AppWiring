import AppWiring
@testable import NotesExample
import Testing

@MainActor
struct NotesViewModelTests {
    let router = RecordingRouter()
    let store = MockNoteStore()

    /// `Toolbox.test` holds only the overrides you give it; reading anything else fails loudly.
    func makeViewModel() -> NotesView.ViewModel {
        NotesView.ViewModel(tools: .test(router: router, .override(\.noteStore) { store }))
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

    @Test func resolverReportsDeletedNotes() async {
        let tools = Toolbox.test(router: router, .override(\.noteStore) { store })
        let resolution = await OpenNoteResolver().resolve(OpenNote(id: .init()), tools: tools)
        #expect(resolution.unavailableReason == "This note was deleted.")
    }

    @Test func everyMenuItemOpensSomething() throws {
        let app = try AppRegistry.assemble(modules: [NotesModule(), AboutModule()])
        for item in app.plugboard.plugs(\.menuItems).current {
            #expect(app.routes.canHandle(item.intent))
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
