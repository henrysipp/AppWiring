import SwiftUI

extension EnvironmentValues {
  /// Set by whatever hosts the screen. Anywhere else, such as in a preview, it does nothing.
  @Entry public var navigator: any Navigator = MissingNavigator()
}

private struct MissingNavigator: Navigator {
  func present(_: Presentation, @ViewBuilder _: @escaping @MainActor () -> some View) {}

  func present<Result: Sendable>(
    _: Presentation,
    @ViewBuilder _: @escaping @MainActor (Finish<Result>) -> some View
  ) async -> Result? {
    nil
  }

  func pop() {}

  func dismiss() {}
}
