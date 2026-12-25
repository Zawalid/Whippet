// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PathbarCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "PathbarCore", targets: ["PathbarCore"])],
    targets: [
        .target(name: "PathbarCore"),
        .testTarget(name: "PathbarCoreTests", dependencies: ["PathbarCore"]),
    ]
)
