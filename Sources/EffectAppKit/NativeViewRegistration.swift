import AppKit
import SwiftUI

/// An app-owned leaf or container. Reuse registration instances across SwiftUI body evaluations.
@MainActor
public final class NativeViewRegistration {
    public let name: String
    enum Children { case none, stack, callbacks }
    let children: Children
    let mount: (Data, NSStackView?, @escaping @MainActor (String) -> Void) throws -> MountedNativeView

    public convenience init<Props: Decodable, Event: Encodable, V: NSView>(
        name: String,
        make: @escaping @MainActor (Props, @escaping @MainActor (Event) -> Void) -> V,
        update: @escaping @MainActor (V, Props) -> Void,
        dismantle: @escaping @MainActor (V) -> Void = { _ in }
    ) {
        self.init(name: name, children: .none, make: { props, _, emit in make(props, emit) },
                  updateWithEmitter: { view, props, _ in update(view, props) }, dismantle: dismantle)
    }

    /// Install `children` in the returned native shell; only the renderer manages its arranged subviews.
    public convenience init<Props: Decodable, Event: Encodable, V: NSView>(
        container name: String,
        make: @escaping @MainActor (Props, NSStackView, @escaping @MainActor (Event) -> Void) -> V,
        update: @escaping @MainActor (V, Props) -> Void,
        dismantle: @escaping @MainActor (V) -> Void = { _ in }
    ) {
        self.init(name: name, children: .stack, make: { props, children, emit in
            // Container registrations always allocate their slot at node creation, before props arrive.
            make(props, children!, emit)
        }, updateWithEmitter: { view, props, _ in update(view, props) }, dismantle: dismantle)
    }

    /// Arrange actual child views in app-owned slots. A move removes the child before inserting it again.
    public convenience init<Props: Decodable, Event: Encodable, V: NSView>(
        name: String,
        make: @escaping @MainActor (Props, @escaping @MainActor (Event) -> Void) -> V,
        update: @escaping @MainActor (V, Props) -> Void,
        insertChild: @escaping @MainActor (V, NSView, Int) -> Void,
        removeChild: @escaping @MainActor (V, NSView) -> Void,
        dismantle: @escaping @MainActor (V) -> Void = { _ in }
    ) {
        self.init(name: name, children: .callbacks, make: { props, _, emit in make(props, emit) },
                  updateWithEmitter: { view, props, _ in update(view, props) },
                  layout: { view in MountedChildLayout(insert: { insertChild(view, $0, $1) },
                                                       remove: { removeChild(view, $0) }) }, dismantle: dismantle)
    }

    /// Hosts SwiftUI content in one NSHostingView, replacing its root value on prop changes.
    public convenience init<Props: Decodable, Event: Encodable, Content: View>(
        name: String,
        @ViewBuilder content: @escaping @MainActor (Props, @escaping @MainActor (Event) -> Void) -> Content
    ) {
        self.init(name: name, children: .none, make: { props, _, emit in NSHostingView(rootView: content(props, emit)) },
                  updateWithEmitter: { view, props, emit in view.rootView = content(props, emit) }, dismantle: { _ in })
    }

    private init<Props: Decodable, Event: Encodable, V: NSView>(
        name: String,
        children: Children,
        make: @escaping @MainActor (Props, NSStackView?, @escaping @MainActor (Event) -> Void) -> V,
        updateWithEmitter: @escaping @MainActor (V, Props, @escaping @MainActor (Event) -> Void) -> Void,
        layout: @escaping @MainActor (V) -> MountedChildLayout? = { _ in nil },
        dismantle: @escaping @MainActor (V) -> Void
    ) {
        self.name = name
        self.children = children
        mount = { data, children, send in
            let decoder = JSONDecoder()
            let encoder = JSONEncoder()
            let emit: @MainActor (Event) -> Void = { event in
                do { send(String(decoding: try encoder.encode(event), as: UTF8.self)) }
                catch { NSLog("EffectAppKit: cannot encode event for custom:%@: %@", name, String(describing: error)) }
            }
            let view = make(try decoder.decode(Props.self, from: data), children, emit)
            return MountedNativeView(view: view, layout: layout(view), update: { data in
                updateWithEmitter(view, try decoder.decode(Props.self, from: data), emit)
            }, dismantle: { dismantle(view) })
        }
    }
}

@MainActor
struct MountedNativeView {
    let view: NSView
    let layout: MountedChildLayout?
    let update: (Data) throws -> Void
    let dismantle: () -> Void
}

@MainActor
struct MountedChildLayout {
    let insert: (NSView, Int) -> Void
    let remove: (NSView) -> Void
}
