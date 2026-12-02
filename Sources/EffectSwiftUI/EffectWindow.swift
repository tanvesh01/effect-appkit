#if os(macOS)
import SwiftUI

/// A scene exists before its Effect surface mounts. Read its declaration from a bundle resource.
public struct EffectWindowConfiguration: Decodable {
    public let id, title: String
    public let width, height: CGFloat
    public let minWidth, minHeight: CGFloat?
    public let material, appearanceMenu: Bool?

    public init(id: String, title: String, width: CGFloat, height: CGFloat) {
        self.id = id; self.title = title; self.width = width; self.height = height
        minWidth = nil; minHeight = nil; material = nil; appearanceMenu = nil
    }

    public init(contentsOf url: URL) throws {
        self = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }
}

public struct EffectWindow<Content: View>: Scene {
    let config: EffectWindowConfiguration
    let content: Content
    @State private var appearance: ColorScheme?

    public init(_ config: EffectWindowConfiguration, @ViewBuilder content: () -> Content) {
        self.config = config; self.content = content()
    }

    public var body: some Scene {
        Window(config.title, id: config.id) {
            content.frame(minWidth: config.minWidth, maxWidth: .infinity, minHeight: config.minHeight, maxHeight: .infinity)
                .background { if config.material == true { Rectangle().fill(.regularMaterial).ignoresSafeArea() } }
                .preferredColorScheme(appearance)
        }
        .defaultSize(width: config.width, height: config.height)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            EffectWindowCommands()
            CommandGroup(after: .toolbar) {
                if config.appearanceMenu == true {
                    Menu("Appearance") {
                        Picker("Appearance", selection: $appearance) {
                            Text("System").tag(nil as ColorScheme?)
                            Text("Light").tag(ColorScheme.light as ColorScheme?)
                            Text("Dark").tag(ColorScheme.dark as ColorScheme?)
                        }.pickerStyle(.inline)
                    }
                }
            }
        }
    }
}
#endif
