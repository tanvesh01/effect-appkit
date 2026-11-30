import AppKit
import ApplicationServices

private struct NotebookUIError: Error, CustomStringConvertible, LocalizedError {
    let description: String
    init(_ message: String) { description = message }
    var errorDescription: String? { description }
}

private func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
}

private func element(_ v: CFTypeRef?) -> AXUIElement? {
    guard let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
}

private func geometry(_ p: AnyObject?, _ s: AnyObject?) -> CGRect? {
    guard let p, let s, CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
    var point = CGPoint.zero, size = CGSize.zero
    guard AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size),
          size.width > 0, size.height > 0 else { return nil }
    return CGRect(origin: point, size: size)
}

private func bounds(_ e: AXUIElement) -> CGRect? {
    geometry(attribute(e, "AXPosition"), attribute(e, "AXSize"))
}

private struct AXNode {
    let e: AXUIElement
    let role: String
    let labels: [String]
    let children: [AXUIElement]
    let frame: CGRect?

    static let keys = ["AXRole", "AXTitle", "AXDescription", "AXValue", "AXPlaceholderValue", "AXChildren", "AXPosition", "AXSize"] as CFArray
    init?(_ e: AXUIElement) {
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(e, Self.keys, [], &result) == .success,
              let a = result as? [AnyObject], a.count == 8, let role = a[0] as? String else { return nil }
        self.e = e
        self.role = role
        self.labels = a[1...4].compactMap { $0 as? String }
        self.children = a[5] as? [AXUIElement] ?? []
        self.frame = geometry(a[6], a[7])
    }

    func names(_ text: String) -> Bool {
        labels.contains { $0 == text || $0.hasPrefix(text + ",") || $0.hasPrefix(text + "\n") }
    }
}

// Only AXChildren is followed (never parents or linked elements). A clipping rectangle
// limits visibility checks to the queue; the reader can contain the very same task labels.
@discardableResult private func visit(_ root: AXUIElement, clip: CGRect? = nil,
                                      _ body: (AXNode) -> Bool) -> AXNode? {
    var todo = [root], i = 0
    while i < todo.count {
        let e = todo[i]; i += 1
        guard let n = AXNode(e) else { continue }
        if let clip, let f = n.frame, !clip.intersects(f) { continue }
        if body(n) { return n }
        todo.append(contentsOf: n.children)
    }
    return nil
}

private func until<T>(_ what: @autoclosure () -> String, seconds: Double = 4, _ read: () -> T?) throws -> T {
    let end = ProcessInfo.processInfo.systemUptime + seconds
    repeat {
        if let result = read() { return result }
        Thread.sleep(forTimeInterval: 0.025)
    } while ProcessInfo.processInfo.systemUptime < end
    throw NotebookUIError("Notebook UI did not establish: \(what())")
}

final class NotebookUI {
    private let pid: pid_t
    private let app: AXUIElement
    private let source: CGEventSource
    private var previousFocus: AXUIElement?
    private var win: AXUIElement?, search: AXUIElement?, queue: AXUIElement?, bar: AXUIElement?
    private(set) var queueFrame = CGRect.zero
    private var firstRouteY = CGFloat.zero, routePitch = CGFloat.zero
    private let title = "Postcards from Naples", a = "Route A 001", b = "Route B 002"

    init(pid: pid_t) throws {
        guard pid > 0, AXIsProcessTrusted() else { throw NotebookUIError("A valid notebook PID and Accessibility permission are required") }
        guard let source = CGEventSource(stateID: .privateState) else { throw NotebookUIError("No Quartz event source") }
        self.pid = pid; self.app = AXUIElementCreateApplication(pid); self.source = source
        AXUIElementSetMessagingTimeout(app, 1)
    }

