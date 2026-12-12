import Observation

/// What view models depend on. Inject the real `Router`; use `RecordingRouter` in tests.
@MainActor
public protocol Routing: AnyObject {
    func open(_ intent: some RouteIntent, style: PresentationStyle)
    func pop()
    func popToRoot()
    /// Closes the sheet or cover this router presents.
    func dismissSheet()
    /// Whether this router was presented by another (it hosts a sheet) and can close itself.
    var canDismiss: Bool { get }
    /// Closes the sheet this router hosts, from any page within it.
    func dismiss()
    /// Pops to the nearest screen below the top that matches, leaving it on top. The top screen
    /// never matches itself. Returns `false`, leaving the path alone, when nothing matches.
    @discardableResult
    func pop(to predicate: (AnyRouteIntent) -> Bool) -> Bool
    /// Closes every sheet and cover above the window's own stack, from any router in the chain.
    func dismissAllSheets()
}

public extension Routing {
    func open(_ intent: some RouteIntent) { open(intent, style: .push) }

    /// Pops to the nearest screen below the top that shows an intent of `type`.
    @discardableResult
    func pop<I: RouteIntent>(to type: I.Type) -> Bool {
        pop { $0.as(type) != nil }
    }

    // Defaults, so a 1.0 conformer keeps compiling.
    @discardableResult
    func pop(to _: (AnyRouteIntent) -> Bool) -> Bool { false }
    func dismissAllSheets() { dismissSheet() }
}

/// Navigation state for one window. Create one per window, not a global singleton.
@MainActor
@Observable
public final class Router: Routing {
    public var path: [AnyRouteIntent] = []
    public var sheet: AnyRouteIntent?
    /// The intent shown as a full-screen cover. Always `nil` on macOS.
    public var cover: AnyRouteIntent?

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
        case .fullScreen:
            #if os(macOS)
                sheet = erased
            #else
                cover = erased
            #endif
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

    @discardableResult
    public func pop(to predicate: (AnyRouteIntent) -> Bool) -> Bool {
        guard let index = path.dropLast().lastIndex(where: predicate) else { return false }
        path.removeSubrange((index + 1)...)
        return true
    }

    public func dismissSheet() {
        sheet = nil
        cover = nil
    }

    public func dismissAllSheets() {
        var window = self
        while let presenter = window.presenter { window = presenter }
        window.dismissSheet()
    }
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
    public private(set) var dismissAllSheetsCount = 0

    /// The screens a test says are on the stack, for `pop(to:)` to search.
    public var path: [AnyRouteIntent] = []
    /// The screen each successful `pop(to:)` went back to.
    public private(set) var poppedTo: [AnyRouteIntent] = []

    public func pop() {}
    public func popToRoot() {}
    public func dismissSheet() {}
    public func dismiss() { dismissCount += 1 }
    public func dismissAllSheets() { dismissAllSheetsCount += 1 }

    @discardableResult
    public func pop(to predicate: (AnyRouteIntent) -> Bool) -> Bool {
        guard let match = path.dropLast().last(where: predicate) else { return false }
        poppedTo.append(match)
        return true
    }
}
