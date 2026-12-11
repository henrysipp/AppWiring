/// What a feature's `wire(_:)` adds to. Every closure gets the feature's `Toolbox`, and runs the
/// first time something reads what it makes, not during wiring.
@MainActor
public final class Wiring<F: Feature> {
    let feature: F
    let id: FeatureID
    let collector: Collector

    init(feature: F, collector: Collector) {
        self.feature = feature
        id = F.id
        self.collector = collector
    }

    // MARK: Providing

    /// Provides a dependency. `scope: .unique` builds it again on every read. `priority`: the first
    /// enabled provider wins, so `.early` replaces the default.
    public func provide<V>(
        _ socket: KeyPath<SocketCatalog, Dependency<V>>,
        scope: Scope = .shared,
        priority: Priority = .default,
        _ make: @escaping @MainActor (Toolbox<F>) -> V,
    ) {
        add(SocketKey(path: socket), .dependency, scope: scope, priority: priority, gate: nil, make: make)
    }

    /// Provides a dependency while `isEnabled` holds, re-checked on every read: read observable
    /// state in it and readers update when it changes.
    public func provide<V>(
        _ socket: KeyPath<SocketCatalog, Dependency<V>>,
        scope: Scope = .shared,
        priority: Priority = .default,
        when isEnabled: @autoclosure @escaping @MainActor () -> Bool,
        _ make: @escaping @MainActor (Toolbox<F>) -> V,
    ) {
        add(SocketKey(path: socket), .dependency, scope: scope, priority: priority, gate: isEnabled, make: make)
    }

    /// Provides an optional dependency.
    public func provide<V>(
        _ socket: KeyPath<SocketCatalog, OptionalDependency<V>>,
        scope: Scope = .shared,
        priority: Priority = .default,
        _ make: @escaping @MainActor (Toolbox<F>) -> V,
    ) {
        add(SocketKey(path: socket), .optionalDependency, scope: scope, priority: priority, gate: nil, make: make)
    }

    /// Provides an optional dependency while `isEnabled` holds.
    public func provide<V>(
        _ socket: KeyPath<SocketCatalog, OptionalDependency<V>>,
        scope: Scope = .shared,
        priority: Priority = .default,
        when isEnabled: @autoclosure @escaping @MainActor () -> Bool,
        _ make: @escaping @MainActor (Toolbox<F>) -> V,
    ) {
        add(SocketKey(path: socket), .optionalDependency, scope: scope, priority: priority, gate: isEnabled, make: make)
    }

    /// Adds to a contribution socket. Each contribution is built once.
    public func contribute<V>(
        _ socket: KeyPath<SocketCatalog, Contribution<V>>,
        priority: Priority = .default,
        _ make: @escaping @MainActor (Toolbox<F>) -> V,
    ) {
        addContribution(socket, priority: priority, gate: nil, make: make)
    }

    /// Adds to a contribution socket while `isEnabled` holds.
    public func contribute<V>(
        _ socket: KeyPath<SocketCatalog, Contribution<V>>,
        priority: Priority = .default,
        when isEnabled: @autoclosure @escaping @MainActor () -> Bool,
        _ make: @escaping @MainActor (Toolbox<F>) -> V,
    ) {
        addContribution(socket, priority: priority, gate: isEnabled, make: make)
    }

    // MARK: Decorating

    /// Wraps whichever provider wins, built once with it (`.unique`: on every read). Decorators
    /// stack by priority, then feature id: the lowest is innermost. Overridden reads skip them.
    public func decorate<V>(
        _ socket: KeyPath<SocketCatalog, Dependency<V>>,
        priority: Priority = .default,
        _ wrap: @escaping @MainActor (V, Toolbox<F>) -> V,
    ) {
        addDecorator(SocketKey(path: socket), .dependency, priority: priority, gate: nil, wrap: wrap)
    }

    /// Wraps whichever provider wins while `isEnabled` holds.
    public func decorate<V>(
        _ socket: KeyPath<SocketCatalog, Dependency<V>>,
        priority: Priority = .default,
        when isEnabled: @autoclosure @escaping @MainActor () -> Bool,
        _ wrap: @escaping @MainActor (V, Toolbox<F>) -> V,
    ) {
        addDecorator(SocketKey(path: socket), .dependency, priority: priority, gate: isEnabled, wrap: wrap)
    }

