import AppKit
import SwiftUI

/// An app-owned leaf type. Reuse the same registration instance across SwiftUI body evaluations.
@MainActor
public final class NativeViewRegistration {
    public let name: String
    let mount: (Data, @escaping @MainActor (String) -> Void) throws -> MountedNativeView

    public convenience init<Props: Decodable, Event: Encodable, V: NSView>(
        name: String,
        make: @escaping @MainActor (Props, @escaping @MainActor (Event) -> Void) -> V,
        update: @escaping @MainActor (V, Props) -> Void,
        dismantle: @escaping @MainActor (V) -> Void = { _ in }
    ) {
        self.init(name: name, make: make, updateWithEmitter: { view, props, _ in update(view, props) }, dismantle: dismantle)
    }

    /// Hosts SwiftUI content in one NSHostingView, replacing its root value on prop changes.
    public convenience init<Props: Decodable, Event: Encodable, Content: View>(
        name: String,
        @ViewBuilder content: @escaping @MainActor (Props, @escaping @MainActor (Event) -> Void) -> Content
    ) {
        self.init(name: name, make: { props, emit in NSHostingView(rootView: content(props, emit)) },
                  updateWithEmitter: { view, props, emit in view.rootView = content(props, emit) }, dismantle: { _ in })
    }

    private init<Props: Decodable, Event: Encodable, V: NSView>(
        name: String,
        make: @escaping @MainActor (Props, @escaping @MainActor (Event) -> Void) -> V,
        updateWithEmitter: @escaping @MainActor (V, Props, @escaping @MainActor (Event) -> Void) -> Void,
        dismantle: @escaping @MainActor (V) -> Void
    ) {
        self.name = name
        mount = { data, send in
            let decoder = JSONDecoder()
            let encoder = JSONEncoder()
            let emit: @MainActor (Event) -> Void = { event in
                do { send(String(decoding: try encoder.encode(event), as: UTF8.self)) }
                catch { NSLog("EffectAppKit: cannot encode event for custom:%@: %@", name, String(describing: error)) }
            }
            let view = make(try decoder.decode(Props.self, from: data), emit)
            return MountedNativeView(view: view, update: { data in
                updateWithEmitter(view, try decoder.decode(Props.self, from: data), emit)
            }, dismantle: { dismantle(view) })
        }
    }
}

@MainActor
struct MountedNativeView {
    let view: NSView
    let update: (Data) throws -> Void
    let dismantle: () -> Void
}