    func prepare() throws {
        let window: AXUIElement = try until("one normal notebook window for PID \(pid)", seconds: 10) {
            let windows = (attribute(self.app, "AXWindows") as? [AXUIElement] ?? []).filter {
                attribute($0, "AXSubrole") as? String == "AXStandardWindow"
            }
            return windows.count == 1 ? windows.first : nil
        }
        win = window
        previousFocus = element(attribute(app, "AXFocusedUIElement"))
        guard let screen = NSScreen.screens.first else { throw NotebookUIError("No primary screen") }
        let visible = screen.visibleFrame, scale = min(1, visible.width / 1000, visible.height / 600)
        var size = CGSize(width: floor(1000 * scale), height: floor(600 * scale))
        var point = CGPoint(x: round(visible.midX - size.width / 2), y: round(screen.frame.maxY - visible.midY - size.height / 2))
        let target = CGRect(origin: point, size: size)
        guard let sizeValue = AXValueCreate(.cgSize, &size), let pointValue = AXValueCreate(.cgPoint, &point) else {
            throw NotebookUIError("Cannot make AX window geometry")
        }
        guard AXUIElementSetAttributeValue(window, "AXSize" as CFString, sizeValue) == .success,
              AXUIElementSetAttributeValue(window, "AXPosition" as CFString, pointValue) == .success else {
            throw NotebookUIError("Notebook window does not support sizing and positioning")
        }
        let _: Bool = try until("window at \(target); actual \(String(describing: bounds(window)))") {
            guard let f = bounds(window), abs(f.width - target.width) <= 1, abs(f.height - target.height) <= 1,
                  abs(f.minX - target.minX) <= 1, abs(f.minY - target.minY) <= 1 else { return nil }
            return true
        }
        let naples = try until("Naples sidebar button") {
            visit(window) { $0.role == "AXButton" && $0.names("Naples") && ($0.frame?.midX ?? .infinity) < target.minX + target.width / 4 }
        }
        AXUIElementSetMessagingTimeout(naples.e, 15)
        let selection = AXUIElementPerformAction(naples.e, "AXPress" as CFString)
        guard selection == .success else { throw NotebookUIError("Cannot select Naples (AX \(selection.rawValue))") }
        search = try until("Search trip notes text field") {
            visit(window) { $0.role == "AXTextField" && $0.labels.contains { $0.hasPrefix("Search trip notes") } }?.e
        }
        let anchor: CGPoint = try until("New Task button in middle pane") {
            guard let f = visit(window, { $0.role == "AXButton" && $0.names("New Task") })?.frame else { return nil }
            return CGPoint(x: f.midX, y: target.midY)
        }
        let area = try until("AXScrollArea above New Task") {
            visit(window) { $0.role == "AXScrollArea" && $0.frame?.contains(anchor) == true && ($0.frame?.width ?? .infinity) < target.width / 2 }
        }
        queue = area.e; queueFrame = area.frame!
        bar = element(attribute(area.e, "AXVerticalScrollBar")) ?? area.children.first {
            attribute($0, "AXRole") as? String == "AXScrollBar" && attribute($0, "AXOrientation") as? String == "AXVerticalOrientation"
        }
        if let e = bar, (attribute(e, "AXValue") as? NSNumber)?.doubleValue == nil { bar = nil }
        let positions: (CGFloat, CGFloat) = try until("visible \(title), \(a), \(b) in Naples middle queue") {
            var yA: CGFloat?, yB: CGFloat?, gotHeading = false
            visit(area.e, clip: self.queueFrame) { node in
                guard let f = node.frame, self.queueFrame.contains(CGPoint(x: f.midX, y: f.midY)) else { return false }
                if node.names(self.title) { gotHeading = true }
                if node.names(self.a), yA == nil { yA = f.midY }
                if node.names(self.b), yB == nil { yB = f.midY }
                return yA != nil && yB != nil && gotHeading
            }
            guard gotHeading, let yA, let yB, yB > yA else { return nil }
            return (yA, yB)
        }
        firstRouteY = positions.0; routePitch = positions.1 - positions.0
        try resetScroll()
    }

    func prepareSearch() throws {
        guard let field = search else { throw NotebookUIError("No prepared search field") }
        guard AXUIElementSetAttributeValue(field, "AXFocused" as CFString, kCFBooleanTrue) == .success else { throw NotebookUIError("Cannot focus sidebar search") }
        let _: Bool = try until("keyboard focus in sidebar Search trip notes") {
            if (attribute(field, "AXFocused") as? NSNumber)?.boolValue == true { return true }
            guard let focused = element(attribute(self.app, "AXFocusedUIElement")), CFEqual(focused, field) else { return nil }
            return true
        }
        guard let query = attribute(field, "AXValue") as? String else { throw NotebookUIError("Search field has no readable text") }
        if !query.isEmpty {
            try key(0, flags: .maskCommand)
            try typeFilter(false)
            let _: Bool = try until("empty sidebar search") { (attribute(field, "AXValue") as? String) == "" ? true : nil }
        }
        try resetScroll()
        try verifyFilter(false)
    }

