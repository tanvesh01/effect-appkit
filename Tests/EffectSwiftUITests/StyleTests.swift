import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class StyleTests: XCTestCase {
    func testStyleWritesReplaceAtomicallyAndClearWithoutChangingTheNode() async throws {
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const stack = __suCreate('stack', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, stack, null); __suInsert(stack, next, null);
            __suSet(stack, 'style', '{"spacing":0,"alignment":"trailing","padding":6}');
            const writes = ['{"padding":20,"spacing":-1}', '{"padding":0}', ''];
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
        XCTAssertEqual(stack.style?.padding, 6)
        XCTAssertEqual(stack.style?.spacing, 0)
        XCTAssertEqual(stack.style?.alignment, .trailing)
        next.press()
        XCTAssertEqual(stack.style?.padding, 0)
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
    func testFocusedButtonSurvivesAddingChangingAndRemovingTint() async throws {
        struct EditableLabel: NSViewRepresentable {
            func makeNSView(context: Context) -> NSTextField { NSTextField(string: "Editable") }
            func updateNSView(_ view: NSTextField, context: Context) {}
        }
        struct EditableButtonStyle: ButtonStyle {
            func makeBody(configuration: Configuration) -> some View { EditableLabel() }
        }
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const action = __suCreate('button', 'Tint cycle'); __suInsert(__suRoot, action, null);
            const styles = ['{"tint":"primary"}', '{"tint":"secondary"}', ''];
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
        for _ in 0..<3 {
            action.press()
            try await Task.sleep(for: .milliseconds(50))
            XCTAssertTrue(window.firstResponder === responder)
            XCTAssertTrue(control === focusTarget(try XCTUnwrap(window.contentView)))
        }
    }
    #endif

    private func pixel(in image: CGImage, x: Int) throws -> [UInt8] {
        var rgba = [UInt8](repeating: 0, count: 4)
        try rgba.withUnsafeMutableBytes { bytes in
            let canvas = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 1, height: 1,
                bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            canvas.draw(image, in: CGRect(x: -x, y: -(image.height / 2), width: image.width, height: image.height))
        }
        return rgba
    }
}
