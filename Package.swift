// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "EffectSwiftUI",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "EffectSwiftUI", targets: ["EffectSwiftUI"]),
        .library(name: "EffectSnapshotUI", targets: ["EffectSnapshotUI"]),
        .library(name: "NotebookSync", targets: ["NotebookSync"]),
        .executable(name: "EffectCounter", targets: ["EffectCounter"]),
        .executable(name: "WorkBrief", targets: ["WorkBrief"])
    ],
    targets: [
        .target(name: "EffectSwiftUI", dependencies: ["EffectSnapshotUI"]),
        .target(name: "EffectSnapshotUI"),
        .target(name: "NotebookSync"),
        .executableTarget(name: "EffectCounter", dependencies: ["EffectSwiftUI"]),
        .executableTarget(name: "WorkBrief", dependencies: ["EffectSwiftUI"], path: "apps/work-brief/Native"),
        .testTarget(name: "EffectSwiftUITests", dependencies: ["EffectSwiftUI", "EffectSnapshotUI"]),
        .testTarget(name: "NotebookSyncTests", dependencies: ["NotebookSync"])
    ]
)
