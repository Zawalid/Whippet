import Foundation
import Synchronization
import Testing

@testable import WhippetCore

/// A folder of made-up files, gone with the test. Its `trash` stands in for the real one.
private final class Place: Sendable {
    let root: String

    init(_ files: [String: String] = [:], in folder: String = NSTemporaryDirectory()) {
        let path = folder + (folder.hasSuffix("/") ? "" : "/") + "whippet-work-" + UUID().uuidString
        try! FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        root = realpath(path, nil).map { String(cString: $0) }!
        for (name, text) in files { put(name, text) }
    }

    /// As macOS does with Documents, Downloads and Pictures.
    func forbidRemoving(_ name: String) { chmod("+a", "group:everyone deny delete", self[name]) }

    func rules(_ name: String) -> Bool {
        guard let list = acl_get_link_np(self[name], ACL_TYPE_EXTENDED) else { return false }
        acl_free(UnsafeMutableRawPointer(list))
        return true
    }

    private func chmod(_ arguments: String...) {
        let run = Process()
        (run.executableURL, run.arguments, run.standardError) = (URL(filePath: "/bin/chmod"), arguments, FileHandle.nullDevice)
        try! run.run()
        run.waitUntilExit()
    }

    deinit {
        chmod("-RN", root)
        _ = try? FileManager.default.subpathsOfDirectory(atPath: root).map { lchflags(root + "/" + $0, 0) }
        try? FileManager.default.removeItem(atPath: root)
    }

    subscript(_ name: String) -> String { root + "/" + name }

