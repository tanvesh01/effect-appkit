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
    if CommandLine.arguments.count > 1 && !CommandLine.arguments.dropFirst().contains(bundle) { return }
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
    guard CommandLine.arguments.dropFirst().allSatisfy(["counter", "workspace", "work-brief"].contains) else {
        throw Failure("Expected window names: counter, workspace, work-brief")
    }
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

        func control(_ role: String, _ name: String) throws -> AXUIElement {
            try wait("Missing \(name)") { matching(app, role, name).first }
        }
        try press(control(kAXButtonRole, "Trip planner"))
        _ = try control(kAXStaticTextRole, "0 of 2 packed")
        try press(control(kAXCheckBoxRole, "Paper map"))
        _ = try control(kAXStaticTextRole, "1 of 2 packed")
        let pace = try control(kAXSliderRole, "Walking pace")
        for (action, label, walk) in [
            (kAXDecrementAction, "Pace: Easy", "Walk the valley floor beside the Dora di Ferret."),
            (kAXIncrementAction, "Pace: Brisk", "Climb to Rifugio Bonatti, then retrace the high trail.")
        ] {
            for _ in 0..<12 where matching(app, kAXStaticTextRole, label).isEmpty {
                guard AXUIElementPerformAction(pace, action as CFString) == .success else {
                    throw Failure("Walking pace refused \(action)")
                }
            }
            _ = try control(kAXStaticTextRole, label)
            _ = try control(kAXStaticTextRole, walk)
        }
        try press(control(kAXButtonRole, "Close trip planner"))
        try press(control(kAXButtonRole, "Trip planner"))
        _ = try control(kAXStaticTextRole, "Pace: Brisk")
        _ = try control(kAXStaticTextRole, "1 of 2 packed")
        try press(control(kAXCheckBoxRole, "Rain shell"))
        _ = try control(kAXStaticTextRole, "2 of 2 packed")
        try press(control(kAXCheckBoxRole, "Rain shell"))
        try press(control(kAXCheckBoxRole, "Paper map"))
        _ = try control(kAXStaticTextRole, "0 of 2 packed")
        try press(control(kAXButtonRole, "Close trip planner"))
        print("PASS: Planner packing and pace respond to native controls and survive closing and reopening")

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

        let save = try wait("Missing styled Add to Inbox button") { matching(app, kAXButtonRole, "Add to Inbox").first }
        for (title, useKeyboard) in [("Accessible note", false), ("Keyboard note", true)] {
            guard AXUIElementSetAttributeValue(draft, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success else {
                throw Failure("Cannot focus Quick Note editor")
            }
            try key(0, title)
            _ = try wait("Missing draft before button activation") { attribute(draft, kAXValueAttribute) as? String == title ? true : nil }
            if useKeyboard {
                // AppKit routes button shortcuts through the active app's key window.
                guard AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue) == .success else {
                    throw Failure("Cannot activate the notebook window")
                }
                _ = try wait("Notebook is not active for its keyboard shortcut") {
                    (attribute(app, kAXFrontmostAttribute) as? NSNumber)?.boolValue == true ? true : nil
                }
                try key(36, flags: [.maskCommand, .maskShift]) // Button shortcut, not the editor's Command-Return.
            } else {
                try press(save)
            }
            _ = try wait("Button did not save \(title)") {
                attribute(draft, kAXValueAttribute) as? String == "" && !matching(app, kAXButtonRole, title).isEmpty ? true : nil
            }
        }
        print("PASS: Styled native button saved notes via AXPress and keyboard")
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
