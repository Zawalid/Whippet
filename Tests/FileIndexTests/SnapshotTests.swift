import Foundation
import Testing

@testable import FileIndex

@Suite struct SnapshotTests {
    @Test func readsEverythingOnce() {
        let tree = Tree(["a.txt", "Docs/b.txt", "Docs/Deep/c.txt", "Docs/Deep/Résumé.pdf", "Empty/"])
        #expect(tree.crawl().paths == ["Docs", "Docs/Deep", "Docs/Deep/Résumé.pdf", "Docs/Deep/c.txt", "Docs/b.txt", "Empty", "a.txt"].sorted())
    }

    @Test func skipsWhatTheRulesSay() {
        let tree = Tree([
            "app/node_modules/x/index.js", "app/build/out.o", "app/src/main.swift", "tools/build", ".config/zed/settings.json",
            ".env", "Tool.app/Contents/Info.plist", ".Trash/old.txt", "Library/Preferences/p.plist", "Library/stray.txt",
            "Library/Mobile Documents/com~apple~CloudDocs/note.md", "project/.git/HEAD",
        ])
        #expect(tree.crawl().paths == [
            ".config", ".env", "Library", "Library/Mobile Documents", "Library/Mobile Documents/com~apple~CloudDocs",
            "Library/Mobile Documents/com~apple~CloudDocs/note.md", "Tool.app", "app", "app/src", "app/src/main.swift", "project",
            "tools", "tools/build",
        ].sorted())
        let snapshot = tree.crawl()
        #expect(snapshot.itemFlags(snapshot.find(tree.root + "/Tool.app")!) == .package)
        #expect(snapshot.itemFlags(snapshot.find(tree.root + "/.config")!) == [.folder, .dot, .closed])
    }

    @Test func withoutFullDiskAccessLeavesAskedFoldersAlone() {
        let tree = Tree(["Documents/a.txt", "Library/Mobile Documents/b.txt", "Code/c.txt"])
        let snapshot = Crawl(rules: IndexRules(home: tree.root, protected: false)).run()!
        #expect(snapshot.paths == ["Code", "Code/c.txt", "Documents", "Library"])
    }

    @Test func linksAreNotFollowedAndClosedFoldersDoNotStopTheRest() throws {
        let tree = Tree(["real/a.txt", "locked/secret.txt", "other/b.txt"])
        try FileManager.default.createSymbolicLink(atPath: tree.root + "/link", withDestinationPath: tree.root + "/real")
        chmod(tree.root + "/locked", 0)
        defer { chmod(tree.root + "/locked", 0o755) }
        #expect(tree.crawl().paths == ["link", "locked", "other", "other/b.txt", "real", "real/a.txt"])
    }

    @Test func everyEntryIsFoundByItsPathAndRangesHoldDescendants() {
        var paths: [String] = []
        for a in 0..<12 { for b in 0..<8 { for c in 0..<6 { paths.append("Folder \(a)/sub-\(b)/File\(c).txt") } } }
        let snapshot = Tree(paths).crawl()
        #expect(snapshot.count == 12 + 96 + 576)
        #expect(snapshot.nameCount == 1 + 12 + 8 + 6)
        for entry in 0..<snapshot.header.entries {
            let path = snapshot.path(entry)
            #expect(snapshot.find(path) == entry)
            let under = (0..<snapshot.header.entries).filter { snapshot.path($0).hasPrefix(path + "/") }.count
            #expect(Int(snapshot.end[entry]) - entry - 1 == under)
        }
    }

    @Test func coversMatchesWhatIsRead() {
        let rules = IndexRules(home: "/Users/none")
        #expect(rules.covers("/Users/none/a/b"))
        #expect(!rules.covers("/Users/none/a/node_modules/b"))
        #expect(!rules.covers("/Users/none/Library/Caches"))
        #expect(rules.covers("/Users/none/Library/CloudStorage/Drive/x"))
        #expect(!rules.covers("/Users/nonesuch"))
        #expect(!rules.covers("/Users/none/.ssh"))
    }

    @Test func survivesTheDisk() throws {
        let tree = Tree(["one/a.txt", "one/B.md"]), store = Tree()
        let file = URL(filePath: store.root + "/index/names.bin")
        let snapshot = tree.crawl()
        try snapshot.write(to: file)
        #expect(Snapshot.open(file, rules: tree.rules)?.paths == snapshot.paths)
        #expect(Snapshot.open(file, rules: IndexRules(home: tree.root, skipped: [])) == nil)

        let good = try Data(contentsOf: file)
        try good.dropLast(8).write(to: file)
        #expect(Snapshot.open(file, rules: tree.rules) == nil)
        try Data(good.prefix(40)).write(to: file)
        #expect(Snapshot.open(file, rules: tree.rules) == nil)
        var old = good
        old[8] = 99
        try old.write(to: file)
        #expect(Snapshot.open(file, rules: tree.rules) == nil)
        try FileManager.default.removeItem(at: file)
        #expect(Snapshot.open(file, rules: tree.rules) == nil)
    }

    @Test func cancelledReadGivesNothing() {
        let crawl = Crawl(rules: Tree(["a/b"]).rules)
        crawl.cancel()
        #expect(crawl.run() == nil)
    }
}
