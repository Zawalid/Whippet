import Foundation
import Testing
@testable import FileIndex

@Suite struct BuildFolders {
    private let root = FileManager.default.temporaryDirectory.appending(path: "pathbar-build-\(UUID().uuidString)").resolvingSymlinksInPath().path(percentEncoded: false)

    /// Files, and folders with a slash at the end.
    private func make(_ names: String...) throws {
        for name in names {
            let path = root + "/" + name
            if name.hasSuffix("/") { try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true); continue }
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try Data(repeating: 7, count: 5000).write(to: URL(filePath: path))
        }
    }

    private func clean() { try? FileManager.default.removeItem(atPath: root) }

    /// "p/build: npm install", or with why it is listed when it is not known how it is made.
    private func found(_ folder: String? = nil, ignored: [String] = []) throws -> [String] {
        let place = folder.map { root + "/" + $0 } ?? root
        let weigher = SpaceWeigher(place)
        weigher.weigh()
        weigher.leftOut(ignored.map { root + "/" + $0 })
        return try #require(weigher.buildFolders(in: place)).map { "\($0.path.dropFirst(root.count + 1)): \($0.madeBy ?? "? " + $0.reason)" }.sorted()
    }

    private func by(_ name: String, _ contents: [String], _ beside: ProjectSigns, around: ProjectSigns = []) -> String? {
        BuildFolder.madeBy(name, contents, beside: beside, around: around.union(beside), project: "Aright")
    }

    @Test func knowsWhatEachToolMakes() {
        #expect(by("node_modules", [".bin", ".package-lock.json", "next"], [.node, .npm]) == "npm install")
        #expect(by("node_modules", [".bin", ".modules.yaml", ".pnpm"], [.node, .pnpm]) == "pnpm install")
        #expect(by("node_modules", [".bin", ".bun"], [.node, .bun]) == "bun install" && by("node_modules", [".yarn-integrity"], [.node, .yarn]) == "yarn install")
        // One of several packages, installed from the folder above.
        #expect(by("node_modules", [".bin"], .node, around: .pnpm) == "pnpm install")
        #expect(by("node_modules", ["mine"], .node) == nil && by("node_modules", [".bin"], []) == nil)
        #expect(by(".build", [".buildSystem_debug", ".lock", "CACHEDIR.TAG", "artifacts", "checkouts", "debug", "manifest.pif", "out", "repositories", "workspace-state.json"], .swift) == "swift build")
        #expect(by(".build", ["checkouts", "arm64-apple-macosx", "debug", "workspace-state.json", "build.db"], .swift) == "swift build")
        #expect(by(".next", ["cache", "server", "BUILD_ID", "build-manifest.json"], .node) == "next build")
        #expect(by("target", ["debug", "CACHEDIR.TAG", ".rustc_info.json"], .rust) == "cargo build" && by("target", ["classes", "app.jar"], .maven) == "mvn package")
        #expect(by("Pods", ["Manifest.lock", "Alamofire"], .pods) == "pod install")
        // Its settings are only in there, and older versions in a dist folder are not made again.
        #expect(by("build", ["CMakeCache.txt", "x.o"], .cmake) == nil && by("dist", ["me-1.0.whl", "me-2.0.tar.gz"], .python) == nil)
        #expect(by("build", ["Build", "ModuleCache.noindex", "footage.noindex"], .xcode) == nil)
        #expect(by(".venv", ["bin", "lib", "pyvenv.cfg"], [.python, .uv]) == "uv sync" && by("venv", ["bin", "lib", "pyvenv.cfg"], [.python, .requirements]) == "pip install -r requirements.txt")
        #expect(by("venv", ["bin", "lib", "pyvenv.cfg"], []) == nil && by("build", ["classes", "libs"], .gradle) == "gradle build")
    }

    /// Releases, recordings and test runs are often kept in the same folder.
    @Test func isNotSureWhenThereIsMore() {
        let xcode = ["Build", "ModuleCache.noindex", "Index.noindex", "Logs", "SDKStatCaches.noindex", "SourcePackages", "info.plist", ".DS_Store"]
        #expect(by("build", xcode, .xcode) == "Building Aright in Xcode" && by("anything", xcode, .swift) == "Building Aright in Xcode")
        #expect(by("build", xcode + ["Aright.dmg"], .xcode) == nil && by("build", xcode + ["footage"], .xcode) == nil)
        #expect(by("build", ["Aright.dmg", "archives"], .xcode) == nil && by("dist", ["index.html"], .node) == nil)
        #expect(by("target", ["debug", "CACHEDIR.TAG", "keep me"], .rust) == nil && by(".build", ["debug", "notes.md"], .swift) == nil)
    }

    @Test func saysWhy() {
        #expect(BuildFolder.reason(beside: .xcode, isIgnored: true) == "Not in Git, and next to an Xcode project")
        #expect(BuildFolder.reason(beside: [], isIgnored: true) == "Not in Git" && BuildFolder.reason(beside: .node, isIgnored: false) == "Next to a package.json")
    }

    @Test func findsThemInAllProjects() throws {
        defer { clean() }
        try make("site/package.json", "site/package-lock.json", "site/node_modules/.package-lock.json", "site/node_modules/next/package.json", "site/node_modules/next/dist/x.js", "site/node_modules/next/node_modules/.bin/x")
        try make("app/App.xcodeproj/x", "app/build/Build/x", "app/build/ModuleCache.noindex/x", "app/out.noindex/Build/x", "app/out.noindex/ModuleCache.noindex/x")
        try make("release/App.xcodeproj/x", "release/build/App.dmg", "photos/build/mine.jpg", "Tool.app/Contents/app/package.json", "Tool.app/Contents/app/node_modules/.bin/x")
        try make("many/pnpm-lock.yaml", "many/packages/one/package.json", "many/packages/one/node_modules/.bin/x", ".editor/ext/package.json", ".editor/ext/node_modules/.bin/x")
        #expect(try found() == [
            "app/build: Building app in Xcode", "app/out.noindex: Building app in Xcode", "many/packages/one/node_modules: pnpm install", "release/build: ? Next to an Xcode project",
            "site/node_modules: npm install",
        ])
        // The same from further inside, where what is above still counts.
        #expect(try found("site") == ["site/node_modules: npm install"] && found("site/node_modules/next") == [])
    }

    /// In a project with Git, what Git keeps may be someone's own work.
    @Test func gitDecidesWhatNoToolCanBeToldFrom() throws {
        defer { clean() }
        try make("p/.git/HEAD", "p/package.json", "p/build/icon.png", "p/node_modules/.bin/x", "p/deep/dist/x.js", "p/target/x")
        #expect(try found() == ["p/node_modules: npm install"])
        let weigher = SpaceWeigher(root)
        weigher.weigh()
        #expect(weigher.unsureOfGit().sorted() == ["build", "deep/dist", "target"].map { root + "/p/" + $0 })
        #expect(try found(ignored: ["p/build", "p/deep/dist"]) == ["p/build: ? Not in Git, and next to a package.json", "p/deep/dist: ? Not in Git", "p/node_modules: npm install"])
        // Asked from inside the project.
        #expect(try found("p/deep") == [] && found("p/deep", ignored: ["p/deep/dist"]) == ["p/deep/dist: ? Not in Git"])
    }

    @Test func aProjectIsAsOldAsItsOwnFiles() throws {
        defer { clean() }
        try make("p/package.json", "p/src/a.js", "p/node_modules/.bin/x", "p/.git/index")
        for (name, days) in [("p/package.json", 90.0), ("p/src/a.js", 30)] { try FileManager.default.setAttributes([.modificationDate: Date.now - days * 86400], ofItemAtPath: root + "/" + name) }
        let weigher = SpaceWeigher(root)
        weigher.weigh()
        let one = try #require(weigher.buildFolders(in: root)?.first)
        #expect(one.project == root + "/p" && abs((one.projectChanged ?? .now).timeIntervalSinceNow / 86400 + 30) < 0.01)
    }

    /// Reading one again after a change in it sees as much of it as the first time.
    @Test func staysUnsureAfterAChange() throws {
        defer { clean() }
        try make("p/build.gradle", "p/build/classes/x", "p/build/libs/x", "p/build/signed.zip", "p/build/old.txt")
        let weigher = SpaceWeigher(root)
        #expect(weigher.weigh() && weigher.buildFolders(in: root)?.first?.madeBy == nil)
        try FileManager.default.removeItem(atPath: root + "/p/build/old.txt")
        weigher.refresh([root + "/p/build"])
        #expect(weigher.buildFolders(in: root)?.count == 1 && weigher.buildFolders(in: root)?.first?.madeBy == nil)
    }
}
