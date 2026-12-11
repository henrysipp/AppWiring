/// One `provide` or `contribute` call. Built the first time something reads it.
@MainActor
final class Slot {
    let socket: SocketKey
    let kind: SocketKind
    let feature: FeatureID
    let scope: Scope
    let priority: Priority
    let sequence: Int
    let gate: (@MainActor () -> Bool)?
    let make: @MainActor (Plugboard) -> Any
    /// The built value, for `.shared`.
    var instance: Any?
    /// The decorated value per set of enabled decorators, for `.shared`.
    var decorated: [[Int]: Any] = [:]

    init(
        socket: SocketKey,
        kind: SocketKind,
        feature: FeatureID,
        scope: Scope,
        priority: Priority,
        sequence: Int,
        gate: (@MainActor () -> Bool)?,
        make: @escaping @MainActor (Plugboard) -> Any,
    ) {
        self.socket = socket
        self.kind = kind
        self.feature = feature
        self.scope = scope
        self.priority = priority
        self.sequence = sequence
        self.gate = gate
        self.make = make
    }

    var isGated: Bool { gate != nil }
    var isEnabled: Bool { gate?() ?? true }

    /// Priority, then feature id, then wiring order: never the app's list order.
    static func ordered(_ lhs: Slot, _ rhs: Slot) -> Bool {
        (lhs.priority, lhs.feature, lhs.sequence) < (rhs.priority, rhs.feature, rhs.sequence)
    }
}

/// One `decorate` call.
@MainActor
final class Decorator {
    let socket: SocketKey
    let kind: SocketKind
    let feature: FeatureID
    let priority: Priority
    let sequence: Int
    let gate: (@MainActor () -> Bool)?
    let wrap: @MainActor (Any, Plugboard) -> Any

    init(
        socket: SocketKey,
        kind: SocketKind,
        feature: FeatureID,
        priority: Priority,
        sequence: Int,
        gate: (@MainActor () -> Bool)?,
        wrap: @escaping @MainActor (Any, Plugboard) -> Any,
    ) {
        self.socket = socket
        self.kind = kind
        self.feature = feature
        self.priority = priority
        self.sequence = sequence
        self.gate = gate
        self.wrap = wrap
    }

    var isGated: Bool { gate != nil }
    var isEnabled: Bool { gate?() ?? true }

    static func ordered(_ lhs: Decorator, _ rhs: Decorator) -> Bool {
        (lhs.priority, lhs.feature, lhs.sequence) < (rhs.priority, rhs.feature, rhs.sequence)
    }
}

/// Records what features wire, during assembly.
@MainActor
final class Collector {
    struct Read {
        let feature: FeatureID
        let label: String
        let kind: SocketKind
    }

    private(set) var slots: [SocketKey: [Slot]] = [:]
    private(set) var decorators: [SocketKey: [Decorator]] = [:]
    private(set) var reads: [SocketKey: [Read]] = [:]
    private(set) var rules: [SocketKey: RuleCheck] = [:]
    private(set) var screens: [ScreenRegistration] = []
    private var sequence = 0
    private var isOpen = true

    func close() {
        isOpen = false
    }

    private func checkOpen() {
        precondition(isOpen, "Wiring used after assembly: wire only inside wire(_:)")
    }

    func addRead(_ key: SocketKey, kind: SocketKind, feature: FeatureID, label: String, rules: RuleCheck?) {
        reads[key, default: []].append(Read(feature: feature, label: label, kind: kind))
        if let rules { noteRules(key, rules) }
    }

    func noteRules(_ key: SocketKey, _ check: RuleCheck) {
        if rules[key] == nil, check.hasRules { rules[key] = check }
    }

    func addSlot(
        _ key: SocketKey,
        kind: SocketKind,
        feature: FeatureID,
        scope: Scope,
        priority: Priority,
        gate: (@MainActor () -> Bool)?,
        make: @escaping @MainActor (Plugboard) -> Any,
    ) {
        checkOpen()
        sequence += 1
        slots[key, default: []].append(Slot(
            socket: key, kind: kind, feature: feature, scope: scope, priority: priority,
            sequence: sequence, gate: gate, make: make,
        ))
    }

    func addDecorator(
        _ key: SocketKey,
        kind: SocketKind,
        feature: FeatureID,
        priority: Priority,
        gate: (@MainActor () -> Bool)?,
        wrap: @escaping @MainActor (Any, Plugboard) -> Any,
    ) {
        checkOpen()
        sequence += 1
        decorators[key, default: []].append(Decorator(
            socket: key, kind: kind, feature: feature, priority: priority, sequence: sequence, gate: gate, wrap: wrap,
        ))
    }

    func addScreen(_ screen: ScreenRegistration) {
        checkOpen()
        screens.append(screen)
    }
}
