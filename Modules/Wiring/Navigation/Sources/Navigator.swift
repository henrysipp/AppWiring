import SwiftUI

/// Shows a feature's screens. The feature never learns which stack or sheet they go in.
@MainActor
public protocol Navigator: Sendable {
  func present(
    _ presentation: Presentation,
    @ViewBuilder _ screen: @escaping @MainActor () -> some View
  )

  /// Returns what the screen finished with, or nil if it closed any other way.
  func present<Result: Sendable>(
    _ presentation: Presentation,
    @ViewBuilder _ screen: @escaping @MainActor (Finish<Result>) -> some View
  ) async -> Result?

  /// Removes the top screen of the top-most stack.
  func pop()

  /// Closes the top-most sheet or cover.
  func dismiss()
}
