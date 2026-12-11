/// A socket's declaration with its plug type erased. Two declarations of one `SocketID`
/// must agree on all three of `plugType`, `owner` and `cardinality`.
struct SocketDescriptor {
    struct Signature: Hashable {
        let plugType: ObjectIdentifier
        let owner: ContributorID
        let cardinality: Cardinality
    }

    let id: SocketID
    let signature: Signature
    let plugTypeName: String
    let hasRules: Bool
    /// Runs the socket's rules: (rule label, message) per problem.
    let validate: ([Any]) -> [(rule: String, message: String)]

    var owner: ContributorID { signature.owner }
    var cardinality: Cardinality { signature.cardinality }

    init<P>(_ socket: Socket<P>) {
        id = socket.id
        signature = Signature(plugType: ObjectIdentifier(P.self), owner: socket.owner, cardinality: socket.cardinality)
        plugTypeName = String(describing: P.self)
        let rules = socket.rules
        hasRules = !rules.isEmpty
        validate = { erased in
            let plugs = erased.compactMap { $0 as? P }
            return rules.flatMap { rule in rule.check(plugs).map { (rule: rule.label, message: $0) } }
        }
    }
}

/// One `plug(...)` call. Built the first time something reads it, then kept.
@MainActor
final class PlugSlot {
    let socket: SocketID
    let contributor: ContributorID
    let priority: Priority
    let sequence: Int
    let isGated: Bool
    let isEnabled: @MainActor () -> Bool
    let make: @MainActor (PlugContext) -> Any
    var instance: Any?

    init(
        socket: SocketID,
        contributor: ContributorID,
        priority: Priority,
        sequence: Int,
        isEnabled: (@MainActor () -> Bool)?,
        make: @escaping @MainActor (PlugContext) -> Any,
    ) {
        self.socket = socket
        self.contributor = contributor
        self.priority = priority
        self.sequence = sequence
        isGated = isEnabled != nil
        self.isEnabled = isEnabled ?? { true }
        self.make = make
    }

    /// Delivery order: priority, then contributor ID, then registration order.
    static func ordered(_ lhs: PlugSlot, _ rhs: PlugSlot) -> Bool {
        (lhs.priority, lhs.contributor, lhs.sequence) < (rhs.priority, rhs.contributor, rhs.sequence)
    }
}

/// Records what contributors declare during assembly's collect phase.
@MainActor
final class Collector {
    /// Every distinct declaration seen per socket; more than one is a conflict.
    private(set) var declarations: [SocketID: [SocketDescriptor]] = [:]
    private(set) var slots: [SocketID: [PlugSlot]] = [:]
    /// Who said they read each socket, through `Registrar.require`.
    private(set) var requirements: [SocketID: Set<ContributorID>] = [:]
    private var sequence = 0
    private var isOpen = true

    func close() {
        isOpen = false
    }

    func addPlug<P>(
        _ keyPath: KeyPath<SocketCatalog, Socket<P>>,
        contributor: ContributorID,
        priority: Priority,
        isEnabled: (@MainActor () -> Bool)?,
        make: @escaping @MainActor (PlugContext) -> P,
    ) {
        assert(isOpen, "Registrar used after assembly finished: plug only inside contribute(to:)")
        guard isOpen else { return }
        let socket = declare(keyPath)
        sequence += 1
        slots[socket.id, default: []].append(PlugSlot(
            socket: socket.id,
            contributor: contributor,
            priority: priority,
            sequence: sequence,
            isEnabled: isEnabled,
            make: make,
        ))
    }

    func addRequirement<P>(_ keyPath: KeyPath<SocketCatalog, Socket<P>>, contributor: ContributorID) {
        assert(isOpen, "Registrar used after assembly finished: require only inside contribute(to:)")
        guard isOpen else { return }
        let socket = declare(keyPath)
        requirements[socket.id, default: []].insert(contributor)
    }

    private func declare<P>(_ keyPath: KeyPath<SocketCatalog, Socket<P>>) -> Socket<P> {
        let socket = SocketCatalog()[keyPath: keyPath]
        let descriptor = SocketDescriptor(socket)
        var known = declarations[socket.id, default: []]
        if !known.contains(where: { $0.signature == descriptor.signature }) {
            known.append(descriptor)
            declarations[socket.id] = known
        }
        return socket
    }
}
