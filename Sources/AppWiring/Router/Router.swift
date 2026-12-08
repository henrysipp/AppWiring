import Observation

/// What view models depend on. Inject the real `Router`; use `RecordingRouter` in tests.
@MainActor
public protocol Routing: AnyObject {
    func open(_ intent: some RouteIntent, style: PresentationStyle)
    func pop()
    func popToRoot()
    func dismissSheet()
    /// Whether this router was presented by another (it hosts a sheet) and can close itself.
    var canDismiss: Bool { get }
    /// Closes the sheet this router hosts, from any page within it.
    func dismiss()
}

public extension Routing {
    func open(_ intent: some RouteIntent) { open(intent, style: .push) }
}

/// Navigation state for one window. Create one per window, not a global singleton.
@MainActor
@Observable
public final class Router: Routing {
    public var path: [AnyRouteIntent] = []
    public var sheet: AnyRouteIntent?

    /// Set by the UI layer (`RoutedStack`) to SwiftUI's `openWindow`.
    @ObservationIgnored public var openWindow: ((WindowRoute) -> Void)?

    /// Set by whoever hosts this router's stack, for `.root`: shows the intent as a top-level
    /// screen and returns `true`, or returns `false` to fall back to a push.
    @ObservationIgnored public var showRoot: ((AnyRouteIntent) -> Bool)?

    /// The router that presented this one as a sheet; `nil` for a window's router.
    @ObservationIgnored public private(set) weak var presenter: Router?

    public init(presenter: Router? = nil) {
        self.presenter = presenter
    }

    public var canDismiss: Bool { presenter != nil }

    public func dismiss() {
        presenter?.dismissSheet()
    }

    public func open(_ intent: some RouteIntent, style: PresentationStyle) {
        let erased = AnyRouteIntent(intent)
        switch style {
        case .push: path.append(erased)
        case .sheet: sheet = erased
        case .window: openInWindow(intent)
        case .root:
            if showRoot?(erased) != true { path.append(erased) }
        }
    }

    private func openInWindow(_ intent: some RouteIntent) {
        guard let windowIntent = intent as? any WindowRouteIntent,
              let route = try? WindowRoute(windowIntent) else {
            assertionFailure("\(type(of: intent)) must conform to WindowRouteIntent to open in a window")
            path.append(AnyRouteIntent(intent))
            return
        }
        guard let openWindow else {
            assertionFailure("Router is not hosted in a RoutedStack")
            return
        }
        openWindow(route)
    }

    public func pop() {
        if !path.isEmpty { path.removeLast() }
    }

    public func popToRoot() { path.removeAll() }

    public func dismissSheet() { sheet = nil }
}

/// Test double that records what was opened.
@MainActor
public final class RecordingRouter: Routing {
    public struct Event: Hashable, Sendable {
        public let intent: AnyRouteIntent
        public let style: PresentationStyle
    }

    public private(set) var events: [Event] = []
    public var opened: [AnyRouteIntent] { events.map(\.intent) }

    public init() {}

    public func open(_ intent: some RouteIntent, style: PresentationStyle) {
        events.append(Event(intent: AnyRouteIntent(intent), style: style))
    }
    public var canDismiss = false
    public private(set) var dismissCount = 0

    public func pop() {}
    public func popToRoot() {}
    public func dismissSheet() {}
    public func dismiss() { dismissCount += 1 }
}
