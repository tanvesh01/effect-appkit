// Replace the demo after a rebuild, keeping its frame when Accessibility access is available.
import AppKit
import ApplicationServices

func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success ? value : nil
}
func windows(_ app: NSRunningApplication) -> [AXUIElement] {
    attribute(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement] ?? []
}
func wait(_ condition: () -> Bool) -> Bool {
    let deadline = ProcessInfo.processInfo.systemUptime + 5
    repeat {
        if condition() { return true }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    } while ProcessInfo.processInfo.systemUptime < deadline
    return condition()
}
let appURL = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
let legacyURL = URL(fileURLWithPath: ".build/apps/EffectCounter.app").standardizedFileURL
let trusted = AXIsProcessTrusted()
var position: CFTypeRef?, size: CFTypeRef?
for app in NSWorkspace.shared.runningApplications {
    let url = app.bundleURL?.standardizedFileURL
    guard url == appURL || (trusted && url == legacyURL) else { continue }
    let notebook = trusted ? windows(app).first(where: { ["Travel Notebook Example", "Travel Notebook"].contains(attribute($0, kAXTitleAttribute) as? String ?? "") }) : nil
    guard url == appURL || notebook != nil else { continue }
    if let notebook {
        position = attribute(notebook, kAXPositionAttribute)
        size = attribute(notebook, kAXSizeAttribute)
    }
    guard app.terminate(), wait({ app.isTerminated }) else {
        throw CocoaError(.userCancelled, userInfo: [NSLocalizedDescriptionKey: "The previous notebook did not quit. No replacement was opened."])
    }
}
let launch = Process()
launch.executableURL = URL(fileURLWithPath: "/usr/bin/open")
launch.arguments = ["EFFECT_SWIFTUI_DEVTOOLS", "EFFECT_SWIFTUI_DEVTOOLS_PORT"].flatMap { key -> [String] in
    guard let value = ProcessInfo.processInfo.environment[key] else { return [] }
    return ["--env", "\(key)=\(value)"]
} + [appURL.path]
try launch.run(); launch.waitUntilExit()
guard launch.terminationStatus == 0 else { exit(launch.terminationStatus) }
if let position, let size {
    _ = wait {
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.standardizedFileURL == appURL }), let window = windows(app).first else { return false }
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, size)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
        return true
    }
}
