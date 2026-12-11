import os
import SwiftUI

/// Everything the feature modules contribute, collected once at launch.
@MainActor
public final class AppRegistry {
    /// Redirect chains longer than this resolve to `.unavailable`, so two intents can't loop.
    public static let maxRedirects = 5

    /// The view registry `RoutedStack` and `RoutedWindowGroup` read from.
    public let routes: RouteRegistry
    /// The assembled sockets. Handed to every screen and resolver inside its `Toolbox`.
    public let plugboard: Plugboard

    private typealias Resolve = @MainActor (any RouteIntent, Toolbox) async -> Resolution
    private var resolvers: [ObjectIdentifier: Resolve] = [:]

    /// Registers every module's routes and assembles their sockets. A wiring mistake stops the app
    /// here, in Debug and Release alike, with every issue in the message (and logged as a fault):
    /// running on with broken wiring would only crash later, at the first read, saying less.
    public convenience init(modules: [any FeatureModule], routes: RouteRegistry = RouteRegistry()) {
        let plugboard: Plugboard
        do {
            plugboard = try Assembly.run(modules)
        } catch {
            Self.logger.fault("\(error.description, privacy: .public)")
            fatalError(error.description)
        }
        self.init(modules: modules, routes: routes, plugboard: plugboard)
    }

    /// Like `init(modules:)`, but throws wiring mistakes instead of stopping: for tests.
    public static func assemble(
        modules: [any FeatureModule],
        routes: RouteRegistry = RouteRegistry(),
    ) throws(AssemblyError) -> AppRegistry {
        AppRegistry(modules: modules, routes: routes, plugboard: try Assembly.run(modules))
    }

    private init(modules: [any FeatureModule], routes: RouteRegistry, plugboard: Plugboard) {
        self.routes = routes
        self.plugboard = plugboard
        for module in modules {
            module.register(in: self)
        }
    }

    private static let logger = Logger(subsystem: "AppWiring", category: "Assembly")

    // MARK: Registration

    /// Registers a screen that opens directly, with no decision to make first. The view gets a
    /// `Toolbox` holding the router of the stack it's shown in.
    public func register<I: RouteIntent, V: View>(
        _ type: I.Type,
        @ViewBuilder view: @escaping (I, Toolbox) -> V
    ) {
        routes.register(type) { [plugboard] intent, router in
            view(intent, Toolbox(router: router, plugs: plugboard))
        }
        addResolver(for: type) { intent, tools in .show(view(intent, tools)) }
    }

    /// Registers a screen that can also open in its own window.
    public func register<I: WindowRouteIntent, V: View>(
        _ type: I.Type,
        @ViewBuilder view: @escaping (I, Toolbox) -> V
    ) {
        routes.register(type) { [plugboard] intent, router in
            view(intent, Toolbox(router: router, plugs: plugboard))
        }
        addResolver(for: type) { intent, tools in .show(view(intent, tools)) }
    }

    /// Registers a resolver: the screen shows a progress view while it resolves, then the result.
    public func register<I: RouteIntent>(_ type: I.Type, resolver: some RouteResolver<I>) {
        addResolver(for: type) { await resolver.resolve($0, tools: $1) }
        routes.register(type) { [weak self] intent, router in
            ResolvingView(intent: AnyRouteIntent(intent), router: router) { intent, router in
                await self?.resolve(intent, router: router) ?? .unavailable(reason: "App is shutting down.")
            }
        }
    }

    /// Registers a resolver for a screen that can also open in its own window.
    public func register<I: WindowRouteIntent>(_ type: I.Type, resolver: some RouteResolver<I>) {
        addResolver(for: type) { await resolver.resolve($0, tools: $1) }
        routes.register(type) { [weak self] intent, router in
            ResolvingView(intent: AnyRouteIntent(intent), router: router) { intent, router in
                await self?.resolve(intent, router: router) ?? .unavailable(reason: "App is shutting down.")
            }
        }
    }

    // MARK: Lookup

    public func canHandle(_ type: any RouteIntent.Type) -> Bool {
        resolvers[ObjectIdentifier(type)] != nil
    }

    /// Resolves an intent, following redirects. Never returns `.redirect`.
    public func resolve(_ intent: AnyRouteIntent, router: any Routing) async -> Resolution {
        let tools = Toolbox(router: router, plugs: plugboard)
        var current = intent
        for _ in 0...Self.maxRedirects {
            guard let resolve = resolvers[ObjectIdentifier(type(of: current.base))] else {
                return .unavailable(reason: "Nothing handles \(type(of: current.base)).")
            }
            let resolution = await resolve(current.base, tools)
            guard let next = resolution.redirectTarget else { return resolution }
            current = next
        }
        return .unavailable(reason: "Too many redirects opening \(type(of: intent.base)).")
    }

    private func addResolver<I: RouteIntent>(
        for type: I.Type,
        _ resolve: @escaping @MainActor (I, Toolbox) async -> Resolution
    ) {
        let key = ObjectIdentifier(type)
        assert(resolvers[key] == nil, "Duplicate route registration for \(type)")
        resolvers[key] = { intent, tools in
            guard let intent = intent as? I else {
                return .unavailable(reason: "Expected \(I.self), got \(Swift.type(of: intent)).")
            }
            return await resolve(intent, tools)
        }
    }
}

/// Shows a progress view while an intent resolves, then the screen, or why it's unavailable.
struct ResolvingView: View {
    let intent: AnyRouteIntent
    let router: any Routing
    let resolve: @MainActor (AnyRouteIntent, any Routing) async -> Resolution

    @State private var resolution: Resolution?

    var body: some View {
        Group {
            switch resolution {
            case nil:
                ProgressView()
            case let .view(view):
                view
            case let .unavailable(reason):
                ContentUnavailableView(
                    "Unavailable",
                    systemImage: "exclamationmark.triangle",
                    description: Text(reason),
                )
            case .redirect:
                // `AppRegistry.resolve` follows redirects, so this never shows.
                ContentUnavailableView("Unavailable", systemImage: "exclamationmark.triangle")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: intent) {
            resolution = await resolve(intent, router)
        }
    }
}