    func put(_ name: String, _ text: String) {
        try! FileManager.default.createDirectory(atPath: (self[name] as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! text.write(toFile: self[name], atomically: false, encoding: .utf8)
    }

    func text(_ name: String) -> String? { try? String(contentsOfFile: self[name], encoding: .utf8) }
    /// Everything there is, hidden files too.
    var all: [String] { try! FileManager.default.subpathsOfDirectory(atPath: root).sorted() }

    func trash(_ path: String) throws -> String {
        let folder = self[".Trash"]
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let target = folder + "/" + (path as NSString).lastPathComponent
        try FileManager.default.moveItem(atPath: path, toPath: target)
        return target
    }
}

private func noTrash(_ path: String) throws -> String { throw CocoaError(.featureUnsupported) }

private func move(_ paths: [String], into folder: String, trash: @escaping @Sendable (String) throws -> String = noTrash, isStopped: @Sendable () -> Bool = { false }) -> FileWork.Result {
    FileWork.move(paths, into: folder, trash: trash, progress: { _, _ in }, isStopped: isStopped)
}

private func copy(_ paths: [String], into folder: String, isStopped: @Sendable () -> Bool = { false }) -> FileWork.Result {
    FileWork.copy(paths, into: folder, progress: { _, _ in }, isStopped: isStopped)
}

@Suite struct Renaming {
    @Test func changesTheName() throws {
        let place = Place(["a.txt": "one"])
        let done = try FileWork.rename(place["a.txt"], to: "b.md")
        #expect(place.all == ["b.md"] && place.text("b.md") == "one" && done.to == place["b.md"] && done.from == place["a.txt"])
    }

    @Test func aTakenNameIsRefused() {
        let place = Place(["a.txt": "one", "b.txt": "two"])
        #expect(throws: FileWork.Problem.taken) { try FileWork.rename(place["a.txt"], to: "b.txt") }
        #expect(place.text("a.txt") == "one" && place.text("b.txt") == "two")
        // The disk takes these for the same name.
        #expect(throws: FileWork.Problem.taken) { try FileWork.rename(place["a.txt"], to: "B.TXT") }
        #expect(place.all == ["a.txt", "b.txt"])
    }

    @Test func aHardLinkIsNotTheSameName() throws {
        let place = Place(["a.txt": "one"])
        try FileManager.default.linkItem(atPath: place["a.txt"], toPath: place["b.txt"])
        #expect(throws: FileWork.Problem.taken) { try FileWork.rename(place["a.txt"], to: "b.txt") }
        #expect(place.all == ["a.txt", "b.txt"])
    }

    @Test func onlyTheCase() throws {
        let place = Place(["readme": "one", "folder/x": "two"])
        _ = try FileWork.rename(place["readme"], to: "README")
        _ = try FileWork.rename(place["folder"], to: "Folder")
        #expect(place.all == ["Folder", "Folder/x", "README"] && place.text("README") == "one")
    }

    @Test(arguments: ["", ".", "..", "a/b", "/", "a\0b"])
    func badNames(_ name: String) {
        let place = Place(["a.txt": "one"])
        #expect(throws: FileWork.Problem.badName) { try FileWork.rename(place["a.txt"], to: name) }
        #expect(place.all == ["a.txt"])
    }

    @Test func otherRefusals() {
        let place = Place(["a.txt": "one"])
        #expect(throws: FileWork.Problem.nameTooLong) { try FileWork.rename(place["a.txt"], to: String(repeating: "é", count: 300)) }
        #expect(throws: FileWork.Problem.gone) { try FileWork.rename(place["none"], to: "b") }
        chmod(place.root, 0o500)
        defer { chmod(place.root, 0o700) }
        #expect(throws: FileWork.Problem.notAllowed) { try FileWork.rename(place["a.txt"], to: "b") }
    }

    @Test func aLinkItself() throws {
        let place = Place(["real/x": "one"])
        try FileManager.default.createSymbolicLink(atPath: place["link"], withDestinationPath: "real")
        _ = try FileWork.rename(place["link"], to: "other")
        #expect(place.all == ["other", "real", "real/x"] && readlink(place["other"]) == "real")
    }

    private func readlink(_ path: String) -> String? { try? FileManager.default.destinationOfSymbolicLink(atPath: path) }
}

@Suite struct Moving {
    @Test func oneRefusedDoesNotStopTheOthers() {
        let place = Place(["a": "1", "b": "2", "c": "3", "into/b": "kept"])
        let result = move([place["a"], place["b"], place["none"], place["c"]], into: place["into"])
        #expect(result.done.map(\.to) == [place["into/a"], place["into/c"]])
        #expect(result.refused.map(\.path) == [place["b"], place["none"]] && result.refused.map(\.problem) == [.taken, .gone])
        #expect(place.text("into/b") == "kept" && place.text("b") == "2" && place.all == ["b", "into", "into/a", "into/b", "into/c"])
    }

    @Test func notIntoItself() throws {
        let place = Place(["a/b/c": "1"])
        #expect(move([place["a"]], into: place["a"]).refused.map(\.problem) == [.insideItself])
        #expect(move([place["a"]], into: place["a/b"]).refused.map(\.problem) == [.insideItself])
        // Reached by another way.
        try FileManager.default.createSymbolicLink(atPath: place["link"], withDestinationPath: place["a/b"])
        #expect(move([place["a"]], into: place["link"]).refused.map(\.problem) == [.insideItself])
        #expect(copy([place["a"]], into: place["a/b"]).refused.map(\.problem) == [.insideItself])
        #expect(place.all == ["a", "a/b", "a/b/c", "link"])
    }

    @Test func whereItAlreadyIs() {
        let place = Place(["a": "1"])
        #expect(move([place["a"]], into: place.root).refused.map(\.problem) == [.taken])
        #expect(copy([place["a"]], into: place.root).refused.map(\.problem) == [.taken])
        #expect(place.all == ["a"])
    }

    @Test func insideAnotherOneIsDoneWithIt() {
        let place = Place(["a/b": "1", "ab": "2", "into/x": ""])
        #expect(FileWork.outermost([place["a/b"], place["a"], place["ab"], place["a"]]) == [place["a"], place["ab"]])
        #expect(FileWork.outermost(["/", "/a"]) == ["/"])
        let result = move([place["a/b"], place["a"], place["ab"]], into: place["into"])
        #expect(result.refused.isEmpty && place.all == ["into", "into/a", "into/a/b", "into/ab", "into/x"])
    }

    @Test func linksAreMovedAndNotFollowed() throws {
        let place = Place(["real/x": "1", "into/y": ""])
        try FileManager.default.createSymbolicLink(atPath: place["link"], withDestinationPath: place["real"])
        try FileManager.default.createSymbolicLink(atPath: place["broken"], withDestinationPath: "nowhere")
        #expect(move([place["link"], place["broken"]], into: place["into"]).refused.isEmpty)
        #expect(copy([place["into/link"], place["into/broken"]], into: place.root).refused.isEmpty)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: place["link"]) == place["real"])
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: place["broken"]) == "nowhere" && place.text("real/x") == "1")
    }

