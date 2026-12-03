import SwiftUI

@MainActor enum NativeInsets {
    private struct Inset: Decodable {
        enum Edge: String, Decodable { case top, bottom }
        let edge: Edge
        let spacing: CGFloat?
    }
    private struct Empty: Decodable {}
    static let registrations = [
        NativeViewRegistration(name: "EffectSwiftUI.SafeAreaInset", container: { (p: Inset, _: @escaping @MainActor (Never) -> Void, children) in
            children.first.safeAreaInset(edge: p.edge == .top ? .top : .bottom, spacing: p.spacing) {
                if children.count > 1 { children[1] }
            }
        }),
        NativeViewRegistration(name: "EffectSwiftUI.MaterialCapsule", container: { (_: Empty, _: @escaping @MainActor (Never) -> Void, children) in
            children.first.background(.regularMaterial, in: Capsule())
        })
    ] + platformRegistrations

    #if os(macOS)
    // Behind-window blending is an AppKit window-server effect; iOS has no equivalent, so the name stays
    // unregistered there and a use fails as an unregistered node instead of silently drawing nothing.
    private static let platformRegistrations = [
        NativeViewRegistration(name: "EffectSwiftUI.SidebarMaterial", container: { (_: Empty, _: @escaping @MainActor (Never) -> Void, children) in
            // ignoresSafeArea lets a pane that touches the window's top edge run its material under the title bar.
            children.first.background { SidebarMaterialBackground().ignoresSafeArea() }
        })
    ]
    #else
    private static let platformRegistrations: [NativeViewRegistration] = []
    #endif
}

#if os(macOS)
private struct SidebarMaterialBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View { SidebarMaterialFill(opaque: reduceTransparency) }
}

/// Split from the environment read because accessibilityReduceTransparency is read-only in SwiftUI.
struct SidebarMaterialFill: View {
    let opaque: Bool
    var body: some View {
        // NSVisualEffectView also turns opaque under Reduce Transparency; the explicit system color makes the
        // fallback the same in every window and independent of the effect view's active state.
        if opaque { Color(nsColor: .windowBackgroundColor) } else { SidebarEffect() }
    }
}

private struct SidebarEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
#endif
