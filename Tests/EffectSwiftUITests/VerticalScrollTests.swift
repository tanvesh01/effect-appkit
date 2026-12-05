#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class VerticalScrollTests: XCTestCase {
    @Observable fileprivate final class Transcript {
        var count = 1
        var followBottom = true
    }

    private struct TranscriptView: View {
        let transcript: Transcript

        var body: some View {
            VerticalScroll(followBottom: transcript.followBottom) {
                ForEach(0..<transcript.count, id: \.self) { index in
                    Text("Row \(index)").frame(height: 32)
                }
            }
        }
    }

    func testAppendingFollowsOnlyWhileEnabledAndAlreadyAtBottom() async throws {
        _ = NSApplication.shared
        let transcript = Transcript()
        let host = NSHostingView(rootView: TranscriptView(transcript: transcript))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 160),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }

        func findScroll(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            for child in view.subviews {
                if let scroll = findScroll(in: child) { return scroll }
            }
            return nil
        }
        func wait(_ message: String, line: UInt = #line, until ready: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(2)
            while !ready(), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            XCTAssertTrue(ready(), message, line: line)
        }

        try await wait("Expected a laid-out, initially underfilled viewport") {
            guard let scroll = findScroll(in: host), let document = scroll.documentView else { return false }
            return document.bounds.height >= 32 && scroll.documentVisibleRect.height >= document.bounds.height - 1
        }
        let scroll = try XCTUnwrap(findScroll(in: host))
        let document = try XCTUnwrap(scroll.documentView)
        func bottomOffset() -> CGFloat {
            document.isFlipped ? document.bounds.maxY - scroll.documentVisibleRect.maxY
                               : scroll.documentVisibleRect.minY - document.bounds.minY
        }
        func topOffset() -> CGFloat {
            document.isFlipped ? scroll.documentVisibleRect.minY - document.bounds.minY
                               : document.bounds.maxY - scroll.documentVisibleRect.maxY
        }
        func wheel(_ pixels: Int32) throws {
            let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                              wheelCount: 1, wheel1: pixels, wheel2: 0, wheel3: 0))
            scroll.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: event)))
        }

        transcript.count = 20
        try await wait("Underfilled transcript should follow the first overflowing append") {
            document.bounds.height >= 20 * 32 && abs(bottomOffset()) <= 1
        }
        var height = document.bounds.height
        transcript.count += 2
        try await wait("Already at bottom: appended rows should remain visible") {
            document.bounds.height > height && abs(bottomOffset()) <= 1
        }

        try wheel(120)
        try await wait("Scrolling up must leave the bottom") { bottomOffset() > 32 && topOffset() > 0 }
        let readingPosition = topOffset()
        height = document.bounds.height
        transcript.count += 2
        try await wait("Appended rows should be laid out while reading older rows") { document.bounds.height > height }
        XCTAssertEqual(topOffset(), readingPosition, accuracy: 1)

        try wheel(-2048)
        try await wait("Scrolling down must reach the bottom") { abs(bottomOffset()) <= 1 }
        height = document.bounds.height
        transcript.count += 2
        try await wait("Returning to bottom should resume following") {
            document.bounds.height > height && abs(bottomOffset()) <= 1
        }

        transcript.followBottom = false
        let disabledPosition = topOffset()
        height = document.bounds.height
        transcript.count += 2
        try await wait("Disabled follow should still lay out appended rows") { document.bounds.height > height }
        XCTAssertEqual(topOffset(), disabledPosition, accuracy: 1)
        XCTAssertGreaterThan(bottomOffset(), 32)
    }
}
#endif
