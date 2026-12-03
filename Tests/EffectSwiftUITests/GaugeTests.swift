import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class GaugeTests: XCTestCase {
    func testBridgeRejectsInvalidGaugeWrites() throws {
        let cases = [
            ("value", "nan"), ("value", "inf"), ("value", ""), ("value", "half"),
            ("bounds", #"{"lower":1,"upper":1}"#), ("bounds", #"{"lower":2,"upper":1}"#), ("bounds", #"{"lower":0}"#),
            ("total", "2"), ("checked", "true"), ("focused", "true"), ("accessibilityLabel", "Battery"),
            ("style", #"{"tint":"accent"}"#), ("style", #"{"textStyle":"caption"}"#),
            ("currentValueLabel", "40%"), ("currentValueLabel", "40"), ("currentValueLabel", #"{"text":"40%"}"#),
            ("boundsLabels", #"{"minimum":"0"}"#), ("boundsLabels", #"{"minimum":0,"maximum":1}"#), ("boundsLabels", #"["0","1"]"#)
        ]
        for (key, value) in cases {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
                __suSet(__suCreate('gauge', ''), '\(key)', '\(value)');
                """), "\(key)=\(value)")
        }
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suListen(__suCreate('gauge', ''), () => {});"))
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suInsert(__suCreate('gauge', ''), __suCreate('text', 'x'), null);"))
        for kind in ["progress", "stepper"] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: #"__suSet(__suCreate('\#(kind)', ''), 'bounds', '{"lower":0,"upper":1}');"#), kind)
        }
        for kind in ["progress", "slider", "stepper"] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: #"__suSet(__suCreate('\#(kind)', ''), 'currentValueLabel', '"1"');"#), kind)
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: #"__suSet(__suCreate('\#(kind)', ''), 'boundsLabels', '{"minimum":"0","maximum":"1"}');"#), kind)
        }
    }

    /// GaugeStyleConfiguration.value is the fraction SwiftUI computes from value and bounds. The probe style reports
    /// it and draws only configuration.label, so the node's gauge and a stock Gauge(value:in:label:) with the same
    /// verbatim Text must agree on the fraction and render the same label pixels at every step.
    func testFractionAndLabelMatchStockGaugeAcrossWritesWithoutRemounting() async throws {
        final class Probe { var fraction: Double? }
        struct ProbeStyle: GaugeStyle {
            let probe: Probe
            func makeBody(configuration: Configuration) -> some View {
                probe.fraction = configuration.value
                return configuration.label.font(.system(size: 13)).foregroundStyle(.black)
                    .frame(width: 160, height: 24).background(.white)
            }
        }

        let runtime = try EffectSwiftUIRuntime(script: #"""
            const gauge = __suCreate('gauge', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, gauge, null); __suInsert(__suRoot, next, null);
            __suSet(gauge, 'title', 'Battery'); __suSet(gauge, 'value', '0.4');
            const steps = [[['value', '0.9']], [['value', '21.5'], ['bounds', '{"lower":-10,"upper":40}'], ['title', 'Temperature']],
              [['bounds', ''], ['value', '0.25'], ['title', 'Battery']]];
            __suListen(next, () => { for (const [key, value] of steps.shift()) __suSet(gauge, key, value); });
            """#)
        defer { runtime.close() }
        let gauge = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        XCTAssertEqual(gauge.kind, "gauge")
        XCTAssertEqual(gauge.gaugeBounds, 0...1)

        let expected: [(value: Double, bounds: ClosedRange<Double>, title: String, fraction: Double)] = [
            (0.4, 0...1, "Battery", 0.4), (0.9, 0...1, "Battery", 0.9),
            (21.5, -10...40, "Temperature", 0.63), (0.25, 0...1, "Battery", 0.25)
        ]
        let live = Probe()
        let renderer = ImageRenderer(content: NodeView(node: gauge).gaugeStyle(ProbeStyle(probe: live)))
        for (step, state) in expected.enumerated() {
            if step > 0 { await redraw(renderer) { next.press() } }
            XCTAssertEqual(gauge.gaugeValue, state.value, "step \(step)")
            XCTAssertEqual(gauge.gaugeBounds, state.bounds, "step \(step)")
            XCTAssertEqual(gauge.text, state.title, "step \(step)")

            let stock = Probe()
            let reference = try XCTUnwrap(ImageRenderer(content: Gauge(value: state.value, in: state.bounds) { Text(verbatim: state.title) }
                .gaugeStyle(ProbeStyle(probe: stock))).cgImage)
            let image = try XCTUnwrap(renderer.cgImage)
            let fraction = try XCTUnwrap(live.fraction, "step \(step)")
            XCTAssertEqual(fraction, try XCTUnwrap(stock.fraction), accuracy: 1e-9, "step \(step)")
            XCTAssertEqual(fraction, state.fraction, accuracy: 1e-9, "step \(step)")
            XCTAssertEqual(try rgba(image), try rgba(reference), "label pixels, step \(step)")
        }
        // The other title renders different pixels, so the comparison above can tell labels apart.
        let other = try XCTUnwrap(ImageRenderer(content: Gauge(value: 0.25) { Text(verbatim: "Temperature") }
            .gaugeStyle(ProbeStyle(probe: Probe()))).cgImage)
        XCTAssertNotEqual(try rgba(other), try rgba(try XCTUnwrap(renderer.cgImage)))
    }

    /// A drawing built only from the writes history replays (title, value, bounds when set) renders as the live node.
    func testHistoryDrawingMatchesTheLiveGauge() throws {
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const live = __suCreate('gauge', 'Temperature'), drawing = __suCreate('gauge', 'Temperature');
            __suInsert(__suRoot, live, null); __suInsert(__suRoot, drawing, null);
            __suSet(live, 'value', '5'); __suSet(live, 'bounds', '{"lower":0,"upper":20}'); __suSet(live, 'value', '15');
            __suSet(drawing, 'bounds', '{"lower":0,"upper":20}'); __suSet(drawing, 'value', '15');
            """#)
        defer { runtime.close() }
        let live = try XCTUnwrap(runtime.root.children.first)
        let drawing = try XCTUnwrap(runtime.root.children.last)
        func render(_ node: NativeNode) throws -> [UInt8] {
            try rgba(try XCTUnwrap(ImageRenderer(content: NodeView(node: node).frame(width: 200, height: 60)).cgImage))
        }
        XCTAssertEqual(try render(live), try render(drawing))
    }

    /// GaugeStyleConfiguration reports each label slot as optional. The probe draws the label, current-value, minimum and
    /// maximum slots and records which are present, so for each label set the node's gauge and a stock Gauge with the
    /// same Apple overload and verbatim Text must agree on presence and pixels, across writes to one node.
    func testLabelSlotsMatchStockGaugeOverloadsAcrossWrites() async throws {
        final class Probe { var slots: [Bool]? }
        struct ProbeStyle: GaugeStyle {
            let probe: Probe
            func makeBody(configuration: Configuration) -> some View {
                probe.slots = [configuration.currentValueLabel != nil, configuration.minimumValueLabel != nil,
                               configuration.maximumValueLabel != nil]
                return VStack(spacing: 0) {
                    configuration.label
                    configuration.currentValueLabel
                    HStack(spacing: 0) { configuration.minimumValueLabel; Spacer(); configuration.maximumValueLabel }
                }
                .font(.system(size: 13)).foregroundStyle(.black).frame(width: 160, height: 60).background(.white)
            }
        }

        let runtime = try EffectSwiftUIRuntime(script: #"""
            const gauge = __suCreate('gauge', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, gauge, null); __suInsert(__suRoot, next, null);
            __suSet(gauge, 'title', 'Battery'); __suSet(gauge, 'value', '0.4');
            const steps = [[['currentValueLabel', '"40%"']],
              [['boundsLabels', '{"minimum":"Empty","maximum":"Full"}'], ['currentValueLabel', '"41%"']],
              [['currentValueLabel', '']], [['boundsLabels', '']]];
            __suListen(next, () => { for (const [key, value] of steps.shift()) __suSet(gauge, key, value); });
            """#)
        defer { runtime.close() }
        let gauge = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        XCTAssertNil(gauge.gaugeCurrentValueLabel)
        XCTAssertNil(gauge.gaugeBoundsLabels)

        func stock(_ current: String?, _ bounds: (String, String)?, _ probe: Probe) -> AnyView {
            let label = { Text(verbatim: "Battery") }
            switch (current, bounds) {
            case (nil, nil): return AnyView(Gauge(value: 0.4, label: label).gaugeStyle(ProbeStyle(probe: probe)))
            case let (current?, nil):
                return AnyView(Gauge(value: 0.4, label: label, currentValueLabel: { Text(verbatim: current) })
                    .gaugeStyle(ProbeStyle(probe: probe)))
            case let (nil, (minimum, maximum)?):
                return AnyView(Gauge(value: 0.4, label: label, currentValueLabel: { EmptyView() },
                                     minimumValueLabel: { Text(verbatim: minimum) }, maximumValueLabel: { Text(verbatim: maximum) })
                    .gaugeStyle(ProbeStyle(probe: probe)))
            case let (current?, (minimum, maximum)?):
                return AnyView(Gauge(value: 0.4, label: label, currentValueLabel: { Text(verbatim: current) },
                                     minimumValueLabel: { Text(verbatim: minimum) }, maximumValueLabel: { Text(verbatim: maximum) })
                    .gaugeStyle(ProbeStyle(probe: probe)))
            }
        }
        let expected: [(current: String?, bounds: (String, String)?)] = [
            (nil, nil), ("40%", nil), ("41%", ("Empty", "Full")), (nil, ("Empty", "Full")), (nil, nil)
        ]
        let live = Probe()
        let renderer = ImageRenderer(content: NodeView(node: gauge).gaugeStyle(ProbeStyle(probe: live)))
        var images: [[UInt8]] = []
        for (step, state) in expected.enumerated() {
            if step > 0 { await redraw(renderer) { next.press() } }
            XCTAssertEqual(gauge.gaugeCurrentValueLabel, state.current, "step \(step)")
            XCTAssertEqual(gauge.gaugeBoundsLabels, state.bounds.map { GaugeBoundsLabels(minimum: $0.0, maximum: $0.1) }, "step \(step)")
            let reference = Probe()
            let expectedImage = try rgba(try XCTUnwrap(ImageRenderer(content: stock(state.current, state.bounds, reference)).cgImage))
            let image = try rgba(try XCTUnwrap(renderer.cgImage))
            XCTAssertEqual(try XCTUnwrap(live.slots, "step \(step)"), try XCTUnwrap(reference.slots), "slots, step \(step)")
            XCTAssertEqual(image, expectedImage, "label pixels, step \(step)")
            images.append(image)
        }
        // The probe draws the label text, so each label set renders different pixels; the plain gauge renders as before.
        XCTAssertEqual(Set(images[0..<4]).count, 4)
        XCTAssertEqual(images[0], images[4])
        XCTAssertEqual(live.slots, [false, false, false])
    }

    /// A drawing built only from the writes history replays renders as the live gauge with both label slots.
    func testHistoryDrawingMatchesTheLiveGaugeWithLabels() throws {
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const live = __suCreate('gauge', 'Temperature'), drawing = __suCreate('gauge', 'Temperature');
            __suInsert(__suRoot, live, null); __suInsert(__suRoot, drawing, null);
            __suSet(live, 'value', '15'); __suSet(live, 'currentValueLabel', '"9°"'); __suSet(live, 'bounds', '{"lower":0,"upper":20}');
            __suSet(live, 'boundsLabels', '{"minimum":"0°","maximum":"20°"}'); __suSet(live, 'currentValueLabel', '"15°"');
            __suSet(drawing, 'bounds', '{"lower":0,"upper":20}'); __suSet(drawing, 'currentValueLabel', '"15°"');
            __suSet(drawing, 'boundsLabels', '{"minimum":"0°","maximum":"20°"}'); __suSet(drawing, 'value', '15');
            """#)
        defer { runtime.close() }
        let live = try XCTUnwrap(runtime.root.children.first)
        let drawing = try XCTUnwrap(runtime.root.children.last)
        func render(_ node: NativeNode) throws -> [UInt8] {
            try rgba(try XCTUnwrap(ImageRenderer(content: NodeView(node: node).frame(width: 200, height: 80)).cgImage))
        }
        XCTAssertEqual(try render(live), try render(drawing))
    }

    private func redraw<V>(_ renderer: ImageRenderer<V>, after write: () -> Void) async {
        let invalidated = expectation(description: "Gauge snapshot invalidated after model write")
        let observation = renderer.objectWillChange.prefix(1).sink { invalidated.fulfill() }
        write()
        await fulfillment(of: [invalidated], timeout: 2)
        observation.cancel()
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
}
