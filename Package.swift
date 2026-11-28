// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "EffectAppKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "EffectAppKit", targets: ["EffectAppKit"]),
        .executable(name: "EffectCounter", targets: ["EffectCounter"])
    ],
    targets: [
        .target(name: "EffectAppKit"),
        .executableTarget(name: "EffectCounter", dependencies: ["EffectAppKit"]),
        .testTarget(name: "EffectAppKitTests", dependencies: ["EffectAppKit"])
    ]
)
