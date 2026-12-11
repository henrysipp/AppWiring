import AppWiring
import AppWiringTesting
import Observation
import Testing

typealias Injected<V> = AppWiringCore.Injected<Reads, V>
typealias LazyInjected<V> = AppWiringCore.LazyInjected<Reads, V>
typealias InjectedIfPresent<V> = AppWiringCore.InjectedIfPresent<Reads, V>
typealias InjectedAll<V> = AppWiringCore.InjectedAll<Reads, V>

/// A FactoryKit-style view model: no toolbox in its constructor.
@MainActor
@Observable
final class GreetingViewModel {
    @ObservationIgnored @Injected(\.greeter) var greeter
    @ObservationIgnored @Injected(\.owned) var owned
    @ObservationIgnored @LazyInjected(\.counter) var counter
    @ObservationIgnored @InjectedIfPresent(\.optionalGreeter) var optionalGreeter
    @ObservationIgnored @InjectedAll(\.rows) var rows
    private(set) var text = ""

    func load() {
        text = greeter.greeting
    }
}

@MainActor
struct InjectedTests {
    private let tools = Toolbox<Reads>.test(
        .override(\.greeter) { LiveGreeter("mock") },
        .override(\.counter) { Counter() },
        .override(\.optionalGreeter, with: nil),
        .override(\.rows, with: [Row(id: "a")]),
    )

    @Test func wrappersReadTheScopedToolbox() {
        let viewModel = withTools(tools) { GreetingViewModel() }
        viewModel.load()
        #expect(viewModel.text == "mock")
        #expect(viewModel.owned.greeting == "owned mock")
        #expect(viewModel.optionalGreeter == nil)
        #expect(viewModel.rows.current.map(\.id) == ["a"])
    }

    @Test func injectedResolvesInInitAndLazyKeepsItsScope() {
        let viewModel = withTools(tools) { GreetingViewModel() }
        // Outside the scope now: both still read the test toolbox.
        #expect(viewModel.greeter === tools.greeter)
        #expect(viewModel.counter === tools.counter)
    }

    @Test func asyncScopes() async {
        let viewModel = await withTools(tools) {
            await Task.yield()
            return GreetingViewModel()
        }
        #expect(viewModel.greeter.greeting == "mock")
    }

    @Test(.tools(Toolbox<Reads>.test(
        .override(\.greeter) { LiveGreeter("trait") },
        .override(\.counter) { Counter() },
        .override(\.optionalGreeter, with: nil),
        .override(\.rows, with: []),
    )))
    func theTestTraitScopesAToolbox() {
        #expect(GreetingViewModel().greeter.greeting == "trait")
    }

    @Test func installDoesNothingInATestProcess() throws {
        #expect(Ambient.isTestProcess)
        try Plugboard.assemble([]).install()
        #expect(Ambient.installed == nil)
    }

    @Test func injectingOutsideAScopeStopsInTests() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                // install() does nothing in a test process, so this can't reach a live board.
                let board = try? Plugboard.assemble([
                    Reads(),
                    Plain<Alpha> {
                        $0.provide(\.greeter) { _ in LiveGreeter() }
                        $0.provide(\.counter) { _ in Counter() }
                    },
                ])
                board?.install()
                _ = GreetingViewModel()
            }
        }
    }
}
