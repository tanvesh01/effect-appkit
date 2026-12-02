import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class AspectRatioTests: XCTestCase {
    func testAspectRatioMatchesStockSwiftUIThroughChangesAndClearingWithoutClipping() throws {
        // One red rectangle in a wide 60×30 frame. Each press installs the next style on the same node.
        let frame = #""width":60,"height":30"#
        let styles: [(style: String, stock: (AnyView) -> AnyView, ink: CGRect)] = [
            ("{\(frame)}", { $0 }, CGRect(x: 30, y: 65, width: 60, height: 30)),
            (#"{"aspectRatio":{"ratio":0.5,"contentMode":"fit"},\#(frame)}"#,
             { AnyView($0.aspectRatio(0.5, contentMode: .fit)) }, CGRect(x: 52.5, y: 65, width: 15, height: 30)),
            // Fill overflows the 60×30 frame vertically; nothing clips it, as in SwiftUI.
            (#"{"aspectRatio":{"ratio":0.5,"contentMode":"fill"},\#(frame)}"#,
             { AnyView($0.aspectRatio(0.5, contentMode: .fill)) }, CGRect(x: 30, y: 20, width: 60, height: 120)),
            (#"{"aspectRatio":"fit",\#(frame)}"#, { AnyView($0.scaledToFit()) }, .null),
            (#"{"aspectRatio":"fill",\#(frame)}"#, { AnyView($0.scaledToFill()) }, .null),
            (#"{"aspectRatio":{"contentMode":"fit"},\#(frame)}"#, { AnyView($0.aspectRatio(contentMode: .fit)) }, .null),
            ("{\(frame)}", { $0 }, CGRect(x: 30, y: 65, width: 60, height: 30))
        ]
        let runtime = try EffectSwiftUIRuntime(script: """
            const shape = __suCreate('rectangle', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, shape, null); __suInsert(__suRoot, next, null);
            __suSet(shape, 'fill', '{"light":"#FF0000","dark":"#FF0000"}');
            const styles = [\(styles.map { "'\($0.style)'" }.joined(separator: ", "))];
            __suSet(shape, 'style', styles.shift());
            __suListen(next, () => __suSet(shape, 'style', styles.shift()));
            """)
        defer { runtime.close() }
        let shape = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)

        for (step, item) in styles.enumerated() {
            if step > 0 { next.press() }
            XCTAssertTrue(runtime.root.children.first === shape)
            let effect = try canvas(NodeView(node: shape))
            let stock = try canvas(item.stock(AnyView(Rectangle().fill(Color(.sRGB, red: 1, green: 0, blue: 0))))
                .frame(width: 60, height: 30))
            XCTAssertEqual(effect.pixels, stock.pixels, item.style)
            // Independent of stock: the drawn rectangle's bounds, within a pixel of antialiasing.
            if !item.ink.isNull {
                for (actual, expected) in [(effect.ink.minX, item.ink.minX), (effect.ink.minY, item.ink.minY),
                                           (effect.ink.maxX, item.ink.maxX), (effect.ink.maxY, item.ink.maxY)] {
                    XCTAssertEqual(actual, expected, accuracy: 1, "\(item.style): \(effect.ink)")
                }
            }
        }
        XCTAssertNil(shape.style?.aspectRatio)
    }

    func testEditorAndStackRejectAspectRatioAndKeepTheirStyleAndNode() throws {
        // Adding or removing aspectRatio remounts the view, so an editor or container must never take it.
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const editor = __suCreate('textEditor', ''), stack = __suCreate('stack', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, editor, null); __suInsert(__suRoot, stack, null); __suInsert(__suRoot, next, null);
            __suSet(editor, 'style', '{"padding":4}'); __suSet(stack, 'style', '{"spacing":2}');
            let errors = '';
            __suListen(next, () => {
              for (const [node, style] of [[editor, '{"padding":4,"aspectRatio":"fit"}'],
                                           [stack, '{"spacing":2,"aspectRatio":{"ratio":2,"contentMode":"fill"}}']]) {
                try { __suSet(node, 'style', style); } catch (error) { errors += String(error); }
              }
              __suSet(next, 'title', errors);
            });
            """#)
        defer { runtime.close() }
        let (editor, stack, next) = (runtime.root.children[0], runtime.root.children[1], runtime.root.children[2])
        next.press()
        XCTAssertTrue(next.text.contains("textEditor") && next.text.contains("stack"), next.text)
        XCTAssertEqual(next.text.components(separatedBy: "aspectRatio requires an image or a shape").count, 3, next.text)
        XCTAssertEqual(editor.style?.padding, EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
        XCTAssertNil(editor.style?.aspectRatio)
        XCTAssertEqual(stack.style?.spacing, 2)
        XCTAssertNil(stack.style?.aspectRatio)
        XCTAssertTrue(runtime.root.children[0] === editor && runtime.root.children[1] === stack)
    }

    func testResizableSymbolKeepsItsAspectRatioLikeStockSwiftUI() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            for (const style of ['{"width":60,"height":60}', '{"aspectRatio":"fit","width":60,"height":60}']) {
              const image = __suCreate('symbolImage', ''); __suInsert(__suRoot, image, null);
              __suSet(image, 'systemName', 'rectangle.fill'); __suSet(image, 'resizable', '{}');
              __suSet(image, 'style', style); }
            """)
        defer { runtime.close() }
        let (stretched, kept) = (runtime.root.children[0], runtime.root.children[1])
        let symbol = Image(systemName: "rectangle.fill").resizable()
        let stockStretched = try canvas(symbol.frame(width: 60, height: 60))
        let stockKept = try canvas(symbol.aspectRatio(contentMode: .fit).frame(width: 60, height: 60))
        let (a, b) = (try canvas(NodeView(node: stretched)), try canvas(NodeView(node: kept)))
        XCTAssertEqual(a.pixels, stockStretched.pixels)
        XCTAssertEqual(b.pixels, stockKept.pixels)
        // Stretched fills the square frame; fit keeps the wide symbol wider than tall, centered vertically.
        XCTAssertGreaterThan(a.ink.height, 50)
        XCTAssertGreaterThan(b.ink.width, b.ink.height + 10)
        XCTAssertLessThan(b.ink.height, a.ink.height)
    }

    /// Renders the view centered in a transparent 120×160 canvas at scale 1, returning the pixels and the bounds
    /// of any drawn (nonzero alpha) pixel. The canvas is larger than any frame, so content drawn outside a frame shows.
    private func canvas(_ view: some View) throws -> (pixels: [UInt8], ink: CGRect) {
        let renderer = ImageRenderer(content: view.frame(width: 120, height: 160)
            .environment(\.colorScheme, .light).environment(\.layoutDirection, .leftToRight))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width, 120)
        XCTAssertEqual(image.height, 160)
        var pixels = [UInt8](repeating: 0, count: 120 * 160 * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 120, height: 160, bitsPerComponent: 8,
                bytesPerRow: 120 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 120, height: 160))
        }
        // A bitmap context stores the top row first.
        var ink = CGRect.null
        for y in 0..<160 { for x in 0..<120 where pixels[(y * 120 + x) * 4 + 3] > 0 {
            ink = ink.union(CGRect(x: x, y: y, width: 1, height: 1))
        } }
        return (pixels, ink)
    }
}
