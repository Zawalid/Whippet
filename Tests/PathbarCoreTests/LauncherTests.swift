import FileIndex
import Foundation
import Testing

@testable import PathbarCore

private let home = "/Users/me"
private let warp = CommandList.warp
private let builder = ListBuilder(home: home, rules: IndexRules(home: home))

private func contents(_ path: String, _ folders: [String], _ files: [String] = []) -> FolderContents {
    FolderContents(path: path, items: folders.map { .init(name: $0, isFolder: true) } + files.map { .init(name: $0, isFolder: false, size: 1200) })
}

@Suite struct Navigation {
    private func at(_ path: String) -> Navigator { Navigator(home: home, place: .folder(path)) }

    @Test func goingUpHighlightsTheFolderLeft() {
        var nav = at(home + "/Projects/Embers")
        let step1 = nav.goUp()
        #expect(step1)
        #expect(nav.folder == home + "/Projects" && nav.reveal == home + "/Projects/Embers")
        let step2 = nav.goUp()
        #expect(step2 && nav.folder == home)
        let step3 = nav.goUp()
        #expect(step3 && nav.place == .start)
        let step4 = !nav.goUp()
        #expect(step4)
    }

    @Test func outsideHomeUpStopsAtTheTopOfTheDrive() {
        var nav = at("/Volumes/USB/Films")
        let step5 = nav.goUp()
        #expect(step5 && nav.folder == "/Volumes/USB")
        let step6 = nav.goUp()
        #expect(step6 && nav.place == .start)
        nav = at("/Applications")
        let step7 = nav.goUp()
        #expect(step7 && nav.folder == "/")
        let step8 = nav.goUp()
        #expect(step8 && nav.place == .start)
    }

    @Test func slashAfterTextEntersTheHighlightedFolder() {
        var nav = Navigator(home: home)
        let step9 = nav.edit("proj") == .changed
        #expect(step9)
        let step10 = nav.edit("proj/") == .enter
        #expect(step10)
        #expect(nav.text == "proj" && !nav.isPath)
        nav.goIn(home + "/Projects")
        #expect(nav.text.isEmpty && nav.query.isEmpty)
    }

    @Test(arguments: ["/", "~", "~/Proj", "/Applications", "'/a b'", "file:///a%20b"])
    func startsAPath(_ typed: String) {
        for start in [Navigator(home: home), at(home + "/Projects")] {
            var nav = start
            #expect(nav.edit(typed) == .changed && nav.isPath)
            #expect(nav.query.isEmpty)
        }
    }

    @Test func pastedPathsAreCleaned() {
        var nav = Navigator(home: home)
        _ = nav.edit("'/tmp/a b/c.txt'\n")
        #expect(nav.text == "/tmp/a b/c.txt")
        _ = nav.edit("~/My\\ Docs/x")
        #expect(nav.text == "~/My Docs/x")
        // A space being typed is not trimmed away.
        _ = nav.edit("~/My ")
        #expect(nav.text == "~/My " && nav.typedPath! == (home, "My "))
    }

    @Test func aRelativePathPastedInAFolder() {
        var nav = at(home + "/Projects")
        _ = nav.edit("Embers/docs/design.md")
        #expect(nav.text == "~/Projects/Embers/docs/design.md" && nav.isPath)
        #expect(nav.typedPath! == (home + "/Projects/Embers/docs", "design.md"))
        nav = at("/")
        _ = nav.edit("usr/bin")
        #expect(nav.text == "/usr/bin")
    }

    @Test func theFolderAndNameOfATypedPath() {
        func typed(_ text: String) -> (folder: String, name: String)? {
            var nav = at(home + "/Projects")
            _ = nav.edit(text)
            return nav.typedPath
        }
        #expect(typed("~")! == (home, ""))
        #expect(typed("/")! == ("/", ""))
        #expect(typed("~/Pro")! == (home, "Pro"))
        #expect(typed("~/Projects/")! == (home + "/Projects", ""))
        #expect(typed("~/Projects/..")! == (home, ""))
        #expect(typed("~/.")! == (home, "."))
        #expect(typed("projects") == nil)
    }

