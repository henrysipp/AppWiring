import SwiftUI

public struct ZoomSourceID: Hashable, Sendable {
  public let rawValue: String

  public init(_ rawValue: String) {
    self.rawValue = rawValue
  }
}

extension View {
  /// Marks this view as where a `.zoom(from:)` presentation with the same id starts and ends.
  public func zoomSource(_ id: ZoomSourceID) -> some View {
    modifier(ZoomSourceModifier(id: id))
  }
}

extension EnvironmentValues {
  /// Set by whatever hosts the screen: a view that sits behind a zoom source and reports where it is.
  @Entry public var zoomSourceAnchor: (@MainActor (ZoomSourceID) -> AnyView)?
}

private struct ZoomSourceModifier: ViewModifier {
  let id: ZoomSourceID

  @Environment(\.zoomSourceAnchor) private var anchor

  func body(content: Content) -> some View {
    content.background { anchor?(id) }
  }
}
