import SwiftUI

/// Hosts a window's (or detail column's) navigation: a stack plus sheets, both
/// resolved through the environment's plugboard.
///
/// ```swift
/// RoutedStack(router: router) { RootView(router: router) }
/// ```
public struct RoutedStack<Root: View>: View {
    @Bindable private var router: Router
    @Environment(\.plugboard) private var board
    @Environment(\.openWindow) private var openWindow
    private let root: Root

    public init(router: Router, @ViewBuilder root: () -> Root) {
        self.router = router
        self.root = root()
    }

    public var body: some View {
        NavigationStack(path: $router.path) {
            root.navigationDestination(for: AnyRouteIntent.self) {
                board.view(for: $0, router: router)
            }
        }
        .sheet(item: $router.sheet) { intent in
            // Sheets get their own router so they can push internally.
            SheetHost(intent: intent, presenter: router)
        }
        #if !os(macOS)
        .fullScreenCover(item: $router.cover) { intent in
            SheetHost(intent: intent, presenter: router)
        }
        #endif
        .environment(\.router, router)
        .onAppear {
            router.openWindow = { [openWindow] in openWindow(value: $0) }
        }
    }
}

private struct SheetHost: View {
    let intent: AnyRouteIntent
    @Environment(\.plugboard) private var board
    @State private var router: Router

    init(intent: AnyRouteIntent, presenter: Router) {
        self.intent = intent
        _router = State(initialValue: Router(presenter: presenter))
    }

    var body: some View {
        RoutedStack(router: router) { board.view(for: intent, router: router) }
    }
}

public extension EnvironmentValues {
    /// The nearest router, for views that build view models in `init`-less contexts.
    @Entry var router: (any Routing)? = nil // swiftlint:disable:this implicit_optional_initialization
}
