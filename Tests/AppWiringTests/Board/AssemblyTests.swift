import AppWiring
import Observation
import Testing

@MainActor
struct AssemblyTests {
    // MARK: Contributions

    @Test func contributionsSortByPriorityThenFeatureThenWiringOrder() throws {
        let beta = Plain<Beta> {
            $0.contribute(\.rows) { _ in Row(id: "b1") }
            $0.contribute(\.rows) { _ in Row(id: "b2") }
        }
        let alpha = Plain<Alpha> {
            $0.contribute(\.rows) { _ in Row(id: "a") }
            $0.contribute(\.rows, priority: .late) { _ in Row(id: "last") }
        }
        let board = try Plugboard.assemble([beta, alpha])
        #expect(board.read(\.rows).current.map(\.id) == ["a", "b1", "b2", "last"])
    }

    @Test func gatesAreCheckedOnEveryRead() throws {
        let flags = Flags()
        let alpha = Plain<Alpha> { $0.contribute(\.rows) { _ in Row(id: "a") } }
        let beta = Plain<Beta> { $0.contribute(\.rows, when: flags.isOn) { _ in Row(id: "b") } }
        let rows = try Plugboard.assemble([alpha, beta]).read(\.rows)

        #expect(rows.current.map(\.id) == ["a"])
        flags.isOn = true
        #expect(rows.current.map(\.id) == ["a", "b"])
    }

    @Test func gateChangesAreObservable() throws {
        let flags = Flags()
        let rows = try Plugboard.assemble([Plain<Beta> { $0.contribute(\.rows, when: flags.isOn) { _ in Row(id: "b") } }])
            .read(\.rows)
        let changed = Flags()
        withObservationTracking { _ = rows.current } onChange: { MainActor.assumeIsolated { changed.isOn = true } }

        flags.isOn = true

        #expect(changed.isOn)
    }

    @Test func uniqueRuleCatchesDuplicates() {
        let alpha = Plain<Alpha> { $0.contribute(\.rows) { _ in Row(id: "x") } }
        let beta = Plain<Beta> { $0.contribute(\.rows) { _ in Row(id: "x") } }
        #expect(kinds([alpha, beta]) == [.ruleViolated(rule: "unique row id", message: "duplicate row id x")])
    }

    @Test func customRules() {
        let alpha = Plain<Alpha> {
            $0.contribute(\.tagged) { _ in Row(id: "") }
            $0.contribute(\.tagged) { _ in Row(id: "ok") }
        }
        #expect(kinds([alpha]) == [.ruleViolated(rule: "non-empty id", message: "a row has an empty id")])
    }

    @Test func rulesAtLaunchSkipGatedContributions() throws {
        var builds = 0
        let alpha = Plain<Alpha> { $0.contribute(\.rows) { _ in Row(id: "x") } }
        let beta = Plain<Beta> {
            $0.contribute(\.rows, when: false) { _ in
                builds += 1
                return Row(id: "x")
            }
        }
        let board = try Plugboard.assemble([alpha, beta])
        #expect(builds == 0)
        #expect(board.read(\.rows).current.map(\.id) == ["x"])
    }

