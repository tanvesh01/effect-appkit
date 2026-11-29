// Launch the inspect-enabled notebook, open its live DevTools, and leave both windows
// unobscured. Use Tasks / All, Show Completed on, with the Courmayeur row visible.
// Grant Accessibility permission to the driving terminal (not to the notebook).
// swift Tests/devtools-notebook-picker.swift <notebook-pid>
import AppKit
import ApplicationServices

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
func attr(_ el: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, key as CFString, &result) == .success ? result : nil
}
func text(_ el: AXUIElement) -> [String] {
    [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].compactMap { attr(el, $0) as? String }
}
func role(_ el: AXUIElement) -> String { attr(el, kAXRoleAttribute) as? String ?? "" }
func first(_ el: AXUIElement, reversed: Bool = false, _ matches: (AXUIElement) -> Bool) -> AXUIElement? {
    if matches(el) { return el }
    let children = attr(el, kAXChildrenAttribute) as? [AXUIElement] ?? []
    for offset in children.indices {
        let child = children[reversed ? children.count - 1 - offset : offset]
        if let found = first(child, reversed: reversed, matches) { return found }
    }
    return nil
}
func wait<T>(_ message: String, _ read: () -> T?) throws -> T {
    let deadline = ProcessInfo.processInfo.systemUptime + 4
    repeat {
        if let result = read() { return result }
        Thread.sleep(forTimeInterval: 0.05)
    } while ProcessInfo.processInfo.systemUptime < deadline
    throw Failure(message)
}
func click(_ el: AXUIElement, pid: pid_t, pickingIn notebook: AXUIElement? = nil) throws {
    var origin = CGPoint.zero, size = CGSize.zero
    guard let pos = attr(el, kAXPositionAttribute), let bounds = attr(el, kAXSizeAttribute),
          AXValueGetValue(pos as! AXValue, .cgPoint, &origin), AXValueGetValue(bounds as! AXValue, .cgSize, &size),
          size.width > 0, size.height > 0 else { throw Failure("Target has no visible frame") }
    let point = CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
    for type: CGEventType in [.mouseMoved, .leftMouseDown, .leftMouseUp] {
        if type != .leftMouseUp {
            var hit: AXUIElement?, owner: pid_t = 0
            guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
                  let actual = hit, AXUIElementGetPid(actual, &owner) == .success, owner == pid else {
                throw Failure("Target is covered or inaccessible; refusing to click")
            }
            func isInside(_ child: AXUIElement, _ parent: AXUIElement) -> Bool {
                var cursor: AXUIElement? = child
                while let current = cursor {
                    if CFEqual(current, parent) { return true }
                    guard let next = attr(current, kAXParentAttribute) else { break }
                    cursor = (next as! AXUIElement)
                }
                return false
            }
            // The armed picker receives the click above SwiftUI; AX can hit the
            // notebook window itself instead of the underlying virtual control.
            let expected = notebook ?? el
            // A SwiftUI control embedded in an NSViewRepresentable may hit its AX group.
            guard isInside(actual, expected) || (role(actual) == "AXGroup" && isInside(el, actual)) else {
                throw Failure("Target \(text(el)) at \(point) is clipped or obscured by \(role(actual)) \(text(actual)); refusing to click")
            }
        }
        guard let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left) else { throw Failure("Cannot create mouse event") }
        event.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.05)
    }
}
func run() throws {
    guard CommandLine.arguments.count == 2, let pid = Int32(CommandLine.arguments[1]), pid > 0 else { throw Failure("Pass the running notebook PID") }
    guard AXIsProcessTrusted() else { throw Failure("Allow Accessibility for the driving terminal") }
    let app = AXUIElementCreateApplication(pid)
    let label = "Reserve a bunk near Courmayeur"
    func control(_ window: AXUIElement, _ axRole: String, _ name: String) -> AXUIElement? {
        first(window) { role($0) == axRole && text($0).contains(name) }
    }
    let windows = attr(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
    guard let panel = windows.first(where: { (attr($0, kAXTitleAttribute) as? String)?.hasPrefix("Effect UI DevTools —") == true }),
          let notebook = windows.first(where: { control($0, "AXCheckBox", label) != nil && !CFEqual($0, panel) }),
          let today = control(notebook, "AXButton", "Today") else { throw Failure("Open notebook Tasks / All and its DevTools panel") }
    func checkbox() throws -> AXUIElement { try wait("Courmayeur checkbox missing") { control(notebook, "AXCheckBox", label) } }
    func state() -> Bool? { control(notebook, "AXCheckBox", label).flatMap { (attr($0, kAXValueAttribute) as? NSNumber)?.boolValue } }
    // The queue (unlike the document reader) renders a second, open-document button.
    // This undated task's queue button disappears if Today actually activates.
    func allRow() -> AXUIElement? { control(notebook, "AXButton", label) }
    guard allRow() != nil, let initial = state() else { throw Failure("Show the unfiltered queue, including completed tasks") }
    func pick(_ target: AXUIElement, _ name: String, _ kind: String, owner: String, _ value: Bool? = nil) throws {
        let web = try wait("No panel web document") { first(panel) { role($0) == "AXWebArea" } }
        func pickButton() -> AXUIElement? { first(web) { text($0).contains("Pick an element on the page") } }
        func armed() -> Bool? { pickButton().flatMap { (attr($0, kAXValueAttribute) as? NSNumber)?.boolValue } }
        guard armed() == false, let button = pickButton() else { throw Failure("Resume the panel and disarm Pick before running") }
        try click(button, pid: pid)
        _ = try wait("Pick did not arm") { armed() == true ? true : nil }
        try click(target, pid: pid, pickingIn: notebook)
        _ = try wait("Pick did not finish") { armed() == false ? true : nil }
        _ = try wait("Panel snapshot missing or incorrect: \(name), \(kind), \(value.map { $0 ? "checked" : "unchecked" } ?? "enabled")") {
            first(web) { section in
                guard role(section) != "AXHeading", text(section).contains("Picked native control") else { return false }
                return first(section) { role($0) == "AXHeading" && text($0).contains("Picked native control") } != nil
                    && first(section) { text($0).contains { $0.contains("At pick time") } } != nil
                    && first(section) { text($0).contains(name) } != nil
                    && first(section) { text($0).contains { properties in
                        let fields = properties.lowercased().components(separatedBy: " · ")
                        return fields.first?.contains(kind) == true && fields.contains("enabled")
                            && fields.contains("owner: \(owner.lowercased())")
                            && (value.map { fields.contains($0 ? "checked" : "unchecked") } ?? true)
                    } } != nil
            }
        }
    }
    try pick(today, "Today", "button", owner: "/TravelNotebook/TaskQueue[]")
    guard allRow() != nil else { throw Failure("Picking Today activated its filter") }
    func pickCheckbox(_ expected: Bool) throws {
        try pick(checkbox(), label, "check", owner: "/TravelNotebook/TaskQueue[]/TaskRow[hut]", expected)
        guard state() == expected else { throw Failure("Picking activated the checkbox") }
    }
    do {
        try pickCheckbox(initial)
        try click(checkbox(), pid: pid)
        _ = try wait("Ordinary checkbox click did not change state") { state() == !initial ? true : nil }
        try pickCheckbox(!initial)
        let reader = try wait("Document reader checkbox missing") {
            first(notebook, reversed: true) { role($0) == "AXCheckBox" && text($0).contains(label) }
        }
        try pick(reader, label, "check", owner: "/TravelNotebook/DocumentReader[]/TaskRow[hut]", !initial)
    } catch {
        if state() == !initial {
            try click(checkbox(), pid: pid)
            _ = try wait("Could not restore checkbox after failure") { state() == initial ? true : nil }
        }
        throw error
    }
    try click(checkbox(), pid: pid)
    _ = try wait("Could not restore initial checkbox state") { state() == initial ? true : nil }
    try pickCheckbox(initial)
    print("PASS: picked Today and the queue and reader Courmayeur rows by exact owner; normal click changed both, and the original state was restored.")
}
do { try run() } catch { FileHandle.standardError.write(Data(("FAIL: " + error.localizedDescription + "\n").utf8)); exit(1) }
