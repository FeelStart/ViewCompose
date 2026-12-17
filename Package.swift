// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ViewCompose",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "LayoutCore", targets: ["LayoutCore"]),
        .library(name: "ViewCompose", targets: ["ViewCompose"]),
        .executable(name: "ViewComposeDemoMacOS", targets: ["ViewComposeDemoMacOS"]),
    ],
    targets: [
        .target(name: "LayoutCore"),
        .target(name: "ViewCompose", dependencies: ["LayoutCore"]),
        .executableTarget(
            name: "ViewComposeDemoMacOS",
            dependencies: ["ViewCompose"],
            path: "Examples/macOSDemo/Sources"
        ),
        .testTarget(name: "LayoutCoreTests", dependencies: ["LayoutCore"]),
        .testTarget(name: "ViewComposeTests", dependencies: ["ViewCompose"]),
    ]
)
