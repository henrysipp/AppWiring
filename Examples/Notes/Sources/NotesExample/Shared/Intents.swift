import AppWiring
import Foundation

// Intents are the only way features reach each other's screens. In a multi-module app they
// live in a small shared module that every feature imports; features never import each other.

/// The list of notes.
struct OpenNotes: RouteIntent {}

/// One note. Opened through a resolver, which checks the note still exists first.
/// It can also open in its own window, so it is `Codable` and has a stable `routeID`.
struct OpenNote: WindowRouteIntent {
    static let routeID = "notes.note"
    let id: UUID
}

/// The About screen, owned by a different feature.
struct OpenAbout: RouteIntent {}