    @Test func editingThePath() {
        var nav = at(home + "/Projects")
        let step11 = nav.editPath()
        #expect(step11)
        #expect(nav.text == "~/Projects" && nav.isPath)
        // The folder became text, so clearing the text leaves it.
        var cleared = nav
        _ = cleared.edit("")
        #expect(!cleared.isPath && cleared.folder == nil)
        _ = nav.edit("emb")
        #expect(nav.folder == nil && nav.query == "emb")
        // A path typed by hand was never where the person was.
        nav = at(home + "/Projects")
        _ = nav.edit("~/")
        _ = nav.edit("")
        #expect(!nav.isPath && nav.folder == home + "/Projects")
        _ = nav.edit("emb")
        let withText = nav.editPath(withText: true)
        #expect(withText && nav.text == "~/Projects/emb")
        nav = at("/")
        _ = nav.edit("Lib")
        let atTop = nav.editPath(withText: true)
        #expect(atTop && nav.text == "/Lib")
        var start = Navigator(home: home)
        let step12 = !start.editPath()
        #expect(step12)
    }

    @Test func upFromATypedPathShowsItsFolder() {
        var nav = Navigator(home: home)
        _ = nav.edit("~/Projects/Emb")
        let step13 = nav.goUp()
        #expect(step13 && nav.folder == home + "/Projects" && nav.text.isEmpty)
    }

    @Test func textTypedBeforeFinderAnswersIsKept() {
        var nav = Navigator(home: home)
        _ = nav.edit("emb")
        nav.arrive(in: home + "/Projects", reveal: home + "/Projects/a.txt")
        #expect(nav.folder == home + "/Projects" && nav.query == "emb" && nav.reveal == nil)
        nav = Navigator(home: home)
        nav.arrive(in: home + "/Projects", reveal: home + "/Projects/a.txt")
        #expect(nav.reveal == home + "/Projects/a.txt")
    }

    @Test func commandWordsOnlyCountInsideAFolder() {
        var nav = Navigator(home: home)
        _ = nav.edit("warp")
        #expect(!nav.allowsCommands)
        nav = at(home)
        _ = nav.edit("warp")
        #expect(nav.allowsCommands)
        _ = nav.edit("./warp")
        #expect(!nav.allowsCommands && nav.query == "warp" && !nav.isPath)
    }
}

@Suite struct Lists {
    @Test func browsingStartsOnTheFirstItem() {
        let list = builder.browse(contents(home + "/P", ["b", "a", ".git"], ["z.txt", ".env"]), reveal: nil, searched: true)
        #expect(list.rows.map(\.name) == ["a", "b", "z.txt"] && list.initial == 0)
        // The folder itself is not a row, and is still there to act on.
        #expect(list.this?.kind == .thisFolder && list.this?.path == home + "/P")
        #expect(list.sections.map(\.title) == [""] && list.rows.allSatisfy(\.detail.isEmpty))
    }

    @Test func browsingBackHighlightsWhatWasLeft() {
        let folder = contents(home + "/P", ["a", "b", ".git"])
        #expect(builder.browse(folder, reveal: home + "/P/b", searched: true).initial == 1)
        // Even a hidden folder, so going up from it does not lose the place.
        let list = builder.browse(folder, reveal: home + "/P/.git", searched: true)
        #expect(list.rows[list.initial].name == ".git")
        #expect(builder.browse(folder, reveal: home + "/P/gone", searched: true).initial == 0)
        let empty = builder.browse(contents(home + "/P", []), reveal: nil, searched: true)
        #expect(empty.initial == LauncherList.folderItself && empty.rows.isEmpty && empty.this != nil && empty.note == "This folder is empty.")
    }

