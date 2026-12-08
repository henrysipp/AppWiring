@testable import AppWiring
import Testing

private struct OpenProfile: RouteIntent { let userID: String }
private struct OpenSettings: RouteIntent {}
private struct OpenDocument: WindowRouteIntent {
    static let routeID = "document"
    let documentID: String
}

@MainActor
@Suite struct RouterTests {
    @Test func pushAndSheet() {
        let router = Router()
        router.open(OpenProfile(userID: "1"))
        router.open(OpenSettings(), style: .sheet)
        #expect(router.path == [AnyRouteIntent(OpenProfile(userID: "1"))])
        #expect(router.sheet?.as(OpenSettings.self) == OpenSettings())
        router.pop()
        router.dismissSheet()
        #expect(router.path.isEmpty && router.sheet == nil)
    }

    @Test func sheetRouterDismissesItself() {
        let window = Router()
        window.open(OpenSettings(), style: .sheet)
        let sheet = Router(presenter: window)
        sheet.open(OpenProfile(userID: "1"))
        #expect(sheet.canDismiss && !window.canDismiss)
        sheet.dismiss()
        #expect(window.sheet == nil)
    }

    @Test func rootGoesToTheHostOrFallsBackToAPush() {
        let router = Router()
        router.open(OpenSettings(), style: .root)
        #expect(router.path == [AnyRouteIntent(OpenSettings())])

        let hosted = Router()
        var shown: [AnyRouteIntent] = []
        hosted.showRoot = { shown.append($0); return true }
        hosted.open(OpenSettings(), style: .root)
        #expect(shown == [AnyRouteIntent(OpenSettings())] && hosted.path.isEmpty)
    }

    @Test func opensWindow() {
        let router = Router()
        var opened: [WindowRoute] = []
        router.openWindow = { opened.append($0) }
        router.open(OpenDocument(documentID: "abc"), style: .window)
        #expect(opened.map(\.routeID) == ["document"] && router.path.isEmpty)
    }

    @Test func recordingRouter() {
        let router = RecordingRouter()
        router.open(OpenProfile(userID: "42"), style: .sheet)
        #expect(router.events == [.init(intent: AnyRouteIntent(OpenProfile(userID: "42")), style: .sheet)])
    }
}