    @Test func aFolderThatIsGoneOrAFile() {
        let place = Place(["a": "1", "b": "2"])
        #expect(move([place["a"]], into: place["none"]).refused.map(\.problem) == [.folderGone])
        #expect(move([place["a"]], into: place["b"]).refused.map(\.problem) == [.folderGone])
        #expect(copy([place["a"]], into: place["none"]).refused.map(\.problem) == [.folderGone])
        #expect(place.all == ["a", "b"] && place.text("b") == "2")
    }
}

@Suite struct Copying {
    @Test func everythingInAFolder() throws {
        let place = Place(["a/b/c.txt": "1", "a/.hidden": "2", "into/x": ""])
        try FileManager.default.createDirectory(atPath: place["a/empty"], withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000_000), .posixPermissions: 0o640], ofItemAtPath: place["a/b/c.txt"])
        setxattr(place["a/b/c.txt"], "com.example.tag", "red", 3, 0, 0)
        let result = copy([place["a"]], into: place["into"])
        #expect(result.refused.isEmpty && result.done.map(\.to) == [place["into/a"]])
        #expect(place.all.filter { $0.hasPrefix("into") } == ["into", "into/a", "into/a/.hidden", "into/a/b", "into/a/b/c.txt", "into/a/empty", "into/x"])
        #expect(place.text("into/a/b/c.txt") == "1" && place.text("a/b/c.txt") == "1")
        let facts = try FileManager.default.attributesOfItem(atPath: place["into/a/b/c.txt"])
        #expect(facts[.modificationDate] as? Date == Date(timeIntervalSince1970: 1_000_000_000) && facts[.posixPermissions] as? Int == 0o640)
        #expect(getxattr(place["into/a/b/c.txt"], "com.example.tag", nil, 0, 0, 0) == 3)
    }

    @Test func theCopyIsItsOwn() {
        let place = Place(["a.txt": "1", "into/x": ""])
        _ = copy([place["a.txt"]], into: place["into"])
        place.put("into/a.txt", "changed")
        #expect(place.text("a.txt") == "1")
    }

    @Test func aLockedFile() throws {
        let place = Place(["a.txt": "1", "folder/b.txt": "2", "into/x": ""])
        chflags(place["a.txt"], UInt32(UF_IMMUTABLE))
        chflags(place["folder/b.txt"], UInt32(UF_IMMUTABLE))
        #expect(copy([place["a.txt"], place["folder"]], into: place["into"]).refused.isEmpty)
        #expect(place.text("into/a.txt") == "1" && place.text("into/folder/b.txt") == "2")
        #expect(move([place["a.txt"]], into: place["folder"]).refused.map(\.problem) == [.notAllowed])
        #expect(place.text("a.txt") == "1")
    }

    @Test func aStoppedCopyLeavesNothing() {
        let place = Place(["into/x": ""])
        for number in 0..<30 { place.put("a/\(number)", String(repeating: "x", count: 10_000)) }
        chflags(place["a/3"], UInt32(UF_IMMUTABLE))
        let before = place.all
        let asked = Mutex(0)
        let result = copy([place["a"], place["a/3"]], into: place["into"], isStopped: { asked.withLock { (count: inout Int) -> Bool in count += 1; return count > 12 } })
        #expect(result.done.isEmpty && result.refused.map(\.problem) == [.stopped] && place.all == before)
    }

    @Test func whatCannotBeCopied() {
        let place = Place(["a/x": "1", "into/x": ""])
        mkfifo(place["a/pipe"], 0o600)
        let before = place.all
        guard case .other? = copy([place["a"]], into: place["into"]).refused.first?.problem else { Issue.record(); return }
        #expect(place.all == before)
    }

    @Test func aFileThatMayNotBeRead() {
        let place = Place(["a/x": "1", "a/y": "2", "into/x": ""])
        chmod(place["a/y"], 0)
        defer { chmod(place["a/y"], 0o600) }
        let before = place.all
        #expect(copy([place["a"]], into: place["into"]).refused.map(\.problem) == [.notAllowed])
        #expect(place.all == before)
    }

    @Test func saysHowFar() {
        let place = Place(["into/x": ""])
        for number in 0..<5 { place.put("a/\(number)", String(repeating: "x", count: 1000)) }
        let seen = Mutex<[(Int64, Int64)]>([])
        _ = FileWork.copy([place["a"]], into: place["into"], progress: { done, all in seen.withLock { $0.append((done, all)) } }, isStopped: { false })
        let steps = seen.withLock { $0 }
        #expect(steps.last.map { $0.0 == 5000 && $0.1 == 5000 } == true && zip(steps, steps.dropFirst()).allSatisfy { $0.0 <= $1.0 })
    }
}

