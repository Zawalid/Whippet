// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PathbarCore",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "PathbarCore", targets: ["PathbarCore"]),
        .library(name: "FileIndex", targets: ["FileIndex"]),
        .library(name: "FinderLink", targets: ["FinderLink"]),
        .library(name: "Inside", targets: ["Inside"]),
    ],
    targets: [
        .target(name: "PathbarCore", dependencies: ["FileIndex", "FinderLink"], linkerSettings: [.linkedLibrary("sqlite3")]),
        .target(name: "FileIndex"),
        .target(name: "FinderLink"),
        .target(name: "Inside", dependencies: ["FileIndex", "PathbarCore"], linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "pathbar-bench", dependencies: ["FileIndex", "Inside", "PathbarCore"]),
        .testTarget(name: "InsideTests", dependencies: ["Inside", "FileIndex", "PathbarCore"]),
        .testTarget(name: "PathbarCoreTests", dependencies: ["PathbarCore", "FileIndex", "FinderLink"]),
        .testTarget(name: "FileIndexTests", dependencies: ["FileIndex"]),
        .testTarget(name: "FinderLinkTests", dependencies: ["FinderLink"]),
    ]
)
