// Run from the prototype root after building EffectCounter, WorkBrief, and their JS bundles.
// Requires a GUI login and Accessibility permission for the terminal; never targets other apps.
import ApplicationServices
import AppKit // Launch Services automation only; not linked by the renderer.

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
func attribute(_ item: AXUIElement, _ name: String) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(item, name as CFString, &result) == .success ? result : nil
}
func matching(_ app: AXUIElement, _ role: String, _ name: String) -> [AXUIElement] {
    var pending = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? [], result: [AXUIElement] = []
    while let item = pending.popLast() {
        if attribute(item, kAXRoleAttribute) as? String == role,
           [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].contains(where: { attribute(item, $0) as? String == name }) {
            result.append(item)
        }
        pending += attribute(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    return result
}
func wait<T>(_ message: String, _ lookup: () -> T?) throws -> T {
    let deadline = ProcessInfo.processInfo.systemUptime + 5
    repeat {
        if let result = lookup() { return result }
        Thread.sleep(forTimeInterval: 0.05)
    } while ProcessInfo.processInfo.systemUptime < deadline
    throw Failure(message)
}
func press(_ control: AXUIElement) throws {
    guard AXUIElementPerformAction(control, kAXPressAction as CFString) == .success else { throw Failure("Control refused AXPress") }
}
func checkWindow(_ bundle: String, _ body: (AXUIElement) throws -> Void) async throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let brief = bundle == "work-brief"
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    let product = brief ? "WorkBrief" : "EffectCounter"
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    config.arguments = [root.appendingPathComponent("dist/\(bundle).js").path] + (brief ? [root.appendingPathComponent("apps/work-brief/backend/main.ts").path] : [])
    config.environment = ProcessInfo.processInfo.environment.merging(["WORK_BRIEF_HOME": home.path]) { _, new in new }
    let app = try await NSWorkspace.shared.openApplication(at: root.appendingPathComponent(".build/apps/\(product).app"), configuration: config)
    defer { app.terminate() }
    try body(AXUIElementCreateApplication(app.processIdentifier))
}
do {
    guard AXIsProcessTrusted() else { throw Failure("Window checks require Accessibility permission for this terminal.") }
    try await checkWindow("counter") { app in
        let button = try wait("Missing initial counter button") { matching(app, kAXButtonRole, "Count: 0").first }
        try press(button)
        _ = try wait("Button did not increment") { matching(app, kAXButtonRole, "Count: 1").first }
        print("PASS: Counter button changed from Count: 0 to Count: 1")
    }
    try await checkWindow("workspace") { app in
        func rows() -> [AXUIElement] { matching(app, kAXCheckBoxRole, "Reserve a bunk near Courmayeur") }
        let both = try wait("Missing notebook task in queue or reader") { let result = rows(); return result.count == 2 ? result : nil }
        func value(_ row: AXUIElement) -> Bool? { (attribute(row, kAXValueAttribute) as? NSNumber)?.boolValue }
        guard let original = value(both[0]), value(both[1]) == original else { throw Failure("Inconsistent initial checklist") }
        try press(both[0])
        _ = try wait("Not all copies of task changed") { let result = rows(); return result.count == 2 && result.allSatisfy { value($0) == !original } ? true : nil }
        print("PASS: One SwiftUI toggle changed both notebook panes")

        let draft = try wait("Missing Quick Note editor") { matching(app, kAXTextAreaRole, "Quick Note draft").first }
        guard AXUIElementSetAttributeValue(draft, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success else {
            throw Failure("Cannot focus Quick Note editor")
        }
        var pid: pid_t = 0
        guard AXUIElementGetPid(app, &pid) == .success else { throw Failure("Cannot identify notebook PID") }
        func key(_ code: CGKeyCode, _ text: String = "", flags: CGEventFlags = []) throws {
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { throw Failure("Cannot create key event") }
                event.flags = flags
                if !text.isEmpty {
                    Array(text.utf16).withUnsafeBufferPointer {
                        event.keyboardSetUnicodeString(stringLength: $0.count, unicodeString: $0.baseAddress!)
                    }
                }
                event.postToPid(pid)
            }
        }
        try key(0, "Morning train")
        try key(36)
        try key(0, "Change in Turin")
        _ = try wait("Return did not insert a newline in the draft") {
            attribute(draft, kAXValueAttribute) as? String == "Morning train\nChange in Turin" ? true : nil
        }
        try key(36, flags: .maskCommand)
        _ = try wait("Submitted note did not open in the reader and clear the draft") {
            attribute(draft, kAXValueAttribute) as? String == "" && !matching(app, kAXStaticTextRole, "Change in Turin").isEmpty ? true : nil
        }
        print("PASS: Quick Note kept a newline and opened the submitted note")
    }
    try await checkWindow("work-brief") { app in
        let settings = try wait("Missing work brief navigation") { matching(app, kAXButtonRole, "Settings").first }
        try press(settings)
        _ = try wait("Settings did not open") { matching(app, kAXButtonRole, "Find read tools").first }
        print("PASS: Work Brief opened source settings without contacting a source")
    }
} catch {
    FileHandle.standardError.write(Data("FAIL: \(error.localizedDescription)\n".utf8)); exit(1)
}