@Suite struct Undoing {
    @Test func aRenameAndAMove() throws {
        let place = Place(["a.txt": "1", "b.txt": "2", "into/x": ""])
        let before = place.all
        let renamed = try FileWork.rename(place["a.txt"], to: "A.TXT")
        #expect(FileWork.undo([renamed], trash: noTrash).refused.isEmpty && place.all == before)
        let moved = move([place["a.txt"], place["b.txt"]], into: place["into"])
        #expect(FileWork.undo(moved.done, trash: noTrash).refused.isEmpty && place.all == before)
    }

    @Test func refusedWhenThePlaceIsTaken() throws {
        let place = Place(["a.txt": "1"])
        let done = try FileWork.rename(place["a.txt"], to: "b.txt")
        place.put("a.txt", "new")
        let result = FileWork.undo([done], trash: noTrash)
        #expect(result.refused.map(\.problem) == [.taken] && result.refused.map(\.path) == [place["b.txt"]])
        #expect(place.text("a.txt") == "new" && place.text("b.txt") == "1")
    }

    @Test func refusedWhenItIsAnotherFile() throws {
        let place = Place(["a.txt": "1"])
        let done = try FileWork.rename(place["a.txt"], to: "b.txt")
        try FileManager.default.moveItem(atPath: place["b.txt"], toPath: place["c.txt"])
        #expect(FileWork.undo([done], trash: noTrash).refused.map(\.problem) == [.gone])
        place.put("b.txt", "another")
        #expect(FileWork.undo([done], trash: noTrash).refused.map(\.problem) == [.changed])
        #expect(place.all == ["b.txt", "c.txt"] && place.text("b.txt") == "another")
    }

    @Test func refusedWhenItsFolderIsGone() throws {
        let place = Place(["from/a": "1", "into/x": ""])
        let moved = move([place["from/a"]], into: place["into"])
        try FileManager.default.removeItem(atPath: place["from"])
        #expect(FileWork.undo(moved.done, trash: noTrash).refused.map(\.problem) == [.folderGone])
        #expect(place.text("into/a") == "1")
    }
}

/// Another disk: a small image made for the test. Two kinds, since only one can refuse to overwrite by itself.
@Suite(.serialized) struct AnotherDisk {
    private final class Disk {
        let path: String
        private let image: String

        init(_ system: String) throws {
            let name = "whippet-disk-" + UUID().uuidString
            image = NSTemporaryDirectory() + name + ".dmg"
            path = NSTemporaryDirectory() + name
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            try Self.run(["create", "-size", "12m", "-fs", system, "-volname", "Whippet", image])
            try Self.run(["attach", image, "-nobrowse", "-noautoopen", "-mountpoint", path])
        }

        deinit {
            try? Self.run(["detach", path, "-force"])
            for path in [image, path] { try? FileManager.default.removeItem(atPath: path) }
        }

        private static func run(_ arguments: [String]) throws {
            let process = Process()
            process.executableURL = URL(filePath: "/usr/bin/hdiutil")
            process.arguments = arguments
            (process.standardOutput, process.standardError) = (Pipe(), Pipe())
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 { throw CocoaError(.fileWriteUnknown) }
        }
    }

