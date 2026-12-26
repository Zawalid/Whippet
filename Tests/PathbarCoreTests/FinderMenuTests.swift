import FinderLink
import Foundation
import Testing
@testable import PathbarCore

private let home = "/Users/me"
private let invoice = NewFile.Template(path: "/T/Invoice.docx"), makefile = NewFile.Template(path: "/T/Makefile")
private let zed = Command(word: "z", title: "Open in Zed", target: .app(bundleID: "dev.zed.Zed"))
private let claude = Command(word: "claude", title: "Run claude in Warp", target: .shell("claude"))

private func clicked(
    _ items: [FinderMenu.Item], in folder: String? = home + "/P", background: Bool = false, parts: FinderMenu.Parts = .all,
    git: Set<String> = []
) -> FinderMenu {
    FinderMenu(
        folder: folder, items: items, isBackground: background, parts: parts, commands: [CommandList.warp, zed, claude],
        templates: [invoice, makefile], home: home, hasGit: { git.contains($0) })
}

private func folder(_ name: String) -> FinderMenu.Item { .init(path: home + "/P/" + name, isFolder: true) }
private func file(_ name: String) -> FinderMenu.Item { .init(path: home + "/P/" + name, isFolder: false) }

extension FinderMenu {
    /// What an entry does, by the titles on the way to it.
    fileprivate func action(_ part: String, _ title: String) -> Action? {
        entries.first { $0.title.hasPrefix(part) }?.entries.first { $0.title == title }?.choice.map { actions[$0] }
    }
}

@Suite struct FinderMenus {
    @Test func theBackgroundIsTheFolderShown() {
        // Something may still be selected in the window.
        let menu = clicked([file("a.md")], background: true)
        #expect(menu.entries.map(\.title) == ["New file", "Open in", "Copy path"])
        #expect(menu.entries[0].entries.map(\.title) == ["Text file", "Markdown file", "Invoice", "Makefile"])
        #expect(menu.entries[1].entries.map(\.title) == ["Warp", "Zed", "Run claude in Warp"])
        #expect(menu.action("New", "Text file") == .new(folder: home + "/P", template: nil, ending: "txt"))
        #expect(menu.action("New", "Invoice") == .new(folder: home + "/P", template: invoice, ending: "docx"))
        #expect(menu.action("Open", "Warp") == .run(CommandList.warp, [.init(path: home + "/P", isFolder: true)]))
        #expect(menu.action("Copy", "Plain") == .copy(home + "/P"))
        #expect(menu.actions.count == 9)
    }

    @Test func oneFolder() {
        let menu = clicked([folder("Embers")])
        #expect(menu.entries[0].title == "New file in Embers")
        #expect(menu.action("New", "Markdown file") == .new(folder: home + "/P/Embers", template: nil, ending: "md"))
        #expect(menu.action("Open", "Zed") == .run(zed, [folder("Embers")]))
        #expect(menu.action("Copy", "For the shell") == .copy("'\(home)/P/Embers'"))
    }

    @Test func oneFile() {
        let menu = clicked([file("a.md")])
        #expect(menu.entries[0].title == "New file" && menu.action("New", "Text file") == .new(folder: home + "/P", template: nil, ending: "txt"))
        #expect(menu.action("Open", "Run claude in Warp") == .run(claude, [file("a.md")]))
        // Opened up in a list, it is in another folder than the window shows.
        #expect(clicked([file("sub/a.md")]).action("New", "Text file") == .new(folder: home + "/P/sub", template: nil, ending: "txt"))
        // Found by a search, which has no folder.
        #expect(clicked([file("a.md")], in: nil).action("New", "Text file") == .new(folder: home + "/P", template: nil, ending: "txt"))
    }

