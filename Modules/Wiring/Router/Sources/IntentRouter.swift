import Foundation
import Intents

/// Keeps one handler per intent type, builds it on first send and routes each sent intent to it.
public final class IntentRouter: IntentDispatcher, IntentPlugging, @unchecked Sendable {
  private let lock = NSLock()
  private var routes: [ObjectIdentifier: Route] = [:]

  public init() {}

  public func plug<I>(_ intent: I.Type, _ make: @escaping () -> some IntentHandler<I>) {
    let key = ObjectIdentifier(I.self)
    let route = Route {
      let handler = make()
      return { intent in
        guard let intent = intent as? I else { preconditionFailure("Route for \(I.self) got \(type(of: intent))") }
        handler.handle(intent)
      }
    }
    lock.withLock {
      precondition(routes[key] == nil, "Two handlers for \(I.self)")
      routes[key] = route
    }
  }

  public func send<Intent: Sendable>(_ intent: Intent) {
    guard let route = lock.withLock({ routes[ObjectIdentifier(Intent.self)] }) else {
      preconditionFailure("No handler for \(Intent.self)")
    }
    route.handle(intent)
  }
}

private final class Route {
  // Recursive, so a handler that sends its own intent while it is built stops with a message instead of deadlocking.
  private let lock = NSRecursiveLock()
  private var make: (() -> (Any) -> Void)?
  private var built: ((Any) -> Void)?
  private var building = false

  init(_ make: @escaping () -> (Any) -> Void) {
    self.make = make
  }

  func handle(_ intent: Any) {
    let handler = lock.withLock {
      if let built { return built }
      guard !building else { preconditionFailure("A handler sent its own intent while it was built") }
      guard let make else { preconditionFailure("Route lost its builder before building") }
      building = true
      let handler = make()
      built = handler
      self.make = nil
      building = false
      return handler
    }
    handler(intent)
  }
}
