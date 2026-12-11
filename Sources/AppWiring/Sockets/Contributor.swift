/// Something that plugs into sockets: a feature module, or the app itself.
@MainActor
public protocol Contributor {
    /// Stable identifier, used to order plugs and in error messages. Defaults to the type name.
    static var id: ContributorID { get }

    /// Declare plugs. Called once, during assembly; nothing is built yet.
    func contribute(to registrar: inout Registrar)
}

public extension Contributor {
    static var id: ContributorID { ContributorID(String(describing: Self.self)) }
}

/// What a contributor receives during assembly: it can add plugs and state what it reads, never read.
@MainActor
public struct Registrar {
    let contributor: ContributorID
    let collector: Collector

    /// States that this contributor reads `socket`, so assembly fails if nothing plugs into it
    /// (or every plug has a `when:` gate). Assembly only knows the sockets it's told about, so
    /// require every single-plug socket a module reads but doesn't plug itself:
    ///
    /// ```swift
    /// registrar.require(\.noteStore)
    /// ```
    ///
    /// Partial runs (tests) list what they leave out in `AssemblyOptions.allowMissing`.
    public func require<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>) {
        collector.addRequirement(socket, contributor: contributor)
    }

    /// Adds a plug. `make` runs the first time something reads the socket, and the plug is kept.
    /// It can read other sockets through its `PlugContext`:
    ///
    /// ```swift
    /// registrar.plug(\.itemRepository) { plugs in RemoteItemRepository(client: plugs[\.apiClient]) }
    /// ```
    ///
    /// `priority`: lower sorts first. On a single-plug socket the first enabled plug wins, so a
    /// plug at `.early` replaces the default one (e.g. a demo or debug implementation).
    public func plug<P>(
        _ socket: KeyPath<SocketCatalog, Socket<P>>,
        priority: Priority = .default,
        _ make: @escaping @MainActor (PlugContext) -> P,
    ) {
        collector.addPlug(socket, contributor: contributor, priority: priority, isEnabled: nil, make: make)
    }

    /// Adds a plug that needs no other sockets.
    public func plug<P>(
        _ socket: KeyPath<SocketCatalog, Socket<P>>,
        priority: Priority = .default,
        _ make: @escaping @MainActor () -> P,
    ) {
        plug(socket, priority: priority) { _ in make() }
    }

    /// Adds a plug that is only there while `isEnabled` holds, re-checked on every read:
    /// `registrar.plug(\.menuItems, when: flags.newEditor) { … }`. Read observable state in the
    /// condition and readers of the socket update when it changes.
    public func plug<P>(
        _ socket: KeyPath<SocketCatalog, Socket<P>>,
        priority: Priority = .default,
        when isEnabled: @autoclosure @escaping @MainActor () -> Bool,
        _ make: @escaping @MainActor (PlugContext) -> P,
    ) {
        collector.addPlug(socket, contributor: contributor, priority: priority, isEnabled: isEnabled, make: make)
    }

    /// A gated plug that needs no other sockets.
    public func plug<P>(
        _ socket: KeyPath<SocketCatalog, Socket<P>>,
        priority: Priority = .default,
        when isEnabled: @autoclosure @escaping @MainActor () -> Bool,
        _ make: @escaping @MainActor () -> P,
    ) {
        plug(socket, priority: priority, when: isEnabled()) { _ in make() }
    }
}
