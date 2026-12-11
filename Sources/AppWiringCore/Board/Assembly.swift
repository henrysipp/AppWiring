/// What `Plugboard` runs once, at launch.
///
/// 1. Collect: each feature's reads (by reflection) and `wire(_:)`, sorted by id. Nothing is built.
/// 2. Check: needed sockets have a provider that's always on; dependencies have one clear winner;
///    decorators decorate something; one screen per intent.
/// 3. Check rules: contribution sockets with rules build their ungated contributions and run them.
@MainActor
enum Assembly {
    static func collect(_ features: [any Feature], into collector: Collector) -> [WiringIssue] {
        var seen = Set<FeatureID>()
        var issues: [WiringIssue] = []
        for feature in features.sorted(by: { type(of: $0).id < type(of: $1).id }) {
            let id = type(of: feature).id
            guard seen.insert(id).inserted else {
                issues.append(WiringIssue(socket: nil, kind: .duplicateFeature, features: [id]))
                continue
            }
            wire(feature, into: collector)
        }
        return issues
    }

    private static func wire<F: Feature>(_ feature: F, into collector: Collector) {
        for (label, read) in feature.declaredReads {
            collector.addRead(read.socketKey, kind: read.kind, feature: F.id, label: label, rules: read.rules)
        }
        feature.wire(Wiring(feature: feature, collector: collector))
    }

    static func issues(_ collector: Collector, allowingMissing: Set<SocketKey>) -> [WiringIssue] {
        var issues: [WiringIssue] = []
        for (key, reads) in collector.reads where !allowingMissing.contains(key) {
            let needers = Set(reads.filter { $0.kind == .dependency }.map(\.feature)).sorted()
            guard !needers.isEmpty else { continue }
            let slots = collector.slots[key] ?? []
            if slots.isEmpty {
                issues.append(WiringIssue(socket: key.description, kind: .missing, features: needers))
            } else if slots.allSatisfy(\.isGated) {
                let involved = Set(slots.map(\.feature)).union(needers).sorted()
                issues.append(WiringIssue(socket: key.description, kind: .onlyGated, features: involved))
            }
        }
        for (key, slots) in collector.slots where slots.first?.kind != .contribution {
            // Tied providers where one is always on: which wins would depend on feature names.
            // Ties among gated ones alone are allowed (their gates should exclude each other).
            for (priority, tied) in Dictionary(grouping: slots, by: \.priority)
                where tied.count > 1 && tied.contains(where: { !$0.isGated }) {
                issues.append(WiringIssue(
                    socket: key.description,
                    kind: .ambiguous(priority: priority.value),
                    features: Set(tied.map(\.feature)).sorted(),
                ))
            }
        }
        for (key, decorators) in collector.decorators where (collector.slots[key] ?? []).isEmpty {
            issues.append(WiringIssue(
                socket: key.description,
                kind: .decoratesNothing,
                features: Set(decorators.map(\.feature)).sorted(),
            ))
        }
        for (_, screens) in Dictionary(grouping: collector.screens, by: { ObjectIdentifier($0.intentType) })
            where screens.count > 1 {
            issues.append(WiringIssue(
                socket: nil,
                kind: .duplicateScreen(intent: String(describing: screens[0].intentType)),
                features: screens.map(\.feature).sorted(),
            ))
        }
        return issues
    }

    /// Runs rules on the contributions that are always on. Gated ones are checked again on reads
    /// that include them (in Debug).
    static func ruleIssues(_ board: Plugboard) -> [WiringIssue] {
        var issues: [WiringIssue] = []
        for (key, check) in board.rules {
            let slots = board.values(of: key).filter { !$0.isGated }
            let features = Set(slots.map(\.feature)).sorted()
            for problem in check.run(slots.map { board.value(of: $0) }) {
                issues.append(WiringIssue(
                    socket: key.description,
                    kind: .ruleViolated(rule: problem.rule, message: problem.message),
                    features: features,
                ))
            }
        }
        return issues
    }

    static func report(_ collector: Collector) -> WiringReport {
        let keys = Set(collector.slots.keys).union(collector.reads.keys).union(collector.decorators.keys)
        return WiringReport(entries: keys.sorted().map { key in
            let reads = collector.reads[key] ?? []
            let slots = (collector.slots[key] ?? []).sorted(by: Slot.ordered)
            return WiringReport.Entry(
                socket: key.description,
                kind: slots.first?.kind.rawValue ?? reads.first?.kind.rawValue ?? collector.decorators[key]?.first?.kind.rawValue ?? "",
                neededBy: Set(reads.filter { $0.kind == .dependency }.map(\.feature)).sorted(),
                readBy: Set(reads.map(\.feature)).sorted(),
                providers: slots.map { .init(feature: $0.feature, priority: $0.priority.value, isGated: $0.isGated) },
                decorators: (collector.decorators[key] ?? []).sorted(by: Decorator.ordered).map {
                    .init(feature: $0.feature, priority: $0.priority.value, isGated: $0.isGated)
                },
            )
        })
    }
}
