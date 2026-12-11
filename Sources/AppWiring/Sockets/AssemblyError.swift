/// Everything wrong with the app's wiring, found in one assembly run.
public struct AssemblyError: Error, CustomStringConvertible {
    public let issues: [SocketIssue]

    public var description: String {
        (["Socket assembly failed with \(issues.count) issue(s):"] + issues.map { "  • \($0)" })
            .joined(separator: "\n")
    }
}

public struct SocketIssue: Sendable, Equatable, CustomStringConvertible {
    public enum Kind: Sendable, Equatable {
        /// Nothing plugs into a socket that is `.exactlyOne` or that a contributor `require`s.
        case missing(required: Cardinality)
        /// A required socket whose every plug has a `when:` gate: it's empty while they're off.
        case onlyGated
        /// A single-plug socket with two plugs at the same priority: neither clearly wins.
        case ambiguous(priority: Priority)
        case ruleViolated(rule: String, message: String)
        /// One `SocketID` declared with different plug types, owners or cardinalities.
        case conflictingDeclaration(signatures: [String])
        /// Two contributors share an ID.
        case duplicateContributor(ContributorID)
    }

    /// `nil` for contributor-level issues.
    public let socket: SocketID?
    public let kind: Kind
    /// Who's involved, so the message points at the module to fix (for `.missing`, who requires it).
    public let contributors: [ContributorID]

    public var description: String {
        let subject = socket.map { "\($0): " } ?? ""
        let who = contributors.isEmpty ? "" : " [\(contributors.map(\.rawValue).joined(separator: ", "))]"
        return subject + summary + who
    }

    private var summary: String {
        switch kind {
        case let .missing(required): "nothing plugs into it (\(required)); plug one, or allow it missing in a partial run"
        case .onlyGated: "every plug has a `when:` gate, so it's empty while they're off; add an ungated fallback"
        case let .ambiguous(priority): "several plugs at priority \(priority); give one a different priority"
        case let .ruleViolated(rule, message): "\(rule): \(message)"
        case let .conflictingDeclaration(signatures): "declared differently in places: \(signatures.joined(separator: " vs "))"
        case let .duplicateContributor(id): "two contributors share the id \(id)"
        }
    }
}
