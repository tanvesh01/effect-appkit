#if os(macOS)
import AppKit
#endif
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class SymbolImageTests: XCTestCase {
    func testBridgeAcceptsAnySymbolNameAndRejectsOtherProperties() throws {
        // No name grammar or catalog check: an unknown name is stored and draws nothing, as in SwiftUI.
        let runtime = try EffectSwiftUIRuntime(script: """
            const image = __suCreate('symbolImage', ''); __suInsert(__suRoot, image, null);
            __suSet(image, 'systemName', 'Not.A-Symbol/2031');
            """)
        defer { runtime.close() }
        XCTAssertEqual(runtime.root.children.first?.systemImage, "Not.A-Symbol/2031")
        for (key, value) in [("systemImage", "star"), ("title", "Star"), ("value", "star"), ("focused", "true")] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
                __suSet(__suCreate('symbolImage', ''), '\(key)', '\(value)');
                """), "\(key)=\(value)")
        }
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suListen(__suCreate('symbolImage', ''), () => {});"))
    }

    func testVariableValueSetsUpdatesAndClearsOnOneNode() throws {
        for value in ["-0.1", "1.01", "nan", "inf", "half"] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
                __suSet(__suCreate('symbolImage', ''), 'variableValue', '\(value)');
                """), value)
        }
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('symbolLabel', ''), 'variableValue', '0.5');"))
        let runtime = try EffectSwiftUIRuntime(script: """
            const image = __suCreate('symbolImage', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, image, null); __suInsert(__suRoot, next, null);
            __suSet(image, 'systemName', 'speaker.wave.3.fill');
            const values = ['0.3', '1', ''];
            __suListen(next, () => __suSet(image, 'variableValue', values.shift()));
            """)
        defer { runtime.close() }
        let image = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        XCTAssertNil(image.variableValue)
        for expected in [0.3, 1, nil] as [Double?] {
            next.press()
            XCTAssertEqual(image.variableValue, expected)
            XCTAssertNotNil(ImageRenderer(content: NodeView(node: image)).cgImage)
        }
        XCTAssertTrue(runtime.root.children.first === image)
    }

    func testResizableChangesRenderedGeometryAndClearingRestoresTheSymbolSize() throws {
        for value in [#"{"resizingMode":"fit"}"#, #"{"capInsets":{"top":-1}}"#, #"{"capInsets":{"left":1}}"#,
                      #"{"capInsets":{"top":true}}"#, #"{"capInsets":{"top":null}}"#, #"{"capInsets":null}"#,
                      #"{"capInsets":{"top":1e999}}"#, #"{"mode":"tile"}"#, "[]", "{"] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
                __suSet(__suCreate('symbolImage', ''), 'resizable', '\(value)');
                """), value)
        }
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const image = __suCreate('symbolImage', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, image, null); __suInsert(__suRoot, next, null);
            __suSet(image, 'systemName', 'square.fill');
            const writes = ['{}', '{"capInsets":{"top":1,"leading":2},"resizingMode":"tile"}', ''];
            __suListen(next, () => __suSet(image, 'resizable', writes.shift()));
            """#)
        defer { runtime.close() }
        let image = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)

        // Render at a proposal far from the symbol's own size; report the output size and the drawn pixels' bounds.
        func render() throws -> (size: CGSize, ink: CGRect) {
            let renderer = ImageRenderer(content: NodeView(node: image))
            renderer.proposedSize = ProposedViewSize(width: 120, height: 60)
            renderer.scale = 1
            let cg = try XCTUnwrap(renderer.cgImage)
            let width = cg.width, height = cg.height
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            try pixels.withUnsafeMutableBytes { bytes in
                let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            var ink = CGRect.null
            for y in 0..<height { for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 0 {
                ink = ink.union(CGRect(x: x, y: y, width: 1, height: 1))
            } }
            return (CGSize(width: width, height: height), ink)
        }

        XCTAssertNil(image.resizing)
        let original = try render()
        // An unmodified symbol keeps its intrinsic size and ignores the proposal.
        XCTAssertLessThan(original.size.width, 60, "\(original)")
        XCTAssertLessThan(original.size.height, 40, "\(original)")

        next.press()
        XCTAssertEqual(image.resizing, ImageResizing(capInsets: EdgeInsets(), mode: .stretch))
        XCTAssertEqual(image.resizing?.mode, .stretch)
        XCTAssertEqual(image.resizing?.capInsets, EdgeInsets())
        let stretched = try render()
        // Stretch adopts the whole proposal and its ink reaches across most of it, unlike the original.
        XCTAssertEqual(stretched.size, CGSize(width: 120, height: 60))
        XCTAssertGreaterThan(stretched.ink.width, 90, "\(stretched)")
        XCTAssertGreaterThan(stretched.ink.height, 40, "\(stretched)")
        XCTAssertGreaterThan(stretched.ink.width, original.ink.width * 3, "\(stretched) vs \(original)")

        next.press()
        XCTAssertEqual(image.resizing?.mode, .tile)
        XCTAssertEqual(image.resizing?.capInsets, EdgeInsets(top: 1, leading: 2, bottom: 0, trailing: 0))
        // Tile also fills the proposal; how a vector symbol tiles is the platform's, so only the frame is asserted.
        XCTAssertEqual(try render().size, CGSize(width: 120, height: 60))

        next.press()
        XCTAssertNil(image.resizing)
        let restored = try render()
        XCTAssertEqual(restored.size, original.size)
        XCTAssertEqual(restored.ink, original.ink)
        XCTAssertTrue(runtime.root.children.first === image)
    }

    func testSymbolRenderingModeMatchesStockSwiftUIForEachModeAndClearingRestoresTheUnmodifiedImage() throws {
        for value in ["palette", "Hierarchical", "automatic"] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
                __suSet(__suCreate('symbolImage', ''), 'symbolRenderingMode', '\(value)');
                """), value)
        }
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('symbolLabel', ''), 'symbolRenderingMode', 'multicolor');"))
        // Apple's own example symbol for these modes, with one red foreground.
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const image = __suCreate('symbolImage', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, image, null); __suInsert(__suRoot, next, null);
            __suSet(image, 'systemName', 'exclamationmark.triangle.fill');
            __suSet(image, 'style', '{"textStyle":"title","foreground":{"light":"#FF0000","dark":"#FF0000"}}');
            const modes = ['monochrome', 'hierarchical', 'multicolor', ''];
            __suListen(next, () => __suSet(image, 'symbolRenderingMode', modes.shift()));
            """#)
        defer { runtime.close() }
        let image = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)

        struct Paint: Equatable { let width, height: Int; let pixels: [UInt8] }
        func paint(_ view: some View) throws -> Paint {
            let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
            renderer.scale = 2
            let cg = try XCTUnwrap(renderer.cgImage)
            var pixels = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
            try pixels.withUnsafeMutableBytes { bytes in
                let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: cg.width, height: cg.height, bitsPerComponent: 8,
                    bytesPerRow: cg.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            }
            return Paint(width: cg.width, height: cg.height, pixels: pixels)
        }
        // The same stock image, font and foreground with or without Image.symbolRenderingMode(_:), drawn on this OS.
        func stock(_ mode: SymbolRenderingMode?) throws -> Paint {
            let base = Image(systemName: "exclamationmark.triangle.fill")
            return try paint((mode.map { base.symbolRenderingMode($0) } ?? base)
                .font(.title).foregroundStyle(Color(.sRGB, red: 1, green: 0, blue: 0)))
        }
        let modes: [(name: String, mode: SymbolRenderingMode)] = [("monochrome", .monochrome), ("hierarchical", .hierarchical), ("multicolor", .multicolor)]
        let unmodified = try stock(nil)
        let references = try modes.map { try stock($0.mode) }

        // Guard: a node-equals-stock comparison only shows the mode was applied if this OS draws that mode
        // differently from at least one other state. No assumption about which mode, if any, unset matches.
        guard references.contains(where: { $0 != unmodified }) else {
            throw XCTSkip("This OS draws every symbol rendering mode of the example symbol alike")
        }

        XCTAssertNil(image.symbolRenderingMode)
        XCTAssertEqual(try paint(NodeView(node: image)), unmodified, "unset applies no modifier")
        for (index, entry) in modes.enumerated() {
            next.press()
            XCTAssertEqual(image.symbolRenderingMode?.rawValue, entry.name)
            let drawn = try paint(NodeView(node: image))
            XCTAssertEqual(drawn, references[index], entry.name)
        }
        next.press()
        XCTAssertNil(image.symbolRenderingMode)
        XCTAssertEqual(try paint(NodeView(node: image)), unmodified)
        XCTAssertTrue(runtime.root.children.first === image)
    }

    func testForegroundStylesMatchStockPaletteOverloadsAndUnsetKeepsTheSingleStyleAndInheritedMode() throws {
        for value in [#"["accent"]"#, #"["accent","primary","secondary","accent"]"#, #"["accent","red"]"#, #"["accent",null]"#,
                      ##"["accent",{"light":"#FFFFFF"}]"##, #"{"0":"accent"}"#, "[", "\"accent\""] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
                __suSet(__suCreate('symbolImage', ''), 'foregroundStyles', '\(value)');
                """), value)
        }
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: #"__suSet(__suCreate('symbolLabel', ''), 'foregroundStyles', '["accent","primary"]');"#))
        // Apple's palette example symbol (two layers), then a three-figure symbol, on one node with one red style.foreground.
        let runtime = try EffectSwiftUIRuntime(script: ##"""
            const image = __suCreate('symbolImage', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, image, null); __suInsert(__suRoot, next, null);
            __suSet(image, 'systemName', 'exclamationmark.triangle.fill');
            __suSet(image, 'style', '{"textStyle":"title","foreground":{"light":"#FF0000","dark":"#FF0000"}}');
            const yellow = {light: '#FFCC00', dark: '#FFCC00'}, cyan = {light: '#00FFFF', dark: '#00FFFF'},
              magenta = {light: '#FF00FF', dark: '#FF00FF'};
            const steps = [[['foregroundStyles', JSON.stringify([yellow, cyan])]],
              [['systemName', 'person.3.sequence.fill'], ['foregroundStyles', JSON.stringify([yellow, cyan, magenta])]],
              [['symbolRenderingMode', 'hierarchical']],
              [['symbolRenderingMode', ''], ['foregroundStyles', '']]];
            __suListen(next, () => { for (const [key, value] of steps.shift()) __suSet(image, key, value); });
            """##)
        defer { runtime.close() }
        let image = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)

        struct Paint: Equatable { let width, height: Int; let pixels: [UInt8] }
        func paint(_ view: some View) throws -> Paint {
            let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
            renderer.scale = 2
            let cg = try XCTUnwrap(renderer.cgImage)
            var pixels = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
            try pixels.withUnsafeMutableBytes { bytes in
                let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: cg.width, height: cg.height, bitsPerComponent: 8,
                                                      bytesPerRow: cg.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            }
            return Paint(width: cg.width, height: cg.height, pixels: pixels)
        }
        let red = Color(.sRGB, red: 1, green: 0, blue: 0), yellow = Color(.sRGB, red: 1, green: 0.8, blue: 0)
        let cyan = Color(.sRGB, red: 0, green: 1, blue: 1), magenta = Color(.sRGB, red: 1, green: 0, blue: 1)
        // Stock references on this OS: the plain image with SwiftUI's own overloads and nothing else.
        func symbol(_ name: String) -> some View { Image(systemName: name).font(.title) }
        let triangleSingle = try paint(symbol("exclamationmark.triangle.fill").foregroundStyle(red))
        let trianglePalette = try paint(symbol("exclamationmark.triangle.fill").foregroundStyle(yellow, cyan))
        let peopleSingle = try paint(symbol("person.3.sequence.fill").foregroundStyle(red))
        let peoplePalette = try paint(symbol("person.3.sequence.fill").foregroundStyle(yellow, cyan, magenta))
        let peopleHierarchical = try paint(Image(systemName: "person.3.sequence.fill").symbolRenderingMode(.hierarchical)
            .font(.title).foregroundStyle(yellow, cyan, magenta))
        // Guard: equality to a palette reference only shows the overload was applied if this OS draws it
        // differently from the single style. Otherwise the comparison proves nothing.
        guard trianglePalette != triangleSingle, peoplePalette != peopleSingle else {
            throw XCTSkip("This OS draws the palette references like the single foreground style")
        }

        // Unset: only the single style.foreground applies, and an inherited mode reaches the image unchanged.
        XCTAssertEqual(try paint(NodeView(node: image)), triangleSingle)
        XCTAssertEqual(try paint(NodeView(node: image).symbolRenderingMode(.multicolor)),
                       try paint(symbol("exclamationmark.triangle.fill").foregroundStyle(red).symbolRenderingMode(.multicolor)))

        next.press()
        XCTAssertEqual(image.foregroundStyles.count, 2)
        let two = try paint(NodeView(node: image))
        // foregroundStyle(_:_:) without a mode, taking precedence over style.foreground.
        XCTAssertEqual(two, trianglePalette)
        XCTAssertNotEqual(two, triangleSingle)

        next.press()
        XCTAssertEqual(image.foregroundStyles.count, 3)
        let three = try paint(NodeView(node: image))
        XCTAssertEqual(three, peoplePalette)
        XCTAssertNotEqual(three, peopleSingle)

        next.press()
        // An explicit mode keeps it; the three styles are its levels. Compared only to the stock chain, not a fixed look.
        XCTAssertEqual(try paint(NodeView(node: image)), peopleHierarchical)

        next.press()
        XCTAssertTrue(image.foregroundStyles.isEmpty)
        XCTAssertEqual(try paint(NodeView(node: image)), peopleSingle)
        XCTAssertTrue(runtime.root.children.first === image)
    }

    #if os(macOS)
    func testLabelAndHintUpdatesReachTheImageAndClearingRestoresTheDerivedLabel() async throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const image = __suCreate('symbolImage', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, image, null); __suInsert(__suRoot, next, null);
            __suSet(image, 'systemName', 'star.fill');
            const steps = [[['accessibilityLabel', 'Favorite'], ['accessibilityHint', 'Marked by you']],
              [['accessibilityLabel', ''], ['accessibilityHint', '']]];
            __suListen(next, () => { for (const [key, value] of steps.shift()) __suSet(image, key, value); });
            """)
        defer { runtime.close() }
        let image = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 80, height: 80),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: NodeView(node: image))
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }

        func imageElement(_ element: NSAccessibilityProtocol) -> NSAccessibilityProtocol? {
            if element.accessibilityRole() == .image { return element }
            for case let child as NSAccessibilityProtocol in element.accessibilityChildren() ?? [] {
                if let found = imageElement(child) { return found }
            }
            return nil
        }
        func read() -> (label: String?, help: String?)? {
            imageElement(host).map { ($0.accessibilityLabel(), $0.accessibilityHelp()) }
        }
        try await waitFor { read() != nil }
        let derived = read()?.label
        XCTAssertNotEqual(derived, "Favorite")
        next.press()
        try await waitFor { read()?.label == "Favorite" && read()?.help == "Marked by you" }
        next.press()
        try await waitFor {
            guard let image = read() else { return false }
            return image.label == derived && (image.help ?? "").isEmpty
        }
        XCTAssertTrue(runtime.root.children.first === image)
    }

    private func waitFor(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), file: file, line: line)
    }
    #endif
}