    @Test func namesWhatIsNotSearched() {
        #expect(builder.browse(contents(home + "/P", ["build", "src"]), reveal: nil, searched: true).note == "build is not searched.")
        #expect(builder.browse(contents(home + "/P", ["build", "node_modules", "src"]), reveal: nil, searched: true).note
            == "build and node_modules are not searched.")
        #expect(builder.browse(contents(home + "/P", ["src", ".git"]), reveal: nil, searched: true).note == nil)
    }

    @Test func typedPathGoesWhereItSays() {
        let folder = contents(home, ["Projects", "Projects old", "Public"], [".zshrc"])
        #expect(builder.typedPath(folder, name: "pro").rows.map(\.name) == ["Projects", "Projects old"])
        #expect(builder.typedPath(folder, name: "Projects old").rows.map(\.name) == ["Projects old"])
        #expect(builder.typedPath(folder, name: "").rows.map(\.name) == ["Home", "Projects", "Projects old", "Public"])
        #expect(builder.typedPath(folder, name: "").initial == 0)
        #expect(builder.typedPath(folder, name: ".").rows.map(\.name) == [".zshrc"])
        #expect(builder.typedPath(folder, name: "zzz").note != nil)
        // The exact name first, whatever the order.
        let files = contents(home, ["a b"], ["a"])
        #expect(builder.typedPath(files, name: "a").rows[0].name == "a")
    }

    @Test func searchGroupsAndCommand() {
        let results = SearchResults(
            here: [Hit(path: home + "/P/warp.txt", name: "warp.txt", isFolder: false, kind: .exact)],
            elsewhere: [Hit(path: home + "/Q/warp", name: "warp", isFolder: true, kind: .exact)])
        let list = builder.search("warp", in: home + "/P", contents: contents(home + "/P", [], ["warp.txt"]), results: results, command: warp, searched: true)
        #expect(list.sections.map(\.title) == ["Command", "In P", "Everywhere else"])
        #expect(list.rows[0].path == home + "/P" && list.initial == 0)
        #expect(list.rows[1].detail.isEmpty && list.rows[2].detail == "~/Q" && list.this == nil)
        let start = builder.search("warp", in: nil, contents: nil, results: results, command: nil, searched: true)
        #expect(start.sections.last?.title == "Results")
    }

    @Test func aKindAlone() {
        let folder = contents(home + "/P", [], ["a.png"])
        let found = SearchResults(here: [Hit(path: home + "/P/a.png", name: "a.png", isFolder: false, kind: .prefix)])
        #expect(builder.search("", in: home + "/P", contents: folder, results: found, command: nil, searched: true, kind: .pictures).rows.map(\.name) == ["a.png"])
        let none = builder.search("", in: home + "/P", contents: folder, results: SearchResults(), command: nil, searched: true, kind: .films)
        #expect(none.note == "Nothing found.\nOnly films are shown.")
        let named = builder.search("zz", in: nil, contents: nil, results: SearchResults(), command: nil, searched: true, kind: .today)
        #expect(named.note == "Nothing named \u{201C}zz\u{201D}.\nOnly what changed today is shown.")
    }

    @Test func saysWhyNothingWasFound() {
        let folder = contents(home + "/P", ["build"])
        let list = builder.search("zz", in: home + "/P", contents: folder, results: SearchResults(), command: nil, searched: true)
        #expect(list.note == "Nothing named \u{201C}zz\u{201D}.\nbuild is not searched.")
        let outside = builder.search("zz", in: "/Applications", contents: contents("/Applications", []), results: SearchResults(), command: nil, searched: false)
        #expect(outside.note?.contains("Folders inside Applications are not searched.") == true)
    }
}

@Suite struct Learning {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func recentHoldsWhatWasOpenedNotWalked() {
        var usage = Usage(home: home)
        #expect(usage.pinned.map(\.path) == [home, home + "/Desktop", home + "/Documents", home + "/Downloads"])
        usage.record(home + "/P", isFolder: true, opened: false, typed: "p", now: now)
        usage.record(home + "/a.txt", isFolder: false, opened: true, typed: "", now: now)
        usage.record(home + "/b.txt", isFolder: false, opened: true, typed: "", now: now + 1)
        usage.record(home + "/Documents", isFolder: true, opened: true, typed: "", now: now + 2)
        #expect(usage.recent().map(\.path) == [home + "/b.txt", home + "/a.txt"])
        #expect(usage.signal(for: "", now: now).items[home + "/P"]! > 0)
    }

