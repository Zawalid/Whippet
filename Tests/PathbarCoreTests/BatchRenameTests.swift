import Foundation
import ImageIO
import Testing

@testable import PathbarCore

/// A folder of made-up files, gone with the test.
private final class Place {
    let root: String

    init(_ files: [String: String] = [:]) {
        let path = NSTemporaryDirectory() + "pathbar-batch-" + UUID().uuidString
        try! FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        root = realpath(path, nil).map { String(cString: $0) }!
        for (name, text) in files { put(name, text) }
    }

    deinit {
        _ = try? FileManager.default.subpathsOfDirectory(atPath: root).map { lchflags(root + "/" + $0, 0) }
        try? FileManager.default.removeItem(atPath: root)
    }

    subscript(_ name: String) -> String { root + "/" + name }

    func put(_ name: String, _ text: String) {
        try! FileManager.default.createDirectory(atPath: (self[name] as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! text.write(toFile: self[name], atomically: false, encoding: .utf8)
    }

    func text(_ name: String) -> String? { try? String(contentsOfFile: self[name], encoding: .utf8) }
    var all: [String] { try! FileManager.default.subpathsOfDirectory(atPath: root).sorted() }
}

private func items(_ names: [String], folders: Set<String> = []) -> [BatchRename.Item] {
    names.map { BatchRename.Item(path: "/a/" + $0, isFolder: folders.contains($0), date: "2026-12-27") }
}

private func names(_ changes: [BatchRename.Change]) -> [String] { changes.map(\.name) }

@Suite struct BatchNames {
    @Test func replacesAndRemovesWords() {
        let all = items(["IMG draft img.txt", "other.txt"])
        #expect(names(BatchRename.changes(all, .replace(find: "img", with: "photo"))) == ["photo draft photo.txt", "other.txt"])
        #expect(names(BatchRename.changes(all, .replace(find: " draft", with: ""))) == ["IMG img.txt", "other.txt"])
        #expect(names(BatchRename.changes(all, .replace(find: "", with: "x"))) == ["IMG draft img.txt", "other.txt"])
    }

    @Test func theEndingIsNeverTouched() {
        let all = items(["txt notes.txt", "my.txt folder", "README"], folders: ["my.txt folder"])
        #expect(names(BatchRename.changes(all, .replace(find: "txt", with: "md"))) == ["md notes.txt", "my.md folder", "README"])
        #expect(names(BatchRename.changes(all, .number(.after, name: ""))) == ["txt notes 1.txt", "my.txt folder 2", "README 3"])
    }

    @Test func hiddenNamesKeepTheirFirstDot() {
        let all = items([".gitignore", ".env.local"])
        #expect(names(BatchRename.changes(all, .number(.before, name: ""))) == [".1 gitignore", ".2 env.local"])
        #expect(names(BatchRename.changes(all, .date(.after))) == [".gitignore 2026-12-27", ".env 2026-12-27.local"])
    }

    @Test func numbersHaveAsManyZerosAsNeededInTheOrderMarked() {
        let many = items((1...12).map { "n\(13 - $0).png" })
        let changes = BatchRename.changes(many, .number(.newName, name: "Trip"))
        #expect(changes.first?.name == "Trip 01.png" && changes.last?.name == "Trip 12.png")
        #expect(BatchRename.changes(items(["a", "b"]), .number(.newName, name: "x")).map(\.name) == ["x 1", "x 2"])
        #expect(BatchRename.changes(items(["a", "b"]), .number(.newName, name: " ")).allSatisfy { $0.problem == .noName && !$0.isRenamed })
    }

    @Test func dates() {
        #expect(names(BatchRename.changes(items(["a.jpg"]), .date(.before))) == ["2026-12-27 a.jpg"])
        #expect(BatchRename.changes([BatchRename.Item(path: "/a/b", isFolder: false)], .date(.before))[0].problem == .noDate)
    }

    @Test func theChangeStandsOut() {
        let change = BatchRename.changes(items(["old cat.txt"]), .replace(find: "old", with: "new"))[0]
        #expect(change.new.filter(\.isChanged).map(\.text) == ["new"] && change.old.filter(\.isChanged).map(\.text) == ["old"])
        #expect(change.new.map(\.text).joined() == "new cat.txt" && change.old.map(\.text).joined() == "old cat.txt")
        let long = [BatchRename.Part(String(repeating: "a", count: 60)), BatchRename.Part("NEW", true), BatchRename.Part(".txt")]
        let cut = BatchRename.shortened(long, to: 30)
        #expect(cut.map(\.text).joined().count <= 31 && cut[1] == long[1])
    }

    @Test func refusesWhatNoDiskWouldTake() {
        let one = items(["abc.txt"])
        func problem(_ way: BatchRename.Way) -> BatchRename.Problem? { BatchRename.changes(one, way)[0].problem }
        #expect(problem(.replace(find: "abc", with: "")) == .empty)
        #expect(problem(.replace(find: "abc", with: "   ")) == .empty)
        #expect(problem(.replace(find: "b", with: "/")) == .badName)
        #expect(problem(.replace(find: "b", with: ":")) == .badName)
        #expect(problem(.replace(find: "a", with: ".")) == .hidden)
        #expect(problem(.replace(find: "a", with: String(repeating: "é", count: 130))) == .tooLong)
        #expect(problem(.replace(find: "a", with: String(repeating: "x", count: 249))) == nil)
    }

    @Test func comparesAsTheDiskDoes() {
        let two = items(["a1.txt", "a2.txt"])
        let same = BatchRename.changes(two, .replace(find: "1", with: ""), taken: ["/a": ["a1.txt", "a2.txt", "A.TXT"]])
        #expect(same[0].problem == .taken && same[1].problem == nil)
        // Composed and decomposed are one name.
        let accents = BatchRename.changes(items(["x.txt"]), .replace(find: "x", with: "\u{e9}"), taken: ["/a": ["x.txt", "E\u{301}.txt"]])
        #expect(accents[0].problem == .taken)
        let duplicate = BatchRename.changes(items(["ab.txt", "AB b.txt"]), .replace(find: "b", with: ""))
        #expect(duplicate.map(\.name) == ["a.txt", "A .txt"] && duplicate.allSatisfy { $0.problem == nil })
        let twice = BatchRename.changes(items(["cat.txt", "CATb.txt"]), .replace(find: "b", with: ""))
        #expect(twice[0].problem == nil && twice[1].problem == .taken)
        let both = BatchRename.changes(items(["catb.txt", "CATbb.txt"]), .replace(find: "b", with: ""))
        #expect(both.allSatisfy { $0.problem == .duplicate })
        // The same names in two folders are no trouble.
        let apart = [BatchRename.Item(path: "/a/xb", isFolder: false), BatchRename.Item(path: "/c/xbb", isFolder: false)]
        #expect(BatchRename.changes(apart, .replace(find: "b", with: "")).allSatisfy { $0.problem == nil })
    }

    @Test func aNameBeingLeftIsFreeAndAKeptOneIsNot() {
        let two = items(["a.txt", "aa.txt"])
        let passed = BatchRename.changes(two, .replace(find: "a", with: "aa"), taken: ["/a": ["a.txt", "aa.txt"]])
        #expect(names(passed) == ["aa.txt", "aaaa.txt"] && passed.allSatisfy { $0.problem == nil })
    }

    @Test func pathsFollowWhatTheyAreIn() {
        let names = ["/a/dir": "new", "/a/dir/x": "y"]
        #expect(BatchRename.moved("/a/dir/x", names) == "/a/new/y")
        #expect(BatchRename.moved("/a/dir/z/w", names) == "/a/new/z/w")
        #expect(BatchRename.moved("/a/dirt", names) == "/a/dirt")
    }

    @Test func dateOfAFileIsTheDayItWasMade() {
        let place = Place(["a.txt": ""])
        #expect(BatchRename.date(of: place["a.txt"])?.count == 10)
        #expect(BatchRename.date(of: place["none"]) == nil)
    }
}

@Suite struct RenamingMany {
    @Test func renamesAllAndUndoesAll() {
        let place = Place(["a.txt": "1", "b.txt": "2"])
        let result = FileWork.renameAll([(place["a.txt"], "c.txt"), (place["b.txt"], "d.txt")])
        #expect(result.refused == nil && result.done.count == 2 && place.all == ["c.txt", "d.txt"])
        let undone = FileWork.undoRenames(result.done)
        #expect(undone.renamed.refused == nil && undone.left.isEmpty && place.text("a.txt") == "1" && place.text("b.txt") == "2" && place.all.count == 2)
    }

    @Test func namesPassBetweenThem() {
        let place = Place(["a": "1", "b": "2", "c": "3"])
        let chain = FileWork.renameAll([(place["a"], "b"), (place["b"], "c"), (place["c"], "d")])
        #expect(chain.refused == nil && place.all == ["b", "c", "d"] && place.text("b") == "1" && place.text("c") == "2" && place.text("d") == "3")
        let swap = FileWork.renameAll([(place["b"], "c"), (place["c"], "b")])
        #expect(swap.refused == nil && place.text("c") == "1" && place.text("b") == "2" && place.all == ["b", "c", "d"])
        _ = FileWork.undoRenames(swap.done)
        #expect(place.text("b") == "1" && place.text("c") == "2")
    }

    @Test func changesOfCaseOnly() {
        let place = Place(["a.txt": "1", "B.txt": "2"])
        let result = FileWork.renameAll([(place["a.txt"], "A.txt"), (place["B.txt"], "b.txt")])
        #expect(result.refused == nil && place.all == ["A.txt", "b.txt"])
    }

    @Test func foldersAndWhatIsInThem() {
        let place = Place(["dir/sub/x.txt": "1", "dir/y.txt": "2"])
        // Marked from the top down, and renamed from the bottom up.
        let result = FileWork.renameAll([(place["dir"], "D"), (place["dir/sub"], "S"), (place["dir/sub/x.txt"], "X.txt"), (place["dir/y.txt"], "Y.txt")])
        #expect(result.refused == nil && place.text("D/S/X.txt") == "1" && place.text("D/Y.txt") == "2")
        #expect(result.done.map(\.to).contains(place["D/S/X.txt"]))
        let undone = FileWork.undoRenames(result.done)
        #expect(undone.renamed.refused == nil && undone.left.isEmpty && place.all == ["dir", "dir/sub", "dir/sub/x.txt", "dir/y.txt"])
    }

    @Test func nothingIsWrittenOver() {
        let place = Place(["a": "1", "b": "2", "other": "3"])
        let result = FileWork.renameAll([(place["a"], "z"), (place["b"], "OTHER")])
        #expect(result.refused?.problem == .taken && result.done.isEmpty && place.all == ["a", "b", "other"] && place.text("other") == "3")
        #expect(FileWork.renameAll([(place["a"], "z"), (place["b"], "Z")]).refused != nil)
        #expect(FileWork.renameAll([(place["a"], "")]).refused?.problem == .badName)
        #expect(place.all == ["a", "b", "other"])
    }

    @Test func oneLockedPutsTheRestBack() {
        let place = Place(["a": "1", "b": "2", "c": "3"])
        chflags(place["b"], UInt32(UF_IMMUTABLE))
        let result = FileWork.renameAll([(place["a"], "x"), (place["b"], "y"), (place["c"], "z")])
        #expect(result.refused?.problem == .notAllowed && result.done.isEmpty && place.all == ["a", "b", "c"])
    }

    @Test func aFailureHalfwayThroughASwapLeavesNothingBehind() {
        let place = Place(["a": "1", "b": "2", "c": "3"])
        var count = 0
        // The third step fails, as when something took the name in the meantime.
        let result = FileWork.renameAll([(place["a"], "b"), (place["b"], "a"), (place["c"], "d")], place: { from, to throws(FileWork.Problem) in
            count += 1
            if count == 3 { throw .taken }
            try FileWork.place(from, to)
        })
        #expect(result.refused?.problem == .taken && result.done.isEmpty && place.all == ["a", "b", "c"] && place.text("a") == "1")
    }

    @Test func stoppedIsPutBack() {
        let place = Place(["a": "1", "b": "2"])
        var asked = 0
        let result = FileWork.renameAll([(place["a"], "x"), (place["b"], "y")], isStopped: { asked += 1; return asked > 1 })
        #expect(result.refused?.problem == .stopped && result.done.isEmpty && place.all == ["a", "b"])
    }

    @Test func saysWhatCouldNotBePutBackAndUndoCoversIt() {
        let place = Place(["a": "1", "b": "2"])
        var count = 0
        // The second fails, and so does putting the first back.
        let result = FileWork.renameAll([(place["a"], "x"), (place["b"], "y")], place: { from, to throws(FileWork.Problem) in
            count += 1
            if count > 1 { throw .notAllowed }
            try FileWork.place(from, to)
        })
        #expect(result.done.map(\.to) == [place["x"]] && result.done.map(\.from) == [place["a"]] && place.all == ["b", "x"])
        _ = FileWork.undoRenames(result.done)
        #expect(place.all == ["a", "b"])
    }

    @Test func aTemporaryNameNeverStays() {
        let place = Place(["a": "1", "b": "2"])
        var count = 0
        // The swap: a steps aside, then nothing may take the name a again.
        let result = FileWork.renameAll([(place["a"], "b"), (place["b"], "a")], place: { from, to throws(FileWork.Problem) in
            count += 1
            if count == 3 || to == place["a"] && count > 3 { throw .taken }
            try FileWork.place(from, to)
        })
        #expect(!place.all.contains { $0.hasPrefix(".pathbar") } && place.all.count == 2)
        #expect(result.done.allSatisfy { FileManager.default.fileExists(atPath: $0.to) })
    }

    @Test func undoNeverWritesOverWhatTookAnOldName() {
        let place = Place(["a": "1", "b": "2"])
        let result = FileWork.renameAll([(place["a"], "x"), (place["b"], "y")])
        place.put("a", "new")
        let undone = FileWork.undoRenames(result.done)
        #expect(undone.renamed.refused?.problem == .taken && undone.renamed.done.isEmpty && place.text("a") == "new" && place.text("x") == "1" && place.text("y") == "2")
    }

    @Test func undoLeavesOutWhatIsGone() {
        let place = Place(["a": "1", "b": "2"])
        let result = FileWork.renameAll([(place["a"], "x"), (place["b"], "y")])
        try! FileManager.default.removeItem(atPath: place["x"])
        let undone = FileWork.undoRenames(result.done)
        #expect(undone.left == [place["x"]] && place.all == ["b"])
    }
}

@Suite struct RenamingPhotos {
    @Test func aPhotoHasTheDateItWasTaken() throws {
        let path = NSTemporaryDirectory() + "pathbar-photo-" + UUID().uuidString + ".jpg"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let space = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let target = try #require(CGImageDestinationCreateWithURL(URL(filePath: path) as CFURL, "public.jpeg" as CFString, 1, nil))
        let taken = [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2019:03:04 10:11:12"]]
        CGImageDestinationAddImage(target, try #require(context.makeImage()), taken as CFDictionary)
        #expect(CGImageDestinationFinalize(target))
        #expect(BatchRename.date(of: path) == "2019-03-04")
    }
}

/// Always the same row of numbers, so that what fails once fails again.
private struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// Files, folders in folders, names that pass from one to another, and moves that fail at any time.
@Suite struct RenamingAtRandom {
    /// Every file by what it says, and where it is.
    private func files(_ root: String) -> [String: String] {
        var found: [String: String] = [:]
        for path in FileManager.default.enumerator(atPath: root)?.compactMap({ $0 as? String }) ?? [] {
            if let text = try? String(contentsOfFile: root + "/" + path, encoding: .utf8) { found[text] = path }
        }
        return found
    }

    @Test(arguments: 0..<8) func neverLosesAnything(_ seed: UInt64) throws {
        var dice = Dice(state: seed &* 7919)
        let names = ["a", "A", "b", "c", "\u{e9}", "e\u{301}", "d.txt", "D.TXT"], manager = FileManager.default
        let base = manager.temporaryDirectory.path + "/pathbar-random-" + UUID().uuidString
        defer { try? manager.removeItem(atPath: base) }
        for round in 0..<150 {
            let root = "\(base)/\(round)"
            try manager.createDirectory(atPath: root, withIntermediateDirectories: true)
            var folders = [root], all: [String] = []
            for number in 0..<Int.random(in: 2...9, using: &dice) {
                let path = folders.randomElement(using: &dice)! + "/" + names.randomElement(using: &dice)!
                if manager.fileExists(atPath: path) { continue }
                if Bool.random(using: &dice) {
                    try manager.createDirectory(atPath: path, withIntermediateDirectories: false)
                    folders.append(path)
                } else {
                    try "\(number)".write(toFile: path, atomically: false, encoding: .utf8)
                }
                all.append(path)
            }
            let before = files(root)
            let wanted = all.shuffled(using: &dice).prefix(Int.random(in: 1...max(all.count, 1), using: &dice)).map { (path: $0, name: names.randomElement(using: &dice)!) }
            // Nothing fails, one move does, or all after it do too, also those that would put things back.
            let kind = Int.random(in: 0..<3, using: &dice), failing = Int.random(in: 1...6, using: &dice)
            var count = 0
            let result = FileWork.renameAll(wanted, place: { (from: String, to: String) throws(FileWork.Problem) in
                count += 1
                if kind == 1 && count == failing || kind == 2 && count >= failing { throw .stopped }
                try FileWork.place(from, to)
            })
            let after = files(root)
            #expect(Set(after.keys) == Set(before.keys), "seed \(seed) round \(round)")
            if result.refused == nil || kind == 2 {
                for one in result.done { #expect(FileWork.identity(one.to) == one.identity) }
            } else {
                #expect(after == before && result.done.isEmpty, "seed \(seed) round \(round)")
            }
            if kind != 2 { #expect(try manager.subpathsOfDirectory(atPath: root).allSatisfy { !$0.contains(".pathbar-renaming") }) }
            // One undo gives everything its old name back.
            let undone = FileWork.undoRenames(result.done)
            #expect(files(root) == before && undone.left.isEmpty && undone.renamed.refused == nil, "seed \(seed) round \(round) kind \(kind)")
        }
    }
}
