import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class FormTests: XCTestCase {
    // Only a real Form consumes this environment style. Fixed padding makes a stack fallback measurable.
    private struct MeasuredFormStyle: FormStyle {
        func makeBody(configuration: Configuration) -> some View {
            VStack(alignment: .leading, spacing: 13) { configuration.content }.padding(17)
        }
    }

    func testInheritsFormStyleAndLaysOutUpdatedChildrenLikeStockForm() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const form = __suCreate('form', ''), text = __suCreate('text', 'A'), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, form, null); __suInsert(form, __suCreate('text', 'Heading'), null);
            __suInsert(form, text, null); __suInsert(__suRoot, next, null);
            __suListen(next, () => __suSet(text, 'value', 'A much wider second row'));
            """)
        defer { runtime.close() }
        let form = try XCTUnwrap(runtime.root.children.first), next = try XCTUnwrap(runtime.root.children.last)
        func size(_ view: some View) throws -> CGSize {
            let image = try XCTUnwrap(ImageRenderer(content: view.formStyle(MeasuredFormStyle()).fixedSize()).cgImage)
            return CGSize(width: image.width, height: image.height)
        }
        var previous: CGSize?
        for text in ["A", "A much wider second row"] {
            if previous != nil { next.press() }
            let actual = try size(NodeView(node: form))
            XCTAssertEqual(actual, try size(Form { Text(verbatim: "Heading"); Text(verbatim: text) }))
            if let previous { XCTAssertGreaterThan(actual.width, previous.width) }
            previous = actual
        }
    }
}
