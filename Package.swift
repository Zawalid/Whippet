// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PathbarCore",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "PathbarCore", targets: ["PathbarCore"]),
        .library(name: "FileIndex", targets: ["FileIndex"]),
    ],
    targets: [
        .target(name: "PathbarCore", dependencies: ["FileIndex"]),
        .target(name: "FileIndex"),
        .executableTarget(name: "pathbar-bench", dependencies: ["FileIndex"]),
        .testTarget(name: "PathbarCoreTests", dependencies: ["PathbarCore", "FileIndex"]),
        .testTarget(name: "FileIndexTests", dependencies: ["FileIndex"]),
    ]
)
