// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EffectSwiftUI",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "EffectSwiftUI", targets: ["EffectSwiftUI"]),
        .library(name: "EffectSnapshotUI", targets: ["EffectSnapshotUI"]),
        .library(name: "NotebookSync", targets: ["NotebookSync"]),
        .executable(name: "EffectCounter", targets: ["EffectCounter"]),
        .executable(name: "WorkBrief", targets: ["WorkBrief"])
    ],
    dependencies: [.package(url: "https://github.com/gonzalezreal/textual", exact: "0.5.0")],
    targets: [
        .target(name: "EffectSwiftUI", dependencies: ["EffectSnapshotUI", .product(name: "Textual", package: "textual")]),
        .target(name: "EffectSnapshotUI"),
        .target(name: "NotebookSync"),
        .executableTarget(name: "EffectCounter", dependencies: ["EffectSwiftUI"]),
        .executableTarget(name: "WorkBrief", dependencies: ["EffectSwiftUI"], path: "apps/work-brief/Native"),
        .testTarget(name: "EffectSwiftUITests", dependencies: ["EffectSwiftUI", "EffectSnapshotUI"]),
        .testTarget(name: "NotebookSyncTests", dependencies: ["NotebookSync"])
    ],
    swiftLanguageModes: [.v5]
)
