#if os(macOS)
import AppKit
#endif
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class SectionTests: XCTestCase {
    func testBridgeAcceptsSectionOnlyDirectlyInList() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const list = __suCreate('list', ''), section = __suCreate('section', '');
            __suInsert(__suRoot, list, null); __suInsert(list, section, null);
            __suSet(section, 'title', '**Today** %@');
            __suInsert(section, __suCreate('label', 'Alpha'), null); __suInsert(section, __suCreate('text', 'Beta'), null);
            """)
        defer { runtime.close() }
        let section = try XCTUnwrap(runtime.root.children.first?.children.first)
        XCTAssertEqual(section.kind, "section")
        XCTAssertEqual(section.text, "**Today** %@")
        XCTAssertEqual(section.children.map(\.text), ["Alpha", "Beta"])
        for parent in ["__suRoot", "__suCreate('stack', '')", "__suCreate('scroll', '')", "__suCreate('section', '')"] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suInsert(\(parent), __suCreate('section', ''), null);"), parent)
        }
        // No identifier, style, hint or events: SwiftUI would pass them to every row of the section.
        for (key, value) in [("accessibilityIdentifier", "today"), ("style", #"{\"padding\":4}"#), ("accessibilityHint", "Rows"), ("value", "Today")] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('section', ''), '\(key)', '\(value)');"), key)
        }
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suListen(__suCreate('section', ''), () => {});"))
    }

    func testFootedSectionNeedsItsFooterBeforeInsertion() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const list = __suCreate('list', ''), section = __suCreate('sectionWithFooter', '');
            __suSet(section, 'title', 'Today'); __suSet(section, 'footer', '');
            __suInsert(__suRoot, list, null); __suInsert(list, section, null);
            __suInsert(section, __suCreate('label', 'Alpha'), null);
            """)
        defer { runtime.close() }
        let section = try XCTUnwrap(runtime.root.children.first?.children.first)
        XCTAssertEqual(section.kind, "sectionWithFooter")
        XCTAssertEqual(section.text, "Today")
        // An empty footer is present, not missing.
        XCTAssertEqual(section.footerText, "")
        XCTAssertEqual(section.children.map(\.text), ["Alpha"])
        // No footer written: missing, which only h.section expresses.
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
            const list = __suCreate('list', ''); __suInsert(__suRoot, list, null);
            const section = __suCreate('sectionWithFooter', ''); __suSet(section, 'title', 'Today');
            __suInsert(list, section, null);
            """))
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('section', ''), 'footer', 'x');"))
        for (key, value) in [("accessibilityIdentifier", "today"), ("style", #"{\"padding\":4}"#), ("accessibilityHint", "Rows")] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('sectionWithFooter', ''), '\(key)', '\(value)');"), key)
        }
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
            const section = __suCreate('sectionWithFooter', ''); __suSet(section, 'footer', 'x');
            __suInsert(__suCreate('stack', ''), section, null);
            """))
    }

    #if os(macOS)
    func testHeaderChangesKeepTheListRowsAndTheirNativeViews() async throws {
        struct MountProbe: NSViewRepresentable {
            let didMount: () -> Void
            func makeNSView(context: Context) -> NSView { didMount(); return NSView() }
            func updateNSView(_ view: NSView, context: Context) {}
        }
        var mounts = 0
        let probe = NativeViewRegistration(name: "Probe") { (_: Bool, _: @escaping @MainActor (Int) -> Void) in
            MountProbe(didMount: { mounts += 1 }).frame(width: 20, height: 20)
        }
        let runtime = try EffectSwiftUIRuntime(script: """
            const list = __suCreate('list', ''), section = __suCreate('section', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, list, null); __suInsert(__suRoot, next, null);
            __suSet(section, 'title', 'Today'); __suInsert(list, section, null);
            const row = __suCreate('custom:Probe', ''); __suSet(row, 'props', 'true');
            __suInsert(section, row, null); __suInsert(section, __suCreate('label', 'Alpha'), null);
            const titles = ['Due today', '', 'Later'];
            __suListen(next, () => __suSet(section, 'title', titles.shift()));
            """, registrations: [probe])
        defer { runtime.close() }
        let list = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        let section = try XCTUnwrap(list.children.first)
        let rows = section.children

        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 320),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let host = NSHostingView(rootView: NodeView(node: list))
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }

        func findTable(in view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            for child in view.subviews { if let table = findTable(in: child) { return table } }
            return nil
        }
        func texts(in view: NSView) -> [String] {
            var found: [String] = []
            // SwiftUI Text is exposed as a static text element whose value is the string.
            func visit(_ element: NSAccessibilityProtocol) {
                if element.accessibilityRole() == .staticText,
                   let value = element.accessibilityValue() as? String ?? element.accessibilityLabel() { found.append(value) }
                for case let child as NSAccessibilityProtocol in element.accessibilityChildren() ?? [] { visit(child) }
            }
            visit(view)
            return found
        }
        func wait(_ ready: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(2)
            while !ready(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        }

        try await wait { findTable(in: host) != nil && mounts == 1 && texts(in: host).contains("Today") }
        let table = try XCTUnwrap(findTable(in: host))
        let rowCount = table.numberOfRows
        XCTAssertGreaterThanOrEqual(rowCount, 2)
        XCTAssertEqual(mounts, 1)

        var previous = "Today"
        for title in ["Due today", "", "Later"] {
            next.press()
            XCTAssertEqual(section.text, title)
            try await wait { let shown = texts(in: host); return !shown.contains(previous) && (title.isEmpty || shown.contains(title)) }
            let shown = texts(in: host)
            XCTAssertFalse(shown.contains(previous), title)
            if !title.isEmpty { XCTAssertTrue(shown.contains(title), title) }
            XCTAssertTrue(shown.contains("Alpha"), title)
            // The same list, rows and row views: a header change neither reloads nor remounts the section's rows.
            XCTAssertTrue(findTable(in: host) === table, title)
            XCTAssertEqual(table.numberOfRows, rowCount, title)
            XCTAssertEqual(mounts, 1, title)
            XCTAssertTrue(section.children.elementsEqual(rows, by: ===), title)
            previous = title.isEmpty ? previous : title
        }
    }

    func testFooterAndHeaderWritesKeepTheListRowsAndTheirNativeViews() async throws {
        struct MountProbe: NSViewRepresentable {
            let didMount: () -> Void
            func makeNSView(context: Context) -> NSView { didMount(); return NSView() }
            func updateNSView(_ view: NSView, context: Context) {}
        }
        var mounts = 0
        let probe = NativeViewRegistration(name: "Probe") { (_: Bool, _: @escaping @MainActor (Int) -> Void) in
            MountProbe(didMount: { mounts += 1 }).frame(width: 20, height: 20)
        }
        let runtime = try EffectSwiftUIRuntime(script: """
            const list = __suCreate('list', ''), section = __suCreate('sectionWithFooter', ''), next = __suCreate('button', 'Next');
            __suSet(section, 'title', 'Today'); __suSet(section, 'footer', '2 items');
            __suInsert(__suRoot, list, null); __suInsert(__suRoot, next, null); __suInsert(list, section, null);
            const row = __suCreate('custom:Probe', ''); __suSet(row, 'props', 'true');
            __suInsert(section, row, null); __suInsert(section, __suCreate('label', 'Alpha'), null);
            const steps = [['footer', '2 open'], ['title', 'Due today'], ['footer', ''], ['footer', 'Nothing due'], ['title', '']];
            __suListen(next, () => { const [key, value] = steps.shift(); __suSet(section, key, value); });
            """, registrations: [probe])
        defer { runtime.close() }
        let list = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        let section = try XCTUnwrap(list.children.first)
        let rows = section.children

        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 320),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let host = NSHostingView(rootView: NodeView(node: list))
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }

        func findTable(in view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            for child in view.subviews { if let table = findTable(in: child) { return table } }
            return nil
        }
        func texts(in view: NSView) -> [String] {
            var found: [String] = []
            func visit(_ element: NSAccessibilityProtocol) {
                if element.accessibilityRole() == .staticText,
                   let value = element.accessibilityValue() as? String ?? element.accessibilityLabel() { found.append(value) }
                for case let child as NSAccessibilityProtocol in element.accessibilityChildren() ?? [] { visit(child) }
            }
            visit(view)
            return found
        }
        func wait(_ ready: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(2)
            while !ready(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        }

        try await wait { findTable(in: host) != nil && mounts == 1 && texts(in: host).contains("2 items") }
        let table = try XCTUnwrap(findTable(in: host))
        let rowCount = table.numberOfRows
        XCTAssertGreaterThanOrEqual(rowCount, 2)
        XCTAssertTrue(texts(in: host).contains("Today"))

        // Expected header and footer after each press, from the script's steps.
        let expected = [("Today", "2 open"), ("Due today", "2 open"), ("Due today", ""), ("Due today", "Nothing due"), ("", "Nothing due")]
        var gone = ["2 items"]
        for (title, footer) in expected {
            next.press()
            XCTAssertEqual(section.text, title)
            XCTAssertEqual(section.footerText, footer)
            let visible = [title, footer].filter { !$0.isEmpty }
            try await wait { let shown = texts(in: host); return visible.allSatisfy(shown.contains) && !gone.contains(where: shown.contains) }
            let shown = texts(in: host)
            for text in visible { XCTAssertTrue(shown.contains(text), "\(title)/\(footer): \(text)") }
            for text in gone { XCTAssertFalse(shown.contains(text), "\(title)/\(footer): \(text)") }
            XCTAssertTrue(shown.contains("Alpha"))
            // An empty footer keeps the same section: no reload, no remount and no change in table rows.
            XCTAssertTrue(findTable(in: host) === table, "\(title)/\(footer)")
            XCTAssertEqual(table.numberOfRows, rowCount, "\(title)/\(footer)")
            XCTAssertEqual(mounts, 1, "\(title)/\(footer)")
            XCTAssertTrue(section.children.elementsEqual(rows, by: ===))
            gone = ["Today", "2 items", "2 open"].filter { $0 != title && $0 != footer }
        }
    }
    #endif
}
