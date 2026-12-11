/// What a feature's screens, providers, decorators and view models read: exactly the feature's
/// `Need`, `Maybe`, `Gather` and `Owned` properties, by name. Anything else doesn't compile.
///
/// ```swift
/// init(tools: Toolbox<NotesModule>, router: any Routing) {
///     store = tools.store              // Owned
///     database = tools.database        // Need → the value
///     analytics = tools.analytics      // Maybe → the value or nil
///     actions = tools.noteActions      // Gather → Contributions, read `.current`
/// }
/// ```
@MainActor
@dynamicMemberLookup
public struct Toolbox<F: Feature> {
    let feature: F
    /// The assembled board: the app's, or what a test toolbox falls back to.
    private let board: Plugboard?
    /// A test toolbox's overrides.
    private let test: TestReads?

    init(feature: F, board: Plugboard) {
        self.feature = feature
        self.board = board
        test = nil
    }

    private init(test: TestReads, over board: Plugboard?) {
        feature = board?.toolboxFeature(F.self) ?? F()
        self.board = board
        self.test = test
    }

    public subscript<V>(dynamicMember read: KeyPath<F, Need<V>>) -> V {
        if let value = test?.value(for: read) {
            return value as! V // swiftlint:disable:this force_cast
        }
        return live(read).need(SocketKey(path: feature[keyPath: read].socket), as: V.self)
    }

    public subscript<V>(dynamicMember read: KeyPath<F, Maybe<V>>) -> V? {
        if let value = test?.value(for: read) {
            return (value as! OptionalValue<V>).value // swiftlint:disable:this force_cast
        }
        return live(read).maybe(SocketKey(path: feature[keyPath: read].socket), as: V.self)
    }

    public subscript<V>(dynamicMember read: KeyPath<F, Gather<V>>) -> Contributions<V> {
        if let value = test?.value(for: read) {
            return Contributions(fixed: value as! [V]) // swiftlint:disable:this force_cast
        }
        guard let board else {
            // Stops when `current` is read, so a view model can hold contributions a test never uses.
            return Contributions(missing: read)
        }
        return Contributions(board: board, socket: SocketKey(path: feature[keyPath: read].socket))
    }

    public subscript<V>(dynamicMember read: KeyPath<F, Owned<F, V>>) -> V {
        if let test {
            if let value = test.value(for: read) {
                return value as! V // swiftlint:disable:this force_cast
            }
            // Not overridden: the feature's own code, built from the test's reads.
            return test.owned(read) { feature[keyPath: read].make(self) } as! V // swiftlint:disable:this force_cast
        }
        return live(read).owned(read, of: feature, tools: self)
    }

    /// The board to read `read` from: stops in a test toolbox that didn't override it.
    private func live(_ read: AnyKeyPath) -> Plugboard {
        guard let board else { notOverridden(read) }
        return board
    }

    // MARK: Tests and previews

    /// A toolbox holding only `overrides`, named by the feature's properties. Reading anything else
    /// stops, so a test never falls through to a live implementation; `with: []` / `with: nil`
    /// make one empty on purpose. `Owned` values that aren't overridden build from the overrides.
    ///
    /// ```swift
    /// let tools = Toolbox<NotesModule>.test(.override(\.database) { FakeDatabase() })
    /// ```
    public static func test(_ overrides: Override<F>...) -> Self {
        Self(test: TestReads(overrides), over: nil)
    }

    /// Overrides on top of an assembled board: what isn't overridden is read from it, decorators
    /// and all.
    public static func test(over board: Plugboard, _ overrides: Override<F>...) -> Self {
        Self(test: TestReads(overrides), over: board)
    }
}

func notOverridden(_ read: AnyKeyPath) -> Never {
    preconditionFailure("\(read): not overridden. Tests read only what they override: .override(\(read)) { … }")
}

/// A test toolbox's overrides, each built once on first read.
@MainActor
final class TestReads {
    private let makes: [AnyKeyPath: @MainActor () -> Any]
    private var built: [AnyKeyPath: Any] = [:]

    init(_ overrides: [Override<some Feature>]) {
        var makes: [AnyKeyPath: @MainActor () -> Any] = [:]
        for override in overrides {
            makes[override.read] = override.make
        }
        self.makes = makes
    }

    func value(for read: AnyKeyPath) -> Any? {
        if let value = built[read] { return value }
        guard let make = makes[read] else { return nil }
        let value = make()
        built[read] = value
        return value
    }

    func owned(_ read: AnyKeyPath, make: () -> Any) -> Any {
        if let value = built[read] { return value }
        let value = make()
        built[read] = value
        return value
    }
}

/// One replaced read in a test toolbox, named by the feature's property.
@MainActor
public struct Override<F: Feature> {
    let read: AnyKeyPath
    let make: @MainActor () -> Any

    /// Replaces a `Need`.
    public static func override<V>(_ read: KeyPath<F, Need<V>>, _ make: @escaping @MainActor () -> V) -> Self {
        Self(read: read) { make() }
    }

    /// Replaces a `Maybe`: `with: nil` for none.
    public static func override<V>(_ read: KeyPath<F, Maybe<V>>, with value: V?) -> Self {
        Self(read: read) { OptionalValue(value: value) }
    }

    /// Replaces a `Maybe` with a value made on first read.
    public static func override<V>(_ read: KeyPath<F, Maybe<V>>, _ make: @escaping @MainActor () -> V) -> Self {
        Self(read: read) { OptionalValue(value: make()) }
    }

    /// Replaces a `Gather`, in this order: `with: []` for none.
    public static func override<V>(_ read: KeyPath<F, Gather<V>>, with values: [V]) -> Self {
        Self(read: read) { values }
    }

    /// Replaces an `Owned` value.
    public static func override<V>(_ read: KeyPath<F, Owned<F, V>>, _ make: @escaping @MainActor () -> V) -> Self {
        Self(read: read) { make() }
    }
}

/// A `Maybe` override's value, boxed so `nil` isn't confused with "not overridden".
struct OptionalValue<V> {
    let value: V?
}

/// A contribution socket's values, live: `current` re-checks gates on every read, so a view
/// reading it in `body` updates when one opens.
@MainActor
public struct Contributions<Value> {
    private enum Source {
        case board(Plugboard, SocketKey)
        case fixed([Value])
        case missing(AnyKeyPath)
    }

    private let source: Source

    init(board: Plugboard, socket: SocketKey) {
        source = .board(board, socket)
    }

    init(fixed values: [Value]) {
        source = .fixed(values)
    }

    init(missing read: AnyKeyPath) {
        source = .missing(read)
    }

    /// The enabled contributions, in priority order, decorated.
    public var current: [Value] {
        switch source {
        case let .board(board, socket): board.contributions(socket).compactMap { $0 as? Value }
        case let .fixed(values): values
        case let .missing(read): notOverridden(read)
        }
    }
}

extension Plugboard {
    /// The board's instance of `F`, so a test toolbox over it reads with the same feature.
    func toolboxFeature<F: Feature>(_: F.Type) -> F? {
        featureInstance(F.self)
    }
}
