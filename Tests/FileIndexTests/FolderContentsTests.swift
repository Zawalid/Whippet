import Foundation
import Testing

@testable import FileIndex

@Suite struct FolderContentsTests {
    @Test func listsEverythingIncludingWhatSearchSkips() throws {
        let tree = Tree(["b.txt", "File 10.txt", "File 2.txt", "node_modules/x.js", "Zed/", "App.app/Contents/x", ".env"])
        let contents = try FolderContents.read(tree.root)
        #expect(contents.items.map(\.name) == ["node_modules", "Zed", ".env", "App.app", "b.txt", "File 2.txt", "File 10.txt"]
            || contents.items.map(\.name) == ["node_modules", "Zed", "App.app", "b.txt", "File 2.txt", "File 10.txt", ".env"])
        #expect(contents.items.filter(\.isFolder).map(\.name) == ["node_modules", "Zed"])
        #expect(contents.items.filter(\.isHidden).map(\.name) == [".env"])
    }

    @Test func linksBehaveAsWhatTheyLeadTo() throws {
        let tree = Tree(["real/inside.txt", "file.txt"])
        for (link, target) in [("folder", "real"), ("file", "file.txt"), ("broken", "nowhere")] {
            try FileManager.default.createSymbolicLink(atPath: tree.root + "/" + link, withDestinationPath: tree.root + "/" + target)
        }
        let contents = try FolderContents.read(tree.root)
        #expect(contents.items.filter(\.isFolder).map(\.name) == ["folder", "real"])
        #expect(contents.items.contains { $0.name == "broken" })
        let linked = try FolderContents.read(tree.root + "/folder")
        #expect(linked.path == tree.root + "/folder")
        #expect(linked.items.map(\.name) == ["inside.txt"])
    }

    @Test func spellsThePathAsTheDiskDoes() throws {
        let tree = Tree(["Projects/Embers/a.txt"])
        #expect(try FolderContents.read(tree.root + "/projects/EMBERS").path == tree.root + "/Projects/Embers")
    }

    @Test func saysWhyItCannotRead() throws {
        let tree = Tree(["locked/a.txt", "file.txt"])
        chmod(tree.root + "/locked", 0)
        defer { chmod(tree.root + "/locked", 0o755) }
        #expect(throws: FolderContents.Failure.notAllowed) { try FolderContents.read(tree.root + "/locked") }
        #expect(throws: FolderContents.Failure.missing) { try FolderContents.read(tree.root + "/gone") }
        #expect(throws: FolderContents.Failure.missing) { try FolderContents.read(tree.root + "/file.txt") }
    }

    @Test func aThousandItemsAreReadQuickly() throws {
        let tree = Tree((0..<1000).map { "Some report number \($0).pdf" })
        let best = try (0..<5).map { _ in try ContinuousClock().measure { _ = try FolderContents.read(tree.root) } }.min()!
        #expect(best < .milliseconds(60), "\(best)")
        print("LIST 1000 items: \(best)")
    }

    // MARK: Search with the folder's own contents

    @Test func searchFindsWhatTheIndexLeavesOutHere() throws {
        let tree = Tree(["app/node_modules/x.js", "app/Index.noindex/deep.txt", "app/src/nodes.txt", "other/node.txt"])
        let index = FileIndex()
        index.replace(with: tree.crawl())
        let folder = tree.root + "/app"
        let results = index.search(Query("node"), in: folder, contents: try .read(folder))
        #expect(results.here.map(\.name) == ["node_modules"])
        #expect(results.deeper.map(\.name) == ["nodes.txt"])
        #expect(results.elsewhere.map(\.name) == ["node.txt"])
        #expect(index.search(Query("deep")).isEmpty)
        #expect(index.search(Query("ndoe_modules"), in: folder, contents: try .read(folder)).here.map(\.name) == ["node_modules"])
        #expect(index.searches(folder) && index.searches(tree.root))
        #expect(!index.searches(folder + "/node_modules") && !index.searches("/Applications"))
    }

    @Test func searchWorksInTheFolderBeforeAnythingIsRead() throws {
        let tree = Tree(["notes.txt", ".notes"])
        let results = FileIndex().search(Query("notes"), in: tree.root, contents: try .read(tree.root))
        #expect(results.here.map(\.name) == ["notes.txt"])
    }

    @Test func skippedEndings() {
        let rules = IndexRules(home: "/", skipped: ["*.noindex", "build"])
        #expect(rules.skips("Data.noindex") && rules.skips("build") && !rules.skips("noindex") && !rules.skips("builder"))
    }
}
