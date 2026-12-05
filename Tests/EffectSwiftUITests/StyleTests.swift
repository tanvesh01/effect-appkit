import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class StyleTests: XCTestCase {
    #if os(macOS)
    func testConsumerGradientReversalAndNamedFontReset() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runtime = try EffectSwiftUIRuntime(script: String(contentsOf: root.appendingPathComponent("dist/styling.js"), encoding: .utf8))
        defer { runtime.close() }
        let stack = try XCTUnwrap(runtime.root.children.first)
        let panels = stack.children[0].children, labels = stack.children[2].children
        func samples(_ node: NativeNode) throws -> [[UInt8]] {
            let image = try XCTUnwrap(ImageRenderer(content: NodeView(node: node)).cgImage)
            XCTAssertEqual(image.height, 80)
            return try [2, 40, 77].map { try pixel(in: image, x: image.width / 2, y: $0) }
        }
        let down = try samples(panels[0]), green: [UInt8] = [0, 136, 68, 255]
        XCTAssertGreaterThan(down[0][0], 235); XCTAssertLessThan(down[0][2], 64)
        XCTAssertGreaterThan(down[2][2], 235); XCTAssertLessThan(down[2][0], 64)
        XCTAssertTrue((64...210).contains(down[1][0]) && (64...210).contains(down[1][2]))
        XCTAssertEqual(try samples(panels[1]), [green, green, green])
        stack.children[1].press()
        await Task.yield()
        let up = try samples(panels[0])
        for channel in [0, 2] {
            XCTAssertEqual(Int(up[0][channel]), Int(down[2][channel]), accuracy: 2)
            XCTAssertEqual(Int(up[2][channel]), Int(down[0][channel]), accuracy: 2)
        }
        XCTAssertEqual(try samples(panels[1]), [green, green, green])

        XCTAssertNotNil(NSFont(name: "Georgia", size: 18))
        func pixels(_ view: some View) throws -> Data {
            let sample = view.frame(width: 120, height: 32).foregroundStyle(.black).background(.white)
            return try XCTUnwrap(ImageRenderer(content: sample).cgImage?.dataProvider?.data) as Data
        }
        let stock = Text(verbatim: "Build 042")
        let georgia = try pixels(stock.font(.custom("Georgia", fixedSize: 18))), system = try pixels(stock.font(.system(size: 18)))
        XCTAssertNotEqual(georgia, system)
        XCTAssertEqual(try pixels(NodeView(node: labels[0])), georgia)
        XCTAssertEqual(try pixels(NodeView(node: labels[1])), system)
        stack.children[3].press()
        await Task.yield()
        for label in labels { XCTAssertEqual(try pixels(NodeView(node: label)), system) }
    }

    func testButtonAndCheckboxTitlesChangeWeightAndRestoreNativeDefaults() throws {
        _ = NSApplication.shared
        let runtime = try EffectSwiftUIRuntime(script: """
            const controls = ['button', 'checkbox'].map(kind => __suCreate(kind, 'Trip options'));
            controls.forEach(n => __suInsert(__suRoot, n, null));
            const weights = ['light', 'black', ''];
            __suListen(controls[0], () => { const w = weights.shift(); controls.forEach(n => __suSet(n, 'fontWeight', w)); });
            """)
        defer { runtime.close() }
        func pixels(_ view: some View) throws -> Data {
            let host = NSHostingView(rootView: view.frame(width: 180, height: 48).background(.white))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 180, height: 48),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.orderFront(nil)
            defer { window.close() }
            host.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            return try XCTUnwrap(image.representation(using: .png, properties: [:]))
        }
        var samples = [String: Set<Data>]()
        for weight in [Font.Weight?.none, .light, .black, nil].enumerated() {
            if weight.offset != 0 { runtime.root.children[0].press() }
            let stock = Text(verbatim: "Trip options")
            for (i, node) in runtime.root.children.enumerated() {
                let text = weight.element.map { stock.fontWeight($0) } ?? stock
                let expected = i == 0 ? try pixels(Button(action: {}) { text }) :
                    try pixels(Toggle(isOn: .constant(false)) { text }.toggleStyle(.checkbox))
                let actual = try pixels(NodeView(node: node))
                samples[node.kind, default: []].insert(actual)
                XCTAssertEqual(actual, expected, "\(node.kind), step \(weight.offset)")
            }
        }
        XCTAssertEqual(samples["button"]?.count, 3)
        XCTAssertEqual(samples["checkbox"]?.count, 3)
    }
    #endif

    func testGeneratedTypographyMatchesStockAcrossEditsAndClear() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const label = __suCreate('label', 'Trail Wii 47'), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, label, null); __suInsert(__suRoot, next, null);
            const states = [['true','false','uppercase','light'], ['false','true','lowercase','heavy'], ['','','','']];
            __suListen(next, () => states.shift().forEach((v,i) => __suSet(label, ['italic','monospaced','textCase','fontWeight'][i], v)));
            """)
        defer { runtime.close() }
        func pixels(_ view: some View) throws -> Data {
            let sample = view.font(.system(size: 22)).frame(width: 220, height: 52)
                .foregroundStyle(.black).background(.white)
            return try XCTUnwrap(ImageRenderer(content: sample).cgImage?.dataProvider?.data) as Data
        }
        let stock = Text(verbatim: "Trail Wii 47"), node = runtime.root.children[0]
        let plain = try pixels(stock)
        let first = try pixels(stock.italic(true).monospaced(false).textCase(.uppercase).fontWeight(.light))
        let second = try pixels(stock.italic(false).monospaced(true).textCase(.lowercase).fontWeight(.heavy))
        XCTAssertEqual(Set([plain, first, second]).count, 3)
        for expected in [first, second, plain] {
            runtime.root.children[1].press()
            XCTAssertEqual(try pixels(NodeView(node: node)), expected)
        }
    }

    func testScalarTextDecorationAndSpacingMatchStockThenClear() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const n = __suCreate('label', 'Trail 47'), next = __suCreate('button', 'Clear');
            __suInsert(__suRoot, n, null); __suInsert(__suRoot, next, null);
            const props = { fontDesign:'serif', fontWidth:'expanded', tracking:'2.5', baselineOffset:'-3',
                            underline:'true', strikethrough:'true', textScale:'secondary' };
            for (const [k,v] of Object.entries(props)) __suSet(n,k,v);
            let step = 0;
            __suListen(next, () => {
              Object.keys(props).forEach(k => __suSet(n,k,'')); __suSet(n, 'kerning', ++step === 1 ? '-1.5' : '');
            });
            """)
        defer { runtime.close() }
        func pixels(_ view: some View) throws -> Data {
            let sample = view.font(.system(size: 24)).frame(width: 220, height: 60).background(.white)
            return try XCTUnwrap(ImageRenderer(content: sample).cgImage?.dataProvider?.data) as Data
        }
        let stock = Text(verbatim: "Trail 47")
        let expected = try pixels(stock.fontDesign(.serif).fontWidth(.expanded).tracking(2.5).baselineOffset(-3)
            .underline(true).strikethrough(true).textScale(.secondary))
        let plain = try pixels(stock)
        XCTAssertNotEqual(expected, plain)
        XCTAssertEqual(try pixels(NodeView(node: runtime.root.children[0])), expected)
        runtime.root.children[1].press()
        let kerned = try pixels(stock.kerning(-1.5))
        XCTAssertNotEqual(kerned, plain)
        XCTAssertEqual(try pixels(NodeView(node: runtime.root.children[0])), kerned)
        runtime.root.children[1].press()
        XCTAssertEqual(try pixels(NodeView(node: runtime.root.children[0])), plain)
    }

    func testGeneratedBoldMatchesStockTextAfterSetAndClear() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const label = __suCreate('label', 'Trail 47'), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, label, null); __suInsert(__suRoot, next, null);
            const flags = ['true', 'false', '']; __suListen(next, () => __suSet(label, 'bold', flags.shift()));
            """)
        defer { runtime.close() }
        func pixels(_ view: some View, ancestor: Bool) throws -> Data {
            let sample = view.bold(ancestor).font(.system(size: 24)).frame(width: 140, height: 48)
                .foregroundStyle(.black).background(.white)
            return try XCTUnwrap(ImageRenderer(content: sample).cgImage?.dataProvider?.data) as Data
        }
        let stock = Text(verbatim: "Trail 47"), actual = NodeView(node: runtime.root.children[0])
        XCTAssertNotEqual(try pixels(stock.bold(true), ancestor: false), try pixels(stock.bold(false), ancestor: false))
        for (step, flag) in ([nil, true, false, nil] as [Bool?]).enumerated() {
            if step > 0 { runtime.root.children[1].press() }
            for ancestor in [false, true] {
                let expected: Data
                if let flag { expected = try pixels(stock.bold(flag), ancestor: ancestor) }
                else { expected = try pixels(stock, ancestor: ancestor) }
                XCTAssertEqual(try pixels(actual, ancestor: ancestor), expected)
            }
        }
    }

    func testAllowsTighteningMatchesStockNearTruncationAndInheritsAfterClear() throws {
        let value = "This is a wide text element"
        let runtime = try EffectSwiftUIRuntime(script: """
            const label = __suCreate('label', '\(value)'), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, label, null); __suInsert(__suRoot, next, null); __suSet(label, 'lineLimit', '1');
            const flags = ['true', 'false', '']; __suListen(next, () => __suSet(label, 'allowsTightening', flags.shift()));
            """)
        defer { runtime.close() }
        let node = runtime.root.children[0], next = runtime.root.children[1]
        let stock = Text(verbatim: value).lineLimit(1), font = Font.system(size: 20)
        let ideal = try XCTUnwrap(ImageRenderer(content: stock.font(font)).cgImage).width
        func pixels(_ view: some View, width: Int, ancestor: Bool) throws -> Data {
            let block = view.allowsTightening(ancestor).minimumScaleFactor(1).font(font)
                .frame(width: CGFloat(width), height: 48, alignment: .leading).foregroundStyle(.black).background(.white)
            return try XCTUnwrap(ImageRenderer(content: block).cgImage?.dataProvider?.data) as Data
        }
        // Use stock Text to find a discriminating width for the installed font, rather than pinning a glyph width.
        let width = try XCTUnwrap((1...max(1, ideal / 10)).map { ideal - $0 }.first { w in
            try pixels(stock, width: w, ancestor: true) != pixels(stock, width: w, ancestor: false)
        }, "Stock tightening must affect at least one width just below the natural width")
        for (step, flag) in ([nil, true, false, nil] as [Bool?]).enumerated() {
            if step > 0 { next.press() }
            for ancestor in [true, false] {
                XCTAssertEqual(try pixels(NodeView(node: node), width: width, ancestor: ancestor),
                               try pixels(stock, width: width, ancestor: flag ?? ancestor))
            }
            XCTAssertEqual(node.text, value)
        }
    }

    func testMinimumScaleFactorMatchesStockAtConstrainedAndNaturalWidths() throws {
        let value = "Departure 8241 - Platform C"
        let runtime = try EffectSwiftUIRuntime(script: """
            const label = __suCreate('label', '\(value)'), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, label, null); __suInsert(__suRoot, next, null); __suSet(label, 'lineLimit', '1');
            const factors = ['1', '0.8', '', '0', '']; __suListen(next, () => __suSet(label, 'minimumScaleFactor', factors.shift()));
            """)
        defer { runtime.close() }
        let node = runtime.root.children[0], next = runtime.root.children[1]
        let stock = Text(verbatim: value).lineLimit(1), font = Font.system(size: 24, design: .monospaced)
        let ideal = CGFloat(try XCTUnwrap(ImageRenderer(content: stock.font(font)).cgImage).width)
        let narrow = floor(ideal * 0.6), wide = ideal + 40
        func pixels(_ view: some View, width: CGFloat) throws -> Data {
            let block = view.minimumScaleFactor(0.4).font(font).frame(width: width, height: 48)
                .foregroundStyle(.black).background(.white)
            return try XCTUnwrap(ImageRenderer(content: block).cgImage?.dataProvider?.data) as Data
        }
        let natural = try pixels(stock.minimumScaleFactor(1), width: wide)
        var narrowReferences = Set<Data>()
        for (step, effective) in ([0.4, 1, 0.8, 0.4] as [CGFloat]).enumerated() {
            if step > 0 { next.press() }
            let expected = try pixels(stock.minimumScaleFactor(effective), width: narrow)
            narrowReferences.insert(expected)
            XCTAssertEqual(try pixels(NodeView(node: node), width: narrow), expected)
            XCTAssertEqual(try pixels(NodeView(node: node), width: wide), natural)
            XCTAssertEqual(node.text, value)
        }
        XCTAssertEqual(narrowReferences.count, 3, "The width must distinguish the three stock scale limits")
        // Zero calls the modifier; clearing removes it. The two stock drawings need not differ.
        next.press()
        XCTAssertEqual(node.labelModifiers.minimumScaleFactor, 0)
        for width in [narrow, wide] {
            XCTAssertEqual(try pixels(NodeView(node: node), width: width), try pixels(stock.minimumScaleFactor(0), width: width))
        }
        next.press()
        XCTAssertNil(node.labelModifiers.minimumScaleFactor)
        XCTAssertEqual(try pixels(NodeView(node: node), width: narrow), try pixels(stock, width: narrow))
    }

    func testLineSpacingChangesOnlyTheGapsAndClearsToInheritedPoints() throws {
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const label = __suCreate('label', 'Southbound 74\nX\nPlatform 3'), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, label, null); __suInsert(__suRoot, next, null);
            const states = ['0', '6.5', '']; __suListen(next, () => __suSet(label, 'lineSpacing', states.shift()));
            """#)
        defer { runtime.close() }
        let node = runtime.root.children[0], next = runtime.root.children[1]
        let value = "Southbound 74\nX\nPlatform 3", stock = Text(verbatim: value)
        func render(_ view: some View) throws -> CGImage {
            let renderer = ImageRenderer(content: view.font(.system(size: 16)).foregroundStyle(.black).background(.white))
            renderer.scale = 2 // Preserve half-point spacing in the pixel comparison.
            return try XCTUnwrap(renderer.cgImage)
        }
        func framedPixels(_ view: some View) throws -> Data {
            let frame = try render(view.frame(width: 256, height: 96, alignment: .topLeading))
            XCTAssertEqual(frame.width, 512)
            XCTAssertEqual(frame.height, 192)
            return try XCTUnwrap(frame.dataProvider?.data) as Data
        }
        let baseline = try render(stock.lineSpacing(0)).height
        for (step, points) in ([nil, 0, 6.5, nil] as [CGFloat?]).enumerated() {
            if step > 0 { next.press() }
            let actual = NodeView(node: node).lineSpacing(10), effective = points ?? 10
            let expected = stock.lineSpacing(effective)
            XCTAssertEqual(node.text, value)
            // Three lines have two gaps; frame padding would not reproduce these stock pixels.
            XCTAssertEqual(Double(try render(actual).height - baseline), Double(effective) * 2 * 2, accuracy: 2)
            XCTAssertEqual(try framedPixels(actual), try framedPixels(expected))
        }
    }

    func testMultilineTextAlignmentMatchesStockWithoutMovingFrameInLTRAndRTL() throws {
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const label = __suCreate('label', 'Northbound 8241\nQ\nDock 12'), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, label, null); __suInsert(__suRoot, next, null);
            __suSet(label, 'style', '{"width":256,"height":96,"frameAlignment":"bottomTrailing"}');
            const states = ['leading', 'center', 'trailing', ''];
            __suListen(next, () => __suSet(label, 'multilineTextAlignment', states.shift()));
            """#)
        defer { runtime.close() }
        let node = runtime.root.children[0], next = runtime.root.children[1]
        let stock = Text(verbatim: "Northbound 8241\nQ\nDock 12")
        func pixels(_ view: some View, _ direction: LayoutDirection, _ ancestor: TextAlignment) throws -> Data {
            let rendered = view.multilineTextAlignment(ancestor).environment(\.layoutDirection, direction)
                .font(.system(size: 16, design: .monospaced)).foregroundStyle(.black).background(.white)
            return try XCTUnwrap(ImageRenderer(content: rendered).cgImage?.dataProvider?.data) as Data
        }
        let states: [TextAlignment?] = [nil, .leading, .center, .trailing, nil]
        for (step, local) in states.enumerated() {
            if step > 0 { next.press() }
            for direction in [LayoutDirection.leftToRight, .rightToLeft] {
                var reference: [TextAlignment: Data] = [:]
                for alignment in [TextAlignment.leading, .center, .trailing] {
                    let block = stock.multilineTextAlignment(alignment).frame(width: 256, height: 96, alignment: .bottomTrailing)
                    reference[alignment] = try pixels(block, direction, .center)
                }
                XCTAssertEqual(Set(reference.values).count, 3, "The short lines must visibly change position")
                for ancestor in [TextAlignment.leading, .trailing] {
                    XCTAssertEqual(try pixels(NodeView(node: node), direction, ancestor), try XCTUnwrap(reference[local ?? ancestor]))
                }
            }
        }
    }

    func testLabelTruncationMatchesStockAndClearsToInheritedMode() throws {
        let value = "PREFIX-1234567890-abcdefghijk-XYZ-SUFFIX"
        let runtime = try EffectSwiftUIRuntime(script: """
            const label = __suCreate('label', '\(value)'), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, label, null); __suInsert(__suRoot, next, null);
            __suSet(label, 'lineLimit', '1');
            const modes = ['head', 'middle', 'tail', '']; __suListen(next, () => __suSet(label, 'truncationMode', modes.shift()));
            """)
        defer { runtime.close() }
        let node = runtime.root.children[0], next = runtime.root.children[1]
        let stock = Text(verbatim: value).lineLimit(1)
        func pixels(_ view: some View, ancestor: Text.TruncationMode = .middle) throws -> Data {
            let framed = view.truncationMode(ancestor).font(.system(size: 16, design: .monospaced))
                .frame(width: 128, height: 32).foregroundStyle(.black).background(.white)
            return try XCTUnwrap(ImageRenderer(content: framed).cgImage?.dataProvider?.data) as Data
        }
        let head = try pixels(stock.truncationMode(.head)), middle = try pixels(stock.truncationMode(.middle))
        let tail = try pixels(stock.truncationMode(.tail))
        XCTAssertEqual(Set([head, middle, tail]).count, 3, "Each truncation point must produce different pixels")
        for (step, local) in ([nil, head, middle, tail, nil] as [Data?]).enumerated() {
            if step > 0 { next.press() }
            XCTAssertEqual(try pixels(NodeView(node: node), ancestor: .middle), local ?? middle)
            XCTAssertEqual(try pixels(NodeView(node: node), ancestor: .head), local ?? head)
            XCTAssertEqual(node.text, value)
        }
    }

    func testLabelLineLimitMatchesStockTextUnderOneLineAncestor() throws {
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const label = __suCreate('label', '**One**\nTwo\nThree\nFour'), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, label, null); __suInsert(__suRoot, next, null);
            const limits = ['2', 'null', '']; __suListen(next, () => __suSet(label, 'lineLimit', limits.shift()));
            """#)
        defer { runtime.close() }
        let node = runtime.root.children[0], next = runtime.root.children[1]
        let value = "**One**\nTwo\nThree\nFour", stock = Text(verbatim: value)
        func height(_ view: some View) throws -> Int {
            let renderer = ImageRenderer(content: view.lineLimit(1).frame(width: 200))
            return try XCTUnwrap(renderer.cgImage).height
        }
        let inherited = try height(stock), two = try height(stock.lineLimit(2)), unlimited = try height(stock.lineLimit(nil as Int?))
        XCTAssertLessThan(inherited, two)
        XCTAssertLessThan(two, unlimited)
        for (step, expected) in [inherited, two, unlimited, inherited].enumerated() {
            if step > 0 { next.press() }
            XCTAssertEqual(node.text, value)
            XCTAssertEqual(try height(NodeView(node: node)), expected)
        }
    }

    func testStyleWritesReplaceAtomicallyAndClearWithoutChangingTheNode() async throws {
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const stack = __suCreate('stack', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, stack, null); __suInsert(stack, next, null);
            __suSet(stack, 'style', '{"spacing":0,"alignment":"trailing","padding":6}');
            const writes = ['{"padding":20,"spacing":-1}', '{"padding":20,"minWidth":10,"maxWidth":5}', '{"padding":0}', ''];
            __suListen(next, () => {
              try { __suSet(stack, 'style', writes.shift()); }
              catch (error) { __suSet(next, 'title', String(error)); }
            });
            """#)
        defer { runtime.close() }
        let stack = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(stack.children.first)
        next.press()
        XCTAssertTrue(next.text.contains("spacing"), next.text)
        XCTAssertEqual(stack.style?.padding, EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))
        XCTAssertEqual(stack.style?.spacing, 0)
        XCTAssertEqual(stack.style?.alignment, .trailing)
        next.press()
        XCTAssertTrue(next.text.contains("minWidth <= idealWidth <= maxWidth"), next.text)
        XCTAssertEqual(stack.style?.padding, EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))
        XCTAssertNil(stack.style?.minWidth)
        XCTAssertEqual(stack.style?.spacing, 0)
        next.press()
        XCTAssertEqual(stack.style?.padding, EdgeInsets())
        XCTAssertNil(stack.style?.spacing)
        XCTAssertNil(stack.style?.alignment)
        next.press()
        XCTAssertNil(stack.style)
        XCTAssertTrue(stack.children.first === next)
    }

    func testMalformedAndMisplacedStylesReportTheElementAndField() async throws {
        let cases = [
            ("button", #"{"textStyle":"caption"}"#, "textStyle"),
            ("button", #"{"foreground":"primary"}"#, "foreground"),
            ("textEditor", #"{"tint":"accent"}"#, "tint"),
            ("slider", #"{"spacing":4}"#, "spacing"),
            ("stack", #"{"alignment":"bottom"}"#, "alignment"),
            ("row", #"{"alignment":"leading"}"#, "alignment"),
            ("label", #"{"textStyle":"tiny"}"#, "textStyle"),
            ("label", #"{"fill":"blue"}"#, "fill"),
            ("label", ##"{"fill":{"light":"#ffffff"}}"##, "fill"),
            ("label", ##"{"fill":{"light":"#+ff000","dark":"#000000"}}"##, "light"),
            ("label", ##"{"fill":{"light":"#000000","dark":"#000000","typo":0}}"##, "typo"),
            ("label", #"{"border":{"color":"secondary","width":1,"typo":null}}"#, "typo"),
            ("row", #"{"border":{"color":"accent","width":-1}}"#, "width"),
            ("scroll", #"{"padding":null}"#, "padding"),
            ("stack", #"{"spacing":true}"#, "spacing"),
            ("checkbox", #"{"cornerRadius":"2"}"#, "cornerRadius"),
            ("textEditor", #"{"padding":1,"inset":2}"#, "inset"),
            ("stack", #"{"minWidth":10,"maxWidth":5}"#, "maxWidth"), ("label", #"{"idealHeight":30,"maxHeight":20}"#, "idealHeight"),
            ("button", #"{"minHeight":30,"idealHeight":20,"maxHeight":"fill"}"#, "minHeight"),
            ("row", #"{"minWidth":"fill"}"#, "minWidth"), ("slider", #"{"idealWidth":-1}"#, "idealWidth"),
            ("rectangle", #"{"aspectRatio":{"ratio":0,"contentMode":"fit"}}"#, "aspectRatio.ratio"),
            ("symbolImage", #"{"aspectRatio":{"contentMode":"fit","clip":true}}"#, "clip"),
            ("rectangle", #"{"aspectRatio":"stretch"}"#, "aspectRatio"),
            ("rectangle", #"{"clipped":{"antialiased":null}}"#, "antialiased"), ("ellipse", #"{"clipped":{"radius":2}}"#, "radius"),
            ("zStack", #"{"clipped":{}}"#, "clipped"), ("textEditor", #"{"clipped":{"antialiased":false}}"#, "clipped"),
            ("textEditor", #"{"aspectRatio":"fit"}"#, "aspectRatio"), ("stack", #"{"aspectRatio":{"ratio":1,"contentMode":"fill"}}"#, "aspectRatio"),
            ("button", #"{"aspectRatio":"fill"}"#, "aspectRatio"), ("symbolLabel", #"{"aspectRatio":"fit"}"#, "aspectRatio"),
            ("label", #"{"layoutPriority":"high"}"#, "layoutPriority"), ("row", #"{"layoutPriority":null}"#, "layoutPriority"),
            ("label", #"{"fixedSize":{"horizontal":true}}"#, "fixedSize"), ("row", #"{"fixedSize":{"horizontal":true,"vertical":false,"depth":true}}"#, "depth"),
            ("button", #"{"fixedSize":"both"}"#, "fixedSize"), ("label", #"{"fixedSize":{"horizontal":null,"vertical":true}}"#, "horizontal"),
            ("stack", #"{"padding":{"left":4}}"#, "left"), ("row", #"{"padding":{"top":null}}"#, "top"),
            ("label", #"{"padding":{"top":-1}}"#, "padding.top"), ("button", #"{"padding":{"trailing":"4"}}"#, "padding"),
            ("label", #"{"frameAlignment":"left"}"#, "frameAlignment"),
            ("row", #"{"frameAlignment":"leadingFirstTextBaseline"}"#, "frameAlignment"),
            ("stack", #"{"frameAlignment":null}"#, "frameAlignment"),
            ("label", #"{"grayscale":1}"#, "grayscale"), ("row", #"{"grayscale":-0.1}"#, "grayscale"),
            ("button", #"{"contrast":"high"}"#, "contrast"), ("stack", #"{"blur":4}"#, "blur"),
            ("label", #"{"blur":{"opaque":true}}"#, "radius"), ("label", #"{"blur":{"radius":-1}}"#, "blur.radius"),
            ("divider", #"{"blur":{"radius":2,"opaque":1}}"#, "opaque"), ("slider", #"{"blur":{"radius":2,"style":"box"}}"#, "style"),
            ("label", #"{"opacity":1.01}"#, "opacity"), ("stack", #"{"opacity":"0.5"}"#, "opacity"),
            ("button", #"{"brightness":-0.1}"#, "brightness"), ("row", #"{"brightness":2}"#, "brightness"),
            ("slider", #"{"saturation":-1}"#, "saturation"), ("divider", #"{"saturation":null}"#, "saturation"),
            ("root", "{}", "style"), ("text", "{}", "style"),
            ("stack", "[]", "style"), ("row", "null", "style"), ("label", "{", "style")
        ]
        for (kind, payload, field) in cases {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
                __suSet(__suCreate('\(kind)', ''), 'style', '\(payload)');
                """)) { error in
                XCTAssertTrue(error.localizedDescription.contains(kind), error.localizedDescription)
                XCTAssertTrue(error.localizedDescription.contains(field), error.localizedDescription)
            }
        }
    }

    func testPanelPaintsPaddedBoundsAndChangesWithAppearanceWithoutAnotherWrite() async throws {
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const panel = __suCreate('stack', ''); __suInsert(__suRoot, panel, null);
            __suSet(panel, 'style', JSON.stringify({ border: {width: 2, color: {light: '#0000FF', dark: '#0000FF'}},
              padding: 12, fill: {light: '#FF0000FF', dark: '#00FF00'}, cornerRadius: 0 }));
            """#)
        defer { runtime.close() }
        let panel = try XCTUnwrap(runtime.root.children.first)
        for scheme in [ColorScheme.light, .dark] {
            let renderer = ImageRenderer(content: NodeView(node: panel).environment(\.colorScheme, scheme))
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width, 24)
            XCTAssertEqual(image.height, 24)
            XCTAssertEqual(try pixel(in: image, x: 0), [0, 0, 255, 255])
            XCTAssertEqual(try pixel(in: image, x: image.width / 2), scheme == .light ? [255, 0, 0, 255] : [0, 255, 0, 255])
        }
    }

    func testClippedStrokeMatchesStockAndPickStaysInsideLeafFrame() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const leaf = __suCreate('rectangle', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, leaf, null); __suInsert(__suRoot, next, null);
            __suSet(leaf, 'stroke', JSON.stringify({color:{light:'#000000', dark:'#000000'}, lineWidth:8}));
            const states = [undefined, {}, {antialiased:false}, {antialiased:true}, undefined];
            const write = () => __suSet(leaf, 'style', JSON.stringify({width:23.5, height:14, clipped:states.shift()}));
            write(); __suListen(next, write);
            """)
        defer { runtime.close() }
        let leaf = runtime.root.children[0], next = runtime.root.children[1]
        let stock = Rectangle().stroke(.black, lineWidth: 8).frame(width: 23.5, height: 14)
        func alpha(_ view: some View) throws -> [UInt8] {
            let renderer = ImageRenderer(content: view.frame(width: 64, height: 40))
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage)
            return try [18, 20, 22].map { try pixel(in: image, x: $0, y: 20)[3] }
        }
        #if DEBUG
        let inspector = NativeInspector(root: runtime.root)
        inspector.togglePicking()
        #endif
        for (i, flag) in ([nil, false, false, true, nil] as [Bool?]).enumerated() {
            if i > 0 { next.press() }
            let actual = try alpha(NodeView(node: leaf))
            XCTAssertEqual(leaf.style?.clipAntialiased, flag)
            if let flag { XCTAssertEqual(actual, try alpha(stock.clipped(antialiased: flag))) }
            else { XCTAssertEqual(actual, try alpha(stock)) }
            XCTAssertEqual(actual[0], flag == nil ? 255 : 0, "stroke outside frame")
            XCTAssertEqual(actual[2], 255, "stroke inside frame")
            #if DEBUG
            let inspected = NodeView(node: leaf).environment(inspector).frame(width: 64, height: 40)
                .overlayPreferenceValue(PickRegions.self) { regions in
                    GeometryReader { geometry in
                        let rect = regions.first { $0.node === leaf }?.visibleBounds(in: geometry) ?? .zero
                        let outside = rect.contains(CGPoint(x: 18, y: 20)), inside = rect.contains(CGPoint(x: 22, y: 20))
                        (inside && !outside ? Color.black : Color.white)
                    }
                }
            let image = try XCTUnwrap(ImageRenderer(content: inspected).cgImage)
            XCTAssertEqual(try pixel(in: image, x: 18, y: 20), [0, 0, 0, 255])
            #endif
        }
    }

    func testZIndexMatchesStockPixelsAndInspectionAtTheOverlap() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const z = __suCreate('zStack', ''), group = __suCreate('zStack', ''), next = __suCreate('button', 'Next');
            function bar(parent, color, style) {
                const n = __suCreate('rectangle', ''); __suSet(n, 'style', JSON.stringify(style));
                __suSet(n, 'fill', JSON.stringify({light:color, dark:color})); __suInsert(parent, n, null); return n;
            }
            __suInsert(z, group, null); bar(group, '#FF0000', {width:40, height:10, zIndex:20});
            const blue = bar(z, '#0000FF', {width:12, height:30});
            __suInsert(__suRoot, z, null); __suInsert(__suRoot, next, null);
            const steps = [[1.5, 0], [1.5, 1.5], [0, -2.5], [undefined, undefined]];
            __suListen(next, () => { const [a,b] = steps.shift();
                __suSet(group, 'style', a === undefined ? '' : JSON.stringify({zIndex:a}));
                __suSet(blue, 'style', JSON.stringify({width:12, height:30, zIndex:b})); });
            """)
        defer { runtime.close() }
        let z = runtime.root.children[0], next = runtime.root.children[1], original = z.children
        let red = Color(.sRGB, red: 1, green: 0, blue: 0), blue = Color(.sRGB, red: 0, green: 0, blue: 1)
        func overlap(_ view: some View) throws -> [UInt8] {
            let renderer = ImageRenderer(content: view.fixedSize())
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage)
            return try pixel(in: image, x: image.width / 2, y: image.height / 2)
        }
        #if DEBUG
        let inspector = NativeInspector(root: runtime.root)
        inspector.togglePicking()
        #endif
        let cases: [(Double, Double, Bool)] = [(0, 0, false), (1.5, 0, true), (1.5, 1.5, false), (0, -2.5, true), (0, 0, false)]
        for (i, (back, front, redOnTop)) in cases.enumerated() {
            if i > 0 { next.press() }
            let stock = ZStack {
                ZStack { Rectangle().fill(red).frame(width: 40, height: 10).zIndex(20) }.zIndex(back)
                Rectangle().fill(blue).frame(width: 12, height: 30).zIndex(front)
            }
            let expected: [UInt8] = redOnTop ? [255, 0, 0, 255] : [0, 0, 255, 255]
            XCTAssertEqual(try overlap(stock), expected)
            XCTAssertEqual(try overlap(NodeView(node: z)), expected)
            XCTAssertEqual(z.children, original)
            #if DEBUG
            // Paint the deepest target selected by the tap/hover ranking; green exposes a missing or parent hit.
            let inspected = NodeView(node: z).environment(inspector).overlayPreferenceValue(PickRegions.self) { regions in
                GeometryReader { geometry in
                    let point = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
                    let hit = PickRegions.frontToBack(regions).first { $0.visibleBounds(in: geometry).contains(point) }?.node
                    (hit === original[0].children.first ? red : hit === original[1] ? blue : Color.green)
                }
            }
            XCTAssertEqual(try overlap(inspected), expected)
            #endif
        }
    }

    func testZStackMatchesStockAlignmentAndPaintOrder() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const z = __suCreate('zStack', ''), next = __suCreate('button', 'Next');
            function bar(width, height, color) {
                const n = __suCreate('rectangle', '');
                __suSet(n, 'style', JSON.stringify({width, height}));
                __suSet(n, 'fill', JSON.stringify({light:color, dark:color}));
                __suInsert(z, n, null); return n;
            }
            const wide = bar(40, 10, '#FF0000'), tall = bar(12, 30, '#0000FF');
            __suInsert(__suRoot, z, null); __suInsert(__suRoot, next, null);
            const steps = [() => __suSet(z, 'style', '{"alignment":"bottomTrailing"}'), () => __suInsert(z, tall, wide)];
            __suListen(next, () => steps.shift()());
            """)
        defer { runtime.close() }
        let z = try XCTUnwrap(runtime.root.children.first), next = try XCTUnwrap(runtime.root.children.last)
        let red: [UInt8] = [255, 0, 0, 255], blue: [UInt8] = [0, 0, 255, 255], clear: [UInt8] = [0, 0, 0, 0]
        let wide = Rectangle().fill(Color(.sRGB, red: 1, green: 0, blue: 0)).frame(width: 40, height: 10)
        let tall = Rectangle().fill(Color(.sRGB, red: 0, green: 0, blue: 1)).frame(width: 12, height: 30)
        func samples(_ view: some View) throws -> [[UInt8]] {
            let renderer = ImageRenderer(content: view.fixedSize().environment(\.layoutDirection, .leftToRight))
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual([image.width, image.height], [40, 30])
            return try [(20, 15), (2, 15), (20, 2), (34, 25), (2, 25), (34, 2)].map { try pixel(in: image, x: $0.0, y: $0.1) }
        }
        for (index, expected) in [[blue, red, blue, clear, clear, clear], [clear, clear, clear, blue, red, blue],
                                  [clear, clear, clear, red, red, blue]].enumerated() {
            if index > 0 { next.press() }
            let stock = ZStack(alignment: index == 0 ? .center : .bottomTrailing) {
                if index == 2 { tall } else { wide }
                if index == 2 { wide } else { tall }
            }
            let actual = try samples(NodeView(node: z))
            XCTAssertEqual(actual, try samples(stock))
            XCTAssertEqual(actual, expected)
        }
    }

    func testFrameAlignmentPlacesTheBuiltInSeparatelyFromItsChildren() async throws {
        // Each stack holds a 40×10 red bar over a 10×10 blue square. Its own `alignment` places the square
        // inside the 40×20 stack; `frameAlignment` places the whole stack inside its 100×60 frame.
        let cases: [(style: String, probes: [(x: Int, y: Int, color: String)])] = [
            (#""width":100,"height":60,"alignment":"leading""#,
             [(35, 35, "blue"), (65, 35, "clear"), (50, 25, "red"), (65, 15, "clear")]),
            (#""width":100,"height":60,"alignment":"leading","frameAlignment":"topTrailing""#,
             [(65, 15, "blue"), (95, 15, "clear"), (80, 5, "red"), (35, 35, "clear"), (65, 35, "clear")]),
            (#""minWidth":100,"minHeight":60,"alignment":"trailing","frameAlignment":"bottomLeading""#,
             [(35, 55, "blue"), (5, 55, "clear"), (20, 45, "red"), (95, 55, "clear"), (35, 35, "clear")])
        ]
        func panel(_ width: Int, _ fill: String) -> String {
            let color = #"{"light":"\#(fill)","dark":"\#(fill)"}"#
            return """
                { const bar = __suCreate('stack', ''); __suInsert(panel, bar, null);
                  __suSet(bar, 'style', '{"width":\(width),"height":10,"fill":\(color)}'); }
                """
        }
        let runtime = try EffectSwiftUIRuntime(script: cases.map { item in
            """
            { const panel = __suCreate('stack', ''); __suInsert(__suRoot, panel, null);
              __suSet(panel, 'style', '{"spacing":0,\(item.style)}');
              \(panel(40, "#FF0000")) \(panel(10, "#0000FF")) }
            """
        }.joined(separator: "\n"))
        defer { runtime.close() }
        XCTAssertEqual(runtime.root.children.count, cases.count)
        for (node, item) in zip(runtime.root.children, cases) {
            let image = try XCTUnwrap(ImageRenderer(content: NodeView(node: node).environment(\.layoutDirection, .leftToRight)).cgImage)
            XCTAssertEqual(image.width, 100, item.style)
            XCTAssertEqual(image.height, 60, item.style)
            for probe in item.probes {
                let rgba = try pixel(in: image, x: probe.x, y: probe.y)
                let color = rgba == [255, 0, 0, 255] ? "red" : rgba == [0, 0, 255, 255] ? "blue" : rgba[3] == 0 ? "clear" : "\(rgba)"
                XCTAssertEqual(color, probe.color, "\(item.style) at (\(probe.x), \(probe.y))")
            }
        }
    }

    func testLayoutPriorityMatchesStockSwiftUIWhenARowIsCompressed() async throws {
        // A long leading and a shorter trailing label share a 200-point row narrower than both ideal widths.
        let (long, short) = ("Leading label with many more words in it", "Trailing label words")
        let red = ##"{"light":"#FF0000","dark":"#FF0000"}"##, blue = ##"{"light":"#0000FF","dark":"#0000FF"}"##
        let cases: [(name: String, leading: Double?, trailing: Double?)] = [
            ("default", nil, nil), ("trailing 1", nil, 1), ("leading -1", -1, nil), ("leading 3, then cleared", 3, nil)
        ]
        func style(_ fill: String, _ priority: Double?) -> String {
            #"{"fill":\#(fill)"# + (priority.map { #","layoutPriority":\#($0)"# } ?? "") + "}"
        }
        let rows = cases.map { item in
            """
            { const row = __suCreate('row', ''), a = __suCreate('label', ''), b = __suCreate('label', '');
              __suInsert(__suRoot, row, null); __suInsert(row, a, null); __suInsert(row, b, null);
              __suSet(row, 'style', '{"spacing":0,"alignment":"top"}');
              __suSet(a, 'value', '\(long)'); __suSet(b, 'value', '\(short)');
              __suSet(a, 'style', '\(style(red, item.leading))'); __suSet(b, 'style', '\(style(blue, item.trailing))');
              globalThis.lastLeading = a; }
            """
        }
        let runtime = try EffectSwiftUIRuntime(script: rows.joined(separator: "\n") + """

            const clear = __suCreate('button', 'Clear'); __suInsert(__suRoot, clear, null);
            __suListen(clear, () => __suSet(lastLeading, 'style', '\(style(red, nil))'));
            """)
        defer { runtime.close() }
        let nodes = Array(runtime.root.children.prefix(cases.count))
        let clear = try XCTUnwrap(runtime.root.children.last)
        XCTAssertEqual(runtime.root.children.count, cases.count + 1)

        // Widths of the red and blue backgrounds along the top row, from their first to last pixel.
        func spans<Content: View>(_ view: Content) throws -> (leading: Int, trailing: Int) {
            let renderer = ImageRenderer(content: view.environment(\.layoutDirection, .leftToRight))
            renderer.proposedSize = ProposedViewSize(width: 200, height: nil)
            let image = try XCTUnwrap(renderer.cgImage)
            func extent(_ color: [UInt8]) throws -> Int {
                let hits = try (0..<image.width).filter { try pixel(in: image, x: $0, y: 0) == color }
                return (hits.last ?? -1) - (hits.first ?? 0) + 1
            }
            return (try extent([255, 0, 0, 255]), try extent([0, 0, 255, 255]))
        }
        func stock(_ leading: Double?, _ trailing: Double?) -> some View {
            HStack(alignment: .top, spacing: 0) {
                Text(verbatim: long).layoutPriority(leading ?? 0).background(Color(.sRGB, red: 1, green: 0, blue: 0))
                Text(verbatim: short).layoutPriority(trailing ?? 0).background(Color(.sRGB, red: 0, green: 0, blue: 1))
            }
        }
        let idealTrailing = try XCTUnwrap(ImageRenderer(content: Text(verbatim: short)).cgImage).width
        XCTAssertGreaterThan(idealTrailing, 100, "the shorter label still needs more than half the row")

        var measured: [(leading: Int, trailing: Int)] = []
        for (node, item) in zip(nodes, cases) {
            let effect = try spans(NodeView(node: node)), expected = try spans(stock(item.leading, item.trailing))
            XCTAssertEqual(effect.leading, expected.leading, accuracy: 1, item.name)
            XCTAssertEqual(effect.trailing, expected.trailing, accuracy: 1, item.name)
            measured.append(effect)
        }
        let (control, raised, lowered, before) = (measured[0], measured[1], measured[2], measured[3])
        // Equal priorities share the compression, so neither label reaches its ideal width.
        XCTAssertLessThan(control.trailing, idealTrailing - 4)
        // The higher-priority trailing label keeps its ideal width; a negative leading priority does the same.
        XCTAssertEqual(raised.trailing, idealTrailing, accuracy: 1)
        XCTAssertLessThan(raised.leading, control.leading)
        XCTAssertEqual(lowered.trailing, raised.trailing, accuracy: 1)
        XCTAssertEqual(lowered.leading, raised.leading, accuracy: 1)
        // A higher leading priority takes space from the trailing label until the style clears it.
        XCTAssertLessThan(before.trailing, control.trailing)
        clear.press()
        let cleared = try spans(NodeView(node: nodes[3]))
        XCTAssertEqual(cleared.leading, control.leading)
        XCTAssertEqual(cleared.trailing, control.trailing)
        XCTAssertNil(nodes[3].children.first?.style?.layoutPriority)
    }

    func testFixedSizeKeepsOnlyTheNamedAxesAtTheLabelsIdealSize() async throws {
        // The same long label under a 40×30 proposal: too narrow for one line, too short for the wrapped text.
        let styles = ["", #"{"fixedSize":false}"#, #"{"fixedSize":{"horizontal":false,"vertical":false}}"#,
                      #"{"fixedSize":{"horizontal":true,"vertical":false}}"#, #"{"fixedSize":{"horizontal":false,"vertical":true}}"#,
                      #"{"fixedSize":true}"#, #"{"fixedSize":true,"padding":{"leading":5}}"#]
        let runtime = try EffectSwiftUIRuntime(script: styles.map { style in
            """
            { const label = __suCreate('label', ''); __suInsert(__suRoot, label, null);
              __suSet(label, 'value', 'Fixed size keeps this label wide'); __suSet(label, 'style', '\(style)'); }
            """
        }.joined(separator: "\n"))
        defer { runtime.close() }
        func size(_ node: NativeNode, _ proposal: ProposedViewSize) throws -> (width: Int, height: Int) {
            let renderer = ImageRenderer(content: NodeView(node: node))
            renderer.proposedSize = proposal
            let image = try XCTUnwrap(renderer.cgImage)
            return (image.width, image.height)
        }
        let nodes = runtime.root.children
        XCTAssertEqual(nodes.count, styles.count)
        let ideal = try size(nodes[0], .unspecified)
        XCTAssertGreaterThan(ideal.width, 40, "one line is wider than the proposal")
        XCTAssertLessThan(ideal.height, 30, "one line is shorter than the proposal")
        let constrained = ProposedViewSize(width: 40, height: 30)
        let (omitted, off, neither, horizontal, vertical, both, padded) =
            try (size(nodes[0], constrained), size(nodes[1], constrained), size(nodes[2], constrained),
                 size(nodes[3], constrained), size(nodes[4], constrained), size(nodes[5], constrained), size(nodes[6], constrained))
        // Omitted keeps the label's intrinsic, proposal-bound layout; false and (false, false) are the same.
        XCTAssertLessThanOrEqual(omitted.width, 40)
        XCTAssertLessThanOrEqual(omitted.height, 30)
        for (name, other) in [("false", off), ("neither axis", neither)] {
            XCTAssertEqual(other.width, omitted.width, name)
            XCTAssertEqual(other.height, omitted.height, name)
        }
        // Horizontal only: one unwrapped line, at the ideal width, overflowing the 40-point proposal.
        XCTAssertEqual(horizontal.width, ideal.width)
        XCTAssertEqual(horizontal.height, ideal.height)
        // Vertical only: the width still obeys the proposal, so the text wraps and every line is kept.
        XCTAssertLessThanOrEqual(vertical.width, 40)
        XCTAssertGreaterThan(vertical.height, 30)
        // true is View.fixedSize(): both axes at the ideal size.
        XCTAssertEqual(both.width, ideal.width)
        XCTAssertEqual(both.height, ideal.height)
        // The fixed built-in is padded afterwards, so padding adds to the ideal width instead of shrinking the text.
        XCTAssertEqual(padded.width, ideal.width + 5)
        XCTAssertEqual(padded.height, ideal.height)
    }

    func testEdgePaddingPadsOnlyNamedEdgesAndFollowsLayoutDirection() async throws {
        // A 20×10 red bar inside a blue stack. Only the stack's padding changes between cases.
        let cases: [(padding: String, size: (Int, Int), bar: (x: Int, y: Int))] = [
            (#"5"#, (30, 20), (5, 5)),
            (#"{}"#, (20, 10), (0, 0)),
            (#"{"top":4,"leading":10,"trailing":30}"#, (60, 14), (10, 4)),
            (#"{"top":0,"leading":0,"bottom":6,"trailing":2}"#, (22, 16), (0, 0))
        ]
        let blue = ##"{"light":"#0000FF","dark":"#0000FF"}"##, red = ##"{"light":"#FF0000","dark":"#FF0000"}"##
        let runtime = try EffectSwiftUIRuntime(script: cases.map { item in
            """
            { const panel = __suCreate('stack', ''), bar = __suCreate('stack', '');
              __suInsert(__suRoot, panel, null); __suInsert(panel, bar, null);
              __suSet(panel, 'style', '{"padding":\(item.padding),"fill":\(blue)}');
              __suSet(bar, 'style', '{"width":20,"height":10,"fill":\(red)}'); }
            """
        }.joined(separator: "\n"))
        defer { runtime.close() }
        XCTAssertEqual(runtime.root.children.count, cases.count)
        for (node, item) in zip(runtime.root.children, cases) {
            for direction in [LayoutDirection.leftToRight, .rightToLeft] {
                let image = try XCTUnwrap(ImageRenderer(content: NodeView(node: node).environment(\.layoutDirection, direction)).cgImage)
                let label = "\(item.padding) \(direction)"
                XCTAssertEqual(image.width, item.size.0, label)
                XCTAssertEqual(image.height, item.size.1, label)
                // Leading is the left edge in LTR and the right edge in RTL; top and bottom never flip.
                let left = direction == .leftToRight ? item.bar.x : item.size.0 - item.bar.x - 20
                for y in 0..<item.size.1 {
                    for x in 0..<item.size.0 {
                        let inBar = (left..<left + 20).contains(x) && (item.bar.y..<item.bar.y + 10).contains(y)
                        let rgba = try pixel(in: image, x: x, y: y)
                        XCTAssertEqual(rgba, inBar ? [255, 0, 0, 255] : [0, 0, 255, 255], "\(label) at (\(x), \(y))")
                    }
                }
            }
        }
    }

    func testFlexibleFrameUsesIdealSizesWithoutAProposalAndClampsAProposal() async throws {
        // Empty stacks have no size of their own, so the painted fill is exactly the frame.
        let cases: [(style: String, unproposed: (Int, Int), painted: Int)] = [
            (#""minWidth":30,"minHeight":12"#, (30, 12), 30),
            (#""idealWidth":40,"idealHeight":10,"maxWidth":"fill","maxHeight":"fill""#, (40, 10), 200),
            (#""minWidth":20,"idealWidth":35,"maxWidth":50,"minHeight":10,"maxHeight":10"#, (35, 10), 50)
        ]
        let runtime = try EffectSwiftUIRuntime(script: cases.map { item in
            let fill = ##"{"light":"#FF0000","dark":"#FF0000"}"##
            return """
                { const panel = __suCreate('stack', ''); __suInsert(__suRoot, panel, null);
                  __suSet(panel, 'style', '{"fill":\(fill),\(item.style)}'); }
                """
        }.joined(separator: "\n"))
        defer { runtime.close() }
        XCTAssertEqual(runtime.root.children.count, cases.count)
        for (panel, item) in zip(runtime.root.children, cases) {
            // ImageRenderer proposes no size, so SwiftUI substitutes the ideal size or clamps the content's.
            let alone = try XCTUnwrap(ImageRenderer(content: NodeView(node: panel)).cgImage)
            XCTAssertEqual(alone.width, item.unproposed.0, item.style)
            XCTAssertEqual(alone.height, item.unproposed.1, item.style)
            // A 200-point proposal: fill takes all of it, a finite maximum clamps it, a lone minimum hugs.
            let proposed = try XCTUnwrap(ImageRenderer(content: NodeView(node: panel).frame(width: 200, height: 100)).cgImage)
            XCTAssertEqual(proposed.width, 200)
            let painted = try (0..<proposed.width).filter { try pixel(in: proposed, x: $0) == [255, 0, 0, 255] }.count
            XCTAssertEqual(painted, item.painted, item.style)
        }
    }

    func testValueModifiersAdjustTheWholeBoxAndInertValuesLeaveItUnchanged() async throws {
        let inertValues = #","opacity":1,"brightness":0,"saturation":1,"contrast":1,"grayscale":0,"blur":{"radius":0,"opaque":false}"#
        let cases = [("#FF0000", ""), ("#FF0000", inertValues),
                     ("#FF0000", #","opacity":0.5"#), ("#FF0000", #","brightness":1"#),
                     ("#FF0000", #","saturation":0"#), ("#804040", ""), ("#804040", #","saturation":2"#),
                     ("#FF0000", #","contrast":0"#), ("#FF0000", #","contrast":-1"#), ("#FF0000", #","grayscale":0.99"#),
                     ("#FF0000", #","blur":{"radius":4}"#), ("#FF0000", #","blur":{"radius":4,"opaque":true}"#)]
        let script = cases.map { fill, extra in
            let palette = #"{"light":"\#(fill)","dark":"\#(fill)"}"#
            let border = ##"{"width":2,"color":{"light":"#0000FF","dark":"#0000FF"}}"##
            return """
                { const panel = __suCreate('stack', ''); __suInsert(__suRoot, panel, null);
                  __suSet(panel, 'style', '{"padding":12,"cornerRadius":0,"fill":\(palette),"border":\(border)\(extra)}'); }
                """
        }.joined(separator: "\n")
        let runtime = try EffectSwiftUIRuntime(script: script)
        defer { runtime.close() }
        let pixels = try runtime.root.children.map { panel in
            let image = try XCTUnwrap(ImageRenderer(content: NodeView(node: panel)).cgImage)
            XCTAssertEqual(image.width, 24)
            return (border: try pixel(in: image, x: 0).map(Int.init), fill: try pixel(in: image, x: image.width / 2).map(Int.init))
        }
        XCTAssertEqual(pixels.count, cases.count)
        func near(_ actual: [Int], _ expected: [Int], _ message: String) {
            XCTAssertTrue(zip(actual, expected).allSatisfy { abs($0 - $1) <= 2 }, "\(message): \(actual)")
        }
        let (plain, inert, faded, bright, gray, muted, vivid) =
            (pixels[0], pixels[1], pixels[2], pixels[3], pixels[4], pixels[5], pixels[6])
        XCTAssertEqual(plain.border, [0, 0, 255, 255])
        XCTAssertEqual(plain.fill, [255, 0, 0, 255])
        XCTAssertEqual(inert.border, plain.border)
        XCTAssertEqual(inert.fill, plain.fill)
        // Premultiplied sRGB: half opacity halves every channel, fill and border alike.
        near(faded.border, [0, 0, 128, 128], "opacity border")
        near(faded.fill, [128, 0, 0, 128], "opacity fill")
        near(bright.border, [255, 255, 255, 255], "brightness border")
        near(bright.fill, [255, 255, 255, 255], "brightness fill")
        for (name, color) in [("gray border", gray.border), ("gray fill", gray.fill)] {
            XCTAssertEqual(color[3], 255, name)
            XCTAssertTrue(abs(color[0] - color[1]) <= 2 && abs(color[1] - color[2]) <= 2, "\(name): \(color)")
            XCTAssertTrue((1...254).contains(color[0]), "\(name): \(color)")
        }
        // Desaturation keeps luminance, so pure red and pure blue become different grays.
        XCTAssertGreaterThan(abs(gray.fill[0] - gray.border[0]), 8)
        // Values above 1 are not clamped: the red/green spread grows beyond the source's.
        near(muted.fill, [128, 64, 64, 255], "unsaturated source")
        XCTAssertGreaterThan(vivid.fill[0] - vivid.fill[1], muted.fill[0] - muted.fill[1] + 32, "saturation 2: \(vivid.fill)")
        let (flat, inverted, graying, soft, solid) = (pixels[7], pixels[8], pixels[9], pixels[10], pixels[11])
        // Contrast 0 is Apple's "neutral gray": red and blue collapse to the same opaque gray.
        near(flat.fill, flat.border, "contrast 0 matches")
        XCTAssertEqual(flat.fill[3], 255)
        XCTAssertTrue(abs(flat.fill[0] - flat.fill[1]) <= 2 && abs(flat.fill[1] - flat.fill[2]) <= 2, "contrast 0: \(flat.fill)")
        // Negative contrast inverts: red turns cyan and blue turns yellow.
        XCTAssertTrue(inverted.fill[0] < 64 && inverted.fill[1] > 192 && inverted.fill[2] > 192, "contrast -1 fill: \(inverted.fill)")
        XCTAssertTrue(inverted.border[0] > 192 && inverted.border[1] > 192 && inverted.border[2] < 64, "contrast -1 border: \(inverted.border)")
        // Grayscale near Apple's documented upper end removes nearly all color but keeps luminance differences.
        XCTAssertEqual(graying.fill[3], 255)
        XCTAssertTrue(abs(graying.fill[0] - graying.fill[2]) <= 4, "grayscale 0.99: \(graying.fill)")
        XCTAssertGreaterThan(abs(graying.fill[0] - graying.border[0]), 8)
        // Blur mixes the red fill into the 2-point blue edge. Without opaque, the transparent outside also
        // mixes in; with opaque, the edge stays fully covered.
        for (name, edge) in [("blur", soft.border), ("opaque blur", solid.border)] {
            XCTAssertGreaterThan(edge[0], 16, "\(name) edge: \(edge)")
        }
        XCTAssertLessThan(soft.border[3], 240, "blur edge: \(soft.border)")
        XCTAssertEqual(solid.border[3], 255, "opaque blur edge: \(solid.border)")
    }

    func testRemovingControlTintRestoresTheEmbeddingViewsTint() async throws {
        struct TintSwatch: ButtonStyle {
            func makeBody(configuration: Configuration) -> some View {
                Rectangle().fill(.tint).frame(width: 8, height: 8)
            }
        }
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const action = __suCreate('button', 'Clear tint'); __suInsert(__suRoot, action, null);
            __suSet(action, 'style', '{"tint":{"light":"#ff0000","dark":"#ff0000"}}');
            __suListen(action, () => __suSet(action, 'style', ''));
            """#)
        defer { runtime.close() }
        let action = try XCTUnwrap(runtime.root.children.first)
        func swatch() throws -> [UInt8] {
            let renderer = ImageRenderer(content: NodeView(node: action).buttonStyle(TintSwatch())
                .tint(Color(.sRGB, red: 0, green: 1, blue: 0)))
            let image = try XCTUnwrap(renderer.cgImage)
            return try pixel(in: image, x: image.width / 2)
        }
        XCTAssertEqual(try swatch(), [255, 0, 0, 255])
        action.press()
        XCTAssertEqual(try swatch(), [0, 255, 0, 255])
    }

    #if os(macOS)
    func testPackedReadingColumnCentersAndShrinksWhenWindowResizes() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runtime = try EffectSwiftUIRuntime(script: String(contentsOf: root.appendingPathComponent("dist/packed-column.js"), encoding: .utf8))
        defer { runtime.close() }
        _ = NSApplication.shared
        let host = NSHostingView(rootView: NodeView(node: runtime.root).environment(\.colorScheme, .light).background(.white))
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 120),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        for (width, margin) in [(600, 120), (280, 0)] {
            window.setContentSize(NSSize(width: width, height: 120))
            host.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let image = try XCTUnwrap(bitmap.cgImage)
            XCTAssertEqual(host.bounds.width, CGFloat(width))
            let scale = image.width / width
            // The mint panel has more green than red; the white gutters do not.
            func panel(at x: Int) throws -> Bool {
                let rgba = try pixel(in: image, x: x * scale)
                return Int(rgba[1]) - Int(rgba[0]) > 10
            }
            XCTAssertTrue(try panel(at: margin))
            XCTAssertTrue(try panel(at: width - margin - 1))
            if margin > 0 {
                XCTAssertFalse(try panel(at: margin - 1))
                XCTAssertFalse(try panel(at: width - margin))
            }
        }
    }

    func testFocusedButtonSurvivesAddingChangingAndRemovingTintAndValueModifiers() async throws {
        struct EditableLabel: NSViewRepresentable {
            func makeNSView(context: Context) -> NSTextField { NSTextField(string: "Editable") }
            func updateNSView(_ view: NSTextField, context: Context) {}
        }
        struct EditableButtonStyle: ButtonStyle {
            func makeBody(configuration: Configuration) -> some View { EditableLabel() }
        }
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const action = __suCreate('button', 'Tint cycle'); __suInsert(__suRoot, action, null);
            const styles = ['{"tint":"primary","width":160,"frameAlignment":"leading"}', '{"tint":"secondary","opacity":0.5}',
              '{"brightness":0.2,"saturation":0,"contrast":-1,"grayscale":0.5,"blur":{"radius":3,"opaque":true}}', '{"opacity":0,"padding":{"leading":8,"bottom":2},"fixedSize":{"horizontal":true,"vertical":false}}', '{"fixedSize":true,"layoutPriority":-2.5}', ''];
            __suSet(action, 'focused', 'true');
            __suListen(action, () => __suSet(action, 'style', styles.shift()));
            """#)
        defer { runtime.close() }
        let action = try XCTUnwrap(runtime.root.children.first)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 80),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = NSHostingView(rootView: NodeView(node: action).buttonStyle(EditableButtonStyle()))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        func focusTarget(_ view: NSView) -> NSView? {
            for child in view.subviews {
                if child is NSTextField { return child }
                if let found = focusTarget(child) { return found }
            }
            return nil
        }
        try await Task.sleep(for: .milliseconds(80))
        let control = try XCTUnwrap(focusTarget(try XCTUnwrap(window.contentView)))
        XCTAssertTrue(window.makeFirstResponder(control))
        let responder = try XCTUnwrap(window.firstResponder as? NSTextView)
        for _ in 0..<6 {
            action.press()
            try await Task.sleep(for: .milliseconds(50))
            XCTAssertTrue(window.firstResponder === responder)
            XCTAssertTrue(control === focusTarget(try XCTUnwrap(window.contentView)))
        }
    }
    #endif

    /// Reads one pixel; `y` counts from the top and defaults to the middle row.
    private func pixel(in image: CGImage, x: Int, y: Int? = nil) throws -> [UInt8] {
        var rgba = [UInt8](repeating: 0, count: 4)
        try rgba.withUnsafeMutableBytes { bytes in
            let canvas = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 1, height: 1,
                bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            let row = y.map { image.height - 1 - $0 } ?? image.height / 2
            canvas.draw(image, in: CGRect(x: -x, y: -row, width: image.width, height: image.height))
        }
        return rgba
    }
}