    @Test func useFadesByHalfInThreeWeeks() {
        var usage = Usage(home: home)
        for _ in 0..<2 { usage.record("/a", isFolder: false, opened: true, typed: "", now: now) }
        var once = Usage(home: home)
        once.record("/a", isFolder: false, opened: true, typed: "", now: now)
        let later = now + Usage.halfLife
        #expect(abs(usage.signal(for: "", now: later).items["/a"]! - once.signal(for: "", now: now).items["/a"]!) < 0.001)
        #expect(usage.signal(for: "", now: now).items["/a"]! < 1)
    }

    @Test func aPickIsLearnedAfterTwoChoicesAndCanChange() {
        var usage = Usage(home: home)
        usage.record("/a", isFolder: true, opened: false, typed: "Pro ", now: now)
        #expect(usage.signal(for: "pro").picked == nil)
        usage.record("/a", isFolder: true, opened: false, typed: "pro", now: now)
        #expect(usage.signal(for: "PRO").picked == "/a")
        #expect(usage.signal(for: "pr").picked == nil)
        for _ in 0..<3 { usage.record("/b", isFolder: true, opened: false, typed: "pro", now: now) }
        #expect(usage.signal(for: "pro").picked == "/b")
    }

    @Test func pinsAndForgetting() throws {
        var usage = Usage(home: home)
        usage.setPinned(true, .init(path: "/x/y", isFolder: true))
        usage.record("/x/y/z", isFolder: false, opened: true, typed: "z", now: now)
        #expect(usage.isPinned("/x/y"))
        #expect(try JSONDecoder().decode(Usage.self, from: JSONEncoder().encode(usage)) == usage)
        usage.forget("/x")
        #expect(!usage.isPinned("/x/y") && usage.recent().isEmpty)
        usage.setPinned(false, .init(path: home, isFolder: true))
        #expect(usage.pinned.count == 3)
    }

    @Test func staysSmall() {
        var usage = Usage(home: home)
        for item in 0..<1700 { usage.record("/\(item)", isFolder: false, opened: true, typed: "t\(item)", now: now + Double(item)) }
        #expect(usage.items.count <= 1500 && usage.picks.count <= 1000 && usage.items["/1699"] != nil)
    }
}

@Suite struct Actions {
    private func titles(_ row: LauncherRow, pinned: Bool = false, trash: Bool = true) -> [String] {
        ItemAction.available(for: row, commands: [warp], isPinned: pinned, canChange: trash).map(\.title)
    }

    @Test func forEachKindOfRow() {
        let folder = titles(LauncherRow(path: "/a", name: "a", isFolder: true))
        #expect(folder.prefix(4) == ["Go in", "Open in Finder", "Open with", "Open in Warp"] && folder.last == "Move to Trash")
        #expect(titles(LauncherRow(path: "/a.txt", name: "a.txt", isFolder: false)).prefix(2) == ["Open", "Show in Finder"])
        #expect(titles(LauncherRow(kind: .thisFolder, path: "/a", name: "a", isFolder: true), pinned: true, trash: false).first == "Open in Finder")
        #expect(folder.contains("Folder size") && !folder.contains("Quick Look"))
        #expect(titles(LauncherRow(path: "/a", name: "a", isFolder: true), pinned: true).contains("Unpin"))
        #expect(titles(LauncherRow(kind: .command(warp), path: "/a", name: "a", isFolder: true)) == ["Open in Warp"])
    }

    @Test func inGroups() {
        let groups = ItemAction.available(for: LauncherRow(path: "/a.txt", name: "a.txt", isFolder: false), commands: [warp], isPinned: false, canChange: true).map(\.group)
        #expect(groups == groups.sorted() && Set(groups).count == 3 && groups.last == ItemAction.trash.group)
    }

    @Test func typingFilters() {
        #expect(ItemAction.matches("Move to Trash", "tra") && ItemAction.matches("Copy path", "cp") && !ItemAction.matches("Pin", "tra"))
    }
}
