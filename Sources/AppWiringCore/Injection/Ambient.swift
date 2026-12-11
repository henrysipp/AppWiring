import Foundation

/// Where the property wrappers read from: a test's or preview's scoped toolboxes first (a
/// task-local), else the app's installed plugboard.
package enum Ambient {
    /// Toolboxes scoped with `withTools` or the `.tools` test trait, by feature type.
    @TaskLocal package static var scoped = ScopedToolboxes()

    @MainActor package static var installed: Plugboard?

    /// Whether this process runs tests: `install()` does nothing then, so a wrapper read outside a
    /// test's scope stops instead of reaching live implementations.
    package static let isTestProcess: Bool = {
        let environment = ProcessInfo.processInfo.environment
        let markers = ["XCTestConfigurationFilePath", "XCTestBundlePath", "XCTestSessionIdentifier"]
        let name = ProcessInfo.processInfo.processName
        return markers.contains { environment[$0] != nil }
            || ["xctest", "swiftpm-testing-helper"].contains(name)
            || NSClassFromString("XCTestCase") != nil
    }()

    /// Runs `body` with `scoped` in place, on the caller's actor.
    nonisolated(nonsending) package static func scoping<R>(
        _ scoped: ScopedToolboxes,
        _ body: nonisolated(nonsending) () async throws -> R,
    ) async rethrows -> R {
        try await $scoped.withValue(scoped, operation: body)
    }

    /// The toolbox a test scoped for `F`, if any.
    @MainActor
    static func scopedToolbox<F: Feature>(_: F.Type) -> Toolbox<F>? {
        scoped.toolboxes[ObjectIdentifier(F.self)] as? Toolbox<F>
    }

    /// `F`'s toolbox: scoped, else the installed plugboard's. Stops, saying which, when neither.
    @MainActor
    static func toolbox<F: Feature>(_: F.Type) -> Toolbox<F> {
        if let tools = scopedToolbox(F.self) { return tools }
        if let board = installed { return board.toolbox(for: F.self) }
        if isTestProcess {
            preconditionFailure("""
                No toolbox for \(F.self): build what uses @Injected inside withTools(Toolbox<\(F.self)>.test(…)) { … }, \
                or use the .tools(…) test trait.
                """)
        }
        preconditionFailure("No plugboard for @Injected: call plugboard.install() at launch.")
    }
}

/// The toolboxes in scope, by feature type. Toolboxes are main-actor values; this only carries
/// them through the task-local.
package struct ScopedToolboxes: @unchecked Sendable {
    var toolboxes: [ObjectIdentifier: Any] = [:]

    package init() {}

    @MainActor
    package func adding<F: Feature>(_ tools: Toolbox<F>) -> Self {
        var copy = self
        copy.toolboxes[ObjectIdentifier(F.self)] = tools
        return copy
    }
}

public extension Plugboard {
    /// Makes this the plugboard `@Injected` and the other wrappers read from. Call it once, at
    /// launch. Does nothing in a test process: tests scope their own toolboxes.
    func install() {
        guard !Ambient.isTestProcess else { return }
        Ambient.installed = self
    }
}

/// Runs `body` with `tools` as `F`'s toolbox for the property wrappers: for tests and previews.
/// Build what uses `@Injected` inside it. Parallel tests don't see each other's.
@MainActor
public func withTools<F: Feature, R>(_ tools: Toolbox<F>, _ body: () throws -> R) rethrows -> R {
    try Ambient.$scoped.withValue(Ambient.scoped.adding(tools), operation: body)
}

/// Runs `body` with `tools` as `F`'s toolbox for the property wrappers.
@MainActor
public func withTools<F: Feature, R>(
    _ tools: Toolbox<F>,
    _ body: () async throws -> R,
) async rethrows -> R {
    try await Ambient.scoping(Ambient.scoped.adding(tools), body)
}
