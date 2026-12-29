import Foundation

@testable import FileIndex

/// A folder tree on disk that goes away with the test.
final class Tree {
    let root: String

    init(_ paths: [String] = []) {
        let url = FileManager.default.temporaryDirectory.appending(path: "whippet-tests-" + UUID().uuidString)
        try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        root = IndexRules.realPath(url.path(percentEncoded: false))!
        paths.forEach(add)
    }

    deinit { try? FileManager.default.removeItem(atPath: root) }

    /// A trailing slash makes a folder.
    func add(_ path: String) {
        let full = root + "/" + path
        if path.hasSuffix("/") {
            try! FileManager.default.createDirectory(atPath: full, withIntermediateDirectories: true)
        } else {
            try! FileManager.default.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: full, contents: nil)
        }
    }

    func remove(_ path: String) { try! FileManager.default.removeItem(atPath: root + "/" + path) }
    func move(_ from: String, _ to: String) { try! FileManager.default.moveItem(atPath: root + "/" + from, toPath: root + "/" + to) }

    var rules: IndexRules { IndexRules(home: root) }
    func crawl() -> Snapshot { Crawl(rules: rules).run(threads: 4)! }
}

extension Snapshot {
    /// Relative to home, sorted.
    var paths: [String] { (1..<header.entries).map { String(path($0).dropFirst(home.count + 1)) }.sorted() }
}
