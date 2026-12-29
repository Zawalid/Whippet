import FileIndex
import Foundation
import Testing
@testable import WhippetCore

private let home = "/Users/me"
private let builder = ListBuilder(home: home, rules: IndexRules(home: home))

private func hit(_ name: String, _ kind: InsideKind = .document, days: Double = 0, together: Bool = true) -> InsideHit {
    InsideHit(path: home + "/" + name, kind: kind, changed: Date(timeIntervalSince1970: 1_000_000 - days * 86_400), count: 1, line: 3, text: "a late fee", marks: [NSRange(location: 2, length: 8)], isTogether: together)
}

private func names(_ count: Int) -> LauncherList {
    var list = LauncherList()
    list.sections = [LauncherList.Section("Results", (0..<count).map { LauncherRow(kind: .item, path: home + "/n\($0).md", name: "n\($0).md", isFolder: false) })]
    return list
}

@Suite struct BesideNamesTests {
    @Test func namesComeFirst() {
        let found = InsideFound(hits: [hit("old.md", days: 9), hit("apart.md", together: false), hit("n0.md"), hit("new.md"), hit("mid.md", days: 3)])
        let list = builder.with(found, after: names(2))
        #expect(list.rows.map(\.name) == ["n0.md", "n1.md", "new.md", "mid.md", "old.md", "All 5 files"])
        #expect(list.sections.map(\.title) == ["Results", "Inside files"] && list.rows.last?.kind == .allInside && list.rows[2].hit?.line == 3)
        // Again, with other files.
        #expect(builder.with(InsideFound(hits: [hit("x.md")]), after: list).rows.map(\.name) == ["n0.md", "n1.md", "x.md"])
        #expect(builder.with(nil, after: list).rows.count == 2)
        #expect(builder.with(InsideFound(hits: [hit("x.md")], isMore: true), after: names(0)).rows.map(\.name) == ["x.md", "All 1+ files"])
    }

    @Test func theHighlightedOneStays() {
        let found = InsideFound(hits: [hit("a.md", days: 1), hit("b.md", days: 2), hit("new.md"), hit("c.md", days: 3)])
        #expect(builder.with(found, after: names(0), keeping: home + "/c.md").rows.map(\.name) == ["new.md", "a.md", "c.md", "All 4 files"])
        #expect(builder.with(found, after: names(0), keeping: home + "/gone.md").rows.map(\.name) == ["new.md", "a.md", "b.md", "All 4 files"])
    }

    @Test func aFileIsNotSaidTwice() {
        // The one that says it is among the names, so there is nothing to add but the way to see where.
        #expect(builder.with(InsideFound(hits: [hit("n0.md")]), after: names(1)).rows.map(\.name) == ["n0.md", "All 1 file"])
    }

    @Test func takesTheEmptyScreenAway() {
        var none = LauncherList()
        none.empty = EmptyScreen("Nothing", "")
        #expect(builder.with(InsideFound(hits: [hit("x.md")]), after: none).empty == nil && builder.with(InsideFound(), after: none).empty != nil)
    }
}

@Suite struct OnlyInsideTests {
    private func answer(_ hits: [InsideHit], _ progress: InsideProgress = .ready, folder: String? = nil) -> InsideAnswer { InsideAnswer(query: "late fee", found: InsideFound(hits: hits), folder: folder, progress: progress) }

    @Test func sortsByKind() {
        let hits = [hit("a.swift", .code), hit("s.png", .screenshot), hit("b.md", days: 2), hit("c.md")]
        #expect(builder.inside(answer(hits)).sections.map { [$0.title] + $0.rows.map(\.name) } == [["Documents", "c.md", "b.md"], ["Code", "a.swift"], ["Screenshots", "s.png"]])
        #expect(builder.inside(answer(hits, folder: home + "/w")).sections.map(\.title) == [""])
    }

