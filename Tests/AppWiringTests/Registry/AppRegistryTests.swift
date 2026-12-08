import AppWiring
import SwiftUI
import Testing

private struct Start: RouteIntent {}
private struct Middle: RouteIntent {}
private struct End: RouteIntent {}
private struct Loop: RouteIntent {}
private struct Unhandled: RouteIntent {}

private struct RedirectResolver<From: RouteIntent, To: RouteIntent>: RouteResolver {
    let target: To
    func resolve(_: From, tools _: Toolbox) async -> Resolution { .redirect(to: target) }
}

private struct TestModule: FeatureModule {
    func register(in app: AppRegistry) {
        app.register(Start.self, resolver: RedirectResolver<Start, Middle>(target: Middle()))
        app.register(Middle.self, resolver: RedirectResolver<Middle, End>(target: End()))
        app.register(End.self) { _, _ in Text("End") }
        app.register(Loop.self, resolver: RedirectResolver<Loop, Loop>(target: Loop()))
    }
}

@MainActor
struct AppRegistryTests {
    let app = AppRegistry(modules: [TestModule()])
    let router = RecordingRouter()

    @Test func followsRedirectChainToAView() async {
        let resolution = await app.resolve(AnyRouteIntent(Start()), router: router)
        #expect(resolution.isView)
    }

    @Test func redirectLoopsBecomeUnavailable() async {
        let resolution = await app.resolve(AnyRouteIntent(Loop()), router: router)
        #expect(resolution.unavailableReason?.contains("Too many redirects") == true)
    }

    @Test func unhandledIntentIsUnavailable() async {
        let resolution = await app.resolve(AnyRouteIntent(Unhandled()), router: router)
        #expect(resolution.unavailableReason != nil)
        #expect(!app.canHandle(Unhandled.self))
    }

    @Test func registersIntoTheViewRegistry() {
        #expect(app.canHandle(Start.self))
        #expect(app.routes.canHandle(AnyRouteIntent(Start())))
        #expect(app.routes.canHandle(AnyRouteIntent(End())))
    }
}
