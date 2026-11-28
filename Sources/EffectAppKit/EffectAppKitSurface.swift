import AppKit
import SwiftUI

/// Mounts a trusted script in a native surface, displaying mount errors in its place.
@MainActor
public struct EffectAppKitSurface: NSViewRepresentable {
    private let script: String
    private let registrations: [NativeViewRegistration]
    private let services: [NativeAppService]
    private let props: Data?

    public init(script: String, registrations: [NativeViewRegistration] = [], services: [NativeAppService] = [], props: Data? = nil) {
        self.script = script
        self.registrations = registrations
        self.services = services
        self.props = props
    }

    @MainActor
    public final class Coordinator {
        fileprivate var script: String?
        fileprivate var registrations: [NativeViewRegistration] = []
        fileprivate var services: [NativeAppService] = []
        fileprivate var props: Data?
    }

    public func makeCoordinator() -> Coordinator { Coordinator() }

    public func makeNSView(context: Context) -> NSView {
        let container = NSView()
        updateNSView(container, context: context)
        return container
    }

    public func updateNSView(_ container: NSView, context: Context) {
        let sameRoot = context.coordinator.script?.utf8.elementsEqual(script.utf8) == true &&
            context.coordinator.registrations.elementsEqual(registrations, by: { $0 === $1 }) &&
            context.coordinator.services.elementsEqual(services, by: { $0 === $1 })
        if sameRoot && context.coordinator.props == props { return }
        let content: NSView
        do {
            if sameRoot, let surface = container.subviews.first as? EffectAppKitView {
                if let props { try surface.updateProps(json: props) }
                context.coordinator.props = props
                return
            }
            Self.dismantleNSView(container, coordinator: context.coordinator)
            let surface = try EffectAppKitView(script: script, registrations: registrations, services: services)
            do { if let props { try surface.updateProps(json: props) } }
            catch { surface.close(); throw error }
            content = surface
        } catch {
            Self.dismantleNSView(container, coordinator: context.coordinator)
            let label = NSTextField(wrappingLabelWithString: "EffectAppKit: \(error.localizedDescription)")
            label.isSelectable = true
            content = label
        }
        context.coordinator.script = script
        context.coordinator.registrations = registrations
        context.coordinator.services = services
        context.coordinator.props = props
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
        coordinator.props = nil
    }
}
