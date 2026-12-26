import Foundation
import Testing

@testable import FileIndex

private func index(_ tree: Tree) -> FileIndex {
    let index = FileIndex()
    index.replace(with: tree.crawl())
    return index
}

extension SearchResults {
    var names: [String] { groups.flatMap { $0.hits.map(\.name) } }
}

@Suite struct SearchTests {
    @Test(arguments: [
        ("read", "read", MatchKind.exact), ("read", "Read.md", .exact), ("read", "README.md", .prefix), ("read", "please-read.txt", .wordStart),
        ("read", "quickRead.swift", .wordStart), ("read", "thread.c", .inside), ("ir", "invoice-report.pdf", .initials), ("ir", "invoiceReport", .initials),
        ("resume", "Résumé.pdf", .exact), ("resume", "Re\u{301}sume\u{301}.pdf", .exact), ("résumé", "resume.pdf", .exact), ("pdf", "a.pdf", .wordStart),
        ("my file", "My File.txt", .exact), ("file my", "My File.txt", .prefix), ("LICENSE", "license", .exact),
    ]) func kinds(text: String, name: String, kind: MatchKind) {
        #expect(Query(text).match(name) == kind)
    }

    @Test(arguments: [("read", "raed"), ("ir", "invoice-paper-report"), ("a b", "a"), ("", "a"), ("  ", "a"), ("long text", "long")])
    func noMatch(text: String, name: String) { #expect(Query(text).match(name) == nil) }

    @Test func betterKindsComeFirst() {
        let tree = Tree(["a/thread.c", "a/please-read.txt", "a/README.md", "a/read", "a/r-e-a-d.txt"])
        #expect(index(tree).search(Query("read")).names == ["read", "README.md", "please-read.txt", "r-e-a-d.txt", "thread.c"])
    }

    @Test func shallowThenShortThenFolders() {
        let tree = Tree(["x/y/z/Projects/k", "Projects/k", "x/projects-old/k", "x/projects.md"])
        #expect(index(tree).search(Query("projects")).elsewhere.map { String($0.path.dropFirst(tree.root.count + 1)) }
            == ["Projects", "x/projects.md", "x/y/z/Projects", "x/projects-old"])
    }

    @Test func swappedLettersOnlyWhenNothingElseMatches() {
        let tree = Tree(["project.txt", "other.txt"])
        #expect(index(tree).search(Query("proejct")).names == ["project.txt"])
        #expect(index(tree).search(Query("proejct")).elsewhere[0].kind == .swapped)
        tree.add("proejct.txt")
        #expect(index(tree).search(Query("proejct")).names == ["proejct.txt"])
    }

    @Test func foldersHelpTheirContentsMatch() {
        let tree = Tree(["Embers/docs/design.md", "Lanterns/design.md", "Embers/readme.md", "members/design.md"])
        #expect(index(tree).search(Query("embers design")).elsewhere.map(\.path) == [tree.root + "/Embers/docs/design.md"])
        #expect(index(tree).search(Query("design embers")).elsewhere.map(\.path) == [tree.root + "/Embers/docs/design.md"])
        #expect(index(tree).search(Query("embers nothing")).isEmpty)
    }

    @Test func dotFilesNeedADot() {
        let tree = Tree([".env", "environment.md", ".envrc"])
        #expect(index(tree).search(Query("env")).names == ["environment.md"])
        #expect(index(tree).search(Query(".env")).names == [".env", ".envrc"])
    }

    @Test func groupsAreNearestFirstUnlessWeak() {
        let tree = Tree(["Embers/readme.md", "Embers/docs/read.txt", "Lanterns/read.txt", "Embers/thread.c", "bread.txt", "Embers/docs/spread.txt"])
        let index = index(tree)
        let near = index.search(Query("read"), in: tree.root + "/Embers")
        #expect(near.here.map(\.name) == ["readme.md", "thread.c"])
        #expect(near.deeper.map(\.name) == ["read.txt", "spread.txt"])
        #expect(near.elsewhere.map(\.name) == ["read.txt", "bread.txt"])
        #expect(near.groups.map(\.group) == [.here, .deeper, .elsewhere])

        tree.remove("Embers/readme.md")
        tree.remove("Embers/docs/read.txt")
        #expect(self.index(tree).search(Query("read"), in: tree.root + "/Embers").groups.map(\.group) == [.elsewhere, .here, .deeper])
    }

