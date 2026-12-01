import AppKit

let arguments = CommandLine.arguments
let config = NSWorkspace.OpenConfiguration()
config.createsNewApplicationInstance = true
config.arguments = [URL(fileURLWithPath: "dist/counter.js").path]
config.environment = ["EFFECT_SWIFTUI_DEVTOOLS": arguments[1], "EFFECT_SWIFTUI_DEVTOOLS_PORT": arguments[2]]
func launch() async throws -> NSRunningApplication {
    try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: ".build/apps/EffectCounter.app"), configuration: config)
}
print(try await launch().processIdentifier)
