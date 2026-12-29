import Foundation
import Testing

@testable import FileIndex

struct LatestTests {
    @Test func theFilesChangedLastUnderAFolder() throws {
        let files = ["p/old.txt", "p/src/mid.swift", "p/src/new.swift", "p/.env", "p/.hidden/x.txt", "p/node_modules/lib.js", "p/out/built.o", "p/inner/theirs.txt", "q/other.txt"]
        let tree = Tree(files)
        // The index takes the later of when a file changed and when it came there, so the times here are ahead of now.
        let soon = Date().timeIntervalSince1970 + 10_000
        for (place, file) in files.enumerated() {
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: soon + Double(place) * 100)], ofItemAtPath: tree.root + "/" + file)
        }
        let index = FileIndex()
        index.replace(with: tree.crawl())
        let root = tree.root + "/p"
        func latest(_ limit: Int, _ left: Set<String> = []) -> [String] {
            index.latest(under: root, limit: limit) { path, _ in left.contains(String(path.dropFirst(root.count + 1))) }.map { String($0.path.dropFirst(root.count + 1)) }
        }
        #expect(latest(10, ["out", "inner"]) == ["src/new.swift", "src/mid.swift", "old.txt"])
        #expect(latest(2) == ["inner/theirs.txt", "out/built.o"])
        #expect(latest(10, ["out", "inner", "src/new.swift"]) == ["src/mid.swift", "old.txt"])
        #expect(index.latest(under: tree.root + "/gone", limit: 5) { _, _ in false }.isEmpty)
    }
}
