import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class CustomEventDeliveryTests: XCTestCase {
    private final class CountedEvent: Encodable {
        private(set) var encodings = 0
        var onEncode: (() -> Void)?

        func encode(to encoder: Encoder) throws {
            encodings += 1
            onEncode?()
            try ["steps": [-3, 0, 4]].encode(to: encoder)
        }
    }

    private typealias Sender<Event> = @MainActor (Event) -> Void
    private typealias ProbeContent<Event> = @MainActor (Bool, @escaping Sender<Event>) -> EmptyView

    private func mount<Event: Encodable>(_: Event.Type, script: String) throws -> (EffectSwiftUIRuntime, @MainActor (Event) -> Void) {
        try mount(script: script) { (content: @escaping ProbeContent<Event>) in
            NativeViewRegistration(name: "Probe", content: content)
        }
    }

    private func mount<Event>(_ format: NativeEventFormat<Event>, script: String) throws -> (EffectSwiftUIRuntime, Sender<Event>) {
        try mount(script: script) { (content: @escaping ProbeContent<Event>) in
            NativeViewRegistration(name: "Probe", event: format, content: content)
        }
    }

    private func mount<Event>(
        script: String,
        registration: (@escaping ProbeContent<Event>) -> NativeViewRegistration
    ) throws -> (EffectSwiftUIRuntime, Sender<Event>) {
        var send: Sender<Event>?
        let probe = registration { _, emit in
            send = emit
            return EmptyView()
        }
        let runtime = try EffectSwiftUIRuntime(script: """
            const probe = __suCreate('custom:Probe', '');
            __suSet(probe, 'props', 'true');
            __suInsert(__suRoot, probe, null);
            const output = __suCreate('label', 'no event');
            __suInsert(__suRoot, output, null);
            const receive = payload => __suSet(output, 'value', typeof payload === 'string' ? payload : 'not a string');
            \(script)
            """, registrations: [probe])
        let build = try XCTUnwrap(runtime.root.children.first?.customContent)
        _ = build([])
        return (runtime, try XCTUnwrap(send))
    }

    func testEncodesStructuredEventOnlyWhileListening() throws {
        let (runtime, emit) = try mount(CountedEvent.self, script: """
            const listen = __suCreate('checkbox', 'Listen');
            __suInsert(__suRoot, listen, null);
            __suListen(listen, on => __suListen(probe, on ? receive : null));
            const remove = __suCreate('button', 'Remove');
            __suInsert(__suRoot, remove, null);
            __suListen(remove, () => { __suRemove(probe); __suSet(output, 'value', 'removed'); });
            """)
        defer { runtime.close() }
        let output = try XCTUnwrap(runtime.root.children.first { $0.kind == "label" })
        let listen = try XCTUnwrap(runtime.root.children.first { $0.kind == "checkbox" })
        let remove = try XCTUnwrap(runtime.root.children.first { $0.kind == "button" })
        let event = CountedEvent()

        emit(event)
        XCTAssertEqual(event.encodings, 0)
        XCTAssertEqual(output.text, "no event")

        listen.change(checked: true)
        emit(event)
        XCTAssertEqual(event.encodings, 1)
        XCTAssertEqual(try JSONDecoder().decode([String: [Int]].self, from: Data(output.text.utf8)), ["steps": [-3, 0, 4]])

        listen.change(checked: false)
        emit(event)
        XCTAssertEqual(event.encodings, 1)

        listen.change(checked: true)
        event.onEncode = { remove.press() }
        emit(event)
        XCTAssertEqual(output.text, "removed", "Do not call a listener removed during encoding")
        emit(event)
        XCTAssertEqual(event.encodings, 2)
    }

    func testNestedSnapshotKeepsFoundationValuesAndFullCodingPath() throws {
        struct Path: Encodable {
            func encode(to encoder: Encoder) throws {
                var value = encoder.singleValueContainer()
                try value.encode(encoder.codingPath.map { $0.intValue.map(String.init) ?? $0.stringValue })
            }
        }
        struct Row: Encodable {
            let path = Path(), bytes = Data([0, 255]), url = URL(string: "https://example.org/a")!
            let amount = Decimal(string: "123.125")!
            let number: Double
        }
        struct Event: Encodable { let rows: [Row] }
        let (runtime, emit) = try mount(Event.self, script: """
            let deliveries = 0;
            __suListen(probe, payload => {
                ++deliveries;
                const row = JSON.parse(payload).rows[1];
                receive(JSON.stringify([deliveries, row.path.join('.'), row.bytes, row.url, row.amount]));
            });
            """)
        defer { runtime.close() }
        let output = try XCTUnwrap(runtime.root.children.first { $0.kind == "label" })
        emit(Event(rows: [Row(number: 0), Row(number: .nan)]))
        emit(Event(rows: [Row(number: 0), Row(number: 1)]))
        XCTAssertEqual(output.text, #"[1,"rows.1.path","AP8=","https://example.org/a",123.125]"#)
    }

    func testScalarIntArrivesAsJSONString() throws {
        let (runtime, emit) = try mount(Int.self, script: """
            __suListen(probe, (...args) => { if (args.length === 1) receive(args[0]); });
            """)
        defer { runtime.close() }
        let output = try XCTUnwrap(runtime.root.children.first { $0.kind == "label" })
        emit(-17)
        XCTAssertEqual(output.text, "-17")
        emit(0)
        XCTAssertEqual(output.text, "0")
    }

    func testListenerCanThrowAndNextEventPreservesUnicodeAndEscapedNul() throws {
        let (runtime, emit) = try mount(String.self, script: """
            let first = true;
            __suListen(probe, payload => {
                if (first) { first = false; throw Error('rejected first event'); }
                __suSet(output, 'value', JSON.parse(payload));
            });
            """)
        defer { runtime.close() }
        let output = try XCTUnwrap(runtime.root.children.first { $0.kind == "label" })
        emit("first")
        XCTAssertEqual(output.text, "no event")
        let text = "é\u{0}🚄"
        emit(text)
        XCTAssertEqual(output.text, text)
    }

    func testTypedContainerDeliversNestedValuesAndSkipsNonfiniteNumbers() throws {
        struct Row { let value: Double; let note: String? }
        struct Batch { let title: String; let rows: [Row] }
        let row = NativeEventFormat<Row>.object(
            .field("value", .double, { $0.value }),
            .field("note", .nullable(.string), { $0.note })
        )
        let batch = NativeEventFormat<Batch>.object(
            .field("__proto__", .string, { $0.title }),
            .field("rows", .array(row), { $0.rows })
        )
        let (runtime, emit) = try mount(script: """
            let deliveries = 0;
            __suListen(probe, (...args) => {
                const [event, direct] = args;
                receive(JSON.stringify([++deliveries, args.length, direct === true,
                    Object.prototype.propertyIsEnumerable.call(event, '__proto__'), event.__proto__,
                    Array.isArray(event.rows), event.rows[0].note === null, event.rows[1].note,
                    event.rows[1].value]));
            });
            """) { (content: @escaping ProbeContent<Batch>) in
                NativeViewRegistration(name: "Probe", event: batch, container: { props, emit, _ in content(props, emit) })
            }
        defer { runtime.close() }
        let output = try XCTUnwrap(runtime.root.children.first { $0.kind == "label" })
        let first = Row(value: 0, note: nil)
        for invalid in [Double.nan, .infinity, -.infinity] {
            emit(Batch(title: "invalid", rows: [first, Row(value: invalid, note: nil)]))
            XCTAssertEqual(output.text, "no event")
        }
        emit(Batch(title: "🚄", rows: [first, Row(value: -1.25, note: "京都")]))
        XCTAssertEqual(output.text, #"[1,2,true,true,"🚄",true,true,"京都",-1.25]"#)
    }

    func testTypedNestedArraysIgnoreInheritedIndexSetters() throws {
        let format = NativeEventFormat<[[Int]?]>.array(.nullable(.array(.int)))
        let (runtime, emit) = try mount(format, script: """
            let hits = 0;
            Object.defineProperty(Array.prototype, '7', { configurable: true, set() { ++hits; } });
            __suListen(probe, value => {
                delete Array.prototype[7];
                const inner = value[0];
                receive(JSON.stringify([hits, Object.getPrototypeOf(value) === Array.prototype,
                    Object.getPrototypeOf(inner) === Array.prototype, Object.hasOwn(inner, 7),
                    inner[7], value[1], value[2].length]));
            });
            """)
        defer { runtime.close() }
        let output = try XCTUnwrap(runtime.root.children.first { $0.kind == "label" })
        emit([Array(0...7), nil, []])
        XCTAssertEqual(output.text, "[0,true,true,true,7,null,0]")
    }

    func testTypedStringDeliversLiteralJSONTextWithoutEncodingIt() throws {
        let (runtime, emit) = try mount(NativeEventFormat<String>.string, script: """
            __suListen(probe, (value, direct) => { if (direct === true) receive(value); });
            """)
        defer { runtime.close() }
        let output = try XCTUnwrap(runtime.root.children.first { $0.kind == "label" })
        for text in [#"{"answer":42}"#, "é\u{0}🚄"] {
            emit(text)
            XCTAssertEqual(output.text, text)
        }
    }

    func testTypedProjectionOnlyRunsWhileListeningAndUsesCurrentListener() throws {
        final class Event {
            var projections = 0
            var onProject: (() -> Void)?
        }
        let format = NativeEventFormat<Event>.object(.field("count", .int, {
            $0.projections += 1
            $0.onProject?()
            return $0.projections
        }))
        let (runtime, emit) = try mount(format, script: """
            const listen = __suCreate('checkbox', 'Listen');
            __suInsert(__suRoot, listen, null);
            let generation = 0;
            __suListen(listen, enabled => {
                const id = ++generation;
                __suListen(probe, enabled ? value => receive(id + ':' + value.count) : null);
            });
            const remove = __suCreate('button', 'Remove');
            __suInsert(__suRoot, remove, null);
            __suListen(remove, () => { __suRemove(probe); receive('removed'); });
            """)
        defer { runtime.close() }
        let output = try XCTUnwrap(runtime.root.children.first { $0.kind == "label" })
        let listen = try XCTUnwrap(runtime.root.children.first { $0.kind == "checkbox" })
        let remove = try XCTUnwrap(runtime.root.children.first { $0.kind == "button" })
        let event = Event()

        listen.change(checked: true)
        listen.change(checked: false)
        emit(event)
        XCTAssertEqual(event.projections, 0)
        listen.change(checked: true)
        event.onProject = {
            listen.change(checked: false)
            listen.change(checked: true)
        }
        emit(event)
        XCTAssertEqual(output.text, "5:1")

        event.onProject = { remove.press() }
        emit(event)
        XCTAssertEqual(output.text, "removed")
        emit(event)
        XCTAssertEqual(event.projections, 2)
    }
}