    private func key(_ code: CGKeyCode, flags: CGEventFlags = [], char: UniChar? = nil) throws {
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else { throw NotebookUIError("Cannot create keyboard event") }
        for event in [down, up] {
            event.flags = flags
            if var c = char { event.keyboardSetUnicodeString(stringLength: 1, unicodeString: &c) }
            event.postToPid(pid)
        }
    }

    func typeFilter(_ on: Bool) throws {
        if on { try key(11, flags: .maskShift, char: 66) } else { try key(51) }
    }

    func verifyFilter(_ on: Bool) throws {
        guard let field = search, let window = win else { throw NotebookUIError("Queue and search field not prepared") }
        let expected = on ? "B" : ""
        var visible: [Int: CGFloat] = [:]
        let _: Bool = try until("filter '\(expected)': field=\(String(describing: attribute(field, "AXValue"))), visible routes=\(visible.keys.sorted())") {
            guard attribute(field, "AXValue") as? String == expected else { return nil }
            visible.removeAll(keepingCapacity: true)
            let step = on ? 2 : 1
            let match = visit(window, clip: self.queueFrame.insetBy(dx: 2, dy: 2)) { n in
                guard let f = n.frame, self.queueFrame.contains(CGPoint(x: f.midX, y: f.midY)) else { return false }
                for label in n.labels where label.hasPrefix("Route A ") || label.hasPrefix("Route B ") {
                    guard let id = Int(label.dropFirst(8).prefix(while: \.isNumber)), !on || id.isMultiple(of: 2) else { continue }
                    visible[id] = f.midY
                    for neighbor in [id-step, id+step] {
                        // Consecutive filtered B rows must actually be adjacent on screen, not separated by an A row.
                        if let y = visible[neighbor], abs(abs(y - f.midY) - self.routePitch) < 2 { return true }
                    }
                }
                return false
            }
            return match == nil ? nil : true
        }
    }

    func scrollToFraction(_ fraction:Double) throws {
        guard let bar, AXUIElementSetAttributeValue(bar,"AXValue" as CFString,NSNumber(value:fraction)) == .success else {throw NotebookUIError("Native queue scrollbar cannot set thumb position")}
    }

    func scrollValue() throws -> Double {
        if let bar {
            guard let n = attribute(bar, "AXValue") as? NSNumber, n.doubleValue.isFinite else { throw NotebookUIError("Lost queue scrollbar value") }
            return n.doubleValue
        }
        guard let area = queue, routePitch > 0 else { throw NotebookUIError("No queue scroll position reference") }
        // Overlay scrollers may expose no AX scrollbar. Uniformly sized, numbered seed
        // rows give an independent offset in points in the unfiltered queue.
        var offset: CGFloat?
        visit(area, clip: queueFrame) { n in
            guard let f = n.frame, self.queueFrame.contains(CGPoint(x: f.midX, y: f.midY)) else { return false }
            for label in n.labels where label.hasPrefix("Route A ") || label.hasPrefix("Route B ") {
                guard let index = Int(label.dropFirst(8).prefix(3)), index >= 1 else { continue }
                offset = self.firstRouteY + CGFloat(index - 1) * self.routePitch - f.midY
                return true
            }
            return false
        }
        guard let offset else { throw NotebookUIError("No visible numbered queue row for scroll position") }
        return Double(offset)
    }

    func resetScroll() throws {
        guard queue != nil else { throw NotebookUIError("Queue not prepared") }
        let tolerance = bar == nil ? 0.75 : 0.00001
        if let value = try? scrollValue(), abs(value) <= tolerance { return }
        try scrollToFraction(0)
        let _: Bool = try until("middle queue returned to its top") {
            guard let value = try? self.scrollValue(), abs(value) <= tolerance else { return nil }
            return true
        }
    }

    func cleanup() {
        if let previousFocus, let search, let current = element(attribute(app, "AXFocusedUIElement")), CFEqual(current, search) {
            AXUIElementSetAttributeValue(previousFocus, "AXFocused" as CFString, kCFBooleanTrue)
        }
    }
}
