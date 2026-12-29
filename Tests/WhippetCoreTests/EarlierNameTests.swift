import Foundation
import Testing
@testable import WhippetCore

struct EarlierNameTests {
    private let place = FileManager.default.temporaryDirectory.appending(path: "whippet-earlier-\(UUID().uuidString)")
    private var old: URL { place.appending(path: "Pathbar") }
    private var new: URL { place.appending(path: "Whippet") }

    private func write(_ text: String, _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    @Test func bringsEverythingAndLeavesTheOldOnes() throws {
        defer { try? FileManager.default.removeItem(at: place) }
        try write("pins", old.appending(path: "usage.json"))
        try write("letter", old.appending(path: "Templates/Letter.md"))
        #expect(EarlierName.bring(from: old, to: new))
        #expect(try String(contentsOf: new.appending(path: "usage.json"), encoding: .utf8) == "pins")
        #expect(try String(contentsOf: new.appending(path: "Templates/Letter.md"), encoding: .utf8) == "letter")
        #expect(try String(contentsOf: old.appending(path: "usage.json"), encoding: .utf8) == "pins")
        #expect(try FileManager.default.contentsOfDirectory(atPath: place.path).sorted() == ["Pathbar", "Whippet"])
    }

    @Test func neverOverWhatIsThere() throws {
        defer { try? FileManager.default.removeItem(at: place) }
        try write("old", old.appending(path: "usage.json"))
        try write("new", new.appending(path: "usage.json"))
        #expect(!EarlierName.bring(from: old, to: new))
        #expect(try String(contentsOf: new.appending(path: "usage.json"), encoding: .utf8) == "new")
    }

    @Test func nothingToBring() throws {
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        #expect(!EarlierName.bring(from: old, to: new))
        #expect(try FileManager.default.contentsOfDirectory(atPath: place.path).isEmpty)
    }

    @Test func newerSettingsWin() {
        let brought = EarlierName.settings(["preview": false, "listWidth": 300.0], under: ["preview": true])
        #expect(brought.keys.sorted() == ["listWidth"])
    }
}
