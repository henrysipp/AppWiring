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
        /// Fewer plugs than the socket's cardinality requires.
        case missing(required: Cardinality)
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
    /// Who's involved, so the message points at the module to fix.
    public let contributors: [ContributorID]

    public var description: String {
        let subject = socket.map { "\($0): " } ?? ""
        let who = contributors.isEmpty ? "" : " [\(contributors.map(\.rawValue).joined(separator: ", "))]"
        return subject + summary + who
    }

    private var summary: String {
        switch kind {
        case let .missing(required): "expected \(required) plug(s), found none"
        case let .ambiguous(priority): "several plugs at priority \(priority); give one a different priority"
        case let .ruleViolated(rule, message): "\(rule): \(message)"
        case let .conflictingDeclaration(signatures): "declared differently in places: \(signatures.joined(separator: " vs "))"
        case let .duplicateContributor(id): "two contributors share the id \(id)"
        }
    }
}
