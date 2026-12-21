/// Closes the screen it was handed to and returns `result` to whoever presented it.
public struct Finish<Result: Sendable>: Sendable {
  private let finish: @MainActor (Result) -> Void

  public init(_ finish: @escaping @MainActor (Result) -> Void) {
    self.finish = finish
  }

  /// Only the first call counts.
  @MainActor
  public func callAsFunction(_ result: Result) {
    finish(result)
  }
}