    private func index(_ tree: Tree) -> FileIndex {
        let index = FileIndex()
        index.replace(with: tree.crawl())
        return index
    }

    @Test func useLiftsButNeverBeatsABetterName() {
        let tree = Tree(["a/report-1.txt", "a/report-2.txt", "a/thread.c", "a/readme.md"])
        let index = index(tree)
        let used = UsageSignal(items: [tree.root + "/a/report-2.txt": 1, tree.root + "/a/thread.c": 1])
        #expect(index.search(Query("report"), usage: used).names == ["report-2.txt", "report-1.txt"])
        #expect(index.search(Query("read"), usage: used).names == ["readme.md", "thread.c"])
        #expect(index.search(Query("read"), usage: UsageSignal(picked: tree.root + "/a/thread.c")).names == ["thread.c", "readme.md"])
        // Learned for this text, but the text is not in the name.
        #expect(index.search(Query("read"), usage: UsageSignal(picked: tree.root + "/a/report-1.txt")).names == ["readme.md", "thread.c"])
    }

    @Test func usedItemsThatAreGoneAreLeftOut() {
        let tree = Tree(["a/report.txt"])
        #expect(index(tree).search(Query("report"), usage: UsageSignal(items: [tree.root + "/a/report-gone.txt": 1])).names == ["report.txt"])
    }

    @Test func limitKeepsTheBest() {
        let tree = Tree((0..<300).map { "many/item \($0) notes.txt" } + ["notes.txt"])
        let found = index(tree).search(Query("notes"), limit: 20)
        #expect(found.elsewhere.count == 20)
        #expect(found.elsewhere[0].name == "notes.txt")
    }

    /// The engine against a plain loop over every path.
    @Test func agreesWithBruteForce() {
        var random = SystemRandomNumberGenerator()
        let syllables = ["pro", "ject", "Read", "me", "ab", "É", "x", "Note", "s", "in", "voice", ".", "-", "_", " ", "7"]
        func name() -> String {
            let text = (0..<Int.random(in: 1...5, using: &random)).map { _ in syllables.randomElement(using: &random)! }.joined()
            return text.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).isEmpty ? "plain" : "f" + text
        }
        var listings: [Listing?] = [Listing()]
        var paths: [(path: String, name: String)] = []
        for folder in 0..<50 {
            var listing = Listing()
            for item in Set((0..<100).map { _ in name() }) {
                listing.items.append(.init(start: UInt32(listing.names.count), length: UInt16(item.utf8.count), flags: 0, child: Listing.none))
                listing.names.append(contentsOf: item.utf8)
                paths.append(("/nowhere/me/d\(folder)/" + item, item))
            }
            let title = "d\(folder)"
            listings[0]!.items.append(.init(
                start: UInt32(listings[0]!.names.count), length: UInt16(title.utf8.count), flags: ItemFlags.folder.rawValue, child: UInt32(listings.count)))
            listings[0]!.names.append(contentsOf: title.utf8)
            listings.append(listing)
        }
        let index = FileIndex()
        index.replace(with: SnapshotBuilder.build(listings, rules: IndexRules(home: "/nowhere/me"), eventID: 0))
        for text in ["pro", "read", "e", "ject", "note s", "in voice", "s7", "invoice", "readme", "x-"] {
            let query = Query(text)
            let expected = Set(paths.filter { query.match($0.name) != nil }.map(\.path))
            let found = index.search(query, limit: 10_000).elsewhere
            #expect(Set(found.map(\.path)) == expected, "\(text)")
            #expect(found.allSatisfy { query.match($0.name) == $0.kind }, "\(text)")
        }
    }
}
