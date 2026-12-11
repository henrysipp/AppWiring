import os

/// The assembled app: every feature's providers, contributions, decorators and screens, checked
/// once. Features read it only through their `Toolbox`; the app (the shell composing features)
/// reads it directly.
///
/// ```swift
/// let board = Plugboard(features: [NotesModule(), AboutModule()])
/// board.install()                                   // for @Injected
/// let menu = board.read(\.menuItems).current
/// ```
@MainActor
public final class Plugboard {
    /// What was wired.
    public let report: WiringReport
    let slots: [SocketKey: [Slot]]
    let decorators: [SocketKey: [Decorator]]
    let rules: [SocketKey: RuleCheck]
    private let features: [ObjectIdentifier: any Feature]
    package let screens: [ScreenRegistration]
    /// Owned values, by their key path on the feature.
    private var owned: [AnyKeyPath: Any] = [:]
    /// What's being built right now, to catch cycles.
    private var building: [String] = []
    /// Per-board caches of AppWiring's SwiftUI half.
    package var extras: [String: AnyObject] = [:]

    /// Assembles `features`. A wiring mistake stops the app here, in Debug and Release, listing
    /// every issue (and logging it as a fault): running on would only crash later, saying less.
    public convenience init(features: [any Feature]) {
        do {
            try self.init(assembling: features, allowingMissing: [])
        } catch {
            Self.logger.fault("\(error.description, privacy: .public)")
            fatalError(error.description)
        }
    }

    /// Assembles `features`, throwing wiring mistakes instead of stopping: for tests.
    /// `allowingMissing`: needed sockets whose providers aren't part of this run.
    public static func assemble(
        _ features: [any Feature],
        allowingMissing: Set<AnyKeyPath> = [],
    ) throws(WiringError) -> Plugboard {
        try Plugboard(assembling: features, allowingMissing: allowingMissing)
    }

    /// The checks `init(features:)` runs at launch, as a test: `try Plugboard.verify(AppModules.all)`.
    public static func verify(
        _ features: [any Feature],
        allowingMissing: Set<AnyKeyPath> = [],
    ) throws(WiringError) {
        _ = try assemble(features, allowingMissing: allowingMissing)
    }

    private init(assembling features: [any Feature], allowingMissing: Set<AnyKeyPath>) throws(WiringError) {
        let collector = Collector()
        var issues = Assembly.collect(features, into: collector)
        collector.close()
        slots = collector.slots.mapValues { $0.sorted(by: Slot.ordered) }
        decorators = collector.decorators.mapValues { $0.sorted(by: Decorator.ordered) }
        rules = collector.rules
        screens = collector.screens
        var byType: [ObjectIdentifier: any Feature] = [:]
        for feature in features {
            byType[ObjectIdentifier(type(of: feature))] = feature
        }
        self.features = byType
        report = Assembly.report(collector)
        issues += Assembly.issues(collector, allowingMissing: Set(allowingMissing.map { SocketKey(path: $0) }))
        issues += Assembly.ruleIssues(self)
        guard issues.isEmpty else {
            throw WiringError(issues: issues.sorted { ($0.socket ?? "", $0.description) < ($1.socket ?? "", $1.description) })
        }
    }

    private static let logger = Logger(subsystem: "AppWiring", category: "Assembly")

    // MARK: The app's reads

    /// A dependency's winning provider, decorated. Stops if none is enabled.
    public func read<V>(_ socket: KeyPath<SocketCatalog, Dependency<V>>) -> V {
        need(SocketKey(path: socket), as: V.self)
    }

    /// An optional dependency's winning provider, decorated, or `nil`.
    public func read<V>(_ socket: KeyPath<SocketCatalog, OptionalDependency<V>>) -> V? {
        maybe(SocketKey(path: socket), as: V.self)
    }

    /// A contribution socket's values, live.
    public func read<V>(_ socket: KeyPath<SocketCatalog, Contribution<V>>) -> Contributions<V> {
        Contributions(board: self, socket: SocketKey(path: socket))
    }

    /// The toolbox `F`'s screens and providers read: for code the app builds itself.
    public func toolbox<F: Feature>(for _: F.Type) -> Toolbox<F> {
        guard let feature = features[ObjectIdentifier(F.self)] as? F else {
            preconditionFailure("\(F.self) isn't one of this plugboard's features")
        }
        return Toolbox(feature: feature, board: self)
    }

    func featureInstance<F: Feature>(_: F.Type) -> F? {
        features[ObjectIdentifier(F.self)] as? F
    }

    // MARK: Reading

    func need<V>(_ key: SocketKey, as _: V.Type) -> V {
        guard let value = maybe(key, as: V.self) else {
            preconditionFailure("\(key): nothing provides it right now. Provide it in a feature, or override it in tests.")
        }
        return value
    }

    func maybe<V>(_ key: SocketKey, as _: V.Type) -> V? {
        let enabled = (slots[key] ?? []).lazy.filter(\.isEnabled)
        guard let winner = enabled.first else { return nil }
        #if DEBUG
        // Assembly lets gated providers share a priority, trusting their gates to exclude each other.
        let tied = enabled.prefix(2).filter { $0.priority == winner.priority }
        assert(
            tied.count < 2,
            "\(key): \(tied.map(\.feature.rawValue).joined(separator: " and ")) both provide it at priority \(winner.priority)",
        )
        #endif
        return value(of: winner) as? V
    }

    func contributions(_ key: SocketKey) -> [Any] {
        let enabled = (slots[key] ?? []).filter(\.isEnabled)
        let values = enabled.map { value(of: $0) }
        #if DEBUG
        // Assembly checked the rules on the ungated contributions only.
        if let check = rules[key], enabled.contains(where: \.isGated) {
            let problems = check.run(values)
            assert(problems.isEmpty, "\(key): \(problems.map { "\($0.rule): \($0.message)" }.joined(separator: "; "))")
        }
        #endif
        return values
    }

    func owned<F: Feature, V>(_ read: KeyPath<F, Owned<F, V>>, of feature: F, tools: Toolbox<F>) -> V {
        if let value = owned[read] as? V { return value }
        let value = building(String(describing: read)) { feature[keyPath: read].make(tools) }
        owned[read] = value
        return value
    }

    /// A slot's value: built (once, for `.shared`), then wrapped by the enabled decorators.
    func value(of slot: Slot) -> Any {
        let raw: Any
        if slot.scope == .shared, let instance = slot.instance {
            raw = instance
        } else {
            raw = building(slot.socket.description) { slot.make(self) }
            if slot.scope == .shared { slot.instance = raw }
        }
        let active = (decorators[slot.socket] ?? []).enumerated().filter { $0.element.isEnabled }
        guard !active.isEmpty else { return raw }
        let ids = active.map(\.offset)
        if slot.scope == .shared, let cached = slot.decorated[ids] { return cached }
        let decorated = building("decorating \(slot.socket)") {
            active.reduce(raw) { value, decorator in decorator.element.wrap(value, self) }
        }
        if slot.scope == .shared { slot.decorated[ids] = decorated }
        return decorated
    }

    func values(of key: SocketKey) -> [Slot] { slots[key] ?? [] }

    private func building<T>(_ name: String, _ make: () -> T) -> T {
        if building.contains(name) {
            preconditionFailure("Dependency cycle: \((building + [name]).joined(separator: " → "))")
        }
        building.append(name)
        defer { building.removeLast() }
        return make()
    }
}
