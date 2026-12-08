import AppWiring
import Foundation

// Sockets are declared next to the intents, as computed properties on `SocketCatalog`.

struct Note: Identifiable, Hashable, Sendable {
    let id: UUID
    var title: String
}

/// A dependency: exactly one feature provides it, any feature can read it.
@MainActor
protocol NoteStore: AnyObject {
    func notes() async throws -> [Note]
    func note(id: Note.ID) async throws -> Note?
    func add(title: String) async throws -> Note
}

/// A contribution: every feature can add rows to the sidebar.
struct MenuItem: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    let order: Int
    let intent: AnyRouteIntent

    init(id: String, title: String, systemImage: String, order: Int, intent: some RouteIntent) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.order = order
        self.intent = AnyRouteIntent(intent)
    }
}

extension SocketCatalog {
    var noteStore: Socket<any NoteStore> {
        Socket("notes.store", owner: "NotesModule", .exactlyOne)
    }

    var menuItems: Socket<MenuItem> {
        Socket("app.menuItems", owner: "NotesApp", .many, rules: [.unique(by: \.id, "menu item id")])
    }
}

/// Typed accessor, so screens write `tools.noteStore`.
extension Toolbox {
    var noteStore: any NoteStore { self[\.noteStore] }
}
