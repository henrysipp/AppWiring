import SwiftUI
import UIKit

/// Shows one of the engine's root stacks inside SwiftUI, such as in a `TabView` tab.
public struct StackView<Root: View>: UIViewControllerRepresentable {
  private let engine: NavigationEngine
  private let stack: StackID
  private let root: @MainActor () -> Root

  public init(_ stack: StackID, engine: NavigationEngine, @ViewBuilder root: @escaping @MainActor () -> Root) {
    self.stack = stack
    self.engine = engine
    self.root = root
  }

  public func makeUIViewController(context _: Context) -> UINavigationController {
    engine.controller(for: stack, root: root)
  }

  public func updateUIViewController(_: UINavigationController, context _: Context) {
    engine.updateRoot(of: stack, root: root)
  }
}
