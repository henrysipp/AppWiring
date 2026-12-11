/// The assembled sockets: where every plug is read from.
///
/// There is no global one: `AppRegistry` holds the app's and hands it to screens and resolvers
/// inside a `Toolbox`. Tests build their own with `Toolbox.test` or `Plugboard(over:_:)`.
@MainActor
public final class Plugboard {
    typealias Rules = ([Any]) -> [(rule: String, message: String)]

    /// What assembly wired up.
    public let report: AssemblyReport
    let slots: [SocketID: [PlugSlot]]
    /// Read for sockets this plugboard has no plugs for (overrides on top of a real assembly).
    private let base: Plugboard?
    /// Whether a socket with no plugs here and no `base` is a mistake. True for test boards, so a
    /// test reading anything it didn't override stops; false for an assembled board, where a
    /// socket nothing plugs into is simply empty (assembly already checked the required ones).
    private let isStrict: Bool
    /// The rules of sockets that have any, to check reads that include a gated plug.
    private let rules: [SocketID: Rules]
    private var building: [SocketID] = []

    init(
        slots: [SocketID: [PlugSlot]] = [:],
        report: AssemblyReport = AssemblyReport(entries: []),
        rules: [SocketID: Rules] = [:],
        base: Plugboard? = nil,
        isStrict: Bool = false,
    ) {
        self.slots = slots.mapValues { $0.sorted(by: PlugSlot.ordered) }
        self.report = report
        self.rules = rules
        self.base = base
        self.isStrict = isStrict
    }

    /// The plug of a single-plug socket: the first enabled one. Missing is a programmer error:
    /// assembly checks `.exactlyOne` and required sockets at launch, and tests must override what
    /// they read.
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
        guard let own = ownSlots(id) else { return base?.optional(socket) }
        let enabled = own.lazy.filter { $0.isEnabled() }
        guard let winner = enabled.first else { return nil }
        #if DEBUG
        // Assembly lets gated plugs share a priority, trusting their gates to exclude each other.
        let tied = enabled.prefix(2).filter { $0.priority == winner.priority }
        assert(
            tied.count < 2,
            "\(id): \(tied.map(\.contributor.rawValue).joined(separator: " and ")) are both enabled at priority \(winner.priority)",
        )
        #endif
        return build(winner) as? P
    }

    /// Every enabled plug of a socket, live: `current` re-evaluates gates on each read.
    public func plugs<P>(_ socket: KeyPath<SocketCatalog, Socket<P>>) -> Plugs<P> {
        Plugs(board: self, socket: SocketCatalog()[keyPath: socket].id)
    }

    func values<P>(_ id: SocketID, as _: P.Type) -> [P] {
        guard let own = ownSlots(id) else { return base?.values(id, as: P.self) ?? [] }
        let enabled = own.filter { $0.isEnabled() }
        let values = enabled.compactMap { build($0) as? P }
        #if DEBUG
        // Assembly checked rules on the ungated plugs only.
        if let check = rules[id], enabled.contains(where: \.isGated) {
            let problems = check(values)
            assert(problems.isEmpty, "\(id): \(problems.map { "\($0.rule): \($0.message)" }.joined(separator: "; "))")
        }
        #endif
        return values
    }

    /// This board's plugs for `id`, or `nil` to read `base`. Stops on a strict board with nothing
    /// to fall back to.
    private func ownSlots(_ id: SocketID) -> [PlugSlot]? {
        if let own = slots[id] { return own }
        if base == nil, isStrict {
            preconditionFailure("\(id): not overridden. Tests read only what they override: .override(\\.socket) { … }, or with: [] for none.")
        }
        return nil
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
