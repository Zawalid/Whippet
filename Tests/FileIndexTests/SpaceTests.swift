import Foundation
import Synchronization
import Testing
@testable import FileIndex

/// Everything is made in a folder of its own, and only ever read by what is tested.
@Suite struct Spaces {
    private let root = FileManager.default.temporaryDirectory.appending(path: "pathbar-space-\(UUID().uuidString)").resolvingSymlinksInPath().path(percentEncoded: false)
    private static let large = 1_000_000

    private func file(_ name: String, _ bytes: Int = large) throws {
        let path = root + "/" + name
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        // Not zeros, which the disk may leave out.
        var data = Data(count: bytes)
        data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, bytes) }
        try data.write(to: URL(filePath: path))
    }

    /// Shares its room with the first, as Finder's own copies do.
    private func copy(_ name: String, to new: String) throws {
        try FileManager.default.createDirectory(atPath: ((root + "/" + new) as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        #expect(clonefile(root + "/" + name, root + "/" + new, 0) == 0)
    }

    private func link(_ name: String, to new: String) throws {
        try FileManager.default.createDirectory(atPath: ((root + "/" + new) as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try FileManager.default.linkItem(atPath: root + "/" + name, toPath: root + "/" + new)
    }

    private func weighed(_ path: String? = nil) throws -> SpaceWeigher {
        sync()
        let weigher = SpaceWeigher(path ?? root)
        #expect(weigher.weigh())
        return weigher
    }

    private func clean() { try? FileManager.default.removeItem(atPath: root) }

    /// In whole and half megabytes, since the disk rounds up to its blocks.
    private func about(_ bytes: Int64?, _ megabytes: Double) -> Bool { bytes.map { abs(Double($0) / 1_000_000 - megabytes) < 0.04 } ?? false }

    @Test func eachFolderWithAllThatIsInIt() throws {
        defer { clean() }
        try file("a/one")
        try file("a/deep/er/two")
        try file("b/three", 2_000_000)
        try file(".hidden/four", 3_000_000)
        try file("loose", 500_000)
        let weigher = try weighed(), level = try #require(weigher.level(of: root))
        #expect(about(level.total.bytes, 7.5) && about(level.total.free, 7.5) && about(level.total.looks, 7.5) && level.total.files == 5 && level.total.isDone)
        #expect(level.items.keys.sorted() == [".hidden", "a", "b", "loose"])
        #expect(about(level.items["a"]?.bytes, 2) && about(level.items["b"]?.bytes, 2) && about(level.items[".hidden"]?.bytes, 3) && about(level.items["loose"]?.bytes, 0.5))
        let inside = try #require(weigher.level(of: root + "/a"))
        #expect(inside.items.count == 2 && about(inside.items["deep"]?.bytes, 1) && about(inside.total.bytes, 2))
        #expect(weigher.level(of: root + "/none") == nil && weigher.level(of: "/usr") == nil && weigher.level(of: root + "x") == nil)
    }

    @Test func copiesTakeTheirRoomOnce() throws {
        defer { clean() }
        try file("a/one", 2_000_000)
        try copy("a/one", to: "a/again")
        try copy("a/one", to: "b/too")
        try file("b/own")
        let weigher = try weighed(), level = try #require(weigher.level(of: root))
        // Three copies and one more: together they need no more than the first.
        #expect(about(level.total.bytes, 3) && about(level.total.looks, 7) && about(level.total.free, 3))
        // Each folder needs it, and neither gives it back alone.
        #expect(about(level.items["a"]?.bytes, 2) && about(level.items["a"]?.looks, 4) && about(level.items["a"]?.free, 0) && level.items["a"]?.isShared == true)
        #expect(about(level.items["b"]?.bytes, 3) && about(level.items["b"]?.free, 1))
        // Looked at from inside, the third copy is somewhere else.
        let alone = try #require(try weighed(root + "/a").level(of: root + "/a"))
        #expect(about(alone.total.free, 0))
    }

    @Test func copiesKeptTogetherComeFreeTogether() throws {
        defer { clean() }
        try file("a/x/one", 2_000_000)
        try copy("a/x/one", to: "a/y/again")
        try file("c", 1000)
        let weigher = try weighed(), level = try #require(weigher.level(of: root)), inside = try #require(weigher.level(of: root + "/a"))
        #expect(about(level.items["a"]?.bytes, 2) && about(level.items["a"]?.free, 2) && level.items["a"]?.isShared == false)
        #expect(about(inside.items["x"]?.bytes, 2) && about(inside.items["x"]?.free, 0) && about(inside.items["y"]?.free, 0))
    }

    @Test func aChangedCopyGivesBackWhatIsItsOwn() throws {
        defer { clean() }
        try file("a/one", 4_194_304)
        try copy("a/one", to: "b/changed")
        let file = try FileHandle(forWritingTo: URL(filePath: root + "/b/changed"))
        try file.write(contentsOf: Data((0..<1_048_576).map { UInt8(truncatingIfNeeded: $0 &* 7 + 3) }))
        try file.close()
        let level = try #require(try weighed().level(of: root))
        #expect(about(level.items["b"]?.free, 1.048576) && about(level.items["b"]?.bytes, 4.194304) && level.items["b"]?.isShared == true)
    }

    @Test func hardLinksCountOnce() throws {
        defer { clean() }
        try file("a/one", 2_000_000)
        try link("a/one", to: "a/same")
        try link("a/one", to: "b/same")
        try file("c/two")
        try link("c/two", to: "c/same")
        let level = try #require(try weighed().level(of: root))
        #expect(about(level.total.bytes, 3) && about(level.total.free, 3) && level.total.files == 5)
        #expect(about(level.items["a"]?.bytes, 2) && about(level.items["a"]?.free, 0) && about(level.items["b"]?.bytes, 2) && about(level.items["b"]?.free, 0))
        #expect(about(level.items["c"]?.bytes, 1) && about(level.items["c"]?.free, 1))
    }

    @Test func aLinkedFileWithACopy() throws {
        defer { clean() }
        try file("a/one", 2_000_000)
        try link("a/one", to: "a/same")
        try copy("a/one", to: "b/copy")
        let level = try #require(try weighed().level(of: root))
        #expect(about(level.total.bytes, 2) && about(level.total.free, 2) && about(level.items["a"]?.free, 0) && about(level.items["b"]?.free, 0))
    }

    /// macOS says that nothing comes free by deleting one, which is not so.
    @Test func whatTheDiskPacksComesFree() throws {
        defer { clean() }
        try FileManager.default.createDirectory(atPath: root + "/a", withIntermediateDirectories: true)
        var text = ""
        for number in 0..<200_000 { text += "line \(number &* 7919)\n" }
        try text.write(toFile: root + "/plain", atomically: true, encoding: .utf8)
        let ditto = Process()
        (ditto.executableURL, ditto.arguments) = (URL(filePath: "/usr/bin/ditto"), ["--hfsCompression", root + "/plain", root + "/a/packed"])
        try ditto.run()
        ditto.waitUntilExit()
        var info = stat()
        #expect(lstat(root + "/a/packed", &info) == 0 && info.st_flags & UInt32(UF_COMPRESSED) != 0)
        let packed = try #require(try weighed().level(of: root)?.items["a"])
        #expect(packed.bytes > 100_000 && packed.free == packed.bytes)
        #expect(packed.bytes == Int64(info.st_blocks) * 512)
        // Copied, it is the same as with any other.
        try copy("a/packed", to: "b/packed")
        let level = try #require(try weighed().level(of: root))
        #expect(level.items["a"]?.free == 0 && level.items["b"]?.free == 0 && level.items["a"]?.isShared == true)
        #expect(level.total.free >= packed.bytes)
    }

    @Test func linksAreNotFollowedAndTheFolderItselfMayBeOne() throws {
        defer { clean() }
        try file("real/one")
        for (name, place) in [("circle", root), ("out", "/System"), ("to real", root + "/real")] { try FileManager.default.createSymbolicLink(atPath: root + "/" + name, withDestinationPath: place) }
        let level = try #require(try weighed().level(of: root))
        #expect(about(level.total.bytes, 1) && level.items["out"]?.bytes == 0 && level.items["to real"]?.bytes == 0)
        let linked = try #require(try weighed(root + "/to real").level(of: root + "/to real"))
        #expect(about(linked.total.bytes, 1) && linked.items["one"] != nil)
    }

    @Test func whatCannotBeReadIsCounted() throws {
        try file("open/one")
        try file("shut/two")
        try file("left/three")
        chmod(root + "/shut", 0)
        defer {
            chmod(root + "/shut", 0o755)
            clean()
        }
        let level = try #require(try weighed().level(of: root))
        #expect(level.total.unread == 1 && level.items["shut"]?.unread == 1 && level.items["open"]?.unread == 0 && about(level.total.bytes, 2))
        // Where macOS would ask, it does not look.
        let careful = SpaceWeigher(root, leavingOut: [root + "/left"])
        #expect(careful.weigh())
        let seen = try #require(careful.level(of: root)).total
        #expect(seen.unread == 2 && about(seen.bytes, 1))
    }

    @Test func largestFilesBelow() throws {
        defer { clean() }
        for number in 0..<12 { try file("a/b\(number)/file \(number)", 10_100_000 + number * 100_000) }
        try file("c/huge", 101_000_000)
        try copy("c/huge", to: "c/copy")
        try file("d/small", 1_200_000)
        try file("d/smaller", 40_000)
        let weigher = try weighed(), all = try #require(weigher.largest(in: root))
        // Only two are over 100 MB, which is too short a list to be of use.
        #expect(all.over == 10_000_000 && all.count == 13 && all.files.count == 13)
        // Copies that share their room are one file.
        #expect(all.files[0].path == root + "/c/copy" && all.files[0].copies == 2 && all.files[1].path == root + "/a/b11/file 11" && all.files[1].copies == 1)
        #expect(about(all.files[0].weight.bytes, 101) && all.files[0].weight.free == 0 && about(all.files[1].weight.free, 11.2))
        let few = try #require(weigher.largest(in: root + "/d"))
        #expect(few.files.map(\.path) == [root + "/d/small"] && few.over == 1_000_000)
        #expect(weigher.largest(in: root + "/none") == nil)
    }

    @Test func whatAFolderIsMadeOf() throws {
        defer { clean() }
        for number in 1...7 { try file("a/part\(number)/x", number * 1_000_000) }
        try file("a/big one", 4_500_000)
        try file("a/little", 1000)
        let weigher = try weighed(), parts = weigher.parts(of: root + "/a", 5)
        #expect(parts.map(\.name) == ["part7", "part6", "part5", "big one", "part4"] && about(parts[3].bytes, 4.5))
        #expect(weigher.parts(of: root + "/a/big one", 5).isEmpty)
    }

    /// What is shown stays right without weighing everything again.
    @Test func followsWhatChangesHere() throws {
        defer { clean() }
        try file("p/a/one", 2_000_000)
        try copy("p/a/one", to: "p/b/copy")
        try file("p/c/two")
        try file("p/loose")
        let weigher = try weighed()
        #expect(about(weigher.level(of: root)?.total.bytes, 4))
        // To the Trash, which keeps the copy's room taken.
        let trash = root + "-trash"
        try FileManager.default.createDirectory(atPath: trash, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: trash) }
        for name in ["a", "loose"] { #expect(rename(root + "/p/" + name, trash + "/" + name) == 0) }
        weigher.refresh([root + "/p"])
        var level = try #require(weigher.level(of: root + "/p"))
        #expect(level.items.keys.sorted() == ["b", "c"] && about(level.total.bytes, 3) && about(level.items["b"]?.free, 0) && level.total.files == 2)
        #expect(weigher.largest(in: root)?.files.count == 2 && weigher.level(of: root + "/p/a") == nil)
        // And back.
        for name in ["a", "loose"] { #expect(rename(trash + "/" + name, root + "/p/" + name) == 0) }
        weigher.refresh([root + "/p"])
        level = try #require(weigher.level(of: root + "/p"))
        #expect(level.items.count == 4 && about(level.total.bytes, 4) && about(level.total.free, 4) && level.total.files == 4 && about(weigher.level(of: root)?.total.bytes, 4))
        // Another of the same name, and something new.
        #expect(rename(root + "/p/c", trash + "/c") == 0)
        try file("p/c/more/three", 5_000_000)
        try file("p/new/four")
        weigher.refresh([root + "/p", root + "/not there"])
        level = try #require(weigher.level(of: root + "/p"))
        #expect(about(level.items["c"]?.bytes, 5) && about(level.items["new"]?.bytes, 1) && about(level.total.bytes, 9) && level.total.isDone)
    }

    @Test func tellsWhatIsKnownOnTheWayAndStops() throws {
        defer { clean() }
        for number in 0..<300 { try file("d\(number % 20)/e\(number)/x", 5000) }
        let weigher = SpaceWeigher(root), seen = Mutex<[Int64]>([])
        weigher.weigh { [weigher, root] in
            let bytes = weigher.level(of: root)?.total.bytes ?? -1
            seen.withLock { $0.append(bytes) }
        }
        let told = seen.withLock(\.self)
        #expect(!told.isEmpty && told == told.sorted() && told[0] >= 0)
        let stopped = SpaceWeigher(root)
        let isStopped = !stopped.weigh(isCancelled: { true })
        #expect(isStopped)
        #expect(stopped.level(of: root)?.total.isDone == false)
        // It goes on where it stopped.
        #expect(stopped.weigh())
        #expect(stopped.level(of: root)?.total.isDone == true && stopped.level(of: root) == weigher.level(of: root))
    }

    /// Against a plain count of the same made-up tree, however it is spread.
    @Test func sameAsCountingEveryFolderAlone() throws {
        defer { clean() }
        var names: [String] = [], sizes: [String: Int] = [:]
        for number in 0..<60 {
            let name = "f\(number % 3)/g\(number % 7)/h\(number % 2)/x\(number)"
            if number % 3 == 0 || names.isEmpty {
                try file(name, 20_000 + number * 5000)
                sizes[name] = number
            } else if number % 3 == 1 {
                try copy(names[number * 13 % names.count], to: name)
            } else {
                try link(names[number * 17 % names.count], to: name)
            }
            names.append(name)
        }
        let weigher = try weighed()
        for folder in ["f0", "f1", "f2", "f0/g0", "f1/g1", "f2/g2/h0"] {
            let level = try #require(weigher.level(of: root + "/" + folder))
            let alone = try #require(try weighed(root + "/" + folder).level(of: root + "/" + folder))
            #expect(level.total == alone.total)
        }
    }

    /// The icon given to a folder is a file with nothing in it but what is beside its contents.
    @Test func whatIsBesideTheContents() throws {
        defer { clean() }
        try file("icon", 0)
        let data = [UInt8](repeating: 7, count: 3_000_000)
        #expect(setxattr(root + "/icon", XATTR_RESOURCEFORK_NAME, data, data.count, 0, 0) == 0)
        let weight = try #require(try weighed().weight(of: root))
        #expect(weight.bytes >= 3_000_000 && weight.free == weight.bytes)
    }

    /// Stopped after so many looks at whether to stop.
    private func stopping(after count: Int) -> @Sendable () -> Bool {
        let left = Mutex(count)
        return { left.withLock { $0 -= 1; return $0 < 0 } }
    }

    private func same(_ weigher: SpaceWeigher, _ place: SourceLocation = #_sourceLocation) throws {
        let (this, new) = (try #require(weigher.level(of: root)), try #require(try weighed().level(of: root)))
        #expect(this == new, sourceLocation: place)
        #expect(weigher.largest(in: root)?.count == 12, sourceLocation: place)
    }

    /// Wherever weighing was when something changed, nothing counts twice and nothing is lost.
    @Test func changesOnTheWay() throws {
        defer { clean() }
        for number in 0..<6 {
            try file("p\(number)/a/b/c/one", 1_500_000 + number * 100_000)
            try file("p\(number)/a/b/own", 1_200_000 + number * 10_000)
            try copy("p\(number)/a/b/c/one", to: "p\((number + 1) % 6)/x/copy")
        }
        let folders = [root] + (0..<6).flatMap { number in ["", "/a", "/a/b", "/a/b/c", "/x"].map { root + "/p\(number)" + $0 } }, away = root + "-away"
        defer { try? FileManager.default.removeItem(atPath: away) }
        for count in 1...36 {
            // Read again halfway, then gone on with.
            let one = SpaceWeigher(root)
            #expect(!one.weigh(isCancelled: stopping(after: count)))
            one.refresh(folders.shuffled(), isCancelled: { true })
            #expect(one.weigh())
            try same(one)
            // Gone while the rest is weighed, and back again.
            let two = SpaceWeigher(root)
            #expect(!two.weigh(isCancelled: stopping(after: count)))
            #expect(rename(root + "/p3/a", away) == 0)
            #expect(two.weigh())
            two.refresh([root + "/p3", root + "/p3/a/b"])
            #expect(two.level(of: root + "/p3/a") == nil)
            #expect(rename(away, root + "/p3/a") == 0)
            two.refresh([root + "/p3"])
            try same(two)
            // Read again by another thread all the while.
            let three = SpaceWeigher(root)
            DispatchQueue.concurrentPerform(iterations: 2) { turn in
                if turn == 0 { three.weigh() } else { for folder in folders.shuffled() { three.refresh([folder]) } }
            }
            #expect(three.isDone)
            try same(three)
        }
    }

    /// Two copies of each other give back their room only together.
    @Test func severalAtOnce() throws {
        defer { clean() }
        try file("a/one", 3_000_000)
        try copy("a/one", to: "b/copy")
        try file("a/own", 1_000_000)
        try file("c/x", 2_000_000)
        try copy("c/x", to: "c/y")
        try link("c/x", to: "d/z")
        let weigher = try weighed(), at = { (names: String...) in names.map { [root] in root + "/" + $0 } }
        #expect(about(weigher.free(of: at("a", "b")), 4) && about(weigher.free(of: at("a")), 1) && about(weigher.free(of: at("b")), 0))
        #expect(about(weigher.free(of: at("a/one", "b/copy")), 3) && about(weigher.free(of: at("a/one", "a/own")), 1))
        #expect(about(weigher.free(of: at("c", "d")), 2) && about(weigher.free(of: at("c/x", "c/y")), 0) && weigher.free(of: at("none/x")) == nil)
        #expect(Set(weigher.weights(of: at("a", "c/x", "none/y")).keys) == Set(at("a", "c/x")))
        #expect(SpaceWeigher(root).free(of: at("a")) == nil && SpaceWeigher(root).weight(of: root)?.isFreeKnown == false && weigher.weight(of: root)?.isFreeKnown == true)
    }
}
