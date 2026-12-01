// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "EffectSwiftUI",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "EffectSwiftUI", targets: ["EffectSwiftUI"]),
        .library(name: "NotebookUI", targets: ["NotebookUI"]),
        .library(name: "NotebookSync", targets: ["NotebookSync"]),
        .library(name: "TravelNotebookExample", targets: ["TravelNotebookExample"]),
        .executable(name: "EffectCounter", targets: ["EffectCounter"]),
        .executable(name: "WorkBrief", targets: ["WorkBrief"])
    ],
    targets: [
        .target(name: "EffectSwiftUI"),
        .target(name: "NotebookUI"),
        .target(name: "NotebookSync"),
        .target(name: "TravelNotebookExample", dependencies: ["EffectSwiftUI", "NotebookUI", "NotebookSync"], path: "examples/travel-notebook/Native"),
        .executableTarget(name: "EffectCounter", dependencies: ["EffectSwiftUI", "TravelNotebookExample", "NotebookSync"]),
        .executableTarget(name: "WorkBrief", dependencies: ["EffectSwiftUI"], path: "apps/work-brief/Native"),
        .testTarget(name: "EffectSwiftUITests", dependencies: ["EffectSwiftUI"]),
        .testTarget(name: "NotebookSyncTests", dependencies: ["NotebookSync"])
    ]
)