    @Test func rulesAreCheckedWhenAGatedContributionTurnsOn() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                let alpha = Plain<Alpha> { $0.contribute(\.rows) { _ in Row(id: "x") } }
                let beta = Plain<Beta> { $0.contribute(\.rows, when: true) { _ in Row(id: "x") } }
                _ = try? Plugboard.assemble([alpha, beta]).read(\.rows).current
            }
        }
    }

    @Test func anUnprovidedContributionIsEmpty() throws {
        #expect(try Plugboard.assemble([]).read(\.rows).current.isEmpty)
    }

    // MARK: Dependencies

    @Test func sharedProvidersAreBuiltOnceOnFirstRead() throws {
        var builds = 0
        let alpha = Plain<Alpha> {
            $0.provide(\.greeter) { _ in
                builds += 1
                return LiveGreeter()
            }
        }
        let board = try Plugboard.assemble([alpha])
        #expect(builds == 0)
        #expect(board.read(\.greeter) === board.read(\.greeter))
        #expect(builds == 1)
    }

    @Test func uniqueProvidersAreBuiltOnEveryRead() throws {
        let board = try Plugboard.assemble([Plain<Alpha> { $0.provide(\.counter, scope: .unique) { _ in Counter() } }])
        #expect(board.read(\.counter) !== board.read(\.counter))
    }

    @Test func providersReadTheirFeaturesRequirements() throws {
        let names = Plain<Alpha> { $0.provide(\.name) { _ in "world" } }
        let greeters = NeedsName { $0.provide(\.greeter) { tools in LiveGreeter("hello \(tools.name)") } }
        #expect(try Plugboard.assemble([names, greeters]).read(\.greeter).greeting == "hello world")
    }

    @Test func providersReadOptionalAndContributionSockets() throws {
        let feature = MaybeAndGather {
            $0.contribute(\.rows) { _ in Row(id: "a") }
            $0.contribute(\.rows) { _ in Row(id: "b") }
            $0.provide(\.greeter) { tools in
                LiveGreeter(tools.rows.current.map(\.id).joined() + " " + (tools.optionalGreeter?.greeting ?? "none"))
            }
        }
        #expect(try Plugboard.assemble([feature]).read(\.greeter).greeting == "ab none")
    }

    @Test func anEarlierProviderReplacesTheDefault() throws {
        let flags = Flags()
        let live = Plain<Alpha> { $0.provide(\.greeter) { _ in LiveGreeter("live") } }
        let demo = Plain<Beta> { $0.provide(\.greeter, priority: .early, when: flags.isOn) { _ in LiveGreeter("demo") } }
        let board = try Plugboard.assemble([live, demo])

        #expect(board.read(\.greeter).greeting == "live")
        flags.isOn = true
        #expect(board.read(\.greeter).greeting == "demo")
    }

    @Test func optionalDependenciesMayBeMissing() throws {
        let alpha = Plain<Alpha> { $0.provide(\.optionalGreeter, when: false) { _ in LiveGreeter() } }
        #expect(try Plugboard.assemble([alpha]).read(\.optionalGreeter) == nil)
    }

    @Test func twoProvidersAtOnePriorityAreAmbiguous() {
        let alpha = Plain<Alpha> { $0.provide(\.greeter) { _ in LiveGreeter() } }
        let beta = Plain<Beta> { $0.provide(\.greeter) { _ in LiveGreeter() } }
        #expect(kinds([alpha, beta]) == [.ambiguous(priority: 0)])
        let optional = Plain<Alpha> {
            $0.provide(\.optionalGreeter) { _ in LiveGreeter() }
            $0.provide(\.optionalGreeter, when: true) { _ in LiveGreeter() }
        }
        #expect(kinds([optional]) == [.ambiguous(priority: 0)])
    }

    @Test func gatedProvidersMayShareAPriority() throws {
        let flags = Flags()
        let live = Plain<Alpha> { $0.provide(\.greeter) { _ in LiveGreeter("live") } }
        let demos = Plain<Beta> {
            $0.provide(\.greeter, priority: .early, when: flags.isOn) { _ in LiveGreeter("on") }
            $0.provide(\.greeter, priority: .early, when: !flags.isOn) { _ in LiveGreeter("off") }
        }
        #expect(try Plugboard.assemble([live, demos]).read(\.greeter).greeting == "off")
    }

    @Test func gatedProvidersTiedAndBothOnStop() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                let both = Plain<Beta> {
                    $0.provide(\.greeter, when: true) { _ in LiveGreeter("a") }
                    $0.provide(\.greeter, when: true) { _ in LiveGreeter("b") }
                    $0.provide(\.greeter, priority: .late) { _ in LiveGreeter("fallback") }
                }
                _ = try? Plugboard.assemble([both]).read(\.greeter)
            }
        }
    }

    @Test func dependencyCyclesStop() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                let cycle = Cycle {
                    $0.provide(\.cycleA) { tools in tools.cycleB }
                    $0.provide(\.cycleB) { tools in tools.cycleA }
                }
                _ = try? Plugboard.assemble([cycle]).read(\.cycleA)
            }
        }
    }

    @Test func readingAnUnprovidedDependencyStops() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run { _ = try? Plugboard.assemble([]).read(\.greeter) }
        }
    }

    // MARK: Needs

    @Test func aNeedWithNothingProvidingItIsMissing() throws {
        #expect(kinds([NeedsGreeter()]) == [.missing])
        do {
            _ = try Plugboard.assemble([NeedsGreeter()])
        } catch {
            #expect(error.issues.first?.features == ["NeedsGreeter"])
            #expect(error.issues.first?.socket == "\\SocketCatalog.greeter")
            #expect(error.description.contains("\\SocketCatalog.greeter: nothing provides it"))
        }
    }

    @Test func aNeedWithOnlyGatedProvidersFails() {
        let gated = Plain<Alpha> { $0.provide(\.greeter, when: true) { _ in LiveGreeter() } }
        #expect(kinds([NeedsGreeter(), gated]) == [.onlyGated])
    }

    @Test func allowingMissingCoversNeeds() {
        #expect(kinds([NeedsGreeter()], allowingMissing: [\SocketCatalog.greeter]).isEmpty)
        let gated = Plain<Alpha> { $0.provide(\.greeter, when: true) { _ in LiveGreeter() } }
        #expect(kinds([NeedsGreeter(), gated], allowingMissing: [\SocketCatalog.greeter]).isEmpty)
    }

    @Test func maybeAndGatherAreNotRequired() throws {
        let board = try Plugboard.assemble([MaybeAndGather()])
        #expect(board.report.entries.allSatisfy { $0.neededBy.isEmpty })
        #expect(board.report.entries.map(\.readBy) == [["MaybeAndGather"], ["MaybeAndGather"]])
    }

    @Test func aDependencyNobodyNeedsMayBeUnprovided() throws {
        #expect(kinds([Plain<Alpha>()]).isEmpty)
    }

    @Test func verifyRunsTheLaunchChecks() {
        #expect(throws: WiringError.self) { try Plugboard.verify([NeedsGreeter()]) }
    }

    @Test func launchingWithAWiringMistakeStops() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run { _ = Plugboard(features: [NeedsGreeter()]) }
        }
    }

    // MARK: Features

    @Test func duplicateFeatureIDs() {
        #expect(kinds([Plain<Alpha>(), Plain<Alpha>()]) == [.duplicateFeature])
    }

    @Test func wiringAfterAssemblyStops() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                var kept: Wiring<Plain<Alpha>>?
                _ = try? Plugboard.assemble([Plain<Alpha> { kept = $0 }])
                kept?.contribute(\.rows) { _ in Row(id: "late") }
            }
        }
    }

    @Test func reportListsProvidersDecoratorsAndNeeds() throws {
        let alpha = Plain<Alpha> {
            $0.provide(\.greeter) { _ in LiveGreeter() }
            $0.decorate(\.greeter, when: true) { greeter, _ in greeter }
        }
        let report = try Plugboard.assemble([alpha, NeedsGreeter()]).report
        let entry = try #require(report.entries.first)
        #expect(entry.socket == "\\SocketCatalog.greeter")
        #expect(entry.kind == "Dependency")
        #expect(entry.neededBy == ["NeedsGreeter"])
        #expect(entry.providers.map(\.feature) == ["Alpha"])
        #expect(entry.decorators.map(\.isGated) == [true])
        #expect(report.description == """
            \\SocketCatalog.greeter [Dependency]: Alpha (0); decorated by Alpha (0, gated); needed by NeedsGreeter
            """)
    }
}
