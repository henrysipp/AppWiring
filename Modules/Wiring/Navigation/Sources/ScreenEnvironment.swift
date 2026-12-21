import SwiftUI

/// Environment values a screen needs from outside itself. Each screen is its own SwiftUI root, so nothing is inherited.
public struct ScreenEnvironment: Sendable {
  private let modify: @MainActor (AnyView) -> AnyView

  public init(@ViewBuilder _ modify: @escaping @MainActor (AnyView) -> some View) {
    self.modify = { AnyView(modify($0)) }
  }

  public static var none: ScreenEnvironment {
    ScreenEnvironment { $0 }
  }

  @MainActor
  public func apply(to view: some View) -> AnyView {
    modify(AnyView(view))
  }

  /// `other` is applied inside this one, so its values win.
  public func adding(_ other: ScreenEnvironment) -> ScreenEnvironment {
    ScreenEnvironment { modify(other.modify($0)) }
  }
}
