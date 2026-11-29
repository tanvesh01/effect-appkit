// Opt-in: open Effect Rows and its DevTools side by side, then run
// swift Tests/devtools-picker.swift <app-pid>. Requires macOS Accessibility permission.
import AppKit
import ApplicationServices

func require<T>(_ value: T?, _ message: String) -> T {
    guard let value else { FileHandle.standardError.write(Data((message + "\n").utf8)); exit(1) }
    return value
}
let pid = require(CommandLine.arguments.dropFirst().first.flatMap(Int32.init), "Pass the Effect Rows PID")
let app = AXUIElementCreateApplication(pid)
func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success ? result : nil
}
func first(_ element: AXUIElement, matching predicate: (AXUIElement) -> Bool) -> AXUIElement? {
    if predicate(element) { return element }
    for child in attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
        if let match = first(child, matching: predicate) { return match }
    }
    return nil
}
func waitFor<T>(_ message: String, _ read: () -> T?) -> T {
    let end = Date().addingTimeInterval(2)
    repeat { if let value = read() { return value }; Thread.sleep(forTimeInterval: 0.04) } while Date() < end
    return require(nil, message)
}
func click(_ element: AXUIElement) {
    var origin = CGPoint.zero, size = CGSize.zero
    let position = require(attribute(element, kAXPositionAttribute), "Missing position") as! AXValue
    let bounds = require(attribute(element, kAXSizeAttribute), "Missing size") as! AXValue
    AXValueGetValue(position, .cgPoint, &origin); AXValueGetValue(bounds, .cgSize, &size)
    let point = CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
    var actual: AXUIElement?, owner: pid_t = 0
    AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &actual)
    AXUIElementGetPid(require(actual, "Target is not visible"), &owner)
    guard owner == pid else { fatalError("Another app covers the target; refusing to click") }
    for type: CGEventType in [.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.05)
    }
}
let windows = require(attribute(app, kAXWindowsAttribute) as? [AXUIElement], "No accessible windows")
let rows = require(windows.first { attribute($0, kAXTitleAttribute) as? String == "Effect Rows" }, "Open Effect Rows")
let panel = require(windows.first { (attribute($0, kAXTitleAttribute) as? String)?.hasPrefix("Effect UI DevTools —") == true }, "Open its DevTools")
let button = require(first(rows) { (attribute($0, kAXTitleAttribute) as? String)?.hasPrefix("Count: ") == true }, "Row not mounted")
func count() -> Int? { (attribute(button, kAXTitleAttribute) as? String).flatMap { Int($0.dropFirst(7)) } }
let before = require(count(), "Missing counter value")
click(button)
_ = waitFor("Normal click did not increment the row") { count() == before + 1 ? true : nil }
let pick = waitFor("No Pick control") { first(panel) { attribute($0, kAXDescriptionAttribute) as? String == "Pick an element on the page" || attribute($0, kAXTitleAttribute) as? String == "Pick an element on the page" } }
click(pick)
_ = waitFor("First click focused DevTools instead of arming Pick") { (attribute(pick, kAXValueAttribute) as? NSNumber)?.boolValue == true ? true : nil }
click(button)
_ = waitFor("Pick did not complete") { (attribute(pick, kAXValueAttribute) as? NSNumber)?.boolValue == false ? true : nil }
guard count() == before + 1 else { fatalError("Inspection activated the native button") }
_ = waitFor("Panel did not scope to North") { first(panel) { element in
    [kAXTitleAttribute, kAXDescriptionAttribute].contains { attribute(element, $0) as? String == "Row[north]" }
        && (attribute(element, kAXValueAttribute) as? NSNumber)?.boolValue == true
} }
print("PASS: one click on inactive DevTools picked North without incrementing it")
