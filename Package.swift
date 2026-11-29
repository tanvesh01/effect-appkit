// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "EffectAppKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "EffectAppKit", targets: ["EffectAppKit"]),
        .library(name: "EffectAppKitTesting", targets: ["EffectAppKitTesting"]),
        .executable(name: "EffectCounter", targets: ["EffectCounter"])
    ],
    targets: [
        .target(name: "EffectAppKit", resources: [.copy("Resources/AppKitDevTools.html")]),
        .target(name: "EffectAppKitTesting"),
        .target(name: "KestrelExample", dependencies: ["EffectAppKit"], path: "examples/kestrel/Native"),
        .executableTarget(name: "EffectCounter", dependencies: ["EffectAppKit", "KestrelExample"]),
        .testTarget(name: "EffectAppKitTests", dependencies: ["EffectAppKit", "EffectAppKitTesting"])
    ]
)
