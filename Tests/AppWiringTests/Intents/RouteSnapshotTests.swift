@testable import AppWiring
import Foundation
import Testing

private struct OpenNote: PersistentRouteIntent {
    static let routeID = "test.note"
    let id: Int
}

private struct OpenScratch: RouteIntent {}

private struct OpenNoteAgain: PersistentRouteIntent {
    static let routeID = "test.note"
    let id: Int
}

private struct OpenRenamed: PersistentRouteIntent {
    static let routeID = "test.renamed"
    let title: String
}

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

    @Test func restoredPathsStopAtTheFirstSnapshotThatNoLongerRestores() throws {
        let saved = try [RouteSnapshot(OpenNote(id: 1)), RouteSnapshot(OpenRenamed(title: "x")), RouteSnapshot(OpenNote(id: 2))]
        #expect(RouteSnapshot.restore(saved, using: types) == [AnyRouteIntent(OpenNote(id: 1))])
    }

    @Test func payloadsThatNoLongerDecodeDontRestore() throws {
        let renamed = try RouteSnapshot(OpenRenamed(title: "x"))
        // A saved note whose payload no longer matches `OpenNote` (its fields changed since).
        let json = #"{"routeID":"test.note","payload":"\#(renamed.payload.base64EncodedString())"}"#
        let moved = try JSONDecoder().decode(RouteSnapshot.self, from: Data(json.utf8))
        #expect(moved.restore(using: types) == nil)
    }

    @Test func savedSnapshotsAreStable() throws {
        let snapshot = try RouteSnapshot(OpenNote(id: 7))
        #expect(snapshot.routeID == "test.note")
        #expect(String(decoding: snapshot.payload, as: UTF8.self) == #"{"id":7}"#)
    }

    @Test func twoIntentsSharingARouteIDStop() async {
        await #expect(processExitsWith: .failure) {
            _ = RouteTypes([OpenNote.self, OpenNoteAgain.self])
        }
    }
}
