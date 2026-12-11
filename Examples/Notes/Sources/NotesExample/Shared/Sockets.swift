import AppWiring
import Foundation

// Sockets are declared next to the intents, as computed properties on `SocketCatalog`.
// Their type says what kind they are; the key path is their name.

struct Note: Identifiable, Hashable, Sendable {
    let id: UUID
    var title: String
}

@MainActor
protocol NoteStore: AnyObject {
    func notes() async throws -> [Note]
    func note(id: Note.ID) async throws -> Note?
    func add(title: String) async throws -> Note
}

/// A sidebar row.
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

/// Something any feature can do to a note (shown in its context menu).
struct NoteAction {
    let title: String
}

extension SocketCatalog {
    /// A dependency: one feature provides it, any feature can need it.
    var noteStore: Dependency<any NoteStore> { Dependency() }

    /// Contributions: every feature can add some.
    var menuItems: Contribution<MenuItem> { Contribution(rules: [.unique(by: \.id, "menu item id")]) }
    var noteActions: Contribution<NoteAction> { Contribution() }
}
