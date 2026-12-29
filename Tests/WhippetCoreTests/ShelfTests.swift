import FileIndex
import Foundation
import Testing

@testable import WhippetCore

private func item(_ path: String, isFolder: Bool = false) -> Shelf.Item { Shelf.Item(path: path, isFolder: isFolder) }

private func shelf(_ paths: String...) -> Shelf {
    var shelf = Shelf()
    _ = shelf.add(paths.map { item($0) })
    return shelf
}

private func paths(_ shelf: Shelf) -> [String] { shelf.items.map(\.path) }

@Suite struct ShelfTests {
    @Test func keepsTheOrderAndEachOnce() {
        var shelf = shelf("/b", "/a")
        let added = shelf.add([item("/c"), item("/a"), item("/c")])
        #expect(paths(shelf) == ["/b", "/a", "/c"])
        #expect(added == .init(paths: ["/c"], already: 1, left: 0))
        #expect(shelf.holds(["/a", "/c"]))
        #expect(!shelf.holds(["/a", "/d"]))
        #expect(!shelf.holds([]))
    }

    @Test func holdsNoMoreThanItsLimit() {
        var full = Shelf()
        let added = full.add((1...503).map { item("/\($0)") })
        #expect(full.items.count == Shelf.limit)
        #expect(added.left == 3)
        #expect(full.words(added, of: "503 items").detail == "no room for 3")
        let more = full.add([item("/more")])
        #expect(more.left == 1 && more.paths.isEmpty)
        #expect(full.words(more, of: "more").text == "The shelf holds 500. Nothing was added.")
    }

    @Test func takenOffComesBackToItsPlace() {
        var shelf = shelf("/a", "/b", "/c", "/d")
        let memory = shelf.take(["/b", "/d"])
        #expect(paths(shelf) == ["/a", "/c"])
        #expect(shelf.words(taken: memory).text == "Took 2 off the shelf.")
        shelf.restore(memory)
        #expect(paths(shelf) == ["/a", "/b", "/c", "/d"])
        shelf.restore(memory)
        #expect(paths(shelf) == ["/a", "/b", "/c", "/d"])
    }

    @Test func leavingTakesWhatIsInsideToo() {
        var shelf = shelf("/x/folder/file", "/x/folder", "/x/folder2", "/x/other")
        let memory = shelf.leave(["/x/folder"])
        #expect(paths(shelf) == ["/x/folder2", "/x/other"])
        #expect(memory.only(["/x/folder/file"]).paths == ["/x/folder/file"])
        shelf.restore(memory)
        #expect(paths(shelf) == ["/x/folder/file", "/x/folder", "/x/folder2", "/x/other"])
        // Only what is named, when it is taken off by hand.
        var other = shelf
        other.take(["/x/folder"])
        #expect(paths(other) == ["/x/folder/file", "/x/folder2", "/x/other"])
    }

    @Test func followsRenamesAndMovesThroughWhatIsKept() {
        var usage = Usage(home: "/h")
        usage.shelf = shelf("/h/a/one", "/h/a", "/h/b")
        usage.moved(from: "/h/a", to: "/h/z")
        #expect(paths(usage.shelf) == ["/h/z/one", "/h/z", "/h/b"])
        // Onto the name of one that had gone.
        usage.moved(from: "/h/b", to: "/h/z")
        #expect(paths(usage.shelf) == ["/h/z/one", "/h/z"])
        let memory = usage.forget("/h/z")
        #expect(usage.shelf.isEmpty)
        usage.remember(memory)
        #expect(paths(usage.shelf) == ["/h/z/one", "/h/z"])
    }

    @Test func isKeptWithTheRestAndReadFromWhatHadNone() throws {
        var usage = Usage(home: "/h")
        let old = try JSONEncoder().encode(usage)
        #expect(try JSONDecoder().decode(Usage.self, from: old).shelf.isEmpty)
        usage.shelf = shelf("/h/a")
        #expect(try JSONDecoder().decode(Usage.self, from: JSONEncoder().encode(usage)).shelf == usage.shelf)
    }