    @Test func saysHowFarItIs() {
        var early = answer([hit("a.md"), hit("b.md")], .reading(38, isWaiting: false))
        let list = builder.inside(early)
        #expect(list.rows.isEmpty && list.empty?.title == "38 %" && list.empty?.choices.map(\.title) == ["Show the 2 files found so far", "Look for names instead"])
        early.showsSoFar = true
        #expect(builder.inside(early).rows.count == 2 && builder.inside(early).empty == nil && builder.inside(early).note?.contains("38 %") == true)
        // A folder is read on the spot.
        #expect(builder.inside(answer([hit("a.md")], .reading(38, isWaiting: true), folder: home + "/w")).rows.count == 1)
        #expect(builder.inside(answer([], .reading(0, isWaiting: true))).empty?.text.contains("plugged in") == true)
    }

    @Test func saysWhyThereIsNothing() {
        var none = answer([])
        none.fewer = ("fee", 18, false)
        #expect(builder.inside(none).empty?.title == "No file says \u{201C}late fee\u{201D}" && builder.inside(none).empty?.choices.first?.action == .type("fee"))
        var many = answer([])
        many.found.isMore = true
        #expect(builder.inside(many).empty?.title == "Too many files to look through")
        none.kind = .documents
        #expect(builder.inside(none).empty?.choices.map(\.action).contains(.showAllTypes) == true)
        #expect(builder.inside(answer([], .off)).empty?.choices.first?.action == .settings && builder.inside(answer([], .off, folder: home + "/w")).empty?.title.hasPrefix("No file says") == true)
        #expect(builder.insideStart(in: nil, progress: .ready).title == "Look inside your files" && builder.insideStart(in: home + "/w", progress: .off).title.hasPrefix("Look inside"))
    }
}

@Suite struct InsideTypedTests {
    @Test func takesFiltersOut() {
        #expect(InsideTyped("late fee .pdf").words == "late fee" && InsideTyped("late fee .pdf").filter?.endings == ["pdf"])
        #expect(InsideTyped("\u{201C}late .pdf fee\u{201D}").words == "\"late .pdf fee\"" && InsideTyped("\u{201C}late .pdf fee\u{201D}").filter == nil)
        #expect(InsideTyped("latte fee").filter == nil && InsideTyped.fewer(than: "\"late fee\"").first == "late fee" && InsideTyped.fewer(than: "latte fee").contains("fee"))
    }
}

@Suite struct EditorLineTests {
    @Test func aColonIsNotALine() {
        #expect(EditorLine.command("com.microsoft.VSCode", app: "/C.app", file: "/w/12:30/x.md", line: 7) == nil && EditorLine.command("com.apple.dt.Xcode", app: "/X.app", file: "/w/12:30/x.md", line: 7) != nil)
    }

    @Test func knowsHowToSayIt() {
        #expect(EditorLine.command("com.microsoft.VSCode", app: "/Applications/Code.app", file: "/a b.md", line: 4).map { [$0.program] + $0.words } == ["/Applications/Code.app/Contents/Resources/app/bin/code", "--goto", "/a b.md:4"])
        #expect(EditorLine.command("com.apple.dt.Xcode", app: "/X.app", file: "/a.swift", line: 10)?.words == ["--line", "10", "/a.swift"])
        #expect(EditorLine.command("com.apple.TextEdit", app: "/T.app", file: "/a.md", line: 1) == nil && EditorLine.command("com.microsoft.VSCode", app: "/C.app", file: "-x", line: 1) == nil)
    }
}

@Suite struct CopyTextTests {
    @Test func onlyForPictures() {
        func list(_ name: String, folder: Bool = false) -> [ItemAction] { ItemAction.available(for: LauncherRow(kind: .item, path: "/h/" + name, name: name, isFolder: folder), commands: [], isPinned: false, canChange: true) }
        #expect(list("a.PNG").contains(.copyText) && !list("a.md").contains(.copyText) && !list("a.png", folder: true).contains(.copyText))
    }
}