    @Test(arguments: ["APFS", "ExFAT"])
    func movesByCopying(_ system: String) throws {
        let disk = try Disk(system)
        let here = Place(["a/b.txt": "1", "a/c/d.txt": "2", "one.txt": "3", "two.txt": "4"])
        let there = Place(["two.txt": "kept"], in: disk.path)
        let result = move([here["a"], here["one.txt"], here["two.txt"]], into: there.root, trash: here.trash)
        #expect(result.done.map(\.to) == [there["a"], there["one.txt"]] && result.refused.map(\.problem) == [.taken])
        // This kind of disk keeps what it has no room for in files beside.
        #expect(there.all.filter { !$0.contains("._") } == ["a", "a/b.txt", "a/c", "a/c/d.txt", "one.txt", "two.txt"])
        #expect(there.text("a/c/d.txt") == "2" && there.text("one.txt") == "3" && there.text("two.txt") == "kept")
        #expect(here.all == [".Trash", ".Trash/a", ".Trash/a/b.txt", ".Trash/a/c", ".Trash/a/c/d.txt", ".Trash/one.txt", "two.txt"])

        // Names on that disk.
        #expect(throws: FileWork.Problem.taken) { try FileWork.rename(there["one.txt"], to: "two.txt") }
        #expect(there.text("two.txt") == "kept")
        _ = try FileWork.rename(there["two.txt"], to: "TWO.txt")
        _ = try FileWork.rename(there["TWO.txt"], to: "three.txt")
        #expect(there.text("three.txt") == "kept" && there.text("TWO.txt") == nil)

        // A changed copy stays, and so does what is in the Trash.
        there.put("one.txt", "changed since")
        let back = FileWork.undo(result.done, trash: there.trash)
        #expect(back.refused.map(\.problem) == [.changed] && back.done.count == 1)
        #expect(here.text("a/b.txt") == "1" && here.text(".Trash/one.txt") == "3" && there.text("one.txt") == "changed since")
        #expect(there.text("a/b.txt") == nil && there.text(".Trash/a/b.txt") == "1")
    }

    /// Such a rule comes along with a copy, which then could be neither named nor removed.
    @Test func copiesWhatMustNotBeRemoved() throws {
        let place = Place(["Documents/a/b.txt": "1", "Documents/c.txt": "2", "to/x": ""])
        for name in ["Documents", "Documents/a", "Documents/c.txt"] { place.forbidRemoving(name) }
        let to = place["to"]
        // Stopped once it has begun.
        let stopped = copy([place["Documents"]], into: to, isStopped: { try! FileManager.default.contentsOfDirectory(atPath: to).count > 1 })
        #expect(stopped.refused.map(\.problem) == [.stopped])
        #expect(try FileManager.default.contentsOfDirectory(atPath: to) == ["x"])
        let result = copy([place["Documents"]], into: to)
        #expect(result.refused.isEmpty && place.text("to/Documents/a/b.txt") == "1" && place.text("to/Documents/c.txt") == "2")
        #expect(place.rules("to/Documents") && place.rules("to/Documents/a") && place.rules("Documents"))
        // A move that cannot finish takes its copy away again.
        let disk = try Disk("APFS")
        let there = Place(in: disk.path)
        #expect(move([place["Documents"]], into: there.root).refused.count == 1)
        #expect(there.all.isEmpty && place.text("Documents/a/b.txt") == "1")
    }

    @Test func theOriginalStaysWhenAnythingFails() throws {
        let disk = try Disk("APFS")
        let here = Place(["a.txt": "1", "large": String(repeating: "x", count: 20_000_000)])
        let there = Place(in: disk.path)
        // No room.
        #expect(move([here["large"]], into: there.root, trash: here.trash).refused.map(\.problem) == [.full])
        // Its Trash does not work.
        #expect(move([here["a.txt"]], into: there.root, trash: noTrash).refused.count == 1)
        // Stopped.
        #expect(move([here["a.txt"]], into: there.root, trash: here.trash, isStopped: { true }).refused.map(\.problem) == [.stopped])
        #expect(here.all == ["a.txt", "large"] && there.all.isEmpty)
    }
}

@Suite struct MovedUsage {
    @Test func pinsRecentsAndHabitsFollow() {
        var usage = Usage(home: "/h")
        usage.record("/h/a", isFolder: true, opened: true, typed: "a")
        usage.record("/h/a/x.txt", isFolder: false, opened: true, typed: "ex")
        usage.record("/h/ab", isFolder: false, opened: true, typed: "")
        usage.setPinned(true, .init(path: "/h/a", isFolder: true))
        usage.moved(from: "/h/a", to: "/h/new/b")
        #expect(Set(usage.recent(withPinned: true).map(\.path)) == ["/h/new/b", "/h/new/b/x.txt", "/h/ab"])
        #expect(usage.isPinned("/h/new/b") && !usage.isPinned("/h/a"))
        #expect(usage.picks["ex"]?.keys.first == "/h/new/b/x.txt")
    }
}

