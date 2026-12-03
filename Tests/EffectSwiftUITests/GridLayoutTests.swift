import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class GridLayoutTests: XCTestCase {
    #if os(macOS)
    func testScrollIndicatorCanOverrideAndRestoreInheritedVisibility() async throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const s = __suCreate('scroll',''), box = __suCreate('rectangle',''), b = __suCreate('button','');
            __suInsert(__suRoot,s,null); __suInsert(s,box,null); __suInsert(__suRoot,b,null);
            __suSet(s,'axis','horizontal'); __suSet(box,'style','{"width":800,"height":20}');
            const steps = ['never','']; __suListen(b, () => __suSet(s,'scrollIndicators',steps.shift()));
            """)
        defer { runtime.close() }
        let node = try XCTUnwrap(runtime.root.children.first), next = try XCTUnwrap(runtime.root.children.last)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: NodeView(node: node).scrollIndicators(.visible))
        window.setContentSize(NSSize(width: 200, height: 100)); window.orderFront(nil)
        defer { window.close() }
        let host = try XCTUnwrap(window.contentView)
        func scroll(_ view: NSView) -> NSScrollView? { (view as? NSScrollView) ?? view.subviews.lazy.compactMap(scroll).first }
        for (stage, visible) in [true, false, true].enumerated() {
            if stage != 0 { next.press() }
            let deadline = ContinuousClock.now + .seconds(2)
            func hasIndicator() -> Bool? {
                scroll(host).map { $0.hasHorizontalScroller && $0.horizontalScroller?.isHidden == false }
            }
            while hasIndicator() != visible && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertEqual(hasIndicator(), visible, "stage \(stage)")
        }
    }
    #endif

    func testGapsAlignmentAndCellSpanMatchSwiftUIAcrossReset() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const add = (p, kind) => { const n = __suCreate(kind, ''); __suInsert(p,n,null); return n; };
            const grid = add(__suRoot,'grid'), first = add(grid,'gridRow'), second = add(grid,'gridRow');
            const box = (p,w,h) => { const n = add(p,'rectangle'); __suSet(n,'style',JSON.stringify({width:w,height:h})); return n; };
            box(first,9,18); box(first,15,6); const wide = box(second,53,4);
            __suSet(grid,'style','{"spacing":3}');
            const next = add(__suRoot,'button'); let active = false;
            __suListen(next, () => {
                active = !active;
                __suSet(grid,'horizontalSpacing',active?'13':''); __suSet(grid,'verticalSpacing',active?'7':'');
                __suSet(grid,'alignment',active?'trailing':''); __suSet(first,'alignment',active?'bottom':'');
                __suSet(wide,'style',JSON.stringify({width:53,height:4,...(active?{gridCellColumns:2}:{})}));
            });
            """)
        defer { runtime.close() }
        let grid = try XCTUnwrap(runtime.root.children.first), next = try XCTUnwrap(runtime.root.children.last)
        func pixels(_ view: some View) throws -> Data {
            let image = ImageRenderer(content: view.frame(width: 100, height: 50, alignment: .topLeading).foregroundStyle(.black).background(.white))
            return try XCTUnwrap(image.cgImage?.dataProvider?.data) as Data
        }
        var initial: Data?
        for stage in 0...2 {
            if stage > 0 { next.press() }
            let active = stage == 1
            let stock = Grid(alignment: active ? .trailing : .leading, horizontalSpacing: active ? 13 : 3, verticalSpacing: active ? 7 : 3) {
                GridRow(alignment: active ? .bottom : nil) {
                    Rectangle().frame(width: 9, height: 18); Rectangle().frame(width: 15, height: 6)
                }
                GridRow { Rectangle().frame(width: 53, height: 4).gridCellColumns(active ? 2 : 1) }
            }
            let expected = try pixels(stock)
            if stage == 0 { initial = expected }
            if active { XCTAssertNotEqual(initial, expected) }
            XCTAssertEqual(try pixels(NodeView(node: grid)), expected, "stage \(stage)")
        }
    }

    func testSpacerMinimumAndPlatformDefault() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const s = __suCreate('spacer',''); __suInsert(__suRoot,s,null);
            const b = __suCreate('button',''); __suInsert(__suRoot,b,null);
            const steps = ['31', '0', '']; __suListen(b, () => __suSet(s, 'minLength', steps.shift()));
            """)
        defer { runtime.close() }
        let spacer = try XCTUnwrap(runtime.root.children.first), next = try XCTUnwrap(runtime.root.children.last)
        func width(_ view: some View) throws -> Int {
            try XCTUnwrap(ImageRenderer(content: HStack(spacing: 0) { Color.black.frame(width: 5, height: 3); view }.fixedSize()).cgImage).width
        }
        for length: CGFloat? in [31, 0, nil] {
            next.press()
            XCTAssertEqual(try width(NodeView(node: spacer)), try width(Spacer(minLength: length)))
        }
    }
}
