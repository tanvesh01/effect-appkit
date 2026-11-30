import SwiftUI

/// An application-owned SwiftUI element. Reuse registrations across surface updates.
@MainActor
public final class NativeViewRegistration {
    public let name: String
    let isContainer: Bool
    typealias ContentBuilder = @MainActor ([AnyView]) -> AnyView
    let decode: (Data, @escaping @MainActor (String) -> Void) throws -> ContentBuilder

    public convenience init<Props: Decodable, Event: Encodable, Content: View>(
        name: String,
        @ViewBuilder content: @escaping @MainActor (Props, @escaping @MainActor (Event) -> Void) -> Content
    ) {
        self.init(name: name, isContainer: false) { props, emit, _ in content(props, emit) }
    }

    public convenience init<Props: Decodable, Event: Encodable, Content: View>(
        name: String,
        @ViewBuilder container: @escaping @MainActor (Props, @escaping @MainActor (Event) -> Void, [AnyView]) -> Content
    ) {
        self.init(name: name, isContainer: true, build: container)
    }

    private init<Props: Decodable, Event: Encodable, Content: View>(
        name: String, isContainer: Bool,
        build: @escaping @MainActor (Props, @escaping @MainActor (Event) -> Void, [AnyView]) -> Content
    ) {
        self.name = name
        self.isContainer = isContainer
        decode = { data, send in
            let props = try JSONDecoder().decode(Props.self, from: data)
            let emit: @MainActor (Event) -> Void = { event in
                do { send(String(decoding: try JSONEncoder().encode(event), as: UTF8.self)) }
                catch { NSLog("EffectSwiftUI: cannot encode event for custom:%@: %@", name, String(describing: error)) }
            }
            return { children in AnyView(build(props, emit, children)) }
        }
    }
}
