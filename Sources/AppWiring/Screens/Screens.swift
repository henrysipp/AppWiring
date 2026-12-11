import SwiftUI

public extension Wiring {
    /// Shows `intent` with `view`, directly. The view gets the feature's toolbox and the router of
    /// the stack (or sheet, or window) it's shown in. A `WindowRouteIntent` can also open in its
    /// own window.
    func screen<I: RouteIntent, V: View>(
        _ intent: I.Type,
        @ViewBuilder _ view: @escaping @MainActor (I, Toolbox<F>, any Routing) -> V,
    ) {
        let toolbox = toolbox(on:)
        addScreen(for: I.self) { board in
            Screen.view { intent, router in
                AnyView(view(intent as! I, toolbox(board), router)) // swiftlint:disable:this force_cast
            }
        }
    }

    /// Shows `intent` after a decision (fetch, flag, redirect): a progress view while `resolve`
    /// runs, then what it returns.
    ///
    /// ```swift
    /// app.screen(OpenNote.self) { intent, tools, router async in
    ///     guard let note = await tools.store.note(id: intent.id) else { return .unavailable("Deleted.") }
    ///     return .show(NoteView(note: note))
    /// }
    /// ```
    func screen<I: RouteIntent>(
        _ intent: I.Type,
        resolve: @escaping @MainActor (I, Toolbox<F>, any Routing) async -> Resolution,
    ) {
        let toolbox = toolbox(on:)
        addScreen(for: I.self) { board in
            Screen.resolve { intent, router in
                await resolve(intent as! I, toolbox(board), router) // swiftlint:disable:this force_cast
            }
        }
    }
}

/// A screen's builder, once its board is known.
enum Screen {
    case view(@MainActor (any RouteIntent, any Routing) -> AnyView)
    case resolve(@MainActor (any RouteIntent, any Routing) async -> Resolution)
}

/// What opening an intent leads to.
public enum Resolution {
    /// Show this screen.
    case view(AnyView)
    /// Open a different intent instead (a feature flag, sign-in, a replacement screen).
    case redirect(AnyRouteIntent)
    /// It can't be opened (missing, not permitted): the reason shows in place of the screen.
    case unavailable(reason: String)

    public static func show(_ view: some View) -> Self { .view(AnyView(view)) }
    public static func redirect(to intent: some RouteIntent) -> Self { .redirect(AnyRouteIntent(intent)) }
    public static func unavailable(_ reason: String) -> Self { .unavailable(reason: reason) }

    public var isView: Bool {
        if case .view = self { true } else { false }
    }

    public var redirectTarget: AnyRouteIntent? {
        if case let .redirect(intent) = self { intent } else { nil }
    }

    public var unavailableReason: String? {
        if case let .unavailable(reason) = self { reason } else { nil }
    }
}

public extension Plugboard {
    /// Redirect chains longer than this resolve to `.unavailable`, so two intents can't loop.
    static let maxRedirects = 5

    /// The screen for `intent`, shown with `router`: for `RoutedStack` and the app's root views.
    func view(for intent: AnyRouteIntent, router: any Routing) -> AnyView {
        switch screens[ObjectIdentifier(type(of: intent.base))] {
        case let .view(build)?:
            build(intent.base, router)
        case .resolve?:
            AnyView(ResolvingView(intent: intent, router: router) { [weak self] intent, router in
                await self?.resolve(intent, router: router) ?? .unavailable("The app is shutting down.")
            })
        case nil:
            AnyView(ContentUnavailableView(
                "Unavailable",
                systemImage: "exclamationmark.triangle",
                description: Text("Nothing shows \(String(describing: type(of: intent.base))).")
            ))
        }
    }

    /// Whether some feature shows `intent`.
    func canOpen(_ intent: AnyRouteIntent) -> Bool {
        canOpen(type(of: intent.base))
    }

    /// Whether some feature shows intents of `type`.
    func canOpen(_ type: any RouteIntent.Type) -> Bool {
        screens[ObjectIdentifier(type)] != nil
    }

    /// Resolves `intent`, following redirects: never returns `.redirect`.
    func resolve(_ intent: AnyRouteIntent, router: any Routing) async -> Resolution {
        var current = intent
        for _ in 0...Self.maxRedirects {
            let resolution: Resolution
            switch screens[ObjectIdentifier(type(of: current.base))] {
            case let .view(build)?: resolution = .view(build(current.base, router))
            case let .resolve(resolve)?: resolution = await resolve(current.base, router)
            case nil: return .unavailable("Nothing shows \(type(of: current.base)).")
            }
            guard let next = resolution.redirectTarget else { return resolution }
            current = next
        }
        return .unavailable("Too many redirects opening \(type(of: intent.base)).")
    }

    /// The intent a restored window shows.
    func intent(for route: WindowRoute) -> AnyRouteIntent? {
        guard let type = windowTypes[route.routeID] else { return nil }
        return Self.decode(type, from: route.payload)
    }

    private static func decode<I: WindowRouteIntent>(_: I.Type, from data: Data) -> AnyRouteIntent? {
        (try? JSONDecoder().decode(I.self, from: data)).map(AnyRouteIntent.init)
    }

    /// Screens by intent type, built once per board.
    private var screens: [ObjectIdentifier: Screen] {
        cache.screens
    }

    private var windowTypes: [String: any WindowRouteIntent.Type] {
        cache.windowTypes
    }

    private var cache: ScreenCache {
        if let cache = extras["AppWiring.screens"] as? ScreenCache { return cache }
        let cache = ScreenCache(board: self)
        extras["AppWiring.screens"] = cache
        return cache
    }
}

/// A board's screens, typed.
@MainActor
private final class ScreenCache {
    let screens: [ObjectIdentifier: Screen]
    let windowTypes: [String: any WindowRouteIntent.Type]

    init(board: Plugboard) {
        var screens: [ObjectIdentifier: Screen] = [:]
        var windowTypes: [String: any WindowRouteIntent.Type] = [:]
        for registration in board.screens {
            screens[ObjectIdentifier(registration.intentType)] = registration.build(board) as? Screen
            if let window = registration.intentType as? any WindowRouteIntent.Type {
                windowTypes[window.routeID] = window
            }
        }
        self.screens = screens
        self.windowTypes = windowTypes
    }
}

/// A progress view while an intent resolves, then the screen or why it's unavailable.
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
                ContentUnavailableView("Unavailable", systemImage: "exclamationmark.triangle", description: Text(reason))
            case .redirect:
                // `Plugboard.resolve` follows redirects, so this never shows.
                ContentUnavailableView("Unavailable", systemImage: "exclamationmark.triangle")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: intent) {
            resolution = await resolve(intent, router)
        }
    }
}

public extension EnvironmentValues {
    /// The app's plugboard, for `RoutedStack` and `RoutedWindowGroup`: set it once at the root
    /// with `.environment(\.plugboard, board)`.
    @Entry var plugboard: Plugboard? = nil // swiftlint:disable:this implicit_optional_initialization
}

extension Plugboard? {
    @MainActor func view(for intent: AnyRouteIntent, router: any Routing) -> AnyView {
        guard let self else {
            assertionFailure("No plugboard in the environment: .environment(\\.plugboard, board)")
            return AnyView(EmptyView())
        }
        return self.view(for: intent, router: router)
    }
}
