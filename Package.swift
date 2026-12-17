// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LayoutComposer",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "LayoutCore", targets: ["LayoutCore"]),
        .library(name: "LayoutComposer", targets: ["LayoutComposer"]),
        .executable(name: "LayoutComposerDemo", targets: ["LayoutComposerDemo"]),
    ],
    targets: [
        .target(name: "LayoutCore"),
        .target(name: "LayoutComposer", dependencies: ["LayoutCore"]),
        .executableTarget(name: "LayoutComposerDemo", dependencies: ["LayoutComposer"]),
        .testTarget(name: "LayoutCoreTests", dependencies: ["LayoutCore"]),
        .testTarget(name: "LayoutComposerTests", dependencies: ["LayoutComposer"]),
    ]
)
