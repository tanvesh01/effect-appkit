import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class SymbolLabelTests: XCTestCase {
    func testStockStylesOverrideThenRestoreInheritedTitleOnly() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const n = __suCreate('symbolLabel', 'Inbox'); __suSet(n, 'systemImage', 'tray'); __suInsert(__suRoot, n, null);
            const next = __suCreate('button', 'Next'); __suInsert(__suRoot, next, null);
            const styles = ['iconOnly','titleAndIcon','automatic','titleOnly',''];
            __suListen(next, () => __suSet(n, 'labelStyle', styles.shift()));
            """)
        defer { runtime.close() }
        func pixels(_ view: some View) throws -> Data {
            let content = view.labelStyle(.titleOnly).frame(width: 150, height: 50).background(.white)
            return try XCTUnwrap(ImageRenderer(content: content).cgImage?.dataProvider?.data) as Data
        }
        let stock = Label("Inbox", systemImage: "tray")
        let icon = try pixels(stock.labelStyle(.iconOnly)), both = try pixels(stock.labelStyle(.titleAndIcon)), title = try pixels(stock)
        XCTAssertEqual(Set([icon, both, title]).count, 3)
        for expected in [icon, both, try pixels(stock.labelStyle(.automatic)), title, title] {
            runtime.root.children[1].press()
            XCTAssertEqual(try pixels(NodeView(node: runtime.root.children[0])), expected)
        }
    }

    func testBridgeRejectsInvalidSymbolLabelWrites() throws {
        let cases = [
            ("value", "Inbox"), ("checked", "true"), ("focused", "true"), ("style", #"{"tint":"accent"}"#)
        ]
        for (key, value) in cases {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
                __suSet(__suCreate('symbolLabel', ''), '\(key)', '\(value)');
                """), "\(key)=\(value)")
        }
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suListen(__suCreate('symbolLabel', ''), () => {});"))
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
            __suInsert(__suCreate('symbolLabel', ''), __suCreate('text', 'Inbox'), null);
            """))
        // The plain label keeps its text-only properties.
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('label', ''), 'systemImage', 'folder');"))
    }

    func testOneNodeFollowsTitleSymbolAndTextStyleWrites() throws {
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const label = __suCreate('symbolLabel', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, label, null); __suInsert(__suRoot, next, null);
            __suSet(label, 'title', 'Inbox'); __suSet(label, 'systemImage', 'tray');
            __suSet(label, 'style', '{"textStyle":"headline","foreground":"secondary"}');
            const steps = [[['title', 'Archive'], ['systemImage', 'archivebox.fill'], ['style', '']], [['systemImage', '']]];
            __suListen(next, () => { for (const [key, value] of steps.shift()) __suSet(label, key, value); });
            """#)
        defer { runtime.close() }
        let label = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        XCTAssertEqual(label.kind, "symbolLabel")
        XCTAssertEqual(label.text, "Inbox")
        XCTAssertEqual(label.systemImage, "tray")
        XCTAssertNotNil(label.style?.font)
        XCTAssertNotNil(label.style?.foreground)
        next.press()
        XCTAssertEqual(label.text, "Archive")
        XCTAssertEqual(label.systemImage, "archivebox.fill")
        XCTAssertNil(label.style)
        next.press()
        XCTAssertEqual(label.systemImage, "")
        XCTAssertTrue(runtime.root.children.first === label)
        XCTAssertNotNil(ImageRenderer(content: NodeView(node: label)).cgImage)
    }
}
