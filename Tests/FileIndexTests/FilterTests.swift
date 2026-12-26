import Foundation
import Testing

@testable import FileIndex

@Suite struct Filters {
    private static let now = Date()

    private func index(_ tree: Tree) -> FileIndex {
        let index = FileIndex()
        index.replace(with: tree.crawl())
        return index
    }

    private func age(_ tree: Tree, _ path: String, days: Double) {
        let date = Self.now.addingTimeInterval(-days * 86_400)
        try! FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: tree.root + "/" + path)
        // A file made just now was also added just now, which counts as a change.
        var when = attrlist()
        when.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        when.commonattr = attrgroup_t(ATTR_CMN_ADDEDTIME)
        var time = timespec(tv_sec: Int(date.timeIntervalSince1970), tv_nsec: 0)
        #expect(setattrlist(tree.root + "/" + path, &when, &time, MemoryLayout<timespec>.size, 0) == 0)
    }

    private func names(_ results: SearchResults) -> [String] { (results.here + results.deeper + results.elsewhere).map(\.name) }

    @Test func keepsAnEnding() {
        let tree = Tree(["a/sunset.png", "a/sunset.jpg", "sunset.PNG", "sunset.png.txt", "b/sunset.png/", "sunpng"])
        let index = index(tree)
        #expect(Set(names(index.search(Query("sun"), filter: SearchFilter(endings: ["png"])))) == ["sunset.png", "sunset.PNG"])
        #expect(Set(names(index.search(Query("sun"), filter: SearchFilter(endings: ["png", "jpg"])))) == ["sunset.png", "sunset.PNG", "sunset.jpg"])
    }

    @Test func aFileThatIsOnlyTheEnding() {
        let tree = Tree(["p/.env", "p/prod.env", "p/.envrc", "p/environment"])
        let index = index(tree)
        #expect(Set(names(index.search(Query(""), filter: SearchFilter(endings: ["env"])))) == [".env", "prod.env"])
    }

    @Test func anEndingAloneListsTheNewestFirst() {
        let tree = Tree(["old.png", "deep/er/new.png", "deep/middle.png", "other.txt"])
        for (path, days) in [("old.png", 30.0), ("deep/er/new.png", 1), ("deep/middle.png", 10)] { age(tree, path, days: days) }
        let found = index(tree).search(Query(""), filter: SearchFilter(endings: ["png"]))
        #expect(found.elsewhere.map(\.name) == ["new.png", "middle.png", "old.png"])
        #expect(found.elsewhere.allSatisfy { $0.date != nil })
    }

    /// The best names are short ones near the top. A new file is found however long its name is.
    @Test func withNothingTypedEveryDateCounts() {
        let tree = Tree(["a/b/c/d/Screenshot of something with a long name.png"])
        for number in 0..<20_050 { close(open(tree.root + "/\(number)", O_CREAT, 0o600)) }
        let found = index(tree).search(Query(""), filter: SearchFilter(since: Self.now.addingTimeInterval(-3600)), newestFirst: true)
        #expect(found.elsewhere.count == 50)
        try! FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(600)], ofItemAtPath: tree.root + "/a/b/c/d/Screenshot of something with a long name.png")
        #expect(names(index(tree).search(Query(""), filter: SearchFilter(since: Self.now.addingTimeInterval(-3600)))).first == "Screenshot of something with a long name.png")
    }

    /// The index holds the dates, so they have to follow the disk, also through saving and folding.
    @Test func datesFollowTheDisk() throws {
        let tree = Tree(["a/old.txt", "a/older.txt", "b/x.txt"])
        for path in ["a/old.txt", "a/older.txt", "b/x.txt", "a", "b"] { age(tree, path, days: 9) }
        let index = index(tree)
        func today() -> [String] { names(index.search(Query(""), filter: SearchFilter(since: Self.now.addingTimeInterval(-3600)))).sorted() }
        #expect(today() == [])
        // Written in: only the file changes.
        try Data("x".utf8).write(to: URL(filePath: tree.root + "/a/old.txt"))
        index.refresh(folder: tree.root + "/a", rules: tree.rules, reader: FolderReader())
        #expect(today() == ["old.txt"])
        // Something new changes its folder too, which only that folder is reported for.
        tree.add("b/new.txt")
        index.refresh(folder: tree.root + "/b", rules: tree.rules, reader: FolderReader())
        #expect(today() == ["b", "new.txt", "old.txt"])
        let file = URL(filePath: tree.root).deletingLastPathComponent().appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try index.compacted(rules: tree.rules, eventID: 1)!.write(to: file)
        index.replace(with: Snapshot.open(file, rules: tree.rules))
        #expect(today() == ["b", "new.txt", "old.txt"])
        // Gone, though the index has not heard of it yet.
        tree.remove("b/new.txt")
        #expect(today() == ["b", "old.txt"])
    }

    @Test func onlyWhatChangedInTime() {
        let tree = Tree(["report new.txt", "x/report old.txt", "x/report middle.txt"])
        age(tree, "x/report old.txt", days: 20)
        age(tree, "x/report middle.txt", days: 3)
        let index = index(tree)
        func since(_ days: Double, before: Double? = nil) -> [String] {
            names(index.search(Query("report"), filter: SearchFilter(since: Self.now.addingTimeInterval(-days * 86_400), before: before.map { Self.now.addingTimeInterval(-$0 * 86_400) })))
        }
        #expect(since(1) == ["report new.txt"])
        #expect(Set(since(7)) == ["report new.txt", "report middle.txt"])
        #expect(since(7, before: 1) == ["report middle.txt"])
    }

    @Test func foldersAndPictures() {
        let index = index(Tree(["embers/a.txt", "embers.txt", "x/embers.heic", "x/embers.svg"]))
        #expect(names(index.search(Query("embers"), filter: SearchFilter(isFolder: true))) == ["embers"])
        #expect(Set(names(index.search(Query("embers"), filter: SearchFilter(isImage: true)))) == ["embers.heic", "embers.svg"])
    }

    /// The folder's name still helps, though it does not have the ending itself.
    @Test func severalWordsAcrossFolders() {
        let index = index(Tree(["embers/design/logo.png", "embers/design/logo.txt", "other/logo.png"]))
        let found = index.search(Query("embers logo"), filter: SearchFilter(endings: ["png"]))
        #expect(found.elsewhere.map(\.path).count == 1 && found.elsewhere[0].path.hasSuffix("embers/design/logo.png"))
    }

    @Test func whatIsInTheFolderComesFromTheDisk() throws {
        let tree = Tree(["node_modules/a.png", "node_modules/b.txt", "node_modules/c.png"])
        age(tree, "node_modules/a.png", days: 1)
        age(tree, "node_modules/c.png", days: 5)
        let folder = tree.root + "/node_modules"
        let found = index(tree).search(Query(""), in: folder, contents: try FolderContents.read(folder), filter: SearchFilter(endings: ["png"]))
        #expect(found.here.map(\.name) == ["a.png", "c.png"])
    }

    @Test func changesSinceTheIndexWasMade() {
        let tree = Tree(["a.png"])
        let index = index(tree)
        tree.add("later.png")
        tree.add("later.txt")
        index.refresh(folder: tree.root, rules: tree.rules, reader: FolderReader())
        #expect(Set(names(index.search(Query(""), filter: SearchFilter(endings: ["png"])))) == ["a.png", "later.png"])
    }

    @Test func usedItemsMustPassToo() {
        let tree = Tree(["sun.png", "sun.txt"])
        let used = UsageSignal(items: [tree.root + "/sun.txt": 1])
        #expect(names(index(tree).search(Query("sun"), usage: used, filter: SearchFilter(endings: ["png"]))) == ["sun.png"])
    }

    /// Only so many names are asked for their dates, and those must be the best ones.
    @Test func theBestOfVeryMany() {
        var top = Top(limit: 2000)
        for score in 0..<9000 { top.insert(score * 7 % 9000, score) }
        #expect(top.best.count == 2000 && top.best.allSatisfy { $0.score >= 7000 })
        var equal = Top(limit: 2000)
        for entry in 0..<5000 { equal.insert(3000, entry) }
        #expect(equal.best.count == 2000)
    }

    @Test func manyMatches() {
        let tree = Tree((0..<300).map { "f\($0 % 7)/item \($0).log" })
        age(tree, "f0/item 7.log", days: -1)
        let found = index(tree).search(Query(""), filter: SearchFilter(endings: ["log"]))
        #expect(found.elsewhere.count == 50 && found.elsewhere[0].name == "item 7.log")
    }

    // MARK: Dates of a folder's contents

    @Test func contentsKnowWhenTheyChanged() throws {
        let tree = Tree(["new.txt", "old.txt", "moved.txt"])
        age(tree, "old.txt", days: 40)
        // Written long ago, and put here now.
        try FileManager.default.setAttributes([.modificationDate: Self.now.addingTimeInterval(-90 * 86_400)], ofItemAtPath: tree.root + "/moved.txt")
        let items = Dictionary(uniqueKeysWithValues: try FolderContents.read(tree.root).items.map { ($0.name, $0) })
        #expect(abs(items["old.txt"]!.changed!.timeIntervalSince(Self.now) + 40 * 86_400) < 5)
        #expect(abs(items["new.txt"]!.changed!.timeIntervalSince(Self.now)) < 60 && abs(items["moved.txt"]!.changed!.timeIntervalSince(Self.now)) < 60)
        #expect(items["moved.txt"]!.added != nil)
    }

    @Test func equalMatchesByDateWhereTheNewestComeFirst() throws {
        let tree = Tree(["report a.txt", "report much longer b.txt", "my report.txt"])
        age(tree, "report a.txt", days: 9)
        age(tree, "report much longer b.txt", days: 2)
        age(tree, "my report.txt", days: 0)
        let contents = try FolderContents.read(tree.root)
        let found = index(tree).search(Query("report"), in: tree.root, contents: contents, newestFirst: true)
        #expect(found.here.map(\.name) == ["report much longer b.txt", "report a.txt", "my report.txt"])
    }
}

struct HoldingTests {
    @Test func foldersThatHoldAName() throws {
        let tree = Tree(["work/a/.git/HEAD", "work/b/x.txt", ".dots/.git/HEAD", "work/node_modules/c/.git/HEAD"])
        let index = FileIndex()
        index.replace(with: tree.crawl())
        #expect(index.folders(holding: ".git").map { ($0 as NSString).lastPathComponent } == ["a"])
    }
}
