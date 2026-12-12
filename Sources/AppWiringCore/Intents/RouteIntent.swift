import Foundation

/// A request to show something, without knowing what screen handles it.
///
/// Declare intents in a shared module so features can open each other's screens
/// without importing each other:
///
/// ```swift
/// public struct OpenProfile: RouteIntent {
///     public let userID: String
///     public init(userID: String) { self.userID = userID }
/// }
/// ```
public protocol RouteIntent: Hashable, Sendable {}

/// How a routed screen is presented.
public enum PresentationStyle: Hashable, Sendable {
    case push
    case sheet
    /// Covers the whole screen. On macOS, where there is no cover, it shows as a sheet.
    case fullScreen
    /// Opens a new window. The intent must conform to `WindowRouteIntent`.
    case window
    /// Shows it as a top-level screen of the window (for example, by selecting the sidebar row
    /// for that intent). Falls back to a push when the host can't show it that way.
    case root
}

/// An intent that can open in its own window. Window state is restored by the
/// system, so these must be `Codable` and carry a stable identifier.
public protocol WindowRouteIntent: PersistentRouteIntent {}

/// The value SwiftUI's `WindowGroup(for:)` stores for routed windows.
public struct WindowRoute: Codable, Hashable, Sendable {
    public let routeID: String
    public let payload: Data

    public init<I: WindowRouteIntent>(_ intent: I) throws {
        routeID = I.routeID
        payload = try JSONEncoder().encode(intent)
    }
}

/// Type-erased intent, so heterogeneous intents can share one navigation path.
public struct AnyRouteIntent: Hashable, Identifiable, Sendable {
    public let base: any RouteIntent

    public init(_ intent: some RouteIntent) {
        base = intent
    }

    public var id: AnyHashable { AnyHashable(base) }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// The underlying intent, if it is of type `I`.
    public func `as`<I: RouteIntent>(_: I.Type) -> I? { base as? I }
}
