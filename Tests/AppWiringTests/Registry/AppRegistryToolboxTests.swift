import AppWiring
import SwiftUI
import Testing

private struct OpenPlain: RouteIntent {}
private struct OpenDecided: RouteIntent {}
private struct OpenGone: RouteIntent {}
private struct OpenDoc: WindowRouteIntent {
    static let routeID = "test.doc"
    let id: String
}

private struct OpenDecidedDoc: WindowRouteIntent {
    static let routeID = "test.decidedDoc"
    let id: String
}

/// What screens and resolvers were handed.
@MainActor
private final class Seen {
    var routers: [any Routing] = []
    var names: [String] = []
}

private struct Recorder: RouteResolver {
    let seen: Seen
    func resolve(_: OpenDecided, tools: Toolbox) async -> Resolution {
        seen.routers.append(tools.router)
        seen.names.append(tools[\.name])
        return .show(Text("decided"))
    }
}

private struct Gone: RouteResolver {
    func resolve(_: OpenGone, tools _: Toolbox) async -> Resolution { .unavailable(reason: "deleted") }
}

private struct DocResolver: RouteResolver {
    func resolve(_ intent: OpenDecidedDoc, tools _: Toolbox) async -> Resolution { .show(Text(intent.id)) }
}

private struct ScreensModule: FeatureModule {
    let seen: Seen

    func register(in app: AppRegistry) {
        app.register(OpenPlain.self) { [seen] _, tools in
            let _ = seen.routers.append(tools.router)
            let _ = seen.names.append(tools[\.name])
            Text("plain")
        }
        app.register(OpenDecided.self, resolver: Recorder(seen: seen))
        app.register(OpenGone.self, resolver: Gone())
        app.register(OpenDoc.self) { intent, _ in Text(intent.id) }
        app.register(OpenDecidedDoc.self, resolver: DocResolver())
    }

    func contribute(to registrar: inout Registrar) {
        registrar.plug(\.name) { "from the plugboard" }
    }
}

/// Needs `\.greeter`, which nothing in these tests plugs.
private struct NeedsGreeter: FeatureModule {
    func contribute(to registrar: inout Registrar) {
        registrar.require(\.greeter)
    }
}

private struct RegistersTwice: FeatureModule {
    func register(in app: AppRegistry) {
        app.register(OpenPlain.self) { _, _ in Text("one") }
        app.register(OpenPlain.self) { _, _ in Text("two") }
    }
}

@MainActor
struct AppRegistryToolboxTests {
    private let seen = Seen()
    private var app: AppRegistry { AppRegistry(modules: [ScreensModule(seen: seen)]) }

    // MARK: The toolbox a screen gets

    @Test func screensGetTheRouterOfTheStackTheyShowIn() {
        let app = app
        let window = RecordingRouter()
        let sheet = RecordingRouter()

        _ = app.routes.view(for: AnyRouteIntent(OpenPlain()), router: window)
        _ = app.routes.view(for: AnyRouteIntent(OpenPlain()), router: sheet)

        #expect(seen.routers.map(ObjectIdentifier.init) == [ObjectIdentifier(window), ObjectIdentifier(sheet)])
    }

    @Test func screensReadTheAppsSockets() {
        _ = app.routes.view(for: AnyRouteIntent(OpenPlain()), router: RecordingRouter())
        #expect(seen.names == ["from the plugboard"])
    }

    @Test func resolversGetTheRouterAndSocketsToo() async {
        let router = RecordingRouter()
        let resolution = await app.resolve(AnyRouteIntent(OpenDecided()), router: router)
        #expect(resolution.isView)
        #expect(seen.routers.map(ObjectIdentifier.init) == [ObjectIdentifier(router)])
        #expect(seen.names == ["from the plugboard"])
    }

    @Test func plainRegistrationsResolveToTheirScreen() async {
        let router = RecordingRouter()
        #expect(await app.resolve(AnyRouteIntent(OpenPlain()), router: router).isView)
        #expect(seen.routers.count == 1)
    }

    @Test func unavailableKeepsItsReason() async {
        let resolution = await app.resolve(AnyRouteIntent(OpenGone()), router: RecordingRouter())
        #expect(resolution.unavailableReason == "deleted")
    }

    // MARK: Windows

    @Test func windowIntentsDecodeFromTheirRoute() throws {
        let app = app
        let plain = try WindowRoute(OpenDoc(id: "a"))
        let resolved = try WindowRoute(OpenDecidedDoc(id: "b"))
        #expect(app.routes.intent(for: plain)?.as(OpenDoc.self) == OpenDoc(id: "a"))
        #expect(app.routes.intent(for: resolved)?.as(OpenDecidedDoc.self) == OpenDecidedDoc(id: "b"))
    }

    @Test func unknownWindowRoutesDontDecode() throws {
        let route = try WindowRoute(OpenDoc(id: "a"))
        #expect(AppRegistry(modules: []).routes.intent(for: route) == nil)
    }

    // MARK: Wiring mistakes

    @Test func assembleThrowsWiringMistakes() {
        #expect(throws: AssemblyError.self) {
            try AppRegistry.assemble(modules: [NeedsGreeter()])
        }
    }

    @Test func assembleReturnsTheSameWiring() throws {
        let app = try AppRegistry.assemble(modules: [ScreensModule(seen: seen)])
        #expect(app.plugboard[\.name] == "from the plugboard")
        #expect(app.canHandle(OpenDoc.self))
    }

    @Test func launchingWithAWiringMistakeStops() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run { _ = AppRegistry(modules: [NeedsGreeter()]) }
        }
    }

    @Test func registeringAnIntentTwiceStops() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run { _ = AppRegistry(modules: [RegistersTwice()]) }
        }
    }
}
