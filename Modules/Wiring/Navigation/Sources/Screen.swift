import SwiftUI

/// One presented screen, as the value an app keeps in its navigation paths and sheet stacks.
public struct Screen: Identifiable, Sendable {
  public let id: UUID
  public let presentation: Presentation
  private let build: @MainActor () -> AnyView

  public init(
    id: UUID = UUID(),
    presentation: Presentation,
    @ViewBuilder content: @escaping @MainActor () -> some View
  ) {
    self.id = id
    self.presentation = presentation
    build = { AnyView(content()) }
  }

  @MainActor public var content: AnyView {
    build()
  }
}

extension Screen: Hashable {
  public static func == (lhs: Screen, rhs: Screen) -> Bool {
    lhs.id == rhs.id
  }

  public func hash(into hasher: inout Hasher) {
    hasher.combine(id)
  }
}
