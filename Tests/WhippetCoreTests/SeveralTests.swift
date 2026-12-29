import FileIndex
import Foundation
import Testing

@testable import WhippetCore

private let file = LauncherRow(path: "/h/a.txt", name: "a.txt", isFolder: false)
private let folder = LauncherRow(path: "/h/b", name: "b", isFolder: true)
private let editor = Command(word: "zed", title: "Open in Zed", target: .app(bundleID: "dev.zed.Zed"))
private let warp = Command(word: "warp", title: "Open in Warp", target: .warp)

@Suite struct ActionsForSeveral {
    @Test func onlyWhatWorksForAll() {
        let titles = ItemAction.available(forSeveral: [file, folder], commands: [warp, editor], canChange: true).map { $0.title(count: 2) }
        #expect(titles == ["Open 2 items", "Show in Finder", "AirDrop", "Share", "Open in Zed", "Zip", "Copy paths", "Copy files", "Rename 2 items", "Move to", "Copy to", "Move to Trash"])
        let kept = ItemAction.available(forSeveral: [file, folder], commands: [], canChange: false)
        #expect(!kept.contains(.rename) && !kept.contains(.moveTo) && !kept.contains(.trash) && kept.contains(.copyTo))
    }

    @Test func newFilesFromWhatSuitsThem() {
        func made(_ names: String...) -> [String] {
            let rows = names.map { LauncherRow(path: "/h/" + $0, name: $0, isFolder: false) }
            let all = rows.count > 1 ? ItemAction.available(forSeveral: rows, commands: [], canChange: true) : ItemAction.available(for: rows[0], commands: [], isPinned: false, canChange: true)
            return all.filter { $0.group == 1 }.map(\.title)
        }
        #expect(made("a.png", "b.HEIC") == ["Make smaller", "Convert to", "Zip"] && made("a.jpg") == ["Make smaller", "Convert to", "Zip"] && made("a.gif") == ["Convert to", "Zip"])
        #expect(made("a.pdf", "b.pdf") == ["Join PDFs", "Zip"] && made("a.pdf") == ["Zip"] && made("a.pdf", "b.png") == ["Zip"])
        #expect(made("a.zip") == ["Unzip"] && made("a.zip", "b.tar.gz") == ["Unzip"] && made("a.zip", "b.txt") == ["Zip"] && made("a.svg") == ["Zip"])
        #expect(Make.formats(for: ["a.png", "b.png"]).map { $0.title(count: 2) } == ["JPEG", "HEIC", "One PDF"] && Make.formats(for: ["a.heic"]).map { $0.title(count: 1) } == ["JPEG", "PNG", "PDF"])
        #expect(Make.formats(for: ["a.png", "b.jpg"]).count == 4)
        let disk = LauncherRow(kind: .thisFolder, path: "/", name: "Macintosh HD", isFolder: true)
        #expect(!ItemAction.available(for: disk, commands: [], isPinned: false, canChange: false).contains(.make(.zip)))
    }

    @Test func oneFileHasRenameToo() {
        let all = ItemAction.available(for: file, commands: [], isPinned: false, canChange: true)
        #expect(all.contains(.rename) && all.contains(.moveTo) && all.contains(.copyTo) && all.last == .trash)
        let stays = ItemAction.available(for: folder, commands: [], isPinned: false, canChange: false)
        #expect(!stays.contains(.rename) && !stays.contains(.moveTo) && !stays.contains(.trash) && stays.contains(.copyTo))
        let this = ItemAction.available(for: LauncherRow(kind: .thisFolder, path: "/h", name: "h", isFolder: true), commands: [], isPinned: false, canChange: false)
        #expect(!this.contains(.rename) && !this.contains(.copyTo))
    }
}

@Suite struct ChoosingAFolder {
    private let builder = ListBuilder(home: "/h", rules: IndexRules(home: "/h"))

    @Test func theLastUsedFirst() {
        var usage = Usage(home: "/h")
        usage.record("/h/old", isFolder: true, opened: false, typed: "", now: Date(timeIntervalSince1970: 1000))
        usage.record("/h/file.txt", isFolder: false, opened: true, typed: "", now: Date(timeIntervalSince1970: 1500))
        usage.record("/h/Desktop", isFolder: true, opened: true, typed: "", now: Date(timeIntervalSince1970: 2000))
        #expect(usage.folders().map(\.path) == ["/h/Desktop", "/h/old", "/h", "/h/Documents", "/h/Downloads"])
        let list = builder.folders(usage.folders())
        #expect(list.sections.map(\.title) == ["Folders"] && list.rows.first?.name == "Desktop" && list.rows.allSatisfy(\.isFolder))
    }
}

@Suite struct ChangedLists {
    private let list = ListBuilder(home: "/h", rules: IndexRules(home: "/h")).browse(
        FolderContents(path: "/h", items: ["a", "b", "c"].map { .init(name: $0, isFolder: false) }), reveal: nil, searched: true)

    @Test func aRowIsRenamedInPlace() {
        var list = list
        list.rename("/h/b", to: "/h/z")
        #expect(list.rows.map(\.name) == ["a", "z", "c"] && list.rows[1].id == "/h/z")
    }

    @Test func rowsThatLeft() {
        var list = list
        list.remove(["/h/a", "/h/c"])
        #expect(list.rows.map(\.name) == ["b"] && list.sections.last?.count == "1 item")
        list.remove(["/h/b"])
        #expect(list.sections.isEmpty && list.this != nil)
    }
}

@Suite struct WorkMessages {
    private func words(_ done: Int, _ refused: [(String, FileWork.Problem)], copy: Bool = false) -> String {
        var result = FileWork.Result()
        for number in 0..<done { result.done.append(.init(from: "/a/f\(number).txt", to: "/b/f\(number).txt", identity: .init(device: 1, number: 1))) }
        result.refused = refused.map { ("/a/" + $0.0, $0.1) }
        return result.words(isCopy: copy, into: "Papers")
    }

    @Test func all() {
        #expect(words(1, []) == "Moved f0.txt to Papers.")
        #expect(words(3, [], copy: true) == "Copied 3 items to Papers.")
        #expect(words(0, [("x", .taken)]) == "x is already there. Nothing was moved.")
        #expect(words(2, [("x", .taken)]) == "Moved 2 of 3 to Papers. x is already there.")
        #expect(words(1, [("x", .taken), ("y", .gone), ("z", .taken)], copy: true) == "Copied 1 of 4 to Papers. x is already there. 2 more were left.")
        #expect(words(1, [("x", .stopped), ("y", .stopped)]) == "Stopped. Moved 1 of 3 to Papers.")
        #expect(words(0, [("x", .stopped)], copy: true) == "Stopped. Nothing was copied.")
    }
}
