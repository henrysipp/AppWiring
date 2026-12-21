import Foundation
import Navigation
import SwiftUI

extension NavigationEngine: Navigator {
  public func present(_ presentation: Presentation, @ViewBuilder _ screen: @escaping @MainActor () -> some View) {
    present(Screen(presentation: presentation, content: screen))
  }

  public func present<Result: Sendable>(
    _ presentation: Presentation,
    @ViewBuilder _ screen: @escaping @MainActor (Finish<Result>) -> some View
  ) async -> Result? {
    await present(presentation, tag: nil, screen)
  }

  public func pop() {
    pop(animated: true)
  }

  public func dismiss() {
    dismiss(animated: true)
  }
}
