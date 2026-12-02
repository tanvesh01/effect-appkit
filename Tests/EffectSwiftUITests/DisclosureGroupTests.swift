import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class DisclosureGroupTests: XCTestCase {
    func testStockDisclosureSizeAndModelOwnedExpansion() throws {
        let title = "**Details** %@", body = "A substantially wider child row"
        let runtime = try EffectSwiftUIRuntime(script: """
            const group = __suCreate('disclosureGroup', ''), child = __suCreate('text', '\(body)');
            __suSet(group, 'title', '\(title)'); __suInsert(group, child, null); __suInsert(__suRoot, group, null);
            let requests = 0;
            __suListen(group, proposed => {
                if (++requests > 1) __suSet(group, 'isExpanded', String(proposed));
            });
            """)
        defer { runtime.close() }
        let group = try XCTUnwrap(runtime.root.children.first), child = try XCTUnwrap(group.children.first)
        func size(_ view: some View) throws -> CGSize {
            let image = try XCTUnwrap(ImageRenderer(content: view.fixedSize()).cgImage)
            return CGSize(width: image.width, height: image.height)
        }
        let collapsed = try size(DisclosureGroup(title, isExpanded: .constant(false)) { Text(verbatim: body) })
        let expanded = try size(DisclosureGroup(title, isExpanded: .constant(true)) { Text(verbatim: body) })
        XCTAssertGreaterThan(expanded.height, collapsed.height)
        XCTAssertEqual(try size(NodeView(node: group)), collapsed)
        for (proposal, accepted) in [(true, false), (true, true), (false, false), (true, true)] {
            group.requestExpansion(proposal)
            XCTAssertEqual(group.isExpanded, accepted)
            XCTAssertEqual(try size(NodeView(node: group)), accepted ? expanded : collapsed)
            XCTAssertTrue(group.children.first === child)
        }
    }
}
