import SwiftUI
import XCTest
#if os(macOS)
import AppKit
#endif
@testable import EffectSwiftUI

@MainActor
final class PresentationControlsTests: XCTestCase {
    func testBridgeAcceptsEachValueOnlyOnItsBuilderAndClears() throws {
        for (kind, key, value) in [("form", "formStyle", "inset"), ("list", "formStyle", "grouped"), ("sheet", "presentationDetents", "[]"),
                                   ("sheet", "presentationDetents", "[\"medium\",\"medium\"]"), ("sheet", "presentationDetents", "[\"fraction\"]"),
                                   ("sheet", "presentationDetents", "medium"), ("popover", "presentationDetents", "[\"large\"]"),
                                   ("popover", "attachmentAnchor", "zero"), ("popover", "arrowEdge", "Top"), ("sheet", "arrowEdge", "top"),
                                   ("confirmationDialog", "titleVisibility", "shown"), ("alert", "titleVisibility", "hidden")] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('\(kind)', ''), '\(key)', '\(value)');"), "\(kind) \(key) \(value)")
        }
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
            __suSet(__suCreate('tabView', ''), 'tabs', JSON.stringify([{id: 'a', title: 'A', systemImage: ''}]));
            """))
        let runtime = try EffectSwiftUIRuntime(script: """
            const nodes = ['form', 'sheet', 'popover', 'confirmationDialog', 'tabView'].map(kind => __suCreate(kind, ''));
            const [form, sheet, popover, dialog, tabs] = nodes;
            const stack = __suCreate('zStack', ''), reset = __suCreate('button', 'Reset');
            __suInsert(__suRoot, stack, null); __suInsert(__suRoot, reset, null);
            for (const node of nodes) __suInsert(stack, node, null);
            __suSet(form, 'formStyle', 'columns'); __suSet(sheet, 'presentationDetents', '["medium","large"]');
            __suSet(popover, 'attachmentAnchor', 'topLeading'); __suSet(popover, 'arrowEdge', 'trailing');
            __suSet(dialog, 'titleVisibility', 'hidden');
            __suSet(tabs, 'tabs', JSON.stringify([{id: 'a', title: 'A', systemImage: 'star'}, {id: 'b', title: 'B'}]));
            __suListen(reset, () => {
              __suSet(form, 'formStyle', ''); __suSet(sheet, 'presentationDetents', ''); __suSet(popover, 'attachmentAnchor', '');
              __suSet(popover, 'arrowEdge', ''); __suSet(dialog, 'titleVisibility', '');
            });
            """)
        defer { runtime.close() }
        let nodes = runtime.root.children[0].children
        XCTAssertEqual(nodes[0].presentationControls.formStyle, .columns)
        XCTAssertEqual(nodes[1].presentationControls.presentationDetentsValue, [.medium, .large])
        XCTAssertEqual(nodes[2].presentationControls.attachmentAnchor, .topLeading)
        XCTAssertEqual(nodes[2].presentationControls.arrowEdgeValue, .trailing)
        XCTAssertEqual(nodes[3].presentationControls.titleVisibilityValue, .hidden)
        XCTAssertEqual(nodes[4].tabs.map(\.systemImage), ["star", nil])
        runtime.root.children[1].press()
        // Omitted values: inherited form style, the system's large detent, the bounds anchor, a system-chosen edge,
        // and the visible dialog title this renderer used before the prop existed.
        XCTAssertNil(nodes[0].presentationControls.formStyle)
        XCTAssertEqual(nodes[1].presentationControls.presentationDetentsValue, [.large])
        XCTAssertNil(nodes[2].presentationControls.attachmentAnchor)
        XCTAssertNil(nodes[2].presentationControls.arrowEdgeValue)
        XCTAssertEqual(nodes[3].presentationControls.titleVisibilityValue, .visible)
    }

    func testFormStyleReplacesThenRestoresTheInheritedStyle() throws {
        // Fixed padding makes the inherited style measurable; a stock style replaces it.
        struct MeasuredFormStyle: FormStyle {
            func makeBody(configuration: Configuration) -> some View {
                VStack(alignment: .leading, spacing: 13) { configuration.content }.padding(17)
            }
        }
        let runtime = try EffectSwiftUIRuntime(script: """
            const form = __suCreate('form', ''); __suInsert(__suRoot, form, null);
            __suInsert(form, __suCreate('text', 'Name'), null); __suInsert(form, __suCreate('text', 'Address'), null);
            const reset = __suCreate('button', 'Reset'); __suInsert(__suRoot, reset, null);
            __suSet(form, 'formStyle', 'columns'); __suListen(reset, () => __suSet(form, 'formStyle', ''));
            """)
        defer { runtime.close() }
        let form = try XCTUnwrap(runtime.root.children.first)
        func size(_ view: some View) throws -> CGSize {
            let image = try XCTUnwrap(ImageRenderer(content: view.formStyle(MeasuredFormStyle()).fixedSize()).cgImage)
            return CGSize(width: image.width, height: image.height)
        }
        let inherited = try size(Form { Text(verbatim: "Name"); Text(verbatim: "Address") })
        let columns = try size(Form { Text(verbatim: "Name"); Text(verbatim: "Address") }.formStyle(.columns))
        XCTAssertNotEqual(columns, inherited)
        XCTAssertEqual(try size(NodeView(node: form)), columns)
        runtime.root.children[1].press()
        XCTAssertEqual(try size(NodeView(node: form)), inherited)
    }

    #if os(macOS)
    func testPopoverAnchorAndArrowEdgePlaceTheNativePopover() async throws {
        guard #available(macOS 15.1, *) else { throw XCTSkip("The SDK can ignore arrowEdge on earlier systems") }
        _ = NSApplication.shared
        // Popover frame relative to a 200 x 20 anchor centered in a 640 x 480 window, in screen points.
        func place(anchor: String, edge: String) async throws -> (popover: NSRect, anchor: NSRect) {
            let runtime = try EffectSwiftUIRuntime(script: """
                const popover = __suCreate('popover', ''), target = __suCreate('rectangle', ''), body = __suCreate('text', 'Popover body');
                __suSet(target, 'style', '{"width":200,"height":20}');
                __suInsert(popover, target, null); __suInsert(popover, body, null); __suInsert(__suRoot, popover, null);
                __suSet(popover, 'attachmentAnchor', '\(anchor)'); __suSet(popover, 'arrowEdge', '\(edge)');
                __suSet(popover, 'isPresented', 'true');
                """)
            defer { runtime.close() }
            let popover = try XCTUnwrap(runtime.root.children.first)
            let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 640, height: 480), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let existing = Set(NSApp.windows.filter(\.isVisible).map(ObjectIdentifier.init))
            window.contentView = NSHostingView(rootView: NodeView(node: popover).frame(width: 640, height: 480))
            window.makeKeyAndOrderFront(nil)
            defer { window.close() }
            func shown() -> NSWindow? { NSApp.windows.first { $0 !== window && $0.isVisible && !existing.contains(ObjectIdentifier($0)) } }
            let deadline = ContinuousClock.now + .seconds(4)
            while shown() == nil, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            try await Task.sleep(for: .milliseconds(400)) // Let the presentation animation finish.
            let frame = try XCTUnwrap(shown(), "No popover window").frame
            let content = window.convertToScreen(window.contentLayoutRect)
            return (frame, NSRect(x: content.midX - 100, y: content.midY - 10, width: 200, height: 20))
        }
        let trailing = try await place(anchor: "bounds", edge: "trailing")
        XCTAssertGreaterThanOrEqual(trailing.popover.minX, trailing.anchor.maxX - 2)
        let leading = try await place(anchor: "bounds", edge: "leading")
        XCTAssertLessThanOrEqual(leading.popover.maxX, leading.anchor.minX + 2)
        // Screen y grows upward: a top arrow edge places the popover above the anchor.
        let top = try await place(anchor: "bounds", edge: "top")
        XCTAssertGreaterThanOrEqual(top.popover.minY, top.anchor.maxY - 2)
        XCTAssertEqual(top.popover.midX, top.anchor.midX, accuracy: 4)
        let bottom = try await place(anchor: "bounds", edge: "bottom")
        XCTAssertLessThanOrEqual(bottom.popover.maxY, bottom.anchor.minY + 2)
        // A point anchor moves the attachment from the bounds center to the anchor's leading corner.
        let corner = try await place(anchor: "topLeading", edge: "top")
        XCTAssertEqual(corner.popover.midX, corner.anchor.minX, accuracy: 4)
    }

    #endif
}