    @Test func looksAtWhatIsThereGoneOrOnADiskThatIsNot() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "shelf-\(UUID().uuidString)").path(percentEncoded: false)
        try FileManager.default.createDirectory(atPath: folder + "/sub", withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        if case .there(let isFolder, _) = Shelf.look(at: folder + "/sub", home: folder, hasAccess: true) { #expect(isFolder) } else { Issue.record("not there") }
        #expect(Shelf.look(at: folder + "/none", home: folder, hasAccess: true) == .gone)
        #expect(Shelf.look(at: "/Volumes/No such disk \(UUID().uuidString)/a", home: folder, hasAccess: true) == .noDisk)
        #expect(Shelf.look(at: folder + "/Documents/a", home: folder, hasAccess: false) == .closed)
        #expect(Shelf.disk(of: "/Volumes/Drive/a/b") == "/Volumes/Drive")
        #expect(Shelf.disk(of: "/Users/me/a") == "")
    }

    @Test func listsThemInOrderWithWhatIsMissing() {
        let builder = ListBuilder(home: "/h", rules: IndexRules(home: "/h"))
        let shelf = shelf("/h/Documents/b.txt", "/h/a.txt", "/Volumes/Drive/c.txt")
        let states: [String: Shelf.State] = ["/h/Documents/b.txt": .there(isFolder: false, changed: .distantPast), "/h/a.txt": .gone]
        let list = builder.shelf(shelf, states: states, typed: "")
        #expect(list.rows.map(\.name) == ["b.txt", "a.txt", "c.txt"])
        #expect(list.rows.map(\.detail) == ["~/Documents", "~", "/Volumes/Drive"])
        #expect(list.rows.map(\.exists) == [true, false, false])
        #expect(list.rows.filter { !$0.takesOff }.isEmpty)
        #expect(list.rows[1].kind == .lost("No longer there"))
        #expect(builder.shelf(shelf, states: states, typed: "a.tx").rows.map(\.name) == ["a.txt"])
        #expect(builder.shelf(shelf, states: states, typed: "zzz").empty?.title == "Nothing on the shelf is named \u{201C}zzz\u{201D}")
        #expect(builder.shelf(Shelf(), states: [:], typed: "").empty?.title == "Nothing on the shelf")
    }

    @Test func saysWhatHappened() {
        var shelf = Shelf()
        var added = shelf.add([item("/a/one.txt")])
        #expect(shelf.words(added, of: "one.txt") == ("Put one.txt on the shelf.", nil))
        added = shelf.add([item("/a/one.txt")])
        #expect(shelf.words(added, of: "one.txt").text == "one.txt is on the shelf already.")
        added = shelf.add([item("/b"), item("/c")])
        #expect(shelf.words(added, of: "2 items") == ("Put 2 on the shelf.", "3 on it"))
        let memory = shelf.take(["/b"])
        #expect(shelf.words(taken: memory) == ("Took b off the shelf.", "2 on it"))
    }

    @Test func theActionsOfferItOnAndOff() {
        let row = LauncherRow(path: "/a", name: "a", isFolder: false)
        func actions(_ shelved: Bool?) -> [ItemAction] { ItemAction.available(for: row, commands: [], isPinned: false, canChange: true, shelved: shelved) }
        #expect(actions(false).contains(.shelve(true)))
        #expect(actions(true).contains(.shelve(false)))
        #expect(!actions(nil).contains { if case .shelve = $0 { true } else { false } })
        #expect(ItemAction.available(forSeveral: [row, row], commands: [], canChange: true, shelved: false).contains(.shelve(true)))
        #expect(ItemAction.shelfHere(isCopy: false, what: "the 3", folder: nil).title == "Move the 3 from the shelf here")
        #expect(ItemAction.shelfHere(isCopy: true, what: "a.txt", folder: "Embers").title == "Copy a.txt from the shelf to Embers")
        #expect(ItemAction.takeOff("a").title != ItemAction.trash.title)
    }

    /// Puts on, takes off, renames, moves, trashes and undoes at random, as the panel does. No file is ever lost, and the
    /// shelf always says where the same files are.
    @Test func atRandomNothingIsLostAndTheShelfMatchesTheDisk() throws {
        let files = FileManager.default
        let top = files.temporaryDirectory.appending(path: "shelf-random-\(UUID().uuidString)").resolvingSymlinksInPath().path(percentEncoded: false)
        defer { try? files.removeItem(atPath: top) }
        var generator = SystemRandomNumberGenerator()
        for round in 0..<12 {
            let root = top + "/\(round)", bin = root + "/bin"
            try files.createDirectory(atPath: bin, withIntermediateDirectories: true)
            var written: [String] = []
            for folder in ["a", "b", "c", "a/deep"] {
                try files.createDirectory(atPath: "\(root)/files/\(folder)", withIntermediateDirectories: true)
                for name in ["one", "two", "three"] where Bool.random() || name == "one" {
                    written.append("\(folder) \(name)")
                    try written.last!.write(toFile: "\(root)/files/\(folder)/\(name)", atomically: false, encoding: .utf8)
                }
            }
            func everything() -> [String] { (files.subpaths(atPath: root + "/files") ?? []).map { "\(root)/files/\($0)" }.sorted() }
            func inode(_ path: String) -> UInt64 { FileWork.identity(path)?.number ?? 0 }
            let trash: @Sendable (String) throws -> String = { path in
                let place = bin + "/" + UUID().uuidString
                try FileManager.default.moveItem(atPath: path, toPath: place)
                return place
            }
            var usage = Usage(home: root)
            // Which files are meant to be on it, whatever they are called.
            var meant: Set<UInt64> = []
            for step in 0..<60 {
                let all = everything()
                guard let one = all.randomElement(), let other = all.randomElement() else { break }
                let some = [one, other]
                let folders = all.filter { var folder: ObjCBool = false; return files.fileExists(atPath: $0, isDirectory: &folder) && folder.boolValue } + [root + "/files"]
                let into = folders.randomElement()!
                let what = Int.random(in: 0..<6, using: &generator)
                func on() -> Set<UInt64> { Set(usage.shelf.items.map { inode($0.path) }) }
                switch what {
                case 0:
                    var shelf = usage.shelf
                    _ = shelf.add(some.map { item($0) })
                    usage.shelf = shelf
                    meant.formUnion(some.map(inode))
                case 1:
                    let before = usage.shelf
                    let memory = usage.shelf.take([one])
                    meant.remove(inode(one))
                    if Bool.random() {
                        usage.shelf.restore(memory)
                        #expect(usage.shelf == before)
                        meant = on()
                    }
                case 2:
                    guard let done = try? FileWork.rename(one, to: "n\(step)") else { continue }
                    usage.moved(from: done.from, to: done.to)
                    if Bool.random() {
                        for back in FileWork.undo([done], trash: trash).done { usage.moved(from: back.from, to: back.to) }
                    }
                case 3:
                    // Moved from the shelf leaves it; moved any other way stays on it.
                    let isFromShelf = Bool.random()
                    let chosen = isFromShelf ? usage.shelf.items.map(\.path) : some
                    let result = FileWork.move(chosen, into: into, trash: trash, progress: { _, _ in }, isStopped: { false })
                    let left = isFromShelf ? usage.shelf.leave(result.done.map(\.from)) : Shelf.Memory()
                    for done in result.done { usage.moved(from: done.from, to: done.to) }
                    let was = meant
                    meant = on()
                    #expect(meant.isSubset(of: was))
                    if !isFromShelf { #expect(meant == was) }
                    if Bool.random() {
                        let back = FileWork.undo(result.done, trash: trash)
                        for done in back.done { usage.moved(from: done.from, to: done.to) }
                        usage.shelf.restore(left.only(back.done.map(\.to)))
                        if back.refused.isEmpty { #expect(on() == was) }
                        meant = on()
                    }
                case 4:
                    let was = meant
                    let result = FileWork.trash(some, trash: trash)
                    #expect(result.refused.isEmpty)
                    let memories = result.done.map { usage.forget($0.from) }
                    meant = on()
                    if Bool.random() {
                        let back = FileWork.putBack(result.done)
                        #expect(back.refused.isEmpty)
                        for memory in memories.reversed() { usage.remember(memory) }
                        #expect(on() == was)
                        meant = was
                    }
                default:
                    let result = FileWork.copy(usage.shelf.items.map(\.path), into: into, progress: { _, _ in }, isStopped: { false })
                    #expect(on() == meant)
                    // Copies are taken away again, so that the count of what was written stays true.
                    for done in result.done { try files.removeItem(atPath: done.to) }
                }
                #expect(usage.shelf.items.allSatisfy { files.fileExists(atPath: $0.path) })
                #expect(on() == meant)
                #expect(Set(usage.shelf.items.map(\.path)).count == usage.shelf.items.count)
            }
            let found = [root + "/files", bin].flatMap { folder in
                (files.subpaths(atPath: folder) ?? []).compactMap { try? String(contentsOfFile: "\(folder)/\($0)", encoding: .utf8) }
            }
            #expect(found.sorted() == written.sorted())
        }
    }
}
