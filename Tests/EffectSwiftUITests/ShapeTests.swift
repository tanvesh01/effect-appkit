import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class ShapeTests: XCTestCase {
    private let shapes = ["rectangle", "roundedRectangle", "capsule", "circle", "ellipse"]

    func testBridgeValidatesShapeFillAndCornerRadius() throws {
        var cases: [(kind: String, key: String, value: String, field: String)] = []
        for kind in shapes {
            for fill in [#""red""#, #""foreground""#, "red", "null", "1", #"["accent"]"#, ##"{"light":"#FF0000"}"##,
                         ##"{"light":"#FF0000","dark":null}"##, ##"{"light":"red","dark":"#00FF00"}"##,
                         ##"{"light":"#FF0000","dark":"#00FF00","typo":1}"##] {
                cases.append((kind, "fill", fill, "fill"))
            }
            for key in ["title", "value", "accessibilityHint", "accessibilityLabel", "focused", "checked", "props"] {
                cases.append((kind, key, "", key))
            }
            for stroke in [#""accent""#, "null", #"{"color":"accent"}"#, #"{"lineWidth":1}"#, #"{"color":"accent","lineWidth":0}"#,
                           #"{"color":"accent","lineWidth":-1}"#, #"{"color":"accent","lineWidth":1e999}"#,
                           #"{"color":"accent","lineWidth":"1"}"#, #"{"color":"red","lineWidth":1}"#,
                           #"{"color":null,"lineWidth":1}"#, #"{"color":"accent","width":1}"#,
                           #"{"color":"accent","lineWidth":1,"dash":[-2]}"#, ##"{"color":{"light":"#FF0000"},"lineWidth":1}"##,
                           ##"{"color":{"light":"#FF0000","dark":"#00FF00","typo":1},"lineWidth":1}"##] {
                cases.append((kind, "stroke", stroke, "stroke"))
            }
            if kind != "roundedRectangle" {
                cases.append((kind, "cornerRadius", "8", "cornerRadius"))
                cases.append((kind, "cornerSize", #"{"width":1,"height":1}"#, "cornerSize"))
            }
            for style in kind == "roundedRectangle" || kind == "capsule" ? ["round", "Circular", " continuous", ".circular", "null", "0"] : ["circular"] {
                cases.append((kind, "cornerStyle", style, "cornerStyle"))
            }
            cases.append((kind, "style", #"{"foreground":"accent"}"#, "foreground"))
        }
        for size in ["8", "null", "[30,10]", #"{"width":30}"#, #"{"width":-1,"height":10}"#, #"{"width":"30","height":10}"#,
                     #"{"width":null,"height":10}"#, #"{"width":1e999,"height":10}"#, #"{"width":30,"height":10,"depth":1}"#] {
            cases.append(("roundedRectangle", "cornerSize", size, "cornerSize"))
        }
        for radius in ["-1", "nan", "inf", "-inf", "", "8px", "8 pt"] {
            cases.append(("roundedRectangle", "cornerRadius", radius, "corner radius"))
        }
        // `fill` is a shape prop, not a box style alias, on every other element.
        cases.append(("label", "fill", #""accent""#, "fill"))
        cases.append(("stack", "stroke", #"{"color":"accent","lineWidth":1}"#, "stroke"))
        for (kind, key, value, field) in cases {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
                __suSet(__suCreate('\(kind)', ''), '\(key)', '\(value)');
                """), "\(kind) \(key)=\(value)") { error in
                XCTAssertTrue(error.localizedDescription.contains(field), error.localizedDescription)
            }
        }
        for kind in shapes {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suListen(__suCreate('\(kind)', ''), () => {});"), kind)
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
                __suInsert(__suCreate('\(kind)', ''), __suCreate('text', 'x'), null);
                """), kind)
        }

        // Valid writes of the same keys: the shape keeps its own fill apart from style.fill.
        let runtime = try EffectSwiftUIRuntime(script: shapes.map { kind in
            ##"""
            { const shape = __suCreate('\##(kind)', ''); __suInsert(__suRoot, shape, null);
              __suSet(shape, 'fill', '{"light":"#FF0000","dark":"#00FF00"}'); __suSet(shape, 'fill', '"accent"');
              __suSet(shape, 'style', '{"fill":"secondary","padding":2}');
              __suSet(shape, 'stroke', '{"color":"primary","lineWidth":0.5}');
              if ('\##(kind)' === 'roundedRectangle') { __suSet(shape, 'cornerRadius', '-0'); __suSet(shape, 'cornerRadius', '6.5'); } }
            """##
        }.joined(separator: "\n"))
        defer { runtime.close() }
        XCTAssertEqual(runtime.root.children.map(\.kind), shapes)
        for shape in runtime.root.children {
            XCTAssertEqual(shape.shapeFill, .accentColor, shape.kind)
            XCTAssertEqual(shape.style?.fill, .secondary, shape.kind)
            XCTAssertEqual(shape.shapeStroke?.color, .primary, shape.kind)
            XCTAssertEqual(shape.shapeStroke?.style.lineWidth, 0.5, shape.kind)
            XCTAssertEqual(shape.cornerRadius, shape.kind == "roundedRectangle" ? 6.5 : 0, shape.kind)
        }
    }

    func testEachStockShapeDrawsItsOwnGeometry() throws {
        // 120 x 40 frames. Each probe pixel (x, y from the top-left) lies wholly inside or wholly outside
        // every shape, so no antialiased coverage is involved: center, corner, inside an 8pt corner arc,
        // left of the circle, and the top row of the capsule's straight run, above the ellipse. RoundedRectangle
        // and Capsule default to .continuous corners, whose curves can start up to about 1.53 radii from a corner.
        let probes = [(60, 20), (0, 0), (3, 5), (10, 20), (34, 0)]
        let expected: [String: [Bool]] = [
            "rectangle": [true, true, true, true, true],
            "roundedRectangle": [true, false, true, true, true],
            "capsule": [true, false, false, true, true],
            "circle": [true, false, false, false, false],
            "ellipse": [true, false, false, true, false]
        ]
        let runtime = try EffectSwiftUIRuntime(script: shapes.map { kind in
            ##"""
            { const shape = __suCreate('\##(kind)', ''); __suInsert(__suRoot, shape, null);
              __suSet(shape, 'style', '{"width":120,"height":40}');
              __suSet(shape, 'fill', '{"light":"#FF0000","dark":"#FF0000"}');
              if ('\##(kind)' === 'roundedRectangle') {
                __suSet(shape, 'cornerRadius', '8');
                const square = __suCreate('button', 'Square'); __suInsert(__suRoot, square, null);
                __suListen(square, () => __suSet(shape, 'cornerRadius', '0'));
              } }
            """##
        }.joined(separator: "\n"))
        defer { runtime.close() }
        func coverage(_ node: NativeNode) throws -> [Bool] {
            let image = try XCTUnwrap(ImageRenderer(content: NodeView(node: node)).cgImage)
            XCTAssertEqual(image.width, 120, node.kind)
            XCTAssertEqual(image.height, 40, node.kind)
            return try probes.map { x, y in
                let rgba = try pixel(in: image, x: x, y: y)
                XCTAssertTrue(rgba == [255, 0, 0, 255] || rgba == [0, 0, 0, 0], "\(node.kind) (\(x), \(y)): \(rgba)")
                return rgba[3] == 255
            }
        }
        let nodes = runtime.root.children.filter { $0.kind != "button" }
        XCTAssertEqual(nodes.map(\.kind), shapes)
        for node in nodes {
            XCTAssertEqual(try coverage(node), expected[node.kind], node.kind)
        }
        // The same node redraws when only its radius changes.
        let rounded = nodes[1]
        try XCTUnwrap(runtime.root.children.first { $0.kind == "button" }).press()
        XCTAssertEqual(rounded.cornerRadius, 0)
        XCTAssertEqual(try coverage(rounded), expected["rectangle"])
    }

    func testFillInheritsForegroundUntilSetAndStaysInsideTheBoxBackground() throws {
        let runtime = try EffectSwiftUIRuntime(script: ##"""
            const dot = __suCreate('circle', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, dot, null); __suInsert(__suRoot, next, null);
            __suSet(dot, 'style', '{"width":40,"height":40,"padding":4,"fill":{"light":"#0000FF","dark":"#0000FF"}}');
            const fills = ['{"light":"#FF0000","dark":"#00FFFF"}', ''];
            __suListen(next, () => __suSet(dot, 'fill', fills.shift()));
            """##)
        defer { runtime.close() }
        let dot = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        let yellow = Color(.sRGB, red: 1, green: 1, blue: 0)
        // Box corner (style.fill), padding (style.fill) and circle center (shape fill).
        func paint(_ scheme: ColorScheme) throws -> [[UInt8]] {
            let renderer = ImageRenderer(content: NodeView(node: dot).foregroundStyle(yellow).environment(\.colorScheme, scheme))
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width, 40)
            return try [(0, 0), (1, 20), (20, 20)].map { try pixel(in: image, x: $0.0, y: $0.1) }
        }
        let blue: [UInt8] = [0, 0, 255, 255]
        for scheme in [ColorScheme.light, .dark] {
            XCTAssertEqual(try paint(scheme), [blue, blue, [255, 255, 0, 255]], "inherited, \(scheme)")
        }
        next.press()
        XCTAssertEqual(try paint(.light), [blue, blue, [255, 0, 0, 255]])
        XCTAssertEqual(try paint(.dark), [blue, blue, [0, 255, 255, 255]])
        next.press()
        XCTAssertNil(dot.shapeFill)
        XCTAssertEqual(try paint(.light), [blue, blue, [255, 255, 0, 255]])
        XCTAssertTrue(runtime.root.children.first === dot)
    }

    func testStrokeIsCenteredOnTheShapePathUnlikeTheInsetStyleBorder() throws {
        // A 40 x 24 rectangle at (8, 8) in a 56 x 40 box. style.border is an inset strokeBorder of the box: x 0..<4.
        // Shape.stroke(_:lineWidth: 8) is centered on the shape's edge at x = 8: x 4..<12, half of it in the padding.
        let runtime = try EffectSwiftUIRuntime(script: ##"""
            const box = __suCreate('rectangle', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, box, null); __suInsert(__suRoot, next, null);
            __suSet(box, 'style', '{"width":56,"height":40,"padding":8,"border":{"color":{"light":"#0000FF","dark":"#0000FF"},"width":4}}');
            __suSet(box, 'stroke', '{"color":{"light":"#FF0000","dark":"#FF0000"},"lineWidth":8}');
            __suListen(next, () => __suSet(box, 'stroke', ''));
            """##)
        defer { runtime.close() }
        let box = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        let yellow = Color(.sRGB, red: 1, green: 1, blue: 0)
        // Middle row left to right: border, outer half of the stroke, inner half, unfilled interior, center;
        // then down the middle column: border, outer half of the stroke, interior.
        let probes = [(1, 20), (5, 20), (10, 20), (13, 20), (28, 20), (28, 1), (28, 5), (28, 13)]
        func paint() throws -> [[UInt8]] {
            let image = try XCTUnwrap(ImageRenderer(content: NodeView(node: box).foregroundStyle(yellow)).cgImage)
            XCTAssertEqual(image.width, 56)
            XCTAssertEqual(image.height, 40)
            return try probes.map { try pixel(in: image, x: $0.0, y: $0.1) }
        }
        let (blue, red, clear, fill): ([UInt8], [UInt8], [UInt8], [UInt8]) =
            ([0, 0, 255, 255], [255, 0, 0, 255], [0, 0, 0, 0], [255, 255, 0, 255])
        // A stroke without a fill draws no fill, as Shape.stroke(_:lineWidth:) does.
        XCTAssertEqual(try paint(), [blue, red, red, clear, clear, blue, red, clear])
        next.press()
        XCTAssertNil(box.shapeStroke)
        // Without the stroke the shape is filled with the inherited foreground again; the padding stays clear.
        XCTAssertEqual(try paint(), [blue, clear, fill, fill, fill, blue, clear, fill])
        XCTAssertTrue(runtime.root.children.first === box)
    }

    func testInsideBorderMatchesStockOnEveryShapeAndClears() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const forms = ['rectangle','roundedRectangle','capsule','circle','ellipse'].map(kind => {
              const n = __suCreate(kind, ''); __suInsert(__suRoot, n, null);
              if (kind === 'roundedRectangle') {
                __suSet(n, 'cornerSize', '{"width":17,"height":6}'); __suSet(n, 'cornerRadius', '2');
              }
              __suSet(n, 'strokeBorder', '{"color":"primary","lineWidth":6,"lineCap":"round","lineJoin":"bevel","dash":[9,5],"dashPhase":-2}');
              return n;
            });
            const next = __suCreate('button', 'Clear'); __suInsert(__suRoot, next, null);
            __suListen(next, () => forms.forEach(n => __suSet(n, 'strokeBorder', '')));
            """)
        defer { runtime.close() }
        let style = StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .bevel, dash: [9, 5], dashPhase: -2)
        func pixels(_ view: some View) throws -> [UInt8] {
            try rgba(XCTUnwrap(ImageRenderer(content: view.frame(width: 84, height: 46).padding(8)).cgImage))
        }
        func check(_ index: Int, _ shape: some InsettableShape, cleared: Bool) throws {
            let actual = try pixels(NodeView(node: runtime.root.children[index]))
            let expected = cleared ? try pixels(shape.fill(.foreground)) : try pixels(shape.strokeBorder(.primary, style: style))
            XCTAssertEqual(differing(actual, expected), 0, shapes[index])
        }
        for cleared in [false, true] {
            if cleared { runtime.root.children.last?.press() }
            try check(0, Rectangle(), cleared: cleared)
            try check(1, RoundedRectangle(cornerSize: CGSize(width: 17, height: 6)), cleared: cleared)
            try check(2, Capsule(), cleared: cleared)
            try check(3, Circle(), cleared: cleared)
            try check(4, Ellipse(), cleared: cleared)
        }
    }

    func testExplicitFillIsDrawnUnderAnAdaptiveStroke() throws {
        // A 40 x 40 circle, radius 20, stroked 4 wide on its edge: radii 18 to 22, of which 18 to 20 lie in the frame.
        let runtime = try EffectSwiftUIRuntime(script: ##"""
            const dot = __suCreate('circle', ''); __suInsert(__suRoot, dot, null);
            __suSet(dot, 'style', '{"width":40,"height":40}');
            __suSet(dot, 'fill', '{"light":"#FF0000","dark":"#FF0000"}');
            __suSet(dot, 'stroke', '{"color":{"light":"#00FF00","dark":"#00FFFF"},"lineWidth":4}');
            """##)
        defer { runtime.close() }
        let dot = try XCTUnwrap(runtime.root.children.first)
        // Center, inside the stroke's inner half, just inside it, and the frame corner.
        let probes = [(20, 20), (20, 1), (20, 4), (1, 1)]
        for (scheme, ring) in [(ColorScheme.light, [UInt8]([0, 255, 0, 255])), (.dark, [0, 255, 255, 255])] {
            let image = try XCTUnwrap(ImageRenderer(content: NodeView(node: dot).environment(\.colorScheme, scheme)).cgImage)
            XCTAssertEqual(try probes.map { try pixel(in: image, x: $0.0, y: $0.1) },
                           [[255, 0, 0, 255], ring, [255, 0, 0, 255], [0, 0, 0, 0]], "\(scheme)")
        }
    }

    func testCornerStyleMatchesStockShapesAndClearsToTheDefaultOnLiveAndFreshNodes() throws {
        // r = 24 leaves room for a continuous curve (about 1.53 r) on each 80pt side.
        try checkCornerStyles(kind: "roundedRectangle", width: 80, height: 80) { style in
            style.map { AnyShape(RoundedRectangle(cornerRadius: 24, style: $0)) } ?? AnyShape(RoundedRectangle(cornerRadius: 24))
        }
        try checkCornerStyles(kind: "capsule", width: 120, height: 40) { style in
            style.map { AnyShape(Capsule(style: $0)) } ?? AnyShape(Capsule())
        }
    }

    /// The live node is written circular, continuous, then cleared with "". Each step also builds a fresh node from
    /// only the writes a history drawing replays, where an unset style is not written. Both must render as the stock
    /// SwiftUI shape: the initializer without `style:` when unset, so the SDK default is kept rather than assumed.
    private func checkCornerStyles(kind: String, width: Int, height: Int, stock: (RoundedCornerStyle?) -> AnyShape) throws {
        let runtime = try EffectSwiftUIRuntime(script: ##"""
            const make = style => {
              const shape = __suCreate('\##(kind)', '');
              __suSet(shape, 'style', '{"width":\##(width),"height":\##(height)}');
              __suSet(shape, 'fill', '{"light":"#FF0000","dark":"#FF0000"}');
              if ('\##(kind)' === 'roundedRectangle') __suSet(shape, 'cornerRadius', '24');
              if (style) __suSet(shape, 'cornerStyle', style);
              return shape;
            };
            const live = make(''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, live, null); __suInsert(__suRoot, next, null);
            let drawing = make(''); __suInsert(__suRoot, drawing, next);
            const steps = ['circular', 'continuous', ''];
            __suListen(next, () => {
              const style = steps.shift();
              __suSet(live, 'cornerStyle', style);
              __suRemove(drawing); drawing = make(style); __suInsert(__suRoot, drawing, next);
            });
            """##)
        defer { runtime.close() }
        let live = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        let red = Color(.sRGB, red: 1, green: 0, blue: 0)
        func render(_ view: some View) throws -> [UInt8] {
            let image = try XCTUnwrap(ImageRenderer(content: view).cgImage)
            XCTAssertEqual(image.width, width, kind)
            XCTAssertEqual(image.height, height, kind)
            return try rgba(image)
        }
        let reference = try [nil, RoundedCornerStyle.circular, .continuous].map {
            try render(stock($0).fill(red).frame(width: CGFloat(width), height: CGFloat(height)))
        }
        if kind == "roundedRectangle" {
            // Otherwise the comparisons below could not tell the styles apart.
            XCTAssertGreaterThan(differing(reference[1], reference[2]), 0, "circular and continuous render alike")
        }
        let steps: [(style: RoundedCornerStyle?, reference: Int)] = [(nil, 0), (.circular, 1), (.continuous, 2), (nil, 0)]
        for (step, expected) in steps.enumerated() {
            if step > 0 { next.press() }
            let drawing = runtime.root.children[1]
            XCTAssertTrue(runtime.root.children.first === live)
            XCTAssertFalse(drawing === live)
            XCTAssertEqual(live.cornerStyle, expected.style, "\(kind) step \(step)")
            XCTAssertEqual(drawing.cornerStyle, expected.style, "\(kind) step \(step)")
            for (name, node) in [("live", live), ("drawing", drawing)] {
                XCTAssertEqual(differing(try render(NodeView(node: node)), reference[expected.reference]), 0, "\(kind) \(name) step \(step)")
            }
        }
    }

    func testCornerSizeTakesPrecedenceOverCornerRadiusInAnyWriteOrder() throws {
        // Each step's writes go to the live node in the order listed. A fresh node is then built from only the
        // final props, as a history drawing replays them: the radius always, and cornerSize only when set.
        let runtime = try EffectSwiftUIRuntime(script: ##"""
            const state = { cornerRadius: '8', cornerSize: '' };
            const make = () => {
              const shape = __suCreate('roundedRectangle', '');
              __suSet(shape, 'style', '{"width":80,"height":60}');
              __suSet(shape, 'fill', '{"light":"#FF0000","dark":"#FF0000"}');
              __suSet(shape, 'cornerRadius', state.cornerRadius);
              if (state.cornerSize) __suSet(shape, 'cornerSize', state.cornerSize);
              return shape;
            };
            const live = make(), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, live, null); __suInsert(__suRoot, next, null);
            let drawing = make(); __suInsert(__suRoot, drawing, next);
            const steps = [
              [['cornerSize', '{"width":30,"height":10}'], ['cornerRadius', '0']],
              [['cornerRadius', '20']],
              [['cornerSize', '']],
              [['cornerRadius', '0'], ['cornerSize', '{"width":10,"height":30}']]
            ];
            __suListen(next, () => {
              for (const [key, value] of steps.shift()) { __suSet(live, key, value); state[key] = value; }
              __suRemove(drawing); drawing = make(); __suInsert(__suRoot, drawing, next);
            });
            """##)
        defer { runtime.close() }
        let live = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        let red = Color(.sRGB, red: 1, green: 0, blue: 0)
        func render(_ view: some View) throws -> [UInt8] {
            let image = try XCTUnwrap(ImageRenderer(content: view).cgImage)
            XCTAssertEqual(image.width, 80)
            XCTAssertEqual(image.height, 60)
            return try rgba(image)
        }
        func stock(_ shape: RoundedRectangle) throws -> [UInt8] { try render(shape.fill(red).frame(width: 80, height: 60)) }
        let wide = try stock(RoundedRectangle(cornerSize: CGSize(width: 30, height: 10)))
        let tall = try stock(RoundedRectangle(cornerSize: CGSize(width: 10, height: 30)))
        let radius8 = try stock(RoundedRectangle(cornerRadius: 8)), radius20 = try stock(RoundedRectangle(cornerRadius: 20))
        // The asymmetric corners must differ from both uniform radii and from their transpose.
        for (name, other) in [("radius 30", try stock(RoundedRectangle(cornerRadius: 30))),
                              ("radius 10", try stock(RoundedRectangle(cornerRadius: 10))), ("tall", tall), ("radius 20", radius20)] {
            XCTAssertGreaterThan(differing(wide, other), 0, name)
        }
        let steps: [(radius: Double, size: CGSize?, reference: [UInt8])] = [
            (8, nil, radius8), (0, CGSize(width: 30, height: 10), wide), (20, CGSize(width: 30, height: 10), wide),
            (20, nil, radius20), (0, CGSize(width: 10, height: 30), tall)
        ]
        for (step, expected) in steps.enumerated() {
            if step > 0 { next.press() }
            let drawing = runtime.root.children[1]
            XCTAssertTrue(runtime.root.children.first === live)
            XCTAssertFalse(drawing === live)
            for (name, node) in [("live", live), ("drawing", drawing)] {
                XCTAssertEqual(node.cornerRadius, expected.radius, "\(name) step \(step)")
                XCTAssertEqual(node.cornerSize, expected.size, "\(name) step \(step)")
                XCTAssertEqual(differing(try render(NodeView(node: node)), expected.reference), 0, "\(name) step \(step)")
            }
        }
    }

    /// Pixels with any channel more than 2 levels apart.
    private func differing(_ a: [UInt8], _ b: [UInt8]) -> Int {
        XCTAssertEqual(a.count, b.count)
        return stride(from: 0, to: min(a.count, b.count), by: 4).filter { i in
            (i..<i + 4).contains { abs(Int(a[$0]) - Int(b[$0])) > 2 }
        }.count
    }

    /// Premultiplied sRGB RGBA of every pixel, row by row from the top.
    private func rgba(_ image: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let canvas = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return bytes
    }

    /// Premultiplied sRGB RGBA of the pixel at (x, y), counted from the image's top-left corner.
    private func pixel(in image: CGImage, x: Int, y: Int) throws -> [UInt8] {
        var rgba = [UInt8](repeating: 0, count: 4)
        try rgba.withUnsafeMutableBytes { bytes in
            let canvas = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 1, height: 1,
                bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            // Core Graphics counts rows from the bottom.
            canvas.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        }
        return rgba
    }
}
