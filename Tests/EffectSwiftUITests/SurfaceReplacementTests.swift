#if os(macOS)
import AppKit
import EffectSwiftUI
import SwiftUI
import XCTest

private struct Milestone: Decodable {
    @MainActor static var events: [String] = []

    init(from decoder: Decoder) throws {
        let event = try decoder.singleValueContainer().decode(String.self)
        MainActor.assumeIsolated { Self.events.append(event) }
    }
}

@MainActor
private final class Source: ObservableObject {
    @Published var script: String
    init(_ script: String) { self.script = script }
}

private struct Host: View {
    @ObservedObject var source: Source
    let probe: NativeViewRegistration

    var body: some View { EffectSwiftUISurface(script: source.script, registrations: [probe]) }
}

@MainActor
final class SurfaceReplacementTests: XCTestCase {
    func testSourceChangesDuringReleaseMountOnlyLatestAfterRelease() async throws {
        func script(_ name: String) -> String {
            """
            const node = __suCreate('custom:Probe', '');
            const record = event => __suSet(node, 'props', JSON.stringify(event));
            record('mounted \(name)');
            __suInsert(__suRoot, node, null);
            """
        }
        let source = Source(script("first") + """
            globalThis.__suUnmount = () => new Promise(resolve => {
              record('closing first');
              setTimeout(() => { record('released first'); resolve(); }, 250);
            });
            """)
        let probe = NativeViewRegistration(name: "Probe") { (_: Milestone, _: @escaping @MainActor (String) -> Void) in
            EmptyView()
        }
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 80),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = NSHostingView(rootView: Host(source: source, probe: probe))
        window.orderFront(nil)
        defer { window.close(); Milestone.events.removeAll() }

        func wait(for event: String, line: UInt = #line) async throws {
            let deadline = ContinuousClock.now + .seconds(2)
            while !Milestone.events.contains(event), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            XCTAssertTrue(Milestone.events.contains(event), "Missing \(event): \(Milestone.events)", line: line)
        }
        try await wait(for: "mounted first")
        source.script = script("superseded")
        try await wait(for: "closing first")
        source.script = script("latest")
        try await wait(for: "mounted latest")
        XCTAssertEqual(Milestone.events, ["mounted first", "closing first", "released first", "mounted latest"])
    }
}
#endif
