import Foundation
import NotebookSync
import XCTest

final class TripSnapshotTests: XCTestCase {
    func testSnapshotAndStandaloneTaskShareTheWireFormat() throws {
        let first = TripSnapshot.Task(id: "a", title: "Alps \"by rail\"\nZürich", done: false)
        let second = TripSnapshot.Task(id: "b", title: "Return", done: true)
        let snapshot = TripSnapshot(title: "Out / back", tasks: [first, second], revision: 42)
        let encoder = JSONEncoder()
        let encoded = try encoder.encode(snapshot)
        let expected = Data(#"{"title":"Out / back","revision":42,"tasks":[{"id":"a","title":"Alps \"by rail\"\nZürich","done":false},{"id":"b","title":"Return","done":true}]}"#.utf8)
        func object(_ data: Data) throws -> NSDictionary {
            try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? NSDictionary)
        }
        let json = try object(encoded)
        XCTAssertEqual(json, try object(expected))
        let rows = try XCTUnwrap(json["tasks"] as? [NSDictionary])
        XCTAssertEqual(rows.first, try object(encoder.encode(first)))
        XCTAssertEqual(try JSONDecoder().decode(TripSnapshot.self, from: encoded), snapshot)
    }

    func testEmptyLegacySnapshotWritesAnEmptyArrayAndDefaultRevision() throws {
        let legacy = Data(#"{"title":"New trip","tasks":[]}"#.utf8)
        let snapshot = try JSONDecoder().decode(TripSnapshot.self, from: legacy)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? NSDictionary
        XCTAssertEqual(json, ["title": "New trip", "tasks": [], "revision": 0] as NSDictionary)
    }
}