    /// Wraps whichever provider wins, if one does.
    public func decorate<V>(
        _ socket: KeyPath<SocketCatalog, OptionalDependency<V>>,
        priority: Priority = .default,
        _ wrap: @escaping @MainActor (V, Toolbox<F>) -> V,
    ) {
        addDecorator(SocketKey(path: socket), .optionalDependency, priority: priority, gate: nil, wrap: wrap)
    }

    /// Wraps whichever provider wins, if one does, while `isEnabled` holds.
    public func decorate<V>(
        _ socket: KeyPath<SocketCatalog, OptionalDependency<V>>,
        priority: Priority = .default,
        when isEnabled: @autoclosure @escaping @MainActor () -> Bool,
        _ wrap: @escaping @MainActor (V, Toolbox<F>) -> V,
    ) {
        addDecorator(SocketKey(path: socket), .optionalDependency, priority: priority, gate: isEnabled, wrap: wrap)
    }

    /// Wraps each contribution.
    public func decorate<V>(
        _ socket: KeyPath<SocketCatalog, Contribution<V>>,
        priority: Priority = .default,
        _ wrap: @escaping @MainActor (V, Toolbox<F>) -> V,
    ) {
        addDecorator(SocketKey(path: socket), .contribution, priority: priority, gate: nil, wrap: wrap)
    }

    /// Wraps each contribution while `isEnabled` holds.
    public func decorate<V>(
        _ socket: KeyPath<SocketCatalog, Contribution<V>>,
        priority: Priority = .default,
        when isEnabled: @autoclosure @escaping @MainActor () -> Bool,
        _ wrap: @escaping @MainActor (V, Toolbox<F>) -> V,
    ) {
        addDecorator(SocketKey(path: socket), .contribution, priority: priority, gate: isEnabled, wrap: wrap)
    }

    // MARK: Screens (for AppWiring's SwiftUI half)

    /// Records a screen. `build` is opaque here: AppWiring knows what it is.
    package func addScreen(for intent: any RouteIntent.Type, build: @escaping @MainActor (Plugboard) -> Any) {
        collector.addScreen(ScreenRegistration(intentType: intent, feature: id, build: build))
    }

    /// The feature's toolbox on `board`.
    package func toolbox(on board: Plugboard) -> Toolbox<F> {
        Toolbox(feature: feature, board: board)
    }

    // MARK: Recording

    private func add<V>(
        _ key: SocketKey,
        _ kind: SocketKind,
        scope: Scope,
        priority: Priority,
        gate: (@MainActor () -> Bool)?,
        make: @escaping @MainActor (Toolbox<F>) -> V,
    ) {
        let feature = feature
        collector.addSlot(key, kind: kind, feature: id, scope: scope, priority: priority, gate: gate) { board in
            make(Toolbox(feature: feature, board: board))
        }
    }

    private func addContribution<V>(
        _ socket: KeyPath<SocketCatalog, Contribution<V>>,
        priority: Priority,
        gate: (@MainActor () -> Bool)?,
        make: @escaping @MainActor (Toolbox<F>) -> V,
    ) {
        let key = SocketKey(path: socket)
        collector.noteRules(key, RuleCheck(SocketCatalog()[keyPath: socket]))
        add(key, .contribution, scope: .shared, priority: priority, gate: gate, make: make)
    }

    private func addDecorator<V>(
        _ key: SocketKey,
        _ kind: SocketKind,
        priority: Priority,
        gate: (@MainActor () -> Bool)?,
        wrap: @escaping @MainActor (V, Toolbox<F>) -> V,
    ) {
        let feature = feature
        collector.addDecorator(key, kind: kind, feature: id, priority: priority, gate: gate) { value, board in
            // Safe: only values of this socket, whose plug type is V, reach it.
            // swiftlint:disable:next force_cast
            wrap(value as! V, Toolbox(feature: feature, board: board))
        }
    }
}

/// One `screen(…)` call, its builder opaque to the core.
package struct ScreenRegistration {
    package let intentType: any RouteIntent.Type
    package let feature: FeatureID
    package let build: @MainActor (Plugboard) -> Any
}
