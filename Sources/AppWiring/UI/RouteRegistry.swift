import SwiftUI

/// Maps intent types to the screens that handle them. Features register at launch;
/// the app owns the single registry.
///
/// ```swift
/// registry.register(OpenProfile.self) { intent, router in
///     ProfileView(userID: intent.userID, router: router)
/// }
/// ```
///
/// The builder receives the router that is presenting the screen (the window's,
/// or the sheet's own), so views can hand it straight to their view model's init.
@MainActor
public final class RouteRegistry {
    private var builders: [ObjectIdentifier: (any RouteIntent, any Routing) -> AnyView] = [:]
    private var windowDecoders: [String: (Data) throws -> any RouteIntent] = [:]

    public init() {}

    public func register<I: RouteIntent, V: View>(
        _ type: I.Type,
        @ViewBuilder destination: @escaping (I, any Routing) -> V
    ) {
        register(type, plain: destination)
    }

    private func register<I: RouteIntent, V: View>(
        _: I.Type,
        plain destination: @escaping (I, any Routing) -> V
    ) {
        let key = ObjectIdentifier(I.self)
        assert(builders[key] == nil, "Duplicate route registration for \(I.self)")
        // Safe: builders are keyed by ObjectIdentifier(I.self), so only an I reaches this closure.
        // swiftlint:disable:next force_cast
        builders[key] = { AnyView(destination($0 as! I, $1)) }
    }

    /// Registers an intent that can also open in its own window.
    public func register<I: WindowRouteIntent, V: View>(
        _ type: I.Type,
        @ViewBuilder destination: @escaping (I, any Routing) -> V
    ) {
        register(type, plain: destination)
        windowDecoders[I.routeID] = { try JSONDecoder().decode(I.self, from: $0) }
    }

    public func intent(for route: WindowRoute) -> AnyRouteIntent? {
        guard let decode = windowDecoders[route.routeID],
              let intent = try? decode(route.payload) else { return nil }
        return AnyRouteIntent(intent)
    }

    public func canHandle(_ intent: AnyRouteIntent) -> Bool {
        builders[ObjectIdentifier(type(of: intent.base))] != nil
    }

    public func view(for intent: AnyRouteIntent, router: any Routing) -> AnyView {
        guard let build = builders[ObjectIdentifier(type(of: intent.base))] else {
            assertionFailure("No route registered for \(type(of: intent.base))")
            return AnyView(Text("No route for \(String(describing: type(of: intent.base)))"))
        }
        return build(intent.base, router)
    }
}

public extension EnvironmentValues {
    /// Set once at the app root with `.environment(\.routeRegistry, registry)`.
    @Entry var routeRegistry: RouteRegistry? = nil // swiftlint:disable:this implicit_optional_initialization
}

extension RouteRegistry? {
    @MainActor func view(for intent: AnyRouteIntent, router: any Routing) -> AnyView {
        guard let self else {
            assertionFailure("No routeRegistry in the environment")
            return AnyView(EmptyView())
        }
        return self.view(for: intent, router: router)
    }
}
