import XCTest
@testable import EffectSnapshotUI

final class VectorDrawingTests: XCTestCase {
    private func drawing(_ layers: String) throws -> VectorDrawingProps {
        try JSONDecoder().decode(VectorDrawingProps.self, from: Data("""
            {"size":24,"phase":1.09,"layers":[\(layers)]}
            """.utf8))
    }

    func testTrackClampsBeforeAndAfterTheIntervalAndInterpolatesInside() throws {
        let mark = try drawing(#"{"shape":"ellipse","color":"blue","radius":{"start":1,"end":1.5,"from":0.25,"to":0.5,"easeOut":true}}"#)
        let radius = try XCTUnwrap(mark.layers.first?.radius)
        XCTAssertEqual(radius.at(0.5), 0.25)
        XCTAssertEqual(radius.at(1.25), 0.4375)
        XCTAssertEqual(radius.at(2), 0.5)
    }

    func testNativeRegistrationCannotBypassDrawingBounds() {
        let ellipse = #"{"shape":"ellipse","color":"blue","radius":0.5}"#
        for invalid in [Array(repeating: ellipse, count: 33).joined(separator: ","),
                        #"{"shape":"sector","color":"blue","radius":0.8,"turns":1}"#,
                        #"{"shape":"polyline","color":"white","points":[{"x":2,"y":1},{"x":1,"y":1}]}"#,
                        #"{"shape":"ellipse","color":"blue","radius":{"start":1,"end":1,"from":0,"to":0.5}}"#] {
            XCTAssertThrowsError(try drawing(invalid))
        }
    }
}
