import Foundation
import Synchronization
import Testing
@testable import FileIndex

@Suite struct FolderSizes {
    private let root = FileManager.default.temporaryDirectory.appending(path: "pathbar-size-\(UUID().uuidString)").resolvingSymlinksInPath().path(percentEncoded: false)

    private func file(_ name: String, _ bytes: Int) throws {
        let path = root + "/" + name
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        // Not zeros, which the disk may leave out.
        try Data((0..<bytes).map { UInt8(truncatingIfNeeded: $0 &* 31 + 7) }).write(to: URL(filePath: path))
    }

    private func count(_ path: String) -> FolderSize.Total? { FolderSize.count(path, progress: { _ in }, isCancelled: { false }) }

    /// What `du` says, in bytes.
    private func du(_ path: String) throws -> Int64 {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/du")
        process.arguments = ["-skx", path]
        process.standardOutput = pipe
        try process.run()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (Int64(text.prefix { $0.isNumber }) ?? -1) * 1024
    }

    @Test func sameAsDu() throws {
        defer { try? FileManager.default.removeItem(atPath: root) }
        for number in 0..<300 { try file("d\(number % 17)/e\(number % 5)/été \(number).bin", number * 211) }
        try file(".hidden/x", 9000)
        try file("Thing.app/Contents/big", 200_000)
        let total = try #require(count(root))
        #expect(total.files == 302 && total.unread == 0)
        #expect(total.bytes == (try du(root)))
    }

    @Test func theFolderAskedForMayBeALink() throws {
        defer { try? FileManager.default.removeItem(atPath: root) }
        try file("real/x", 9000)
        try FileManager.default.createSymbolicLink(atPath: root + "/link", withDestinationPath: root + "/real")
        #expect(count(root + "/link")?.files == 1)
        // Foundation gives the first for the second.
        #expect((count("/private/etc")?.files ?? 0) > 0 && (count("/etc")?.files ?? 0) > 0)
    }

    @Test func linksCountOnceAndAreNotFollowed() throws {
        defer { try? FileManager.default.removeItem(atPath: root) }
        try file("a/big", 100_000)
        try FileManager.default.linkItem(atPath: root + "/a/big", toPath: root + "/again")
        try FileManager.default.createSymbolicLink(atPath: root + "/a/circle", withDestinationPath: root)
        try FileManager.default.createSymbolicLink(atPath: root + "/out", withDestinationPath: "/System")
        let total = try #require(count(root))
        #expect(total.bytes == (try du(root)) && total.bytes < 200_000 && total.files == 4)
        // The folder asked for may itself be a link.
        try FileManager.default.createSymbolicLink(atPath: root + "/to a", withDestinationPath: root + "/a")
        #expect(count(root + "/to a")?.bytes == (try du(root + "/a")))
    }

    @Test func foldersThatCannotBeReadAreCounted() throws {
        try file("open/x", 5000)
        try file("shut/x", 5000)
        chmod(root + "/shut", 0)
        defer {
            chmod(root + "/shut", 0o755)
            try? FileManager.default.removeItem(atPath: root)
        }
        let total = try #require(count(root))
        #expect(total.unread == 1 && total.files == 1)
        #expect(count(root + "/none") == FolderSize.Total(unread: 1))
    }

    @Test func stopsWhenAsked() throws {
        defer { try? FileManager.default.removeItem(atPath: root) }
        for number in 0..<50 { try file("d\(number)/x", 10) }
        #expect(FolderSize.count(root, progress: { _ in }, isCancelled: { true }) == nil)
    }

    @Test func tellsHowFarItIs() throws {
        defer { try? FileManager.default.removeItem(atPath: root) }
        for number in 0..<200 { try file("d\(number)/x", 5000) }
        let seen = Mutex<[Int]>([])
        let total = FolderSize.count(root, progress: { now in seen.withLock { $0.append(now.files) } }, isCancelled: { false })
        #expect(total?.files == 200 && seen.withLock { $0 == $0.sorted() && !$0.isEmpty })
    }
}
