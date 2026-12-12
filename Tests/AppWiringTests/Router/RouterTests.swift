import Foundation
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

    @Test func fullScreenShowsAsACoverAndDismissesLikeASheet() {
        let router = Router()
        router.open(OpenSettings(), style: .fullScreen)
        #if os(macOS)
            #expect(router.sheet?.as(OpenSettings.self) == OpenSettings() && router.cover == nil)
        #else
            #expect(router.cover?.as(OpenSettings.self) == OpenSettings() && router.sheet == nil)
        #endif
        router.dismissSheet()
        #expect(router.sheet == nil && router.cover == nil)
    }

    @Test func popToGoesBackToTheNearestMatchBelowTheTop() {
        let router = Router()
        router.open(OpenProfile(userID: "1"))
        router.open(OpenSettings())
        router.open(OpenProfile(userID: "2"))
        router.open(OpenSettings())
        #expect(router.pop(to: OpenProfile.self))
        #expect(router.path.last == AnyRouteIntent(OpenProfile(userID: "2")) && router.path.count == 3)
    }

    @Test func popToNeverMatchesTheTopAndLeavesThePathWhenNothingMatches() {
        let router = Router()
        router.open(OpenProfile(userID: "1"))
        router.open(OpenSettings())
        #expect(!router.pop(to: OpenSettings.self))
        #expect(!router.pop { _ in false })
        #expect(router.path.count == 2)
    }

    @Test func dismissAllSheetsClosesEverythingAboveTheWindow() {
        let window = Router()
        window.open(OpenSettings(), style: .sheet)
        let sheet = Router(presenter: window)
        sheet.open(OpenProfile(userID: "1"), style: .sheet)
        let nested = Router(presenter: sheet)
        nested.dismissAllSheets()
        #expect(window.sheet == nil && window.cover == nil)
    }

    @Test func recordingRouterRecordsPopToAndDismissAll() {
        let router = RecordingRouter()
        router.path = [AnyRouteIntent(OpenProfile(userID: "1")), AnyRouteIntent(OpenSettings())]
        #expect(router.pop(to: OpenProfile.self))
        #expect(!router.pop(to: OpenSettings.self))
        router.dismissAllSheets()
        #expect(router.poppedTo == [AnyRouteIntent(OpenProfile(userID: "1"))])
        #expect(router.dismissAllSheetsCount == 1)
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

    @Test func popToRootAndPopOnAnEmptyPath() {
        let router = Router()
        router.pop()
        #expect(router.path.isEmpty)
        router.open(OpenProfile(userID: "1"))
        router.open(OpenProfile(userID: "2"))
        router.open(OpenSettings())
        router.popToRoot()
        #expect(router.path.isEmpty)
    }

    @Test func openPushesByDefault() {
        let router = Router()
        router.open(OpenSettings())
        #expect(router.path == [AnyRouteIntent(OpenSettings())] && router.sheet == nil)
    }

    @Test func aWindowsRouterCantDismissItself() {
        let window = Router()
        window.open(OpenSettings(), style: .sheet)
        window.dismiss()
        #expect(!window.canDismiss)
        #expect(window.sheet != nil)
    }

    @Test func aSheetRouterOutlivingItsPresenterCantDismiss() {
        var window: Router? = Router()
        let sheet = Router(presenter: window)
        window = nil
        #expect(!sheet.canDismiss)
        sheet.dismiss()
    }

    @Test func rootFallsBackToAPushWhenTheHostDeclines() {
        let router = Router()
        router.showRoot = { _ in false }
        router.open(OpenSettings(), style: .root)
        #expect(router.path == [AnyRouteIntent(OpenSettings())])
    }

    @Test func windowRoutesCarryTheIntent() throws {
        let router = Router()
        var opened: [WindowRoute] = []
        router.openWindow = { opened.append($0) }
        router.open(OpenDocument(documentID: "abc"), style: .window)
        let route = try #require(opened.first)
        #expect(try JSONDecoder().decode(OpenDocument.self, from: route.payload) == OpenDocument(documentID: "abc"))
    }

    @Test func aPlainIntentCantOpenAWindow() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run { Router().open(OpenSettings(), style: .window) }
        }
    }

    @Test func openingAWindowNeedsAHost() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run { Router().open(OpenDocument(documentID: "abc"), style: .window) }
        }
    }

    @Test func recordingRouterRecordsPushesAndDismissals() {
        let router = RecordingRouter()
        router.open(OpenSettings())
        router.open(OpenProfile(userID: "1"), style: .root)
        router.dismiss()
        router.dismiss()
        #expect(router.events.map(\.style) == [.push, .root])
        #expect(router.opened == [AnyRouteIntent(OpenSettings()), AnyRouteIntent(OpenProfile(userID: "1"))])
        #expect(router.dismissCount == 2)
    }
}
