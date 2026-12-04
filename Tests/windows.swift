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
func matching(_ app: AXUIElement, _ role: String, _ name: String, in roots: [AXUIElement]? = nil) -> [AXUIElement] {
    var pending = roots ?? attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? [], result: [AXUIElement] = []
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
    let product = brief ? "WorkBrief" : bundle == "asset-image" ? "AssetFixture" : "EffectCounter"
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    config.arguments = [root.appendingPathComponent("dist/\(bundle).js").path] + (brief ? [root.appendingPathComponent("apps/work-brief/backend/main.ts").path] : [])
    config.environment = ProcessInfo.processInfo.environment.merging(["WORK_BRIEF_HOME": home.path]) { _, new in new }
    let app = try await NSWorkspace.shared.openApplication(at: root.appendingPathComponent(".build/apps/\(product).app"), configuration: config)
    defer { app.terminate() }
    try body(AXUIElementCreateApplication(app.processIdentifier))
}
do {
    let windowNames = ["counter", "workspace", "work-brief", "asset-image", "presentations", "chrome", "styling"]
    guard CommandLine.arguments.dropFirst().allSatisfy(windowNames.contains) else {
        throw Failure("Expected window names: \(windowNames.joined(separator: ", "))")
    }
    guard AXIsProcessTrusted() else { throw Failure("Window checks require Accessibility permission for this terminal.") }
    if CommandLine.arguments.dropFirst().contains("styling") {
        try await checkWindow("styling") { app in
            for (value, receipt) in [(0, "none"), (1, "true"), (0, "true, false")] {
                let disclosure = try wait("Missing native disclosure state \(value) / \(receipt)") {
                    guard let group = matching(app, kAXDisclosureTriangleRole, "Thinking, 3 steps").first,
                          (attribute(group, kAXValueAttribute) as? NSNumber)?.intValue == value,
                          !matching(app, kAXStaticTextRole, "Events: \(receipt)").isEmpty,
                          matching(app, kAXStaticTextRole, "Read package manifest").isEmpty == (value == 0) else { return nil as AXUIElement? }
                    return group
                }
                if receipt != "true, false" { try press(disclosure) }
            }
            print("PASS: Native disclosure retained its composed label; AXValue 0, 1, 0; Effect received true, false")
        }
    }
    if CommandLine.arguments.dropFirst().contains("presentations") {
        try await checkWindow("presentations") { app in
            func find(_ role: String, _ title: String) throws -> AXUIElement {
                try wait("Missing \(title)") { matching(app, role, title).first }
            }
            func click(_ title: String) throws { try press(find(kAXButtonRole, title)) }
            func label(_ title: String) throws { _ = try find(kAXStaticTextRole, title) }
            try click("Route details")
            try label("Col du Bonhomme")
            try click("Close details")
            _ = try wait("Model did not close popover") { matching(app, kAXButtonRole, "Close details").isEmpty ? true : nil }
            try label("No action · 0 native dismissals")
            try click("Route details")
            try label("Col du Bonhomme")
            var pid: pid_t = 0
            guard AXUIElementGetPid(app, &pid) == .success else { throw Failure("Missing window PID") }
            for down in [true, false] {
                CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.postToPid(pid)
            }
            try label("No action · 1 native dismissals")
            try click("Show notice")
            try label("The route is available offline.")
            try click("Got it")
            try label("Read · 2 native dismissals")
            for (title, result) in [("Keep route", "Kept · 3"), ("Remove copy", "Deleted · 4")] {
                try click("Remove route")
                try label("This removes the local copy.")
                try click(title)
                try label("\(result) native dismissals")
            }
            print("PASS: Popover closed from Effect and Escape; alert and confirmation actions reached Effect once per dismissal")
        }
    }
    if CommandLine.arguments.dropFirst().contains("chrome") {
        try await checkWindow("chrome") { app in
            func control(_ role: String, _ name: String, in roots: [AXUIElement]? = nil) throws -> AXUIElement {
                try wait("Missing \(role): \(name)") { matching(app, role, name, in: roots).first }
            }
            for (current, proposed, status) in [("Inbox", "Saved", "Folder changed"), ("Saved", "Shared", "Shared requires an account")] {
                try press(control(kAXPopUpButtonRole, current))
                try press(control(kAXMenuItemRole, proposed))
                _ = try control(kAXStaticTextRole, "saved · \(status)")
                _ = try control(kAXPopUpButtonRole, "Saved")
                _ = try wait("Picker menu did not close") { matching(app, kAXMenuItemRole, proposed).isEmpty ? true : nil }
            }
            try press(control(kAXMenuButtonRole, "Organize"))
            guard (attribute(try control(kAXMenuItemRole, "Remove"), kAXEnabledAttribute) as? NSNumber)?.boolValue == false else {
                throw Failure("Remove must be disabled")
            }
            try press(control(kAXMenuItemRole, "Flag for later"))
            _ = try control(kAXStaticTextRole, "saved · Flagged")
            try press(control(kAXButtonRole, "Refresh"))
            _ = try control(kAXStaticTextRole, "saved · Refreshed")
            guard let menuBar = attribute(app, kAXMenuBarAttribute) else { throw Failure("Missing menu bar") }
            let windowMenu = try control(kAXMenuBarItemRole, "Window", in: [menuBar as! AXUIElement])
            try press(windowMenu)
            let group = try control(kAXMenuItemRole, "Reading Desk", in: [windowMenu])
            try press(control(kAXMenuItemRole, "Actual size", in: [group]))
            _ = try control(kAXStaticTextRole, "saved · Reset zoom")
            print("PASS: Native picker accepted and rejected edits; menu, toolbar and Window command dispatched")
        }
    }
    // Opt in after sh Tests/asset-image/prepare.sh. The default hosts have no assets.
    if CommandLine.arguments.dropFirst().contains("asset-image") {
        try await checkWindow("asset-image") { app in
            func image(_ name: String) -> Bool { !matching(app, kAXImageRole, name).isEmpty }
            for (button, label) in [("Crop", "Wide trail marker"), ("Change source", "Wide trail marker"),
                                    ("Clear source", "Tall trail marker"), ("Restore", "")] {
                let next = try wait("Missing \(button)") { matching(app, kAXButtonRole, button).first }
                _ = try wait("Incorrect asset label at \(button)") {
                    let wide = image("Wide trail marker"), tall = image("Tall trail marker")
                    return wide == (label == "Wide trail marker") && tall == (label == "Tall trail marker") ? true : nil
                }
                try press(next)
            }
            _ = try wait("Restore did not bring back the localized image") { image("Wide trail marker") ? true : nil }
            print("PASS: Localized image survived crop, changed, cleared and returned")
        }
    }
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
