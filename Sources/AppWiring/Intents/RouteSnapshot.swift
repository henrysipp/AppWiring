import Foundation

/// An intent that can be saved and restored (window state, open panels).
/// `routeID` must stay stable across launches: it's how a saved intent finds its type again.
public protocol PersistentRouteIntent: RouteIntent, Codable {
    static var routeID: String { get }
}

/// A saved intent: its type's `routeID` plus its JSON.
public struct RouteSnapshot: Codable, Hashable, Sendable {
    public let routeID: String
    public let payload: Data

    /// `nil` when `intent` isn't a `PersistentRouteIntent` (it can't be saved).
    public init?(_ intent: AnyRouteIntent) {
        guard let persistent = intent.base as? any PersistentRouteIntent else { return nil }
        guard let snapshot = try? Self(persistent) else { return nil }
        self = snapshot
    }

    public init<I: PersistentRouteIntent>(_ intent: I) throws {
        routeID = I.routeID
        payload = try JSONEncoder().encode(intent)
    }

    /// The intent again, if `types` knows its `routeID` and it decodes.
    public func restore(using types: RouteTypes) -> AnyRouteIntent? {
        guard let type = types[routeID] else { return nil }
        return Self.decode(type, from: payload)
    }

    private static func decode<I: PersistentRouteIntent>(_: I.Type, from data: Data) -> AnyRouteIntent? {
        (try? JSONDecoder().decode(I.self, from: data)).map(AnyRouteIntent.init)
    }

    /// Snapshots of a navigation path, up to the first screen that can't be saved: a restored path
    /// pops back to the last screen it could keep.
    public static func path(_ path: [AnyRouteIntent]) -> [Self] {
        var saved: [Self] = []
        for intent in path {
            guard let snapshot = Self(intent) else { break }
            saved.append(snapshot)
        }
        return saved
    }

    /// A saved path restored, up to the first snapshot that no longer restores.
    public static func restore(_ path: [Self], using types: RouteTypes) -> [AnyRouteIntent] {
        var restored: [AnyRouteIntent] = []
        for snapshot in path {
            guard let intent = snapshot.restore(using: types) else { break }
            restored.append(intent)
        }
        return restored
    }
}

/// The persistable intent types, by `routeID`, for restoring snapshots.
public struct RouteTypes: Sendable {
    private let types: [String: any PersistentRouteIntent.Type]

    public init(_ types: [any RouteIntent.Type]) {
        var byID: [String: any PersistentRouteIntent.Type] = [:]
        for case let type as any PersistentRouteIntent.Type in types {
            assert(byID[type.routeID] == nil, "Two intents share the routeID \(type.routeID)")
            byID[type.routeID] = type
        }
        self.types = byID
    }

    public subscript(routeID: String) -> (any PersistentRouteIntent.Type)? {
        types[routeID]
    }
}
