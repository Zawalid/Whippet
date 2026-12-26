import Foundation
import Synchronization
import Testing

@testable import FileIndex

private struct Live {
    let tree: Tree
    let index = FileIndex()
    let reader = FolderReader()

    init(_ paths: [String]) {
        tree = Tree(paths)
        index.replace(with: tree.crawl())
    }

    func refresh(_ folder: String = "", deep: Bool = false) {
        index.refresh(folder: folder.isEmpty ? tree.root : tree.root + "/" + folder, deep: deep, rules: tree.rules, reader: reader)
    }

    var paths: [String] { index.compacted(rules: tree.rules, eventID: 0)!.paths }
    func names(_ text: String) -> [String] { index.search(Query(text)).names }
}

@Suite struct UpdateTests {
    @Test func createdDeletedAndRenamed() {
        let live = Live(["a/one.txt", "a/deep/two.txt", "b/three.txt"])
        live.tree.add("a/four.txt")
        live.refresh("a")
        #expect(live.names("four") == ["four.txt"])
        live.tree.remove("a/four.txt")
        live.refresh("a")
        #expect(live.names("four").isEmpty)

        live.tree.move("a/deep", "b/moved")
        live.refresh("a")
        live.refresh("b")
        #expect(live.index.search(Query("two")).elsewhere.map(\.path) == [live.tree.root + "/b/moved/two.txt"])
        #expect(live.paths == live.tree.crawl().paths)
        #expect(live.index.count == live.tree.crawl().count)
    }

    @Test func aFolderAddedThenRemovedTakesItsContents() {
        let live = Live(["a/one.txt"])
        live.tree.add("new/sub/inner.txt")
        live.refresh()
        #expect(live.names("inner") == ["inner.txt"])
        live.tree.add("new/sub/later.txt")
        live.refresh("new/sub")
        #expect(live.names("later") == ["later.txt"])
        live.tree.remove("new")
        live.refresh()
        #expect(live.names("inner").isEmpty && live.names("later").isEmpty)
        #expect(live.index.count == 2)
    }

    @Test func aFileReplacedByAFolder() {
        let live = Live(["thing"])
        live.tree.remove("thing")
        live.tree.add("thing/inside.txt")
        live.refresh()
        #expect(live.index.search(Query("thing")).elsewhere.map(\.isFolder) == [true])
        #expect(live.names("inside") == ["inside.txt"])
    }

    @Test func skippedFoldersStayOut() {
        let live = Live(["app/src/a.js"])
        live.tree.add("app/node_modules/x/index.js")
        live.tree.add(".hidden/index.js")
        live.refresh()
        live.refresh("app")
        live.refresh("app/node_modules/x")
        live.refresh(".hidden")
        #expect(live.names("index").isEmpty)
        #expect(live.names(".hidden") == [".hidden"])
    }

    @Test func deepRefreshFindsWhatWasMissed() {
        let live = Live(["a/b/c/one.txt", "a/x.txt"])
        live.tree.add("a/b/c/two.txt")
        live.tree.remove("a/b/c/one.txt")
        live.refresh("a", deep: true)
        #expect(live.paths == live.tree.crawl().paths)
    }

    @Test func searchInsideAnAddedFolderIsGrouped() {
        let live = Live(["a/note.txt"])
        live.tree.add("fresh/note.txt")
        live.tree.add("fresh/in/note.txt")
        live.refresh()
        let found = live.index.search(Query("note"), in: live.tree.root + "/fresh")
        #expect(found.here.count == 1 && found.deeper.count == 1 && found.elsewhere.count == 1)
        #expect(live.index.search(Query("fresh note")).elsewhere.count == 2)
    }

    @Test func manyChangesStillGiveTheBest() {
        let live = Live(["a/x.txt"])
        for item in 0..<300 { live.tree.add("many/some note \(item).txt") }
        live.tree.add("many/note.txt")
        live.refresh()
        let found = live.index.search(Query("note"), limit: 20).elsewhere
        #expect(found.count == 20 && found[0].name == "note.txt")
    }

    /// The parent looks the same before and after, yet everything inside is different.
    @Test func aFolderReplacedByAnotherOfTheSameName() {
        let live = Live(["proj/old-only.txt", "next/new-only.txt", "next/in/deep.txt"])
        live.tree.move("proj", "proj-old")
        live.tree.move("next", "proj")
        live.refresh()
        #expect(live.paths == live.tree.crawl().paths)
        let saved = live.index.compacted(rules: live.tree.rules, eventID: 0)
        live.tree.move("proj", "third")
        live.tree.move("proj-old", "proj")
        live.index.replace(with: saved)
        live.refresh()
        #expect(live.paths == live.tree.crawl().paths)
    }

