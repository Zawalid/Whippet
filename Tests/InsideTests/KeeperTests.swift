import FileIndex
import Foundation
import PathbarCore
import Synchronization
import Testing
@testable import Inside

/// A home folder of its own, with the names and what files say.
private final class Home: @unchecked Sendable {
    let path: String
    let status = Mutex(InsideStatus.off)
    let power = Mutex(true)
    private(set) var inside: InsideKeeper!
    private(set) var names: IndexKeeper!
    let store: URL

    init(_ files: [String: String], git: Bool = false) throws {
        path = try #require(IndexRules.realPath(FileManager.default.temporaryDirectory.path(percentEncoded: false))) + "/inside-home-\(UUID().uuidString)"
        store = URL(filePath: path + "-store")
        try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
        for (name, text) in files { try write(name, text) }
        if git { for words in [["init", "-q"]] { try #require(run(words)) } }
    }

    func write(_ name: String, _ text: String) throws {
        let url = URL(filePath: path + "/" + name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func run(_ words: [String]) -> Bool {
        let process = Process()
        (process.executableURL, process.arguments) = (GitReader.places.first { access($0, X_OK) == 0 }.map { URL(filePath: $0) }, ["-C", path + "/work"] + words)
        try? process.run()
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    func start() {
        inside = InsideKeeper(file: store.appending(path: "inside.index"), rules: InsideRules(home: path), delay: 0.05, hasPower: { [weak self] in self?.power.withLock { $0 } ?? false }) { [weak self] new in self?.status.withLock { $0 = new } }
        names = IndexKeeper(rules: IndexRules(home: path), file: store.appending(path: "names.index"), changes: { [inside] in inside?.follow($0, of: $1) })
        inside.start()
        names.start()
    }

    func stop() {
        names.stop()
        inside.stop()
    }

    func found(_ query: String) -> [String] {
        guard let store = inside.store, let query = InsideQuery(query) else { return [] }
        return InsideSearch.everywhere(query, in: store, limit: 25).hits.map { String($0.path.dropFirst(path.count + 1)) }.sorted()
    }

    func wait(_ until: () -> Bool) -> Bool {
        for _ in 0..<400 {
            if until() { return true }
            usleep(20_000)
        }
        return false
    }

    var isReady: Bool { if case .ready = status.withLock({ $0 }) { true } else { false } }

    deinit {
        try? FileManager.default.removeItem(atPath: path)
        try? FileManager.default.removeItem(at: store)
    }
}

@Suite struct InsideKeeperTests {
    @Test func readsOnceAndFollows() throws {
        let home = try Home(["a.md": "the late fee", "b/c.swift": "let fee = 2", "node_modules/x.js": "fee", "vendor/y.go": "fee", "my-passwords.txt": "fee", "k.txt": "fee -----BEGIN PRIVATE KEY-----", "z.zip": "fee"])
        home.start()
        defer { home.stop() }
        #expect(home.wait { home.isReady } && home.found("fee") == ["a.md", "b/c.swift"])
        try home.write("a.md", "nothing")
        try home.write("d/new.txt", "another fee")
        home.names.look(in: [home.path])
        #expect(home.wait { home.found("fee") == ["b/c.swift", "d/new.txt"] })
        try FileManager.default.moveItem(atPath: home.path + "/b", toPath: home.path + "/e")
        home.names.look(in: [home.path])
        #expect(home.wait { home.inside.store?.all().keys.contains(home.path + "/e/c.swift") == true && home.found("fee") == ["d/new.txt", "e/c.swift"] })
    }

    @Test func startsAgainWhereItWas() throws {
        let home = try Home(["a.md": "the late fee", "b.md": "fee"])
        home.start()
        #expect(home.wait { home.isReady })
        home.stop()
        try home.write("a.md", "no more, and a date of its own")
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(100)], ofItemAtPath: home.path + "/a.md")
        try FileManager.default.removeItem(atPath: home.path + "/b.md")
        try home.write("c.md", "fee")
        home.start()
        defer { home.stop() }
        #expect(home.wait { home.inside.store?.all().keys.sorted() == [home.path + "/a.md", home.path + "/c.md"] && home.found("fee") == ["c.md"] })
        #expect(home.wait { home.found("date of its own") == ["a.md"] })
    }

    @Test func leavesOutWhatAProjectLeavesOut() throws {
        let home = try Home(["work/.gitignore": "made/\n*.log\n", "work/made/a.txt": "fee", "work/b.txt": "fee", "work/c.log": "fee", "copy/.git": "gitdir: /x/.git/worktrees/copy", "copy/b.txt": "fee"], git: true)
        home.start()
        defer { home.stop() }
        #expect(home.wait { home.isReady } && home.found("fee") == ["work/b.txt", "work/c.log"])
        try home.write("work/made/d.txt", "fee")
        try home.write("work/e.txt", "fee")
        home.names.look(in: [home.path + "/work", home.path + "/work/made"])
        #expect(home.wait { home.found("fee") == ["work/b.txt", "work/c.log", "work/e.txt"] })
    }

    @Test func leavesADamagedDocumentAlone() throws {
        let home = try Home(["a.rtf": "{\\rtf1 the late fee}", "b.rtf": "{\\rtf1 a fee}"])
        // The app ended twice while it read this one.
        try Data("2 \(home.path)/a.rtf".utf8).write(to: home.store.appending(path: "inside.index.now"))
        home.start()
        defer { home.stop() }
        #expect(home.wait { home.isReady } && home.found("fee") == ["b.rtf"] && home.inside.store?.all().keys.contains(home.path + "/a.rtf") == true)
    }

    @Test func aRareEndingAmongMany() throws {
        var files = ["old.txt": "the fee"]
        for number in 0..<300 { files["w/\(number).md"] = "the fee" }
        let home = try Home(files)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000_000)], ofItemAtPath: home.path + "/old.txt")
        home.start()
        defer { home.stop() }
        #expect(home.wait { home.isReady })
        let query = try #require(InsideQuery("the"))
        let store = try #require(home.inside.store)
        #expect(InsideSearch.everywhere(query, in: store, limit: 2, filter: SearchFilter(endings: ["txt"]), patience: .zero).hits.map(\.path) == [home.path + "/old.txt"])
    }

