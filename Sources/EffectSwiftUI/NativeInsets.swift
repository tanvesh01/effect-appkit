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
    ]
}