    /// Dispatch queues change threads, and the rule against downloading cloud folders belongs to a thread.
    @Test func readingNeverChangesTheThreadItRunsOn() async {
        let tree = Tree(["a.txt"]), rules = tree.rules, root = tree.root
        @Sendable func policy() -> Int32 { getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD) }
        let (before, during, after) = await withCheckedContinuation { continuation in
            Thread.detachNewThread {
                let before = policy()
                let reader = FolderReader()
                let during = policy()
                _ = reader.read(root, rules: rules)
                continuation.resume(returning: (before, during, policy()))
                withExtendedLifetime(reader) {}
            }
        }
        #expect(before == during && before == after)
    }

    /// Hundreds of changes at random, then the index must equal a fresh read of the disk.
    @Test(arguments: 0..<6) func randomChangesEqualAFreshRead(round: Int) {
        let live = Live((0..<200).map { "f\($0 % 7)/g\($0 % 5)/file\($0).txt" })
        var random = SystemRandomNumberGenerator()
        for step in 0..<120 {
            let paths = live.tree.crawl().paths
            let victim = paths.randomElement(using: &random)!
            var touched = [(victim as NSString).deletingLastPathComponent]
            switch Int.random(in: 0..<4, using: &random) {
            case 0: live.tree.remove(victim)
            case 1:
                let folder = "f\(Int.random(in: 0..<9, using: &random))"
                touched = ["", folder]
                live.tree.add(folder + "/new\(step).txt")
            case 2: live.tree.move(victim, victim + "-moved\(step)")
            default:
                touched = ["", "h\(step)"]
                live.tree.add("h\(step)/k/m/deep\(step).txt")
            }
            touched.forEach { live.refresh($0) }
            if step % 40 == 39 { live.index.replace(with: live.index.compacted(rules: live.tree.rules, eventID: 0)) }
        }
        let fresh = live.tree.crawl()
        #expect(live.paths == fresh.paths)
        #expect(live.index.count == fresh.count)
    }

    // MARK: The keeper, with real events

    private func waitUntil(_ limit: Double = 10, _ done: () -> Bool) -> Double? {
        let start = Date()
        while Date().timeIntervalSince(start) < limit {
            if done() { return Date().timeIntervalSince(start) }
            usleep(20_000)
        }
        return nil
    }

    @Test func followsTheDiskAndCatchesUpAfterARestart() {
        let tree = Tree(["a/one.txt"]), store = Tree()
        let file = URL(filePath: store.root + "/names.bin")
        let reports = Mutex(0)
        let keeper = IndexKeeper(rules: tree.rules, file: file) { _ in reports.withLock { $0 += 1 } }
        keeper.start()
        #expect(waitUntil { !keeper.index.search(Query("one")).isEmpty } != nil)

        tree.add("a/live.txt")
        let took = waitUntil { !keeper.index.search(Query("live")).isEmpty }
        #expect(took != nil && took! < 2)
        tree.move("a", "renamed")
        #expect(waitUntil { keeper.index.search(Query("live")).elsewhere.first?.path == tree.root + "/renamed/live.txt" } != nil)
        // What the app did itself is known at once, and said even though the number of names is the same.
        tree.move("renamed/live.txt", "renamed/other.txt")
        keeper.look(in: [tree.root + "/renamed"])
        let looked = waitUntil { !keeper.index.search(Query("other")).isEmpty && keeper.index.search(Query("live")).isEmpty }
        #expect(looked != nil)
        #expect(reports.withLock { $0 } > 1)
        keeper.stop()

        tree.add("renamed/while-closed.txt")
        tree.remove("renamed/one.txt")
        let statuses = Mutex<[IndexStatus]>([])
        let again = IndexKeeper(rules: tree.rules, file: file) { status in statuses.withLock { $0.append(status) } }
        again.start()
        #expect(waitUntil { !again.index.search(Query("while-closed")).isEmpty && again.index.search(Query("one")).isEmpty } != nil)
        // It opened the saved index rather than reading the disk.
        #expect(statuses.withLock { list in !list.contains { if case .reading = $0 { true } else { false } } })
        again.erase()
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
        #expect(again.index.count == 0)
    }

    @Test func aLongCatchUpBecomesAFreshRead() {
        let tree = Tree((0..<12).map { "f\($0)/one.txt" }), store = Tree()
        let file = URL(filePath: store.root + "/names.bin")
        let keeper = IndexKeeper(rules: tree.rules, file: file)
        keeper.start()
        #expect(waitUntil { keeper.index.count == 24 } != nil)
        keeper.stop()
        for folder in 0..<12 { tree.add("f\(folder)/later.txt") }
        let statuses = Mutex<[IndexStatus]>([])
        let again = IndexKeeper(rules: tree.rules, file: file, catchUpLimit: 5) { status in statuses.withLock { $0.append(status) } }
        again.start()
        #expect(waitUntil { again.index.count == 36 } != nil)
        #expect(statuses.withLock { $0.contains(.reading(0)) })
        again.stop()
    }

    @Test func aDamagedFileIsReadAgain() throws {
        let tree = Tree(["a/one.txt"]), store = Tree()
        let file = URL(filePath: store.root + "/names.bin")
        try Data("not an index, but long enough to look at".utf8).write(to: file)
        let keeper = IndexKeeper(rules: tree.rules, file: file)
        keeper.start()
        #expect(waitUntil { !keeper.index.search(Query("one")).isEmpty } != nil)
        keeper.stop()
    }
}
