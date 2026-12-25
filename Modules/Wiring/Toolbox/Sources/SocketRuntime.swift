import Foundation
import os

/// An assembly owns its providers. Tasks can select a different assembly or a test double.
public enum Plugboard {
    @TaskLocal private static var local: (any Sendable)?
    private static let installed = OSAllocatedUnfairLock<(any Sendable)?>(initialState: nil)

    public static func install(_ provider: some Sendable) {
        let previous = installed.withLock { slot in
            defer { slot = provider }
            return slot
        }
        withExtendedLifetime(previous) {}
    }

    public static func resolve<P>(_ type: P.Type) -> P {
        let active: (any Sendable)? = local ?? installed.withLock { $0 }
        guard let provider = active as? P else {
            preconditionFailure("No assembly or test provider for \(String(reflecting: type))")
        }
        return provider
    }

    public static func with<Result>(
        _ provider: some Sendable,
        isolation: isolated (any Actor)? = #isolation,
        _ operation: () async throws -> Result
    ) async rethrows -> Result {
        try await $local.withValue(provider, operation: operation)
    }
}

public struct SessionEnded: Error {
    public init() {}
}

/// Capture this object when starting work so a later login cannot change its credentials.
public final class UserSession: Sendable {
    public struct User: Equatable, Sendable {
        public let id: String
        public let name: String
        public let email: String

        public init(id: String, name: String, email: String) {
            self.id = id
            self.name = name
            self.email = email
        }
    }

    public let user: User
    private let credentials: @Sendable () async throws -> String
    private let cache = SessionCache()

    public init(user: User, token: @escaping @Sendable () async throws -> String) {
        self.user = user
        credentials = token
    }

    public var hasEnded: Bool { cache.hasEnded }

    public func end() { cache.clear() }

    public func shared<T: Sendable>(_ create: () -> T) -> T {
        cache.value(create)
    }

    public func token() async throws -> String {
        guard !hasEnded else { throw SessionEnded() }
        let result = try await credentials()
        guard !hasEnded else { throw SessionEnded() }
        return result
    }
}

// Recursive factories share one lock protecting entries, pending and ended.
// swiftlint:disable:next no_unchecked_sendable
private final class SessionCache: @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private var entries: [ObjectIdentifier: any Sendable] = [:]
    private var ended = false
    private var pending = Set<ObjectIdentifier>()

    var hasEnded: Bool { lock.withLock { ended } }

    func clear() {
        let released = lock.withLock {
            ended = true
            defer { entries = [:] }
            return entries
        }
        withExtendedLifetime(released) {}
    }

    func value<T: Sendable>(_ create: () -> T) -> T {
        lock.withLock {
            let id = ObjectIdentifier(T.self)
            if let existing = entries[id] as? T { return existing }
            precondition(pending.insert(id).inserted, "Recursive session factory for \(T.self)")
            defer { pending.remove(id) }
            let instance = create()
            if !ended { entries[id] = instance }
            return instance
        }
    }
}

public final class CurrentSession: Sendable {
    private let current = OSAllocatedUnfairLock<UserSession?>(initialState: nil)

    public init() {}

    public func get() -> UserSession {
        guard let session = current.withLock({ $0 }) else {
            preconditionFailure("Call signIn before fetching a session socket")
        }
        return session
    }

    public func start(_ session: UserSession) {
        let previous = current.withLock { slot in
            defer { slot = session }
            return slot
        }
        if previous !== session { previous?.end() }
    }

    public func end() {
        current.withLock { $0 }?.end()
    }
}
