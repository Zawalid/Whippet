import Foundation
import PathbarCore
import SQLite3
import Testing
@testable import Inside

@Suite struct InsideStoreTests {
    private let file = FileManager.default.temporaryDirectory.appending(path: "inside-\(UUID().uuidString).index")

    private func found(_ store: InsideStore, _ query: String) throws -> [String] {
        try store.candidates(#require(InsideQuery(query)), isOutdated: { false }).sorted { $0.key.rawValue < $1.key.rawValue }.flatMap(\.value).compactMap(store.path)
    }

    @Test func findsWhatFilesSay() throws {
        defer { InsideStore.remove(file) }
        let store = try #require(InsideStore(file: file))
        #expect(store.put([
            .init(path: "/a/one.md", changed: 5, kind: .document, text: "The late Fée is due"), .init(path: "/a/two.md", changed: 9, kind: .document, text: "a fee, \"quoted\" and late"),
            .init(path: "/a/x.swift", changed: 7, kind: .code, text: "func feet()"), .init(path: "/ab/c.pdf", changed: 1, kind: .document, text: "فاتورة\u{0C}Facture", isKept: true),
        ]))
        #expect(try found(store, "fee") == ["/a/two.md", "/a/one.md", "/a/x.swift"] && found(store, "late fee") == ["/a/two.md", "/a/one.md"])
        #expect(try found(store, "\"\"quoted") == ["/a/two.md"] && found(store, "فاتوره").isEmpty && found(store, "فاتورة") == ["/ab/c.pdf"])
        #expect(store.kept("/ab/c.pdf", notOlderThan: Date(timeIntervalSince1970: 1.9)) == "فاتورة\u{0C}Facture" && store.kept("/ab/c.pdf", notOlderThan: Date(timeIntervalSince1970: 2.5)) == nil && store.kept("/a/one.md") == nil)
        #expect(store.count == 4 && store.all() == ["/a/one.md": 5, "/a/two.md": 9, "/a/x.swift": 7, "/ab/c.pdf": 1] && store.size > 0)
        var info = stat()
        #expect(stat(file.path(percentEncoded: false), &info) == 0 && info.st_mode & 0o777 == 0o600)
    }

    /// The app may start again while the one before is still closing it.
    @Test func waitsForOneThatIsBusyAndKeepsIt() throws {
        defer { InsideStore.remove(file) }
        do {
            let store = try #require(InsideStore(file: file))
            store.put([.init(path: "/a/one.md", changed: 5, kind: .document, text: "before")])
        }
        var other: OpaquePointer?
        try #require(sqlite3_open(file.path(percentEncoded: false), &other) == SQLITE_OK)
        // Nobody else can even read it now.
        try #require(sqlite3_exec(other, "PRAGMA locking_mode=EXCLUSIVE; BEGIN EXCLUSIVE; INSERT INTO marks VALUES('x', 1); COMMIT", nil, nil, nil) == SQLITE_OK)
        nonisolated(unsafe) let busy = other
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { sqlite3_close_v2(busy) }
        let store = try #require(InsideStore(file: file))
        #expect(try store.count == 1 && found(store, "before") == ["/a/one.md"])
    }

    @Test func changesAndForgets() throws {
        defer { InsideStore.remove(file) }
        do {
            let store = try #require(InsideStore(file: file))
            store.put([.init(path: "/a/one.md", changed: 5, kind: .document, text: "before"), .init(path: "/a/b/two.md", changed: 5, kind: .document, text: "before"), .init(path: "/ab.md", changed: 5, kind: .document, text: "before")])
            store.put([.init(path: "/a/one.md", changed: 6, kind: .document, text: "after")])
            #expect(try found(store, "before") == ["/ab.md", "/a/b/two.md"] && found(store, "after") == ["/a/one.md"] && store.count == 3)
            store.remove(["/a", "/nothing"])
            #expect(try found(store, "before") == ["/ab.md"] && found(store, "after").isEmpty && store.count == 1)
            store.tidy()
        }
        // Opened again, and then one that is not an index at all.
        #expect(try found(#require(InsideStore(file: file)), "before") == ["/ab.md"])
        InsideStore.remove(file)
        try Data("not an index, but long enough to be looked at as one by SQLite".utf8).write(to: file)
        #expect(try #require(InsideStore(file: file)).count == 0)
    }
}
