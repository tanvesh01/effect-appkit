#if os(macOS)
import AppKit
#endif
import JavaScriptCore
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class GroupBoxTests: XCTestCase {
    func testMatchesStockTitledAndUntitledInitializersAcrossWrites() throws {
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('untitledGroupBox', ''), 'title', '');"))
        let runtime = try EffectSwiftUIRuntime(script: """
            const box = __suCreate('groupBox', '**Draft** %@'), child = __suCreate('text', 'Pending');
            const untitled = __suCreate('untitledGroupBox', ''), otherChild = __suCreate('text', 'Pending');
            const next = __suCreate('button', 'Next');
            __suInsert(__suRoot, box, null); __suInsert(box, child, null);
            __suInsert(__suRoot, untitled, null); __suInsert(untitled, otherChild, null); __suInsert(__suRoot, next, null);
            const steps = [() => __suSet(box, 'title', ''), () => [child, otherChild].forEach(c => __suSet(c, 'value', 'Published'))];
            __suListen(next, () => steps.shift()());
            """)
        defer { runtime.close() }
        let box = try XCTUnwrap(runtime.root.children.first), next = try XCTUnwrap(runtime.root.children.last)
        let untitled = try XCTUnwrap(runtime.root.children.first { $0.kind == "untitledGroupBox" })
        func pixels(_ view: some View) throws -> [UInt8] {
            let content = view.frame(width: 240, height: 100).background(.white).environment(\.colorScheme, .light)
            let image = try XCTUnwrap(ImageRenderer(content: content).cgImage)
            var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
            try bytes.withUnsafeMutableBytes { buffer in
                let canvas = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                    bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
                canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            return bytes
        }
        var previous: [UInt8]?
        for (index, state) in [("**Draft** %@", "Pending"), ("", "Pending"), ("", "Published")].enumerated() {
            if index > 0 { next.press() }
            let (title, body) = state
            let actual = try pixels(NodeView(node: box))
            XCTAssertEqual(actual, try pixels(GroupBox(title) { Text(verbatim: body) }), "step \(index)")
            XCTAssertEqual(try pixels(NodeView(node: untitled)), try pixels(GroupBox(content: { Text(verbatim: body) })), "step \(index)")
            if let previous { XCTAssertNotEqual(actual, previous, "step \(index) must change the drawing") }
            previous = actual
        }
    }

    #if DEBUG
    func testPreviewAcceptsTextContentButRejectsAnEditor() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const drawings = [];
            for (const kind of ['groupBox', 'untitledGroupBox', 'form', 'button']) for (const child of ['text', 'textEditor', 'textField']) {
                const box = __suCreate(kind, '');
                const parent = kind === 'form' ? __suCreate('section', 'Details') : box;
                if (parent !== box) __suInsert(box, parent, null);
                __suInsert(parent, __suCreate(child, ''), null); __suInsert(__suRoot, box, null);
                drawings.push(box);
            }
            """)
        defer { runtime.close() }
        let boxes = runtime.root.children
        runtime.evaluateDevelopmentScript("drawings.forEach(box => __suRemove(box));")
        let inspector = NativeInspector(root: runtime.root)
        let context = try XCTUnwrap(JSContext())
        inspector.install { context.setObject($1, forKeyedSubscript: $0 as NSString) }
        inspector.appeared(runtime.root)
        XCTAssertEqual(boxes.count, 12)
        for box in boxes {
            context.setObject(box, forKeyedSubscript: "drawing" as NSString)
            let result = try XCTUnwrap(context.evaluateScript("__suDevToolsPreview(drawing, 1)"))
            XCTAssertTrue(result.isBoolean)
            let content = box.kind == "form" ? box.children.first?.children.first : box.children.first
            XCTAssertEqual(result.toBool(), content?.kind == "text")
        }
    }
    #endif

    #if os(macOS)
    func testTitleAndDisabledUpdatesKeepTheMountedEditor() async throws {
        for kind in ["groupBox", "untitledGroupBox", "form"] { try await checkMountedEditor(in: kind) }
    }

    private func checkMountedEditor(in kind: String) async throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const box = __suCreate('\(kind)', ''), editor = __suCreate('textEditor', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, box, null); __suInsert(box, editor, null); __suInsert(__suRoot, next, null);
            if ('\(kind)' === 'groupBox') __suSet(box, 'title', 'Draft');
            const steps = [['', 'true'], ['Final', 'false']];
            __suListen(next, () => { const [title, disabled] = steps.shift();
                if ('\(kind)' === 'groupBox') __suSet(box, 'title', title);
                __suSet(box, 'disabled', disabled); });
            """)
        defer { runtime.close() }
        let box = try XCTUnwrap(runtime.root.children.first), next = try XCTUnwrap(runtime.root.children.last)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 120),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let host = NSHostingView(rootView: NodeView(node: box))
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func editor(in view: NSView) -> NSTextView? {
            if let text = view as? NSTextView { return text }
            for child in view.subviews { if let text = editor(in: child) { return text } }
            return nil
        }
        func waitForEditor(editable: Bool) async throws -> NSTextView {
            let deadline = ContinuousClock.now + .seconds(2)
            while editor(in: host)?.isEditable != editable, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            let view = try XCTUnwrap(editor(in: host))
            XCTAssertEqual(view.isEditable, editable)
            return view
        }
        let original = try await waitForEditor(editable: true)
        for editable in [false, true] {
            next.press()
            let current = try await waitForEditor(editable: editable)
            XCTAssertTrue(current === original)
        }
    }
    #endif
}
