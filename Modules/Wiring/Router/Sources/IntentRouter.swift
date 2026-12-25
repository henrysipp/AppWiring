import Intents

@MainActor
public final class IntentRouter: IntentDispatcher, IntentPlugging {
  private var routes: [ObjectIdentifier: (Any) -> Void] = [:]

  public init() {}

  public var dispatcher: any IntentDispatcher { Reference(router: self) }

  private struct Reference: IntentDispatcher {
    weak var router: IntentRouter?

    @MainActor func send(_ intent: some Sendable) {
      guard let router else { preconditionFailure("Assembly has been released") }
      router.send(intent)
    }
  }

  public func plug<I>(_ intent: I.Type, _ make: @escaping @MainActor () -> some IntentHandler<I>) {
    let key = ObjectIdentifier(intent)
    precondition(routes[key] == nil, "Duplicate handler for \(intent)")
    routes[key] = { value in
      guard let intent = value as? I else { preconditionFailure("Unexpected intent for \(I.self)") }
      make().handle(intent)
    }
  }

  public func send<I: Sendable>(_ intent: I) {
    guard let route = routes[ObjectIdentifier(I.self)] else {
      preconditionFailure("No handler for \(I.self)")
    }
    route(intent)
  }
}
