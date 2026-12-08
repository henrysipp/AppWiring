/// Identifies a socket. Use a dotted, owner-prefixed name: `"library.itemActions"`.
public struct SocketID: Hashable, Comparable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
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

/// Identifies a contributor. Used for socket ownership, ordering and diagnostics, so keep it stable.
public struct ContributorID: Hashable, Comparable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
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

/// How many plugs a socket accepts. Checked during assembly.
public enum Cardinality: Sendable, CustomStringConvertible {
    /// Any number, including none: jobs, listeners, menu actions.
    case many
    /// Exactly one: a single provider the owner can't work without.
    case exactlyOne
    /// None or one: an optional override.
    case atMostOne

    public var description: String {
        switch self {
        case .many: "many"
        case .exactlyOne: "exactly one"
        case .atMostOne: "at most one"
        }
    }
}

/// Where a plug sorts within its socket. Lower values come first; ties sort by
/// contributor ID, then registration order, so the result never depends on the app's list order.
public struct Priority: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let value: Int

    public init(_ value: Int) {
        self.value = value
    }

    public static let early = Self(-100)
    public static let `default` = Self(0)
    public static let late = Self(100)

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.value < rhs.value }

    public var description: String { String(value) }
}