    @Test func waitsForPowerAndGoesAway() throws {
        let home = try Home(["a.md": "the late fee"])
        home.power.withLock { $0 = false }
        home.start()
        #expect(home.wait { home.status.withLock { $0 } == .waiting(0) } && home.found("fee").isEmpty)
        home.power.withLock { $0 = true }
        home.names.rebuild()
        #expect(home.wait { home.found("fee") == ["a.md"] })
        let gone = Mutex(false)
        home.inside.erase { gone.withLock { $0 = true } }
        #expect(home.status.withLock { $0 } == .off && home.inside.store == nil && home.found("fee").isEmpty)
        #expect(home.wait { gone.withLock { $0 } } && (try? FileManager.default.contentsOfDirectory(atPath: home.store.path(percentEncoded: false)).contains { $0.hasPrefix("inside.index") }) == false)
        // The names do not have to change for it to be read again.
        home.inside.start()
        #expect(home.wait { home.found("fee") == ["a.md"] })
        home.names.stop()
    }
}

@Suite struct InsideFolderTests {
    @Test func readsAFolderOnTheSpot() throws {
        let home = try Home(["w/a.md": "late fee", "w/b/c.swift": "fee", "w/vendor/d.go": "fee", "w/.env": "fee", "w/e.pdf": "fee"])
        let rules = InsideRules(home: home.path)
        let (files, isCut) = FolderFiles.list(home.path + "/w", endings: InsideKind.textEndings, rules: IndexRules(home: home.path), limit: 100, omits: rules.omits)
        #expect(files.map { $0.path.dropFirst(home.path.count) } == ["/w/a.md", "/w/b/c.swift"] && !isCut)
        #expect(FolderFiles.list(home.path + "/w", endings: ["md", "swift"], rules: IndexRules(home: home.path), limit: 1, omits: rules.omits).isCut)
        #expect(FolderFiles.list(home.path + "/w/vendor", endings: ["go"], rules: IndexRules(home: home.path), limit: 9, omits: rules.omits).files.count == 1)
        func hits(_ filter: SearchFilter? = nil) throws -> [String] {
            try InsideSearch.on(files, #require(InsideQuery("fee")), store: nil, rules: rules, limit: 9, filter: filter).hits.map(\.text)
        }
        #expect(try hits() == ["late fee", "fee"] && hits(SearchFilter(endings: ["md"])) == ["late fee"] && hits(SearchFilter(since: .distantFuture)).isEmpty)
    }
}
