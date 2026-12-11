import AppWiringCore
import Testing

/// Scopes a toolbox around a test (or each test in a suite), for code that reads with
/// `@Injected`. A fresh toolbox for every test:
///
/// ```swift
/// @Test(.tools(Toolbox<NotesModule>.test(.override(\.store) { MockNoteStore() })))
/// func loads() async { let viewModel = NoteDetailViewModel(id: id); … }
/// ```
public struct ToolsTrait: TestTrait, SuiteTrait, TestScoping {
    private let scope: @MainActor @Sendable () -> ScopedToolboxes

    init(scope: @escaping @MainActor @Sendable () -> ScopedToolboxes) {
        self.scope = scope
    }

    public var isRecursive: Bool { true }

    public func provideScope(
        for _: Test,
        testCase _: Test.Case?,
        performing function: @Sendable () async throws -> Void,
    ) async throws {
        let scoped = await MainActor.run { scope() }
        try await Ambient.scoping(scoped) { try await function() }
    }
}

public extension Trait where Self == ToolsTrait {
    /// Scopes `tools` (made fresh for each test) for `@Injected` and the other wrappers.
    static func tools<F: Feature>(_ tools: @autoclosure @escaping @MainActor @Sendable () -> Toolbox<F>) -> Self {
        ToolsTrait { Ambient.scoped.adding(tools()) }
    }
}
