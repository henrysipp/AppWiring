import SwiftUI

/// A button that opens an intent through the nearest router — the routed
/// equivalent of `NavigationLink`. Prefer `didTap…` on a view model when the
/// tap has logic; use this for plain links.
public struct RouteLink<Label: View>: View {
    @Environment(\.router) private var router
    private let intent: AnyRouteIntent
    private let style: PresentationStyle
    private let label: Label
    private let open: @MainActor (any Routing) -> Void

    public init<I: RouteIntent>(_ intent: I, style: PresentationStyle = .push, @ViewBuilder label: () -> Label) {
        self.intent = AnyRouteIntent(intent)
        self.style = style
        self.label = label()
        open = { $0.open(intent, style: style) }
    }

    public var body: some View {
        Button {
            guard let router else {
                assertionFailure("RouteLink used outside a RoutedStack")
                return
            }
            open(router)
        } label: {
            label
        }
    }
}

public extension RouteLink where Label == Text {
    init<I: RouteIntent>(_ title: LocalizedStringKey, _ intent: I, style: PresentationStyle = .push) {
        self.init(intent, style: style) { Text(title) }
    }
}
