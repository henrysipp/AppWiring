/// A dependency the feature can't do without. Reads as the value. Assembly stops the app if
/// nothing provides it, or if every provider has a `when:` gate.
public struct Need<Value> {
    let socket: KeyPath<SocketCatalog, Dependency<Value>>

    public init(_ socket: KeyPath<SocketCatalog, Dependency<Value>>) {
        self.socket = socket
    }
}

/// An optional dependency. Reads as `Value?`: `nil` while nothing provides it.
public struct Maybe<Value> {
    let socket: KeyPath<SocketCatalog, OptionalDependency<Value>>

    public init(_ socket: KeyPath<SocketCatalog, OptionalDependency<Value>>) {
        self.socket = socket
    }
}

/// A contribution socket. Reads as a live `Contributions<Value>`: read `current` where you need
/// the values (a view's body, a computed property), and gates are re-checked each time.
public struct Gather<Value> {
    let socket: KeyPath<SocketCatalog, Contribution<Value>>

    public init(_ socket: KeyPath<SocketCatalog, Contribution<Value>>) {
        self.socket = socket
    }
}

/// The feature's own value (a store, a cache), built once per plugboard the first time it's
/// read, from what the feature reads. Tests can override it like a socket, or let it build from
/// their overrides.
///
/// ```swift
/// let store = Owned { (tools: Toolbox<Self>) in ChatStore(database: tools.database) }
/// ```
public struct Owned<F: Feature, Value> {
    let make: @MainActor (Toolbox<F>) -> Value

    public init(_ make: @escaping @MainActor (Toolbox<F>) -> Value) {
        self.make = make
    }
}

// MARK: Finding a feature's reads

/// A `Need`, `Maybe` or `Gather` with its value type erased, so assembly can list them.
@MainActor
protocol DeclaredRead {
    var socketKey: SocketKey { get }
    var kind: SocketKind { get }
    /// The socket's rules, for a contribution.
    var rules: RuleCheck? { get }
}

extension Need: DeclaredRead {
    var socketKey: SocketKey { SocketKey(path: socket) }
    var kind: SocketKind { .dependency }
    var rules: RuleCheck? { nil }
}

extension Maybe: DeclaredRead {
    var socketKey: SocketKey { SocketKey(path: socket) }
    var kind: SocketKind { .optionalDependency }
    var rules: RuleCheck? { nil }
}

extension Gather: DeclaredRead {
    var socketKey: SocketKey { SocketKey(path: socket) }
    var kind: SocketKind { .contribution }
    var rules: RuleCheck? { RuleCheck(SocketCatalog()[keyPath: socket]) }
}

/// A contribution socket's rules with the value type erased.
struct RuleCheck {
    let hasRules: Bool
    let run: ([Any]) -> [(rule: String, message: String)]

    init<V>(_ socket: Contribution<V>) {
        let rules = socket.rules
        hasRules = !rules.isEmpty
        run = { values in
            let typed = values.compactMap { $0 as? V }
            return rules.flatMap { rule in rule.check(typed).map { (rule: rule.label, message: $0) } }
        }
    }
}

extension Feature {
    /// The feature's reads, labelled by property name.
    var declaredReads: [(label: String, read: any DeclaredRead)] {
        Mirror(reflecting: self).children.compactMap { child in
            (child.value as? any DeclaredRead).map { (child.label ?? "?", $0) }
        }
    }
}
