/// Names one root stack. An app makes one per tab.
public struct StackID: Hashable, Sendable {
  public let name: String

  public init(_ name: String) {
    self.name = name
  }
}
