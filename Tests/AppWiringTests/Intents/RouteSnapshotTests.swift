@testable import AppWiring
import Foundation
import Testing

private struct OpenNote: PersistentRouteIntent {
    static let routeID = "test.note"
    let id: Int
}

private struct OpenScratch: RouteIntent {}

struct RouteSnapshotTests {
    private let types = RouteTypes([OpenNote.self, OpenScratch.self])

    @Test func roundTripsAPersistentIntent() throws {
        let snapshot = try #require(RouteSnapshot(AnyRouteIntent(OpenNote(id: 7))))
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(RouteSnapshot.self, from: data)
        #expect(decoded.restore(using: types) == AnyRouteIntent(OpenNote(id: 7)))
    }

    @Test func plainIntentsCantBeSaved() {
        #expect(RouteSnapshot(AnyRouteIntent(OpenScratch())) == nil)
    }

    @Test func pathsStopAtTheFirstScreenThatCantBeSaved() {
        let path = [AnyRouteIntent(OpenNote(id: 1)), AnyRouteIntent(OpenScratch()), AnyRouteIntent(OpenNote(id: 2))]
        let saved = RouteSnapshot.path(path)
        #expect(RouteSnapshot.restore(saved, using: types) == [AnyRouteIntent(OpenNote(id: 1))])
    }

    @Test func unknownRouteIDsDontRestore() throws {
        let snapshot = try RouteSnapshot(OpenNote(id: 1))
        #expect(snapshot.restore(using: RouteTypes([])) == nil)
    }
}
