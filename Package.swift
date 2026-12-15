// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "LayoutComposer",
  platforms: [.iOS(.v15)],
  products: [
    .library(name: "LayoutCore", targets: ["LayoutCore"]),
    .library(name: "LayoutComposer", targets: ["LayoutComposer"]),
  ],
  targets: [
    .target(name: "LayoutCore"),
    .target(name: "LayoutComposer", dependencies: ["LayoutCore"]),
    .testTarget(name: "LayoutCoreTests", dependencies: ["LayoutCore"]),
  ]
)
