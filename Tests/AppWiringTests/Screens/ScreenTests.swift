import AppWiring
import SwiftUI
import Testing

private struct OpenPlain: RouteIntent {}
private struct OpenDecided: RouteIntent {}
private struct OpenGone: RouteIntent {}
private struct OpenStart: RouteIntent {}
private struct OpenLoop: RouteIntent {}
private struct OpenUnhandled: RouteIntent {}
private struct OpenDoc: WindowRouteIntent {
    static let routeID = "test.doc"
    let id: String
}

/// What screens were handed.
@MainActor
private final class Seen {
    static var routers: [ObjectIdentifier] = []
    static var names: [String] = []
}

private struct Screens: TestFeature {
    let name = Need(\.name)
    var wiring: @MainActor (Wiring<Self>) -> Void = { app in
        app.provide(\.name) { _ in "from the board" }
        app.screen(OpenPlain.self) { _, tools, router in
            let _ = Seen.routers.append(ObjectIdentifier(router))
            let _ = Seen.names.append(tools.name)
            Text("plain")
        }
        app.screen(OpenDecided.self) { _, tools, router async in
            Seen.routers.append(ObjectIdentifier(router))
            Seen.names.append(tools.name)
            return .show(Text("decided"))
        }
        app.screen(OpenGone.self) { _, _, _ async in .unavailable("deleted") }
        app.screen(OpenStart.self) { _, _, _ async in .redirect(to: OpenPlain()) }
        app.screen(OpenLoop.self) { _, _, _ async in .redirect(to: OpenLoop()) }
        app.screen(OpenDoc.self) { intent, _, _ in Text(intent.id) }
    }
}

@MainActor
@Suite(.serialized)
struct ScreenTests {
    private let board: Plugboard

    init() throws {
        Seen.routers = []
        Seen.names = []
        board = try Plugboard.assemble([Screens()])
    }

    @Test func screensGetTheirToolboxAndTheRouterTheyShowIn() {
        let window = RecordingRouter()
        let sheet = RecordingRouter()
        _ = board.view(for: AnyRouteIntent(OpenPlain()), router: window)
        _ = board.view(for: AnyRouteIntent(OpenPlain()), router: sheet)
        #expect(Seen.routers == [ObjectIdentifier(window), ObjectIdentifier(sheet)])
        #expect(Seen.names == ["from the board", "from the board"])
    }

    @Test func decidingScreensGetThemToo() async {
        let router = RecordingRouter()
        #expect(await board.resolve(AnyRouteIntent(OpenDecided()), router: router).isView)
        #expect(Seen.routers == [ObjectIdentifier(router)])
        #expect(Seen.names == ["from the board"])
    }

    @Test func redirectsAreFollowed() async {
        #expect(await board.resolve(AnyRouteIntent(OpenStart()), router: RecordingRouter()).isView)
    }

    @Test func redirectLoopsBecomeUnavailable() async {
        let resolution = await board.resolve(AnyRouteIntent(OpenLoop()), router: RecordingRouter())
        #expect(resolution.unavailableReason?.contains("Too many redirects") == true)
    }

    @Test func unavailableKeepsItsReason() async {
        #expect(await board.resolve(AnyRouteIntent(OpenGone()), router: RecordingRouter()).unavailableReason == "deleted")
    }

    @Test func unhandledIntents() async {
        #expect(!board.canOpen(AnyRouteIntent(OpenUnhandled())))
        #expect(board.canOpen(OpenDoc.self))
        #expect(await board.resolve(AnyRouteIntent(OpenUnhandled()), router: RecordingRouter()).unavailableReason != nil)
    }

    @Test func windowIntentsDecodeFromTheirRoute() throws {
        let route = try WindowRoute(OpenDoc(id: "a"))
        #expect(board.intent(for: route)?.as(OpenDoc.self) == OpenDoc(id: "a"))
        #expect(try Plugboard.assemble([]).intent(for: route) == nil)
    }

    @Test func twoScreensForOneIntentFail() {
        let other = Plain<Alpha> { $0.screen(OpenPlain.self) { _, _, _ in Text("again") } }
        #expect(kinds([Screens(), other]) == [.duplicateScreen(intent: "OpenPlain")])
    }
}
