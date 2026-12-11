/// Every socket in the app. Extend it in a module every feature can import:
///
/// ```swift
/// public extension SocketCatalog {
///     var noteStore: Dependency<any NoteStore> { Dependency() }
///     var analytics: OptionalDependency<any Analytics> { OptionalDependency() }
///     var menuItems: Contribution<MenuItem> { Contribution(rules: [.unique(by: \.id, "menu item id")]) }
/// }
/// ```
///
/// The key path (`\.noteStore`) is the socket's identity and its name in errors.
public struct SocketCatalog: Sendable {
    public init() {}
}

/// A socket with exactly one winning provider. Features read it with `Need`; assembly stops the
/// app if a feature needs it and nothing provides it.
public struct Dependency<Value> {
    public init() {}
}

/// A socket with at most one winning provider, possibly none. Features read it with `Maybe`.
public struct OptionalDependency<Value> {
    public init() {}
}

/// A socket every feature can add to. Features read all of it, in priority order, with `Gather`.
public struct Contribution<Value> {
    let rules: [ContributionRule<Value>]

    public init(rules: [ContributionRule<Value>] = []) {
        self.rules = rules
    }
}

/// A check on a contribution socket's values, run at assembly (and again in Debug on reads that
/// include a gated contribution).
public struct ContributionRule<Value> {
    let label: String
    /// One message per problem; empty when the values pass.
    let check: ([Value]) -> [String]

    /// No two values may share a key: `.unique(by: \.id, "menu item id")`.
    public static func unique<Key: Hashable>(by key: @escaping (Value) -> Key, _ label: String) -> Self {
        Self(label: "unique \(label)") { values in
            var seen = Set<Key>()
            return values.compactMap { value in
                let key = key(value)
                return seen.insert(key).inserted ? nil : "duplicate \(label) \(key)"
            }
        }
    }

    /// Any other check. Return one message per problem.
    public static func custom(_ label: String, _ check: @escaping ([Value]) -> [String]) -> Self {
        Self(label: label, check: check)
    }
}

/// Where a provider, contribution or decorator sorts. Lower comes first; ties sort by feature id,
/// then by the order they were wired. For a dependency the first enabled provider wins, so a
/// provider at `.early` replaces the default one.
public struct Priority: Hashable, Comparable, Sendable, ExpressibleByIntegerLiteral, CustomStringConvertible {
    public let value: Int

    public init(_ value: Int) {
        self.value = value
    }

    public init(integerLiteral value: Int) {
        self.init(value)
    }

    public static let early = Self(-100)
    public static let `default` = Self(0)
    public static let late = Self(100)

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.value < rhs.value }

    public var description: String { String(value) }
}

/// How often a dependency's provider runs.
public enum Scope: Sendable {
    /// Once per plugboard, on first read. Every reader shares it (FactoryKit's `singleton`).
    case shared
    /// On every read: each `@Injected`, each `tools.x` (FactoryKit's `unique`).
    case unique
}

/// A socket's identity: its key path on `SocketCatalog`.
struct SocketKey: Hashable, Comparable, CustomStringConvertible {
    let path: AnyKeyPath

    var description: String { String(describing: path) }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.description < rhs.description }
}

/// What kind of socket a key path leads to.
enum SocketKind: String, Sendable {
    case dependency = "Dependency"
    case optionalDependency = "OptionalDependency"
    case contribution = "Contribution"
}
