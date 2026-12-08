import AppWiring
import Observation
import Testing

struct Row: Equatable {
    let id: String
}

@MainActor
protocol Greeter: AnyObject {
    var greeting: String { get }
}

@MainActor
final class LiveGreeter: Greeter {
    let greeting: String
    init(_ greeting: String = "hello") { self.greeting = greeting }
}

extension SocketCatalog {
    var rows: Socket<Row> {
        Socket("test.rows", owner: "Owner", rules: [.unique(by: \.id, "row id")])
    }

    var greeter: Socket<any Greeter> { Socket("test.greeter", owner: "Owner", .exactlyOne) }
    var optionalGreeter: Socket<any Greeter> { Socket("test.optionalGreeter", owner: "Owner", .atMostOne) }
    var name: Socket<String> { Socket("test.name", owner: "Owner", .exactlyOne) }
    var cycleA: Socket<String> { Socket("test.cycleA", owner: "Owner", .exactlyOne) }
    var clash: Socket<Int> { Socket("test.rows", owner: "Owner") }
}

/// A contributor built from a closure, with its ID taken from the type parameter.
struct Probe<Tag>: Contributor {
    static var id: ContributorID { ContributorID(stringLiteral: String(describing: Tag.self)) }
    let body: @MainActor (inout Registrar) -> Void
    func contribute(to registrar: inout Registrar) { body(&registrar) }
}

enum Alpha {}
enum Beta {}

@MainActor
@Observable
final class Flags {
    var showsBeta = false
}

@MainActor
func kinds(_ contributors: [any Contributor], options: AssemblyOptions = .init()) -> [SocketIssue.Kind] {
    do {
        _ = try Assembly.run(contributors, options: options)
        return []
    } catch {
        return error.issues.map(\.kind)
    }
}

@MainActor
struct AssemblyTests {
    // MARK: Many-plug sockets

    @Test func ordersByPriorityThenContributorThenRegistration() throws {
        let beta = Probe<Beta> {
            $0.plug(\.rows) { Row(id: "b1") }
            $0.plug(\.rows) { Row(id: "b2") }
        }
        let alpha = Probe<Alpha> {
            $0.plug(\.rows) { Row(id: "a") }
            $0.plug(\.rows, priority: .late) { Row(id: "last") }
        }
        let board = try Assembly.run([beta, alpha])
        #expect(board.plugs(\.rows).current.map(\.id) == ["a", "b1", "b2", "last"])
    }

    @Test func gatesAreCheckedOnEveryRead() throws {
        let flags = Flags()
        let alpha = Probe<Alpha> { $0.plug(\.rows) { Row(id: "a") } }
        let beta = Probe<Beta> { $0.plug(\.rows, when: flags.showsBeta) { Row(id: "b") } }
        let rows = try Assembly.run([alpha, beta]).plugs(\.rows)

        #expect(rows.current.map(\.id) == ["a"])
        flags.showsBeta = true
        #expect(rows.current.map(\.id) == ["a", "b"])
    }

    @Test func gateChangesAreObservable() throws {
        let flags = Flags()
        let beta = Probe<Beta> { $0.plug(\.rows, when: flags.showsBeta) { Row(id: "b") } }
        let rows = try Assembly.run([beta]).plugs(\.rows)
        let changed = Flags()
        withObservationTracking { _ = rows.current } onChange: { MainActor.assumeIsolated { changed.showsBeta = true } }

        flags.showsBeta = true

        #expect(changed.showsBeta)
    }

    @Test func uniqueRuleCatchesDuplicates() {
        let alpha = Probe<Alpha> { $0.plug(\.rows) { Row(id: "x") } }
        let beta = Probe<Beta> { $0.plug(\.rows) { Row(id: "x") } }
        let expected = SocketIssue.Kind.ruleViolated(rule: "unique row id", message: "duplicate row id x")
        #expect(kinds([alpha, beta]) == [expected])
    }

    // MARK: Single-plug sockets (dependencies)

