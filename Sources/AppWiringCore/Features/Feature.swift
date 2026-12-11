/// One feature of the app: what it reads, as stored properties, and what it adds, in `wire(_:)`.
///
/// ```swift
/// public struct NotesModule: Feature {
///     public init() {}
///
///     let database = Need(\.database)            // Dependency: required at launch
///     let analytics = Maybe(\.analytics)         // OptionalDependency: may be nil
///     let noteActions = Gather(\.noteActions)    // Contribution: every feature's, live
///     let store = Owned { (tools: Toolbox<Self>) in NoteStore(database: tools.database) }
///
///     public func wire(_ app: Wiring<Self>) {
///         app.screen(OpenNotes.self) { _, tools, router in NotesView(tools: tools, router: router) }
///         app.provide(\.noteSearch) { tools in NoteSearch(store: tools.store) }
///         app.contribute(\.menuItems) { _ in MenuItem(title: "Notes", intent: OpenNotes()) }
///     }
/// }
/// ```
///
/// Its screens, providers, decorators and view models can read its `Need`, `Maybe`, `Gather` and
/// `Owned` properties and nothing else. Assembly finds them by reflection, so they can stay internal.
/// List every socket the feature reads, including ones it provides itself.
@MainActor
public protocol Feature {
    /// Orders contributions and names the feature in errors. Defaults to the type name.
    static var id: FeatureID { get }

    /// Test toolboxes make the feature with it (`Toolbox<NotesModule>.test(…)`).
    init()

    /// Adds the feature's screens, providers, contributions and decorators. Called once, at
    /// assembly. Nothing is built yet: each runs the first time something reads it.
    func wire(_ app: Wiring<Self>)
}

public extension Feature {
    static var id: FeatureID { FeatureID(String(describing: Self.self)) }
    func wire(_: Wiring<Self>) {}
}

/// Names a feature. Keep it stable: it orders contributions.
public struct FeatureID: Hashable, Comparable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }

    public var description: String { rawValue }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}
