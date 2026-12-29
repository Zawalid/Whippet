// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WhippetCore",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "WhippetCore", targets: ["WhippetCore"]),
        .library(name: "FileIndex", targets: ["FileIndex"]),
        .library(name: "FinderLink", targets: ["FinderLink"]),
        .library(name: "Inside", targets: ["Inside"]),
    ],
    targets: [
        .target(name: "WhippetCore", dependencies: ["FileIndex", "FinderLink"], linkerSettings: [.linkedLibrary("sqlite3")]),
        .target(name: "FileIndex"),
        .target(name: "FinderLink"),
        .target(name: "Inside", dependencies: ["FileIndex", "WhippetCore"], linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "whippet-bench", dependencies: ["FileIndex", "Inside", "WhippetCore"]),
        .testTarget(name: "InsideTests", dependencies: ["Inside", "FileIndex", "WhippetCore"]),
        .testTarget(name: "WhippetCoreTests", dependencies: ["WhippetCore", "FileIndex", "FinderLink"]),
        .testTarget(name: "FileIndexTests", dependencies: ["FileIndex"]),
        .testTarget(name: "FinderLinkTests", dependencies: ["FinderLink"]),
    ]
)