    @Test func plugsAreBuiltOnceOnFirstRead() throws {
        var builds = 0
        let alpha = Probe<Alpha> {
            $0.plug(\.greeter) { () -> any Greeter in
                builds += 1
                return LiveGreeter()
            }
        }
        let board = try Assembly.run([alpha])
        #expect(builds == 0)

        let first = board[\.greeter]
        let second = board[\.greeter]

        #expect(builds == 1)
        #expect(first === second)
    }

    @Test func plugsReadTheirOwnDependencies() throws {
        let alpha = Probe<Alpha> {
            $0.plug(\.name) { "world" }
            $0.plug(\.greeter) { plugs in LiveGreeter("hello \(plugs[\.name])") }
        }
        #expect(try Assembly.run([alpha])[\.greeter].greeting == "hello world")
    }

    @Test func earlierPriorityReplacesTheDefault() throws {
        let flags = Flags()
        let live = Probe<Alpha> { $0.plug(\.greeter) { LiveGreeter("live") } }
        let demo = Probe<Beta> {
            $0.plug(\.greeter, priority: .early, when: flags.showsBeta) { LiveGreeter("demo") }
        }
        let board = try Assembly.run([live, demo])

        #expect(board[\.greeter].greeting == "live")
        flags.showsBeta = true
        #expect(board[\.greeter].greeting == "demo")
    }

    @Test func atMostOneMayBeEmpty() throws {
        let alpha = Probe<Alpha> { $0.plug(\.optionalGreeter, when: false) { LiveGreeter() } }
        #expect(try Assembly.run([alpha]).optional(\.optionalGreeter) == nil)
    }

    @Test func twoPlugsAtOnePriorityAreAmbiguous() {
        let alpha = Probe<Alpha> { $0.plug(\.greeter) { LiveGreeter() } }
        let beta = Probe<Beta> { $0.plug(\.greeter) { LiveGreeter() } }
        #expect(kinds([alpha, beta]) == [.ambiguous(priority: .default)])
    }

    // MARK: Declarations and contributors

    @Test func conflictingDeclarations() {
        let alpha = Probe<Alpha> { $0.plug(\.clash) { 1 } }
        let beta = Probe<Beta> { $0.plug(\.rows) { Row(id: "a") } }
        let found = kinds([alpha, beta])
        #expect(found.contains { if case .conflictingDeclaration = $0 { true } else { false } })
    }

    @Test func duplicateContributorIDs() {
        let first = Probe<Alpha> { _ in }
        let second = Probe<Alpha> { _ in }
        #expect(kinds([first, second]) == [.duplicateContributor("Alpha")])
    }

    @Test func reportListsSocketsAndPlugs() throws {
        let alpha = Probe<Alpha> { $0.plug(\.rows, when: true) { Row(id: "a") } }
        let report = try Assembly.run([alpha]).report
        #expect(report.entries.map(\.socket) == ["test.rows"])
        #expect(report.entries.first?.plugs.map(\.contributor) == ["Alpha"])
        #expect(report.description.hasPrefix("test.rows [owner: Owner"))
        #expect(report.description.contains("Alpha ("))
        #expect(report.description.contains("gated"))
    }

    // MARK: Overrides

    @Test func overridesReplacePlugsForTheScopeOnly() throws {
        let board = try Assembly.run([Probe<Alpha> { $0.plug(\.greeter) { LiveGreeter("live") } }])

        let greeting = Plugboard(over: board, .override(\.greeter) { LiveGreeter("mock") })[\.greeter].greeting

        #expect(greeting == "mock")
        #expect(board[\.greeter].greeting == "live")
    }

    @Test func overridesFallBackToTheBase() throws {
        let board = try Assembly.run([Probe<Alpha> { $0.plug(\.name) { "base" } }])
        let name = Plugboard(over: board, .override(\.greeter) { LiveGreeter() })[\.name]
        #expect(name == "base")
    }

    @Test func toolboxReadsItsPlugboard() {
        let tools = Toolbox.test(router: RecordingRouter(), .override(\.greeter) { LiveGreeter("tools") })
        #expect(tools[\.greeter].greeting == "tools")
        #expect(tools.with(router: RecordingRouter())[\.greeter].greeting == "tools")
    }
}
