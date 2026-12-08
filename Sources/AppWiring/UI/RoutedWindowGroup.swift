import SwiftUI

/// A scene for routed windows. Add one to the `App` body:
///
/// ```swift
/// RoutedWindowGroup(registry: registry)
/// ```
public struct RoutedWindowGroup: Scene {
    private let registry: RouteRegistry

    public init(registry: RouteRegistry) {
        self.registry = registry
    }

    public var body: some Scene {
        WindowGroup(for: WindowRoute.self) { $route in
            RoutedWindowRoot(route: route)
                .environment(\.routeRegistry, registry)
        }
    }
}

private struct RoutedWindowRoot: View {
    let route: WindowRoute?
    @Environment(\.routeRegistry) private var registry
    @State private var router = Router()

    var body: some View {
        if let route, let intent = registry?.intent(for: route) {
            RoutedStack(router: router) { registry.view(for: intent, router: router) }
        } else {
            ContentUnavailableView("Window unavailable", systemImage: "macwindow")
        }
    }
}
