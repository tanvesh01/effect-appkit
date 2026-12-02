import JavaScriptCore
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class LabeledContentTests: XCTestCase {
    func testBridgeTakesVerbatimTitleAndValueOnLabeledContentOnly() throws {
        let rejected = [
            ("accessibilityHint", "Sum"), ("accessibilityLabel", "Sum"), ("disabled", "true"), ("role", "cancel"),
            ("currentValueLabel", #""1""#), ("footer", "x"), ("checked", "true"),
            ("style", #"{"textStyle":"caption"}"#), ("style", #"{"tint":"accent"}"#), ("style", #"{"foreground":"primary"}"#)
        ]
        for (key, value) in rejected {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
                __suSet(__suCreate('labeledContent', ''), '\(key)', '\(value)');
                """), "\(key)=\(value)")
        }
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suListen(__suCreate('labeledContent', ''), () => {});"))
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suInsert(__suCreate('labeledContent', ''), __suCreate('text', 'x'), null);"))
        for kind in ["symbolLabel", "button", "checkbox", "section"] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('\(kind)', ''), 'value', 'x');"), kind)
        }

        let runtime = try EffectSwiftUIRuntime(script: #"""
            const item = __suCreate('labeledContent', 'Subtotal'); __suInsert(__suRoot, item, null);
            __suSet(item, 'title', '**Total** %@'); __suSet(item, 'value', '\\(price) _12_ 50%');
            """#)
        defer { runtime.close() }
        let item = try XCTUnwrap(runtime.root.children.first)
        XCTAssertEqual(item.text, "**Total** %@")
        XCTAssertEqual(item.contentValue, #"\(price) _12_ 50%"#)
    }

    /// The node draws LabeledContent(_:value:) with String arguments, the StringProtocol overload. Each step must render
    /// the same pixels as that stock overload with the same strings, in SwiftUI's default style, on one node.
    func testMatchesStockStringProtocolOverloadAcrossWritesOnOneNode() throws {
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const item = __suCreate('labeledContent', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, item, null); __suInsert(__suRoot, next, null);
            __suSet(item, 'title', 'Subtotal'); __suSet(item, 'value', '$10.00');
            const steps = [[['value', '$12.50']], [['title', 'Total'], ['value', '']], [['title', '**Due**'], ['value', '_$14.75_']]];
            __suListen(next, () => { for (const [key, value] of steps.shift()) __suSet(item, key, value); });
            """#)
        defer { runtime.close() }
        let item = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        XCTAssertEqual(item.kind, "labeledContent")

        func paint(_ view: some View) throws -> [UInt8] {
            let framed = view.font(.system(size: 13)).frame(width: 240, height: 30).background(.white)
                .environment(\.colorScheme, .light)
            return try rgba(try XCTUnwrap(ImageRenderer(content: framed).cgImage))
        }
        let expected: [(title: String, value: String)] = [("Subtotal", "$10.00"), ("Subtotal", "$12.50"), ("Total", ""), ("**Due**", "_$14.75_")]
        var images: [[UInt8]] = []
        for (step, state) in expected.enumerated() {
            if step > 0 { next.press() }
            XCTAssertEqual(item.text, state.title, "step \(step)")
            XCTAssertEqual(item.contentValue, state.value, "step \(step)")
            let image = try paint(NodeView(node: item))
            XCTAssertEqual(image, try paint(LabeledContent(state.title, value: state.value)), "step \(step)")
            images.append(image)
        }
        XCTAssertTrue(runtime.root.children.first === item)
        // Every step draws different pixels, so the stock comparison can tell titles and values apart.
        XCTAssertEqual(Set(images).count, images.count)
        // Verbatim: the LocalizedStringKey overload would read **Due** as Markdown and draw a bold "Due" instead.
        let localized = try paint(LabeledContent(LocalizedStringKey("**Due**"), value: "_$14.75_"))
        XCTAssertNotEqual(images[3], localized)
    }

    func testClearingLabelsHiddenInheritsInsteadOfForcingVisible() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const row = __suCreate('labeledContent', 'Amount'), next = __suCreate('button', 'Next');
            __suSet(row, 'value', '$127'); __suInsert(__suRoot, row, null); __suInsert(__suRoot, next, null);
            const states = ['true', 'false']; __suListen(next, () => __suSet(row, 'labelsHidden', states.shift()));
            """)
        defer { runtime.close() }
        let row = NodeView(node: runtime.root.children[0]), next = runtime.root.children[1]
        let stock = LabeledContent(String("Amount"), value: "$127")
        func paint(_ view: some View) throws -> [UInt8] {
            try rgba(try XCTUnwrap(ImageRenderer(content: view.frame(width: 200, height: 32)).cgImage))
        }
        let shown = try paint(stock), hidden = try paint(stock.labelsHidden())
        XCTAssertNotEqual(shown, hidden)
        XCTAssertEqual(try paint(row), shown)
        next.press()
        XCTAssertEqual(try paint(row), hidden)
        next.press()
        XCTAssertEqual(try paint(row), shown)
        XCTAssertEqual(try paint(row.labelsHidden()), hidden)
    }

    #if DEBUG
    /// Preview accepts a detached drawing and displays its recorded state, not the newer live state.
    func testHistoryDrawingMatchesTheLiveLabeledContent() throws {
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const live = __suCreate('labeledContent', ''), drawing = __suCreate('labeledContent', '**Due**');
            __suInsert(__suRoot, live, null); __suInsert(__suRoot, drawing, null);
            __suSet(live, 'title', 'Total'); __suSet(live, 'value', '$1'); __suSet(live, 'title', '**Due**'); __suSet(live, 'value', '_$14.75_');
            __suSet(drawing, 'value', '_$14.75_');
            """#)
        defer { runtime.close() }
        let live = try XCTUnwrap(runtime.root.children.first)
        let drawing = try XCTUnwrap(runtime.root.children.last)
        func render(_ node: NativeNode) throws -> [UInt8] {
            try rgba(try XCTUnwrap(ImageRenderer(content: NodeView(node: node).frame(width: 240, height: 30)).cgImage))
        }
        let recorded = try render(live)
        let inspector = NativeInspector(root: runtime.root)
        let context = try XCTUnwrap(JSContext())
        inspector.install { context.setObject($1, forKeyedSubscript: $0 as NSString) }
        inspector.appeared(runtime.root)
        context.setObject(drawing, forKeyedSubscript: "drawing" as NSString)
        func preview() throws -> Bool {
            let result = try XCTUnwrap(context.evaluateScript("__suDevToolsPreview(drawing, 3)"))
            XCTAssertTrue(result.isBoolean)
            return result.toBool()
        }
        XCTAssertFalse(try preview(), "An attached node must not become a history preview")
        runtime.evaluateDevelopmentScript("__suRemove(drawing); __suSet(live, 'value', '$99');")
        XCTAssertTrue(try preview())
        guard case let .preview(shown, seq) = inspector.mode else { return XCTFail("Expected a history preview") }
        XCTAssertEqual(seq, 3)
        XCTAssertTrue(shown === drawing)
        XCTAssertEqual(try render(shown), recorded)
        XCTAssertNotEqual(try render(live), recorded)
    }
    #endif

    #if os(macOS)
    /// The style body holds an AppKit view, so a remount would make a second one. Title and value writes update the
    /// mounted LabeledContent in place, and the style sees each new label and content.
    func testWritesUpdateTheMountedViewWithoutRemounting() async throws {
        final class Probe { var mounts = 0 }
        struct Marker: NSViewRepresentable {
            let probe: Probe
            func makeNSView(context: Context) -> NSView { probe.mounts += 1; return NSView() }
            func updateNSView(_ view: NSView, context: Context) {}
        }
        struct ProbeStyle: LabeledContentStyle {
            let probe: Probe
            func makeBody(configuration: Configuration) -> some View {
                HStack { configuration.label; Marker(probe: probe).frame(width: 4, height: 4); configuration.content }
            }
        }
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const item = __suCreate('labeledContent', 'Subtotal'), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, item, null); __suInsert(__suRoot, next, null);
            __suSet(item, 'value', '$10.00');
            const steps = [[['value', '$12.50']], [['title', 'Total']], [['title', 'Due'], ['value', '']]];
            __suListen(next, () => { for (const [key, value] of steps.shift()) __suSet(item, key, value); });
            """#)
        defer { runtime.close() }
        let item = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        _ = NSApplication.shared
        let probe = Probe()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 40), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let hosting = NSHostingView(rootView: NodeView(node: item).labeledContentStyle(ProbeStyle(probe: probe)))
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        func settle(_ done: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(2)
            while !done(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        }
        try await settle { probe.mounts > 0 }
        for step in 1...3 {
            next.press()
            hosting.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
            XCTAssertEqual(probe.mounts, 1, "step \(step)")
        }
        XCTAssertEqual([item.text, item.contentValue], ["Due", ""])
    }
    #endif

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
}
