import AppKit
import SwiftUI

/// Mounts a trusted script in a native surface, displaying mount errors in its place.
@MainActor
public struct EffectAppKitSurface: NSViewRepresentable {
    private let script: String
    private let registrations: [NativeViewRegistration]
    private let services: [NativeAppService]

    public init(script: String, registrations: [NativeViewRegistration] = [], services: [NativeAppService] = []) {
        self.script = script
        self.registrations = registrations
        self.services = services
    }

    @MainActor
    public final class Coordinator {
        fileprivate var script: String?
        fileprivate var registrations: [NativeViewRegistration] = []
        fileprivate var services: [NativeAppService] = []
    }

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeNSView(context: Context) -> NSView {
        let container = NSView()
        updateNSView(container, context: context)
        return container
    }

    public func updateNSView(_ container: NSView, context: Context) {
        if let previous = context.coordinator.script, previous.utf8.elementsEqual(script.utf8),
           context.coordinator.registrations.elementsEqual(registrations, by: { $0 === $1 }),
           context.coordinator.services.elementsEqual(services, by: { $0 === $1 }) { return }
        Self.dismantleNSView(container, coordinator: context.coordinator)
        context.coordinator.script = script
        context.coordinator.registrations = registrations
        context.coordinator.services = services

        let content: NSView
        do {
            content = try EffectAppKitView(script: script, registrations: registrations, services: services)
        } catch {
            let label = NSTextField(wrappingLabelWithString: "EffectAppKit: \(error.localizedDescription)")
            label.isSelectable = true
            content = label
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }

    public static func dismantleNSView(_ container: NSView, coordinator: Coordinator) {
        let content = container.subviews.first
        (content as? EffectAppKitView)?.close()
        content?.removeFromSuperview()
        coordinator.script = nil
        coordinator.registrations = []
        coordinator.services = []
    }
}
