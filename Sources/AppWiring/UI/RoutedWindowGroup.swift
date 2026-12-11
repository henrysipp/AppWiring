import SwiftUI

/// A scene for windows opened with `.window`. Add one to the `App` body:
///
/// ```swift
/// RoutedWindowGroup(board: board)
/// ```
public struct RoutedWindowGroup: Scene {
    private let board: Plugboard

    public init(board: Plugboard) {
        self.board = board
    }

    public var body: some Scene {
        WindowGroup(for: WindowRoute.self) { $route in
            RoutedWindowRoot(route: route)
                .environment(\.plugboard, board)
        }
    }
}

private struct RoutedWindowRoot: View {
    let route: WindowRoute?
    @Environment(\.plugboard) private var board
    @State private var router = Router()

    var body: some View {
        if let route, let intent = board?.intent(for: route) {
            RoutedStack(router: router) { board.view(for: intent, router: router) }
        } else {
            ContentUnavailableView("Window unavailable", systemImage: "macwindow")
        }
    }
}
