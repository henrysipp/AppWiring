import Foundation

/// A socket's value, built the first time a feature reads it. Features that share a box share the value.
public final class Lazy<Value>: @unchecked Sendable {
  // Recursive, so a value that needs itself while it is built stops with a message instead of deadlocking.
  private let lock = NSRecursiveLock()
  private var make: (() -> Value)?
  private var value: Value?
  private var building = false

  public init(_ make: @escaping () -> Value) {
    self.make = make
  }

  public func get() -> Value {
    lock.withLock {
      if let value { return value }
      guard !building else { preconditionFailure("\(Value.self) needs itself while it is built") }
      guard let make else { preconditionFailure("Lazy lost its builder before building") }
      building = true
      let built = make()
      value = built
      self.make = nil
      building = false
      return built
    }
  }
}