@Suite struct ProblemWords {
    @Test func namesTheFile() {
        #expect(FileWork.Problem.taken.words("a.txt") == "a.txt is already there.")
        #expect(FileWork.Problem.badName.words("a.txt") == "A name cannot be empty, only dots, or have a slash in it.")
    }
}

@Suite struct TrashAndBack {
    @Test func everythingComesBack() {
        let place = Place(["p/build/a": "1", "p/build/deep/b": "2", "p/note.txt": "n", "q/build/c": "3"]), before = place.all
        let gone = FileWork.trash([place["p/build"], place["p/note.txt"]], trash: place.trash)
        #expect(gone.done.map(\.from) == [place["p/build"], place["p/note.txt"]] && gone.refused.isEmpty && place.text("p/build/a") == nil && place.text(".Trash/note.txt") == "n")
        let back = FileWork.putBack(gone.done)
        #expect(back.refused.isEmpty && Set(back.done.map(\.to)) == [place["p/build"], place["p/note.txt"]])
        #expect(place.all.filter { !$0.hasPrefix(".Trash") } == before && place.text("p/build/deep/b") == "2")
    }

    /// A build that ran again made another one meanwhile. Neither is lost.
    @Test func anotherOfTheSameName() {
        let place = Place(["p/build/a": "old", "p/note.txt": "old"])
        let gone = FileWork.trash([place["p/build"], place["p/note.txt"]], trash: place.trash)
        place.put("p/build/a", "new")
        place.put("p/note.txt", "new")
        place.put("p/note 2.txt", "mine")
        let back = FileWork.putBack(gone.done)
        #expect(back.refused.isEmpty && Set(back.done.map(\.to)) == [place["p/build 2"], place["p/note 3.txt"]])
        #expect(place.text("p/build/a") == "new" && place.text("p/build 2/a") == "old" && place.text("p/note.txt") == "new" && place.text("p/note 2.txt") == "mine" && place.text("p/note 3.txt") == "old")
    }

    @Test func saysWhatCannotComeBack() throws {
        let place = Place(["p/one": "1", "p/two": "2", "q/three": "3"])
        let gone = FileWork.trash([place["p/one"], place["p/two"], place["q/three"], place["none"]], trash: place.trash)
        #expect(gone.done.count == 3 && gone.refused.map(\.path) == [place["none"]] && gone.refused.map(\.problem) == [.gone])
        // The Trash was emptied of one, and the folder of another is gone.
        try FileManager.default.removeItem(atPath: place[".Trash/one"])
        try FileManager.default.removeItem(atPath: place["q"])
        let back = FileWork.putBack(gone.done)
        #expect(back.done.map(\.to) == [place["p/two"]] && Set(back.refused.map(\.path)) == [place["p/one"], place["q/three"]])
        #expect(back.refused.first { $0.path == place["p/one"] }?.problem == .notInTrash && back.refused.first { $0.path == place["q/three"] }?.problem == .folderGone)
        // Something else has its name in the Trash.
        let again = FileWork.trash([place["p/two"]], trash: place.trash)
        try FileManager.default.removeItem(atPath: place[".Trash/two"])
        place.put(".Trash/two", "another")
        #expect(FileWork.putBack(again.done).refused.map(\.problem) == [.notInTrash] && place.text(".Trash/two") == "another")
    }

    @Test func oneThatMayNotGoStays() {
        let place = Place(["p/one": "1", "p/two": "2"])
        let gone = FileWork.trash([place["p/one"], place["p/two"]]) { path in
            if path.hasSuffix("one") { throw CocoaError(.fileWriteNoPermission) }
            return try place.trash(path)
        }
        #expect(gone.done.map(\.from) == [place["p/two"]] && gone.refused.map(\.problem) == [.notAllowed] && place.text("p/one") == "1")
    }
}
