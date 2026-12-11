import AppWiring
import Testing

@MainActor
struct DecoratorTests {
    private let live = Plain<Alpha> { $0.provide(\.greeter) { _ in LiveGreeter("hi") } }

    @Test func wrapsTheWinnerOnce() throws {
        var wraps = 0
        let decorating = Plain<Beta> {
            $0.decorate(\.greeter) { greeter, _ in
                wraps += 1
                return Shouting(greeter)
            }
        }
        let board = try Plugboard.assemble([live, decorating])
        #expect(board.read(\.greeter).greeting == "hi!")
        #expect(board.read(\.greeter) === board.read(\.greeter))
        #expect(wraps == 1)
    }

    @Test func stackLowestPriorityInnermost() throws {
        let decorating = Plain<Beta> {
            $0.decorate(\.greeter, priority: .late) { greeter, _ in Shouting(greeter, " (late)") }
            $0.decorate(\.greeter, priority: .early) { greeter, _ in Shouting(greeter, " (early)") }
        }
        #expect(try Plugboard.assemble([live, decorating]).read(\.greeter).greeting == "hi (early) (late)")
    }

    @Test func gatedDecoratorsApplyWhileOn() throws {
        let flags = Flags()
        let decorating = Plain<Beta> { $0.decorate(\.greeter, when: flags.isOn) { greeter, _ in Shouting(greeter) } }
        let board = try Plugboard.assemble([live, decorating])
        let before = board.read(\.greeter)

        flags.isOn = true

        #expect(before.greeting == "hi")
        #expect(board.read(\.greeter).greeting == "hi!")
        flags.isOn = false
        #expect(board.read(\.greeter) === before)
    }

    @Test func decorateEachContribution() throws {
        let rows = Plain<Alpha> {
            $0.contribute(\.rows) { _ in Row(id: "a") }
            $0.contribute(\.rows) { _ in Row(id: "b") }
        }
        let decorating = Plain<Beta> { $0.decorate(\.rows) { row, _ in Row(id: row.id.uppercased()) } }
        #expect(try Plugboard.assemble([rows, decorating]).read(\.rows).current.map(\.id) == ["A", "B"])
    }

    @Test func decorateOptionalDependencies() throws {
        let optional = Plain<Alpha> { $0.provide(\.optionalGreeter) { _ in LiveGreeter("hi") } }
        let decorating = Plain<Beta> { $0.decorate(\.optionalGreeter) { greeter, _ in Shouting(greeter) } }
        #expect(try Plugboard.assemble([optional, decorating]).read(\.optionalGreeter)?.greeting == "hi!")
    }

    @Test func uniqueValuesAreDecoratedEachRead() throws {
        var wraps = 0
        let counters = Plain<Alpha> { $0.provide(\.counter, scope: .unique) { _ in Counter() } }
        let decorating = Plain<Beta> {
            $0.decorate(\.counter) { counter, _ in
                wraps += 1
                return counter
            }
        }
        let board = try Plugboard.assemble([counters, decorating])
        _ = board.read(\.counter)
        _ = board.read(\.counter)
        #expect(wraps == 2)
    }

    @Test func decoratorsReadTheirFeaturesRequirements() throws {
        let names = Plain<Beta> { $0.provide(\.name) { _ in "!!" } }
        let decorating = NeedsName { $0.decorate(\.greeter) { greeter, tools in Shouting(greeter, tools.name) } }
        #expect(try Plugboard.assemble([live, names, decorating]).read(\.greeter).greeting == "hi!!")
    }

    @Test func decoratingNothingFails() {
        let decorating = Plain<Beta> { $0.decorate(\.greeter) { greeter, _ in greeter } }
        #expect(kinds([decorating]) == [.decoratesNothing])
    }

    @Test func screensAndToolboxesSeeDecoratedValues() throws {
        let decorating = Plain<Beta> { $0.decorate(\.greeter) { greeter, _ in Shouting(greeter) } }
        let board = try Plugboard.assemble([live, decorating, NeedsGreeter()])
        #expect(board.toolbox(for: NeedsGreeter.self).greeter.greeting == "hi!")
    }

    @Test func overridesSkipDecoratorsAndTestsOverABoardKeepThem() throws {
        let decorating = Plain<Beta> { $0.decorate(\.greeter) { greeter, _ in Shouting(greeter) } }
        let board = try Plugboard.assemble([live, decorating, NeedsGreeter()])

        let overridden = Toolbox<NeedsGreeter>.test(over: board, .override(\.greeter) { LiveGreeter("mock") })
        let over = Toolbox<NeedsGreeter>.test(over: board)

        #expect(overridden.greeter.greeting == "mock")
        #expect(over.greeter.greeting == "hi!")
    }
}