    @Test func several() {
        let items = [file("it's.md"), folder("b")]
        let menu = clicked(items, git: [home + "/P"])
        #expect(menu.entries.map(\.title) == ["New file", "Open in", "Copy path"])
        #expect(menu.entries[1].entries.map(\.title) == ["Zed"] && menu.action("Open", "Zed") == .run(zed, items))
        #expect(menu.action("Copy", "Plain") == .copy("\(home)/P/it's.md\n\(home)/P/b"))
        #expect(menu.action("Copy", "For the shell") == .copy("'\(home)/P/it'\\''s.md' '\(home)/P/b'"))
        #expect(menu.action("Copy", "In the project") == .copy("it's.md\nb"))
        // In different folders there is no one place for a new file.
        #expect(clicked([file("a"), file("c/b")]).entries.map(\.title) == ["Open in", "Copy path"])
    }

    @Test func theProjectPathOnlyInAProject() {
        #expect(clicked([file("a.md")]).action("Copy", "In the project") == nil)
        #expect(clicked([file("a.md")], git: [home]).action("Copy", "In the project") == .copy("P/a.md"))
        #expect(clicked([file("a.md"), .init(path: "/x", isFolder: false)], git: [home]).action("Copy", "In the project") == nil)
    }

    @Test func nothingToActOn() {
        #expect(clicked([], in: nil).entries.isEmpty)
        #expect(clicked([]).entries.isEmpty)
        #expect(clicked([], in: nil, background: true).entries.isEmpty)
        #expect(clicked([], in: home + "/.Trash", background: true).entries.isEmpty)
        #expect(clicked([.init(path: home + "/.Trash/a", isFolder: false)]).entries.isEmpty)
    }

    @Test func eachPartCanBeTurnedOff() {
        #expect(clicked([file("a")], parts: []).entries.isEmpty)
        #expect(clicked([file("a")], parts: .copyPath).entries.map(\.title) == ["Copy path"])
        #expect(clicked([file("a")], parts: [.newFile, .openIn]).entries.map(\.title) == ["New file", "Open in"])
    }

    @Test func templatesOfTheSameNameAreToldApart() {
        let templates = ["Letter.md", "Letter.docx", "Text file.txt", "Note.md"].map { NewFile.Template(path: "/T/" + $0) }
        let menu = FinderMenu(
            folder: home, items: [], isBackground: true, parts: .newFile, commands: [], templates: templates, home: home, hasGit: { _ in false })
        #expect(menu.entries[0].entries.map(\.title) == ["Text file", "Markdown file", "Letter.md", "Letter.docx", "Text file.txt", "Note"])
    }

    @Test func aLongFolderNameIsShortened() {
        let title = clicked([folder(String(repeating: "a", count: 60) + "z")]).entries[0].title
        #expect(title.count < 50 && title.hasSuffix("z") && title.contains("\u{2026}"))
    }

    @Test func everyChoiceIsItsOwn() {
        let choices = clicked([file("a.md")]).entries.flatMap(\.entries).compactMap(\.choice)
        #expect(choices == Array(0..<choices.count) && choices.count == clicked([file("a.md")]).actions.count)
    }
}

@Suite struct UntitledFiles {
    @Test func takesTheNextNumberAndNeverOverwrites() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pathbar-untitled-\(UUID().uuidString)").path(percentEncoded: false)
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        try "mine".write(toFile: folder + "/Untitled.txt", atomically: true, encoding: .utf8)
        try "from".write(toFile: folder + "/Makefile", atomically: true, encoding: .utf8)
        #expect(try NewFile.makeUntitled(in: folder, ending: "txt", from: nil) == folder + "/untitled 2.txt")
        #expect(try NewFile.makeUntitled(in: folder, ending: "txt", from: nil) == folder + "/untitled 3.txt")
        #expect(try NewFile.makeUntitled(in: folder, ending: "md", from: nil) == folder + "/untitled.md")
        let template = NewFile.Template(path: folder + "/Makefile")
        #expect(try NewFile.makeUntitled(in: folder, ending: "", from: template) == folder + "/Makefile 2")
        #expect(try String(contentsOfFile: folder + "/Makefile 2", encoding: .utf8) == "from")
        #expect(try String(contentsOfFile: folder + "/Untitled.txt", encoding: .utf8) == "mine")
        #expect(throws: NewFile.Failure.folderGone) { try NewFile.makeUntitled(in: folder + "/no", ending: "txt", from: nil) }
    }
}
