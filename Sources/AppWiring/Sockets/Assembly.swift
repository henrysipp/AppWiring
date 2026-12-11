/// Relaxations for partial setups, mostly tests that assemble a few contributors.
public struct AssemblyOptions: Sendable {
    /// Required sockets (`.exactlyOne` or `require`d) allowed to have no plug, or only gated ones:
    /// their provider isn't part of this run.
    public var allowMissing: Set<SocketID>

    public init(allowMissing: Set<SocketID> = []) {
        self.allowMissing = allowMissing
    }
}

/// Wires contributors together, once, at launch.
///
/// 1. Collect: each contributor's `contribute(to:)` runs, sorted by ID. Nothing is built.
/// 2. Check declarations: one plug type, owner and cardinality per socket ID.
/// 3. Check counts: `.exactlyOne` and required sockets have a plug that's always on; single-plug
///    sockets have one clear winner.
/// 4. Check rules: sockets with rules build their ungated plugs and run them.
/// 5. Any issue: throw them all. Otherwise return the plugboard; other plugs build on first read.
@MainActor
public enum Assembly {
    public static func run(
        _ contributors: [any Contributor],
        options: AssemblyOptions = AssemblyOptions(),
    ) throws(AssemblyError) -> Plugboard {
        let collector = Collector()
        var issues = collect(contributors, into: collector)
        collector.close()

        issues += declarationIssues(collector)
        let descriptors = collector.declarations.compactMapValues(\.first)
        let board = Plugboard(
            slots: collector.slots,
            report: report(collector, descriptors: descriptors),
            rules: descriptors.filter(\.value.hasRules).mapValues(\.validate),
        )
        issues += countIssues(collector, descriptors: descriptors, options: options)
        issues += ruleIssues(board, descriptors: descriptors)

        guard issues.isEmpty else {
            throw AssemblyError(issues: issues.sorted {
                ($0.socket?.rawValue ?? "", $0.description) < ($1.socket?.rawValue ?? "", $1.description)
            })
        }
        return board
    }

    // MARK: Phases

    private static func collect(_ contributors: [any Contributor], into collector: Collector) -> [SocketIssue] {
        let sorted = contributors.sorted { type(of: $0).id < type(of: $1).id }
        var seen = Set<ContributorID>()
        var issues: [SocketIssue] = []
        for contributor in sorted {
            let id = type(of: contributor).id
            guard seen.insert(id).inserted else {
                issues.append(SocketIssue(socket: nil, kind: .duplicateContributor(id), contributors: [id]))
                continue
            }
            var registrar = Registrar(contributor: id, collector: collector)
            contributor.contribute(to: &registrar)
        }
        return issues
    }

    private static func declarationIssues(_ collector: Collector) -> [SocketIssue] {
        collector.declarations.compactMap { id, declarations in
            guard declarations.count > 1 else { return nil }
            let signatures = declarations.map { "\($0.plugTypeName), owner \($0.owner), \($0.cardinality)" }
            let contributors = Set((collector.slots[id] ?? []).map(\.contributor))
            return SocketIssue(
                socket: id,
                kind: .conflictingDeclaration(signatures: signatures),
                contributors: contributors.sorted(),
            )
        }
    }

    private static func countIssues(
        _ collector: Collector,
        descriptors: [SocketID: SocketDescriptor],
        options: AssemblyOptions,
    ) -> [SocketIssue] {
        var issues: [SocketIssue] = []
        for (id, descriptor) in descriptors {
            let slots = collector.slots[id] ?? []
            let requirers = collector.requirements[id] ?? []
            let isRequired = descriptor.cardinality == .exactlyOne || !requirers.isEmpty
            if isRequired, !options.allowMissing.contains(id) {
                // A required socket needs a plug that's always on: a gated one alone can be off.
                if slots.isEmpty {
                    issues.append(SocketIssue(
                        socket: id,
                        kind: .missing(required: descriptor.cardinality),
                        contributors: requirers.isEmpty ? [descriptor.owner] : requirers.sorted(),
                    ))
                } else if slots.allSatisfy(\.isGated) {
                    issues.append(SocketIssue(
                        socket: id,
                        kind: .onlyGated,
                        contributors: Set(slots.map(\.contributor)).union(requirers).sorted(),
                    ))
                }
            }
            guard descriptor.cardinality != .many else { continue }
            // Plugs tied at a priority where one is always on: which wins depends on contributor
            // names, not intent. Ties among gated plugs alone are allowed (their gates are expected
            // to exclude each other) and checked on each read instead.
            for (priority, tied) in Dictionary(grouping: slots, by: \.priority)
                where tied.count > 1 && tied.contains(where: { !$0.isGated }) {
                issues.append(SocketIssue(
                    socket: id,
                    kind: .ambiguous(priority: priority),
                    contributors: tied.map(\.contributor).sorted(),
                ))
            }
        }
        return issues
    }

    /// Checks rules on the plugs that are always on. Gated plugs aren't built until their gate
    /// opens; `Plugboard` checks the rules again on reads that include one (in Debug).
    private static func ruleIssues(_ board: Plugboard, descriptors: [SocketID: SocketDescriptor]) -> [SocketIssue] {
        var issues: [SocketIssue] = []
        for (id, descriptor) in descriptors where descriptor.hasRules {
            let slots = (board.slots[id] ?? []).filter { !$0.isGated }
            let contributors = Set(slots.map(\.contributor)).sorted()
            for problem in descriptor.validate(slots.map { board.build($0) }) {
                issues.append(SocketIssue(
                    socket: id,
                    kind: .ruleViolated(rule: problem.rule, message: problem.message),
                    contributors: contributors,
                ))
            }
        }
        return issues
    }

    private static func report(_ collector: Collector, descriptors: [SocketID: SocketDescriptor]) -> AssemblyReport {
        let slots = collector.slots
        return AssemblyReport(entries: descriptors.values
            .sorted { $0.id < $1.id }
            .map { descriptor in
                AssemblyReport.Entry(
                    socket: descriptor.id,
                    owner: descriptor.owner,
                    cardinality: descriptor.cardinality,
                    requiredBy: (collector.requirements[descriptor.id] ?? []).sorted(),
                    plugs: (slots[descriptor.id] ?? []).sorted(by: PlugSlot.ordered).map {
                        .init(contributor: $0.contributor, priority: $0.priority, isGated: $0.isGated)
                    },
                )
            })
    }
}
