@testable import AppWiring
import SwiftUI
import Testing

private struct OpenProfile: RouteIntent { let userID: String }
private struct OpenSettings: RouteIntent {}
private struct OpenDocument: WindowRouteIntent {
    static let routeID = "document"
    let documentID: String
}

@MainActor
@Suite struct RouteRegistryTests {
    @Test func resolvesByType() {
        let registry = RouteRegistry()
        registry.register(OpenProfile.self) { intent, _ in Text(intent.userID) }
        #expect(registry.canHandle(AnyRouteIntent(OpenProfile(userID: "1"))))
        #expect(!registry.canHandle(AnyRouteIntent(OpenSettings())))
    }

    @Test func windowRouteRoundTrips() throws {
        let registry = RouteRegistry()
        registry.register(OpenDocument.self) { intent, _ in Text(intent.documentID) }
        let route = try WindowRoute(OpenDocument(documentID: "abc"))
        #expect(registry.intent(for: route)?.as(OpenDocument.self) == OpenDocument(documentID: "abc"))
    }
}
