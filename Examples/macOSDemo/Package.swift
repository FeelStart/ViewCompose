// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ViewComposeDemoMacOS",
    platforms: [
        .macOS(.v14),
    ],
    dependencies: [
        .package(path: "../.."),
    ],
    targets: [
        .executableTarget(
            name: "ViewComposeDemoMacOS",
            dependencies: [
                .product(name: "ViewCompose", package: "ViewCompose"),
            ],
            path: "Sources"
        ),
    ]
)
