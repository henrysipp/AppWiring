/// A typed extension point. Contributors plug into it; anyone reads it from the `Plugboard`.
///
/// One concept covers both shapes:
/// - `.many`: contributions gathered from many modules (menu items, importers, jobs).
///   Read with `tools.plugs(\.x).current` (or `plugboard.plugs` in the app).
/// - `.exactlyOne` / `.atMostOne`: a dependency (a repository, an API client). The first enabled
///   plug wins. Read from the `Toolbox` a screen is handed (`tools.x`, `tools[\.x]`).
///
/// Declare one as a computed property on `SocketCatalog` in a module every feature can import, so every module can plug
/// in or read it without importing the owner.
///
/// ```swift
/// public extension SocketCatalog {
///     var noteActions: Socket<NoteAction> {
///         Socket("notes.actions", owner: "NotesModule", rules: [.unique(by: \.id, "action id")])
///     }
/// }
/// ```
public struct Socket<Plug> {
    public let id: SocketID
    /// Who declares the socket and is accountable for its rules (shown in errors and the report).
    public let owner: ContributorID
    public let cardinality: Cardinality
    let rules: [SocketRule<Plug>]

    public init(
        _ id: SocketID,
        owner: ContributorID,
        _ cardinality: Cardinality = .many,
        rules: [SocketRule<Plug>] = [],
    ) {
        self.id = id
        self.owner = owner
        self.cardinality = cardinality
        self.rules = rules
    }
}

/// An extra check on a socket's plugs, run during assembly.
public struct SocketRule<Plug> {
    let label: String
    /// Returns one message per problem; empty when the plugs pass.
    let check: ([Plug]) -> [String]

    /// No two plugs may share a key, e.g. `.unique(by: \.id, "action id")`.
    public static func unique<Key: Hashable>(by key: @escaping (Plug) -> Key, _ label: String) -> Self {
        Self(label: "unique \(label)") { plugs in
            var seen = Set<Key>()
            var messages: [String] = []
            for plug in plugs {
                let value = key(plug)
                if !seen.insert(value).inserted {
                    messages.append("duplicate \(label) \(value)")
                }
            }
            return messages
        }
    }

    /// Any other check. Return one message per problem.
    public static func custom(_ label: String, _ check: @escaping ([Plug]) -> [String]) -> Self {
        Self(label: label, check: check)
    }
}

/// Every socket in the app. Extend it to add one; autocomplete on `\.` then lists them all.
/// (Named `SocketCatalog`, not `Sockets`, so it can never collide with a module name.)
public struct SocketCatalog {
    public init() {}
}
