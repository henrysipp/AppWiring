/// The assembled sockets: where every plug is read from.
///
/// There is no global one: `AppRegistry` holds the app's and hands it to screens and resolvers
/// inside a `Toolbox`. Tests build their own with `Toolbox.test` or `Plugboard(over:_:)`.
@MainActor
public final class Plugboard {
    /// What assembly wired up.
    public let report: AssemblyReport
    let slots: [SocketID: [PlugSlot]]
    /// Read for sockets this plugboard has no plugs for (overrides on top of a real assembly).
    private let base: Plugboard?
    private var building: [SocketID] = []

    init(
        slots: [SocketID: [PlugSlot]] = [:],
        report: AssemblyReport = AssemblyReport(entries: []),
        base: Plugboard? = nil,
    ) {
        self.slots = slots.mapValues { $0.sorted(by: PlugSlot.ordered) }
        self.report = report
        self.base = base
    }

    /// The plug of a single-plug socket: the first enabled one. Missing is a programmer error:
    /// assembly checks `.exactlyOne` sockets at launch, and tests must override what they read.
    public subscript<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>) -> P {
        guard let plug = optional(socket) else {
            let id = SocketCatalog()[keyPath: socket].id
            preconditionFailure("\(id): no enabled plug. Plug one in a module, or override it in tests (Toolbox.test).")
        }
        return plug
    }

    /// The plug of an `.atMostOne` socket, if one is enabled.
    public func optional<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>) -> P? {
        let id = SocketCatalog()[keyPath: socket].id
        guard let own = slots[id] else { return base?.optional(socket) }
        return own.first { $0.isEnabled() }.flatMap { build($0) as? P }
    }

    /// Every enabled plug of a socket, live: `current` re-evaluates gates on each read.
    public func plugs<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>) -> Plugs<P> {
        Plugs(board: self, socket: SocketCatalog()[keyPath: socket].id)
    }

    func values<P>(_ id: SocketID, as _: P.Type) -> [P] {
        guard let own = slots[id] else { return base?.values(id, as: P.self) ?? [] }
        return own.filter { $0.isEnabled() }.compactMap { build($0) as? P }
    }

    func build(_ slot: PlugSlot) -> Any {
        if let instance = slot.instance { return instance }
        if building.contains(slot.socket) {
            let chain = (building + [slot.socket]).map(\.rawValue).joined(separator: " → ")
            preconditionFailure("Socket dependency cycle: \(chain)")
        }
        building.append(slot.socket)
        defer { building.removeLast() }
        let instance = slot.make(PlugContext(board: self))
        slot.instance = instance
        return instance
    }
}

/// A socket's enabled plugs, in order. Read `current` where you need them (a view's body, a
/// computed property): gates are re-checked on every read, so observation picks up changes.
@MainActor
public struct Plugs<P> {
    let board: Plugboard
    let socket: SocketID

    public var current: [P] { board.values(socket, as: P.self) }
}

/// What a plug's factory gets: read-only access to other sockets, for its own dependencies.
@MainActor
public struct PlugContext {
    let board: Plugboard

    public subscript<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>) -> P { board[socket] }
    public func optional<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>) -> P? { board.optional(socket) }
    public func plugs<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>) -> Plugs<P> { board.plugs(socket) }
}
