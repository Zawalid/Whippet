// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PathbarCore",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "PathbarCore", targets: ["PathbarCore"]),
        .library(name: "FileIndex", targets: ["FileIndex"]),
        .library(name: "FinderLink", targets: ["FinderLink"]),
    ],
    targets: [
        .target(name: "PathbarCore", dependencies: ["FileIndex", "FinderLink"]),
        .target(name: "FileIndex"),
        .target(name: "FinderLink"),
        .executableTarget(name: "pathbar-bench", dependencies: ["FileIndex", "PathbarCore"]),
        .testTarget(name: "PathbarCoreTests", dependencies: ["PathbarCore", "FileIndex", "FinderLink"]),
        .testTarget(name: "FileIndexTests", dependencies: ["FileIndex"]),
        .testTarget(name: "FinderLinkTests", dependencies: ["FinderLink"]),
    ]
)
