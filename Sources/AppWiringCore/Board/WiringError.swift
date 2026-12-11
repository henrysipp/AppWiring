/// Everything wrong with the app's wiring, found in one assembly.
public struct WiringError: Error, CustomStringConvertible {
    public let issues: [WiringIssue]

    public var description: String {
        (["Wiring failed with \(issues.count) issue(s):"] + issues.map { "  • \($0)" }).joined(separator: "\n")
    }
}

public struct WiringIssue: Sendable, Equatable, CustomStringConvertible {
    public enum Kind: Sendable, Equatable {
        /// A feature needs it and nothing provides it.
        case missing
        /// A feature needs it and every provider has a `when:` gate, so it can be missing.
        case onlyGated
        /// Two providers at one priority, one of them ungated: neither clearly wins.
        case ambiguous(priority: Int)
        case ruleViolated(rule: String, message: String)
        /// A feature decorates it and nothing provides it.
        case decoratesNothing
        /// Two features show the same intent.
        case duplicateScreen(intent: String)
        /// Two features share an id.
        case duplicateFeature
    }

    /// The socket (`\SocketCatalog.database`), or `nil` for feature-level issues.
    public let socket: String?
    public let kind: Kind
    /// Who's involved: for `.missing`, who needs it.
    public let features: [FeatureID]

    public var description: String {
        let subject = socket.map { "\($0): " } ?? ""
        let who = features.isEmpty ? "" : " [\(features.map(\.rawValue).joined(separator: ", "))]"
        return subject + summary + who
    }

    private var summary: String {
        switch kind {
        case .missing: "nothing provides it; provide it, or allow it missing in a partial run"
        case .onlyGated: "every provider has a `when:` gate, so it's missing while they're off; add an ungated one"
        case let .ambiguous(priority): "several providers at priority \(priority); give one a different priority"
        case let .ruleViolated(rule, message): "\(rule): \(message)"
        case .decoratesNothing: "decorated, but nothing provides it"
        case let .duplicateScreen(intent): "\(intent) has two screens"
        case .duplicateFeature: "two features share this id"
        }
    }
}

/// What assembly wired, socket by socket.
public struct WiringReport: Sendable, CustomStringConvertible {
    public struct Entry: Sendable {
        public struct Plug: Sendable {
            public let feature: FeatureID
            public let priority: Int
            public let isGated: Bool
        }

        public let socket: String
        /// `Dependency`, `OptionalDependency` or `Contribution`.
        public let kind: String
        /// Features with a `Need` of it.
        public let neededBy: [FeatureID]
        /// Features reading it at all.
        public let readBy: [FeatureID]
        public let providers: [Plug]
        public let decorators: [Plug]
    }

    public let entries: [Entry]

    public var description: String {
        entries.map { entry in
            func list(_ plugs: [Entry.Plug]) -> String {
                plugs.map { "\($0.feature) (\($0.priority)\($0.isGated ? ", gated" : ""))" }.joined(separator: ", ")
            }
            var line = "\(entry.socket) [\(entry.kind)]: \(entry.providers.isEmpty ? "nothing" : list(entry.providers))"
            if !entry.decorators.isEmpty { line += "; decorated by \(list(entry.decorators))" }
            if !entry.neededBy.isEmpty { line += "; needed by \(entry.neededBy.map(\.rawValue).joined(separator: ", "))" }
            return line
        }.joined(separator: "\n")
    }
}
