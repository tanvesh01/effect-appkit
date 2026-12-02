#if os(macOS)
import AppKit
#endif
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class DisabledTests: XCTestCase {
    /// Draws an 8×8 swatch from the button's own environment: red when enabled, blue when disabled.
    private struct EnabledSwatch: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { Swatch() }
        struct Swatch: View {
            @Environment(\.isEnabled) private var isEnabled
            var body: some View {
                Rectangle().fill(isEnabled ? Color(.sRGB, red: 1, green: 0, blue: 0) : Color(.sRGB, red: 0, green: 0, blue: 1))
                    .frame(width: 8, height: 8)
            }
        }
    }

    private func enabled(_ view: some View) throws -> Bool {
        let image = try XCTUnwrap(ImageRenderer(content: view.buttonStyle(EnabledSwatch())).cgImage)
        var rgba = [UInt8](repeating: 0, count: 4)
        try rgba.withUnsafeMutableBytes { bytes in
            let canvas = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            canvas.draw(image, in: CGRect(x: -image.width / 2, y: -image.height / 2, width: image.width, height: image.height))
        }
        XCTAssertTrue(rgba == [255, 0, 0, 255] || rgba == [0, 0, 255, 255], "\(rgba)")
        return rgba == [255, 0, 0, 255]
    }

    func testNestedFalseCannotReEnableADisabledAncestorAndClearingRestoresTheDefault() throws {
        // stack(disabled) > row(disabled: false) > button(disabled: false). Only the stack's writes change.
        let runtime = try EffectSwiftUIRuntime(script: """
            const stack = __suCreate('stack', ''), row = __suCreate('row', ''), action = __suCreate('button', 'Go');
            const next = __suCreate('button', 'Next');
            __suInsert(__suRoot, stack, null); __suInsert(stack, row, null); __suInsert(row, action, null);
            __suInsert(__suRoot, next, null);
            __suSet(row, 'disabled', 'false'); __suSet(action, 'disabled', 'false'); __suSet(stack, 'disabled', 'true');
            const writes = ['false', 'true', 'false'];
            __suListen(next, () => __suSet(stack, 'disabled', writes.shift()));
            """)
        defer { runtime.close() }
        let stack = try XCTUnwrap(runtime.root.children.first)
        let row = try XCTUnwrap(stack.children.first), action = try XCTUnwrap(row.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)

        XCTAssertFalse(try enabled(NodeView(node: stack)), "disabled(false) inside a disabled stack")
        XCTAssertFalse(try enabled(NodeView(node: row).disabled(true)), "disabled(false) inside a disabled host")
        XCTAssertTrue(try enabled(NodeView(node: row)), "false alone is SwiftUI's default")
        for expected in [true, false, true] {
            next.press()
            XCTAssertEqual(try enabled(NodeView(node: stack)), expected)
        }
        // A disabled leaf stays disabled under an enabled ancestor.
        let leaf = try EffectSwiftUIRuntime(script: """
            const b = __suCreate('button', 'Leaf'); __suInsert(__suRoot, b, null); __suSet(b, 'disabled', 'true');
            """)
        defer { leaf.close() }
        XCTAssertFalse(try enabled(NodeView(node: try XCTUnwrap(leaf.root.children.first)).disabled(false)))
        XCTAssertTrue(stack.children.first === row && row.children.first === action)
        XCTAssertFalse(stack.disabled)
    }

    func testBridgeRejectsNonBooleansAndUnsupportedKinds() {
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('button', ''), 'disabled', 'yes');"))
        for kind in ["label", "symbolImage", "rectangle", "section", "progress"] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('\(kind)', ''), 'disabled', 'true');"), kind)
        }
    }

    #if os(macOS)
    func testDisablingKeepsTheMountedControlAndTheEditorFollowsItsAncestor() async throws {
        struct MountProbe: NSViewRepresentable {
            let didMount: () -> Void
            func makeNSView(context: Context) -> NSView { didMount(); return NSView() }
            func updateNSView(_ view: NSView, context: Context) {}
        }
        struct ProbeStyle: PrimitiveButtonStyle {
            let didMount: () -> Void
            func makeBody(configuration: Configuration) -> some View {
                Button(configuration).background { MountProbe(didMount: didMount) }
            }
        }
        let runtime = try EffectSwiftUIRuntime(script: """
            const stack = __suCreate('stack', ''), action = __suCreate('button', 'Go'), editor = __suCreate('textEditor', '');
            __suInsert(__suRoot, stack, null); __suInsert(stack, action, null); __suInsert(stack, editor, null);
            __suSet(editor, 'disabled', 'false');
            const writes = [[action, 'true'], [action, 'false'], [stack, 'true'], [stack, 'false']];
            __suListen(action, () => { const [node, value] = writes.shift(); __suSet(node, 'disabled', value); });
            """)
        defer { runtime.close() }
        let stack = try XCTUnwrap(runtime.root.children.first)
        let action = try XCTUnwrap(stack.children.first)
        _ = NSApplication.shared
        var mounts = 0
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: NodeView(node: stack).buttonStyle(ProbeStyle { mounts += 1 }))
        window.orderFront(nil)
        defer { window.close() }
        func textView(_ view: NSView) -> NSTextView? {
            for child in view.subviews { if let t = child as? NSTextView ?? textView(child) { return t } }
            return nil
        }
        func settle(_ condition: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(2)
            while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        }
        try await settle { textView(window.contentView!) != nil }
        let editor = try XCTUnwrap(textView(try XCTUnwrap(window.contentView)))
        // action true/false leaves the editor editable; stack true makes it read-only despite its own false.
        for editable in [true, true, false, true] {
            action.press()
            try await settle { editor.isEditable == editable }
            XCTAssertEqual(editor.isEditable, editable)
            XCTAssertEqual(mounts, 1, "the button was remounted")
            XCTAssertTrue(textView(window.contentView!) === editor, "the editor was remounted")
        }
    }
    #endif
}
