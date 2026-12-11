/// Everything a screen or resolver is handed: its stack's router plus the app's sockets.
///
/// `AppRegistry` builds one for each screen it shows and passes it in, so dependencies arrive
/// through `init` rather than from a global. Read sockets with the typed accessors each socket
/// declares next to itself (`tools.noteStore`), or `tools[\.socket]`.
///
/// ```swift
/// app.register(OpenNotes.self) { _, tools in NotesView(tools: tools) }
///
/// init(tools: Toolbox) {
///     router = tools.router
///     store = tools.noteStore
/// }
/// ```
///
/// A feature with dependencies of its own wraps it (`struct NotesToolbox { let app: Toolbox; let cache: NoteCache }`).
@MainActor
public struct Toolbox {
    /// The router of the stack (or sheet) the screen is shown in.
    public let router: any Routing
    let plugs: Plugboard

    public init(router: any Routing, plugs: Plugboard) {
        self.router = router
        self.plugs = plugs
    }

    /// The plug of a single-plug socket, for sockets with no typed accessor.
    public subscript<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>) -> P { plugs[socket] }

    /// The plug of an `.atMostOne` socket, if one is enabled.
    public func optional<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>) -> P? { plugs.optional(socket) }

    /// Every enabled plug of a socket, live.
    public func plugs<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>) -> Plugs<P> { plugs.plugs(socket) }

    /// The same sockets with another router (a sheet, a side panel).
    public func with(router: any Routing) -> Self {
        Self(router: router, plugs: plugs)
    }

    /// A toolbox holding only `overrides`, on top of `base` if given, for tests and previews.
    /// Without a `base`, reading any socket that isn't overridden stops (`with: []` for an empty one).
    ///
    /// ```swift
    /// NotesView.ViewModel(tools: .test(router: router, .override(\.noteStore) { MockNoteStore() }))
    /// ```
    public static func test(
        router: any Routing,
        _ overrides: PlugOverrides = PlugOverrides(),
        over base: Plugboard? = nil,
    ) -> Self {
        Self(router: router, plugs: Plugboard(over: base, overrides))
    }
}
