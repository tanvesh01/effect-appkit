// swift examples/gallery/smoke.swift [bundle directory] [app name ...]
import AppKit
import ApplicationServices

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func attr(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

final class Window {
    let app: AXUIElement
    init(app: AXUIElement) { self.app = app }
    private var knownWindows: [AXUIElement] = []
    func find(_ name: String, value: String? = nil, role: String? = nil) -> AXUIElement? {
        // WindowServer can omit a live window from AXWindows during a native sheet/Space transition.
        if let windows = attr(app, kAXWindowsAttribute) as? [AXUIElement], !windows.isEmpty { knownWindows = windows }
        var pending = knownWindows
        while let element = pending.popLast() {
            let kind = attr(element, kAXRoleAttribute) as? String
            if role == nil || role == kind {
                let keys = [kAXIdentifierAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute]
                if keys.contains(where: { attr(element, $0) as? String == name }),
                   value == nil || attr(element, kAXValueAttribute) as? String == value { return element }
            }
            // AppKit can expose thousands of virtual rows. Only inspect what's on screen.
            if kind == kAXTableRole || kind == kAXOutlineRole {
                pending += attr(element, kAXVisibleRowsAttribute) as? [AXUIElement] ?? []
            } else { pending += attr(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
        }
        return nil
    }
    @discardableResult func expect(_ name: String, value: String? = nil, role: String? = nil) async throws -> AXUIElement {
        let deadline = ContinuousClock.now + .seconds(6)
        repeat {
            if let match = find(name, value: value, role: role) { return match }
            try await Task.sleep(for: .milliseconds(50))
        } while ContinuousClock.now < deadline
        throw Failure("Missing \(role ?? "element") ‘\(name)’\(value.map { " with value \($0)" } ?? "")")
    }
    func press(_ name: String) async throws {
        let target = try await expect(name, role: kAXButtonRole)
        let result = AXUIElementPerformAction(target, kAXPressAction as CFString)
        guard result == .success else { throw Failure("Press \(name): \(result.rawValue)") }
    }
}

func exercise(_ name: String, _ window: Window) async throws {
    switch name {
    case "Counter":
        try await window.press("Increment")
        try await window.expect("Counter: 1", role: kAXWindowRole)
    case "Counters":
        try await window.press("increment-1"); try await window.press("decrement-3"); try await window.press("remove-2")
        try await window.expect("Counters (2)", role: kAXWindowRole)
        try await window.expect("count-1", value: "1"); try await window.expect("count-3", value: "-1")
        try await window.press("+ Add Counter"); try await window.expect("count-4", value: "0")
    case "Uploads":
        try await window.press("Upload a file"); try await window.press("Upload a file"); try await window.press("Cancel upload 0")
        try await window.expect("status-0", value: "Cancelled"); try await window.expect("status-1", value: "Uploading")
        try await window.press("Cancel all"); try await window.expect("status-1", value: "Cancelled")
    case "Virtual List":
        try await window.press("Jump to end"); try await window.expect("Row 99999")
        try await window.press("Paged results"); try await window.press("Unknown total"); try await window.expect("Results 201 to 250, total unknown")
    case "Routing":
        try await window.press("Browse People"); try await window.expect("People | Routing", role: kAXWindowRole)
        try await window.press("Back"); try await window.expect("Welcome Home")
        try await window.press("Forward"); try await window.expect("Search people")
    case "File Preview":
        try await window.press("Choose a file"); try await window.press("Cancel"); try await window.expect("Choose a text file to preview it.")
    case "Auth":
        // Don't log out or overwrite a session that the user created in the example.
        try await window.expect("Open Route")
        if window.find("Signed out") != nil {
            try await window.press("Dashboard"); try await window.expect("Login | Auth", role: kAXWindowRole)
            try await window.expect("Password")
        } else { try await window.press("Settings"); try await window.expect("Account Information") }
    case "Domains":
        try await window.press("effect"); try await window.press("Add effect.com to cart")
        try await window.press("Cart (1)"); try await window.expect("Registration total   $12.00")
        try await window.press("Done")
    default: throw Failure("Unknown app: \(name)")
    }
}

let args = CommandLine.arguments.dropFirst()
let directory = URL(fileURLWithPath: args.first ?? "dist/gallery", isDirectory: true)
let names = args.count > 1 ? Array(args.dropFirst()) : ["Counter", "Counters", "Uploads", "Routing", "File Preview", "Auth", "Domains", "Virtual List"]
guard AXIsProcessTrusted() else { throw Failure("Grant the terminal Accessibility permission to read the example windows.") }
var failed = false
for name in names {
    do {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        let app: NSRunningApplication = try await NSWorkspace.shared.openApplication(at: directory.appendingPathComponent("\(name).app"), configuration: config)
        defer { if !app.isTerminated { app.terminate() } }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 1)
        try await exercise(name, Window(app: ax))
        print("PASS \(name)")
    } catch { failed = true; print("FAIL \(name): \(error.localizedDescription)") }
}
exit(failed ? 1 : 0)
