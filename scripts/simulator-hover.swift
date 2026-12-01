import AppKit
import ApplicationServices

guard AXIsProcessTrusted() else {
    FileHandle.standardError.write(Data("Allow your terminal in System Settings > Privacy & Security > Accessibility, then run devtools:hover again.\n".utf8))
    exit(1)
}

final class SimulatorHover {
    private var previous: AXUIElement?
    private var location: CGPoint?
    private var pid: pid_t = 0
    private let prefix = "EffectSwiftUI.hoverTarget."

    private func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    private func target(at point: CGPoint, hit: AXUIElement) -> AXUIElement? {
        guard let id = attribute(hit, kAXIdentifierAttribute) as? String else { return nil }
        let surface: AXUIElement
        if id == "EffectSwiftUI.hoverSurface" { surface = hit }
        else {
            guard id.hasPrefix(prefix), let parent = attribute(hit, kAXParentAttribute),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
            surface = parent as! AXUIElement
        }
        guard let children = attribute(surface, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        var best = Int.max, selected: AXUIElement?
        for child in children {
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(child, ["AXIdentifier", "AXPosition", "AXSize"] as CFArray, [], &values) == .success,
                  let attrs = values as? [AnyObject], attrs.count == 3,
                  let name = attrs[0] as? String, name.hasPrefix(prefix),
                  let rank = Int(name.dropFirst(prefix.count)), rank < best,
                  CFGetTypeID(attrs[1]) == AXValueGetTypeID(), CFGetTypeID(attrs[2]) == AXValueGetTypeID() else { continue }
            var origin = CGPoint.zero, size = CGSize.zero
            guard AXValueGetValue(attrs[1] as! AXValue, .cgPoint, &origin),
                  AXValueGetValue(attrs[2] as! AXValue, .cgSize, &size),
                  CGRect(origin: origin, size: size).contains(point) else { continue }
            selected = child; best = rank
            if rank == 0 { break }
        }
        return selected
    }

    func update() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier == "com.apple.dt.Devices" || app.bundleIdentifier == "com.apple.iphonesimulator",
              let point = CGEvent(source: nil)?.location else {
            previous = nil; location = nil
            return
        }
        guard location != point || pid != app.processIdentifier else { return }
        location = point; pid = app.processIdentifier
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateApplication(pid), Float(point.x), Float(point.y), &element) == .success,
              let hit = element, let element = target(at: point, hit: hit) else { previous = nil; return }
        if let previous, CFEqual(previous, element) { return }
        previous = element
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success,
              let action = (names as? [String])?.first(where: {
                  $0 == "Inspect Effect owner" || $0.split(separator: "\n").first == "Name:Inspect Effect owner"
              }) else { return }
        if AXUIElementPerformAction(element, action as CFString) != .success { previous = nil; location = nil }
    }
}

let hover = SimulatorHover()
print("Simulator hover ready. Choose Pick a control in a dispatch-enabled simulator app.")
Timer.scheduledTimer(withTimeInterval: 1 / 24, repeats: true) { _ in hover.update() }
RunLoop.main.run()
