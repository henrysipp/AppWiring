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
    var cycleB: Socket<String> { Socket("test.cycleB", owner: "Owner", .exactlyOne) }
    var tagged: Socket<Row> {
        Socket("test.tagged", owner: "Owner", rules: [
            .custom("non-empty id") { rows in rows.filter(\.id.isEmpty).map { _ in "a row has an empty id" } },
        ])
    }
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

    // MARK: Requirements and gates

    @Test func requiredSocketWithNoPlugIsMissing() throws {
        let alpha = Probe<Alpha> { $0.require(\.rows) }
        #expect(kinds([alpha]) == [.missing(required: .many)])
        do {
            _ = try Assembly.run([alpha])
        } catch {
            #expect(error.issues.first?.contributors == ["Alpha"])
        }
    }

    @Test func requiredSocketWithAPlugPasses() throws {
        let alpha = Probe<Alpha> { $0.require(\.optionalGreeter) }
        let beta = Probe<Beta> { $0.plug(\.optionalGreeter) { LiveGreeter("beta") } }
        let board = try Assembly.run([alpha, beta])
        #expect(board.optional(\.optionalGreeter)?.greeting == "beta")
        #expect(board.report.entries.first?.requiredBy == ["Alpha"])
        #expect(board.report.description.contains("required by Alpha"))
    }

    @Test func allowMissingCoversRequirements() {
        let alpha = Probe<Alpha> { $0.require(\.rows) }
        #expect(kinds([alpha], options: AssemblyOptions(allowMissing: ["test.rows"])).isEmpty)
    }

    @Test func requiredSocketWithOnlyGatedPlugs() {
        let alpha = Probe<Alpha> { $0.plug(\.greeter, when: true) { LiveGreeter() } }
        #expect(kinds([alpha]) == [.onlyGated])
        let beta = Probe<Beta> { $0.require(\.rows); $0.plug(\.rows, when: true) { Row(id: "b") } }
        #expect(kinds([beta]) == [.onlyGated])
    }

    @Test func gatedPlugsMayShareAPriority() throws {
        let flags = Flags()
        let live = Probe<Alpha> { $0.plug(\.greeter) { LiveGreeter("live") } }
        let demos = Probe<Beta> {
            $0.plug(\.greeter, priority: .early, when: flags.showsBeta) { LiveGreeter("on") }
            $0.plug(\.greeter, priority: .early, when: !flags.showsBeta) { LiveGreeter("off") }
        }
        let board = try Assembly.run([live, demos])
        #expect(board[\.greeter].greeting == "off")
    }

    @Test func gatedAndUngatedPlugsAtOnePriorityAreAmbiguous() {
        let alpha = Probe<Alpha> { $0.plug(\.greeter) { LiveGreeter() } }
        let beta = Probe<Beta> { $0.plug(\.greeter, when: true) { LiveGreeter() } }
        #expect(kinds([alpha, beta]) == [.ambiguous(priority: .default)])
    }

    @Test func gatedPlugsTiedAndBothOnStop() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                let both = Probe<Beta> {
                    $0.plug(\.greeter, when: true) { LiveGreeter("a") }
                    $0.plug(\.greeter, when: true) { LiveGreeter("b") }
                    $0.plug(\.greeter, priority: .late) { LiveGreeter("fallback") }
                }
                _ = try? Assembly.run([both])[\.greeter]
            }
        }
    }

    @Test func rulesAtLaunchSkipGatedPlugs() throws {
        var builds = 0
        let alpha = Probe<Alpha> { $0.plug(\.rows) { Row(id: "x") } }
        let beta = Probe<Beta> {
            $0.plug(\.rows, when: false) { () -> Row in
                builds += 1
                return Row(id: "x")
            }
        }
        let board = try Assembly.run([alpha, beta])
        #expect(builds == 0)
        #expect(board.plugs(\.rows).current.map(\.id) == ["x"])
    }

    @Test func rulesAreCheckedWhenAGatedPlugTurnsOn() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                let alpha = Probe<Alpha> { $0.plug(\.rows) { Row(id: "x") } }
                let beta = Probe<Beta> { $0.plug(\.rows, when: true) { Row(id: "x") } }
                _ = try? Assembly.run([alpha, beta]).plugs(\.rows).current
            }
        }
    }

    @Test func exactlyOneMissingIsCaughtThroughARequirement() {
        let alpha = Probe<Alpha> { $0.require(\.greeter) }
        #expect(kinds([alpha]) == [.missing(required: .exactlyOne)])
        #expect(kinds([alpha], options: AssemblyOptions(allowMissing: ["test.greeter"])).isEmpty)
    }

    /// Assembly learns of a socket only from a plug or a `require`: an `.exactlyOne` socket nobody
    /// mentions passes, and fails at its first read instead. That's what `require` is for.
    @Test func socketsNobodyMentionsAreInvisible() throws {
        let board = try Assembly.run([Probe<Alpha> { _ in }])
        #expect(board.report.entries.isEmpty)
    }

    @Test func allowMissingCoversOnlyGatedPlugs() {
        let alpha = Probe<Alpha> { $0.plug(\.greeter, when: true) { LiveGreeter() } }
        #expect(kinds([alpha], options: AssemblyOptions(allowMissing: ["test.greeter"])).isEmpty)
    }

    @Test func atMostOneWithTwoUngatedPlugsIsAmbiguous() {
        let alpha = Probe<Alpha> { $0.plug(\.optionalGreeter) { LiveGreeter() } }
        let beta = Probe<Beta> { $0.plug(\.optionalGreeter) { LiveGreeter() } }
        #expect(kinds([alpha, beta]) == [.ambiguous(priority: .default)])
    }

    @Test func manySocketsAllowTies() throws {
        let alpha = Probe<Alpha> { $0.plug(\.rows) { Row(id: "a") } }
        let beta = Probe<Beta> { $0.plug(\.rows) { Row(id: "b") } }
        #expect(kinds([alpha, beta]).isEmpty)
    }

    @Test func customRules() {
        let alpha = Probe<Alpha> {
            $0.plug(\.tagged) { Row(id: "") }
            $0.plug(\.tagged) { Row(id: "ok") }
        }
        #expect(kinds([alpha]) == [.ruleViolated(rule: "non-empty id", message: "a row has an empty id")])
    }

    @Test func plugsReadOptionalAndManySocketsThroughTheirContext() throws {
        let alpha = Probe<Alpha> {
            $0.plug(\.rows) { Row(id: "a") }
            $0.plug(\.rows) { Row(id: "b") }
            $0.plug(\.greeter) { plugs in
                let rows = plugs.plugs(\.rows).current.map(\.id).joined()
                let fallback = plugs.optional(\.optionalGreeter)?.greeting ?? "none"
                return LiveGreeter("\(rows) \(fallback)")
            }
        }
        #expect(try Assembly.run([alpha])[\.greeter].greeting == "ab none")
    }

    @Test func aPlugIsSharedByEveryRead() throws {
        let alpha = Probe<Alpha> { $0.plug(\.optionalGreeter) { LiveGreeter() } }
        let board = try Assembly.run([alpha])
        let tools = Toolbox(router: RecordingRouter(), plugs: board)
        #expect(board.optional(\.optionalGreeter) === tools[\.optionalGreeter])
        #expect(tools.optional(\.optionalGreeter) === tools.with(router: RecordingRouter())[\.optionalGreeter])
    }

    @Test func dependencyCyclesStop() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                let alpha = Probe<Alpha> {
                    $0.plug(\.cycleA) { plugs in plugs[\.cycleB] }
                    $0.plug(\.cycleB) { plugs in plugs[\.cycleA] }
                }
                _ = try? Assembly.run([alpha])[\.cycleA]
            }
        }
    }

    @Test func readingAnUnpluggedSocketStops() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                _ = try? Assembly.run([])[\.greeter]
            }
        }
    }

    @Test func plugsAddedAfterAssemblyStop() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                var kept: Registrar?
                _ = try? Assembly.run([Probe<Alpha> { kept = $0 }])
                kept?.plug(\.rows) { Row(id: "late") }
            }
        }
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

    @Test func testBoardsStopOnAManySocketTheyDidNotOverride() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                _ = Toolbox.test(router: RecordingRouter()).plugs(\.rows).current
            }
        }
    }

    @Test func testBoardsStopOnAnOptionalSocketTheyDidNotOverride() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                _ = Toolbox.test(router: RecordingRouter()).optional(\.optionalGreeter)
            }
        }
    }

    @Test func overridingWithNothingIsEmpty() {
        let tools = Toolbox.test(
            router: RecordingRouter(),
            PlugOverrides.override(\.rows, with: []).override(\.optionalGreeter, with: []),
        )
        #expect(tools.plugs(\.rows).current.isEmpty)
        #expect(tools.optional(\.optionalGreeter) == nil)
    }

    @Test func overridesKeepTheirOrder() {
        let tools = Toolbox.test(router: RecordingRouter(), .override(\.rows, with: [Row(id: "b"), Row(id: "a")]))
        #expect(tools.plugs(\.rows).current.map(\.id) == ["b", "a"])
    }

    @Test func overridesReplaceEveryPlugOfAManySocket() throws {
        let board = try Assembly.run([Probe<Alpha> { $0.plug(\.rows) { Row(id: "live") } }])
        let rows = Plugboard(over: board, .override(\.rows, with: [Row(id: "mock")])).plugs(\.rows).current
        #expect(rows.map(\.id) == ["mock"])
    }

    @Test func assembledBoardsReadAnUnpluggedManySocketAsEmpty() throws {
        #expect(try Assembly.run([]).plugs(\.rows).current.isEmpty)
    }

    @Test func toolboxReadsItsPlugboard() {
        let tools = Toolbox.test(router: RecordingRouter(), .override(\.greeter) { LiveGreeter("tools") })
        #expect(tools[\.greeter].greeting == "tools")
        #expect(tools.with(router: RecordingRouter())[\.greeter].greeting == "tools")
    }
}
