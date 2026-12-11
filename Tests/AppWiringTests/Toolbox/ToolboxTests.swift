import AppWiring
import Testing

@MainActor
struct ToolboxTests {
    private func board() throws -> Plugboard {
        let providers = Plain<Alpha> {
            $0.provide(\.greeter) { _ in LiveGreeter("live") }
            $0.provide(\.counter) { _ in Counter() }
            $0.contribute(\.rows) { _ in Row(id: "a") }
        }
        return try Plugboard.assemble([providers, Reads()])
    }

    @Test func readsEveryKindByName() throws {
        let tools = try board().toolbox(for: Reads.self)
        #expect(tools.greeter.greeting == "live")
        #expect(tools.optionalGreeter == nil)
        #expect(tools.rows.current.map(\.id) == ["a"])
        #expect(tools.owned.greeting == "owned live")
    }

    @Test func ownedValuesAreBuiltOncePerBoard() throws {
        let first = try board()
        let second = try board()
        #expect(first.toolbox(for: Reads.self).owned === first.toolbox(for: Reads.self).owned)
        #expect(first.toolbox(for: Reads.self).owned !== second.toolbox(for: Reads.self).owned)
    }

    @Test func aFeatureNotOnTheBoardStops() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run { _ = try? Plugboard.assemble([]).toolbox(for: Reads.self) }
        }
    }

    // MARK: Test toolboxes

    @Test func testToolboxesReadTheirOverrides() {
        let tools = Toolbox<Reads>.test(
            .override(\.greeter) { LiveGreeter("mock") },
            .override(\.optionalGreeter, with: LiveGreeter("maybe")),
            .override(\.rows, with: [Row(id: "b"), Row(id: "a")]),
        )
        #expect(tools.greeter.greeting == "mock")
        #expect(tools.greeter === tools.greeter)
        #expect(tools.optionalGreeter?.greeting == "maybe")
        #expect(tools.rows.current.map(\.id) == ["b", "a"])
    }

    @Test func emptyOverrides() {
        let tools = Toolbox<Reads>.test(.override(\.optionalGreeter, with: nil), .override(\.rows, with: []))
        #expect(tools.optionalGreeter == nil)
        #expect(tools.rows.current.isEmpty)
    }

    @Test func ownedValuesBuildFromTheOverrides() {
        let tools = Toolbox<Reads>.test(.override(\.greeter) { LiveGreeter("mock") })
        #expect(tools.owned.greeting == "owned mock")
        #expect(tools.owned === tools.owned)
    }

    @Test func ownedValuesCanBeOverridden() {
        let tools = Toolbox<Reads>.test(.override(\.owned) { LiveGreeter("replaced") })
        #expect(tools.owned.greeting == "replaced")
    }

    @Test func eachTestToolboxIsFresh() {
        let first = Toolbox<Reads>.test(.override(\.greeter) { LiveGreeter() })
        let second = Toolbox<Reads>.test(.override(\.greeter) { LiveGreeter() })
        #expect(first.greeter !== second.greeter)
    }

    @Test func overridesOverABoardFallBackToIt() throws {
        let tools = try Toolbox<Reads>.test(over: board(), .override(\.greeter) { LiveGreeter("mock") })
        #expect(tools.greeter.greeting == "mock")
        #expect(tools.rows.current.map(\.id) == ["a"])
    }

    @Test func readingADependencyThatWasNotOverriddenStops() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run { _ = Toolbox<Reads>.test().greeter }
        }
    }

    @Test func holdingAContributionThatWasNotOverriddenIsFine() {
        _ = Toolbox<Reads>.test().rows
    }

    @Test func readingAContributionThatWasNotOverriddenStops() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run { _ = Toolbox<Reads>.test().rows.current }
        }
    }

    @Test func readingAnOptionalThatWasNotOverriddenStops() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run { _ = Toolbox<Reads>.test().optionalGreeter }
        }
    }
}
