/// What assembly wired together: every socket, its owner and its plugs in order.
/// Print it from a debug menu or log it at launch.
public struct AssemblyReport: Sendable, CustomStringConvertible {
    public struct Entry: Sendable {
        public let socket: SocketID
        public let owner: ContributorID
        public let cardinality: Cardinality
        public let plugs: [PlugSummary]
    }

    public struct PlugSummary: Sendable {
        public let contributor: ContributorID
        public let priority: Priority
        /// Has a `when:` gate, so it may be off at runtime.
        public let isGated: Bool
    }

    /// Sorted by socket ID.
    public let entries: [Entry]

    public var description: String {
        entries.map { entry in
            let plugs = entry.plugs
                .map { "\($0.contributor) (\($0.priority)\($0.isGated ? ", gated" : ""))" }
                .joined(separator: ", ")
            return "\(entry.socket) [owner: \(entry.owner), \(entry.cardinality)] ← \(plugs.isEmpty ? "nothing" : plugs)"
        }
        .joined(separator: "\n")
    }
}
