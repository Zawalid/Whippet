import FileIndex
import Foundation
import Testing

@testable import PathbarCore

private let home = "/Users/me"
private let builder = ListBuilder(home: home, rules: IndexRules(home: home))

private func contents(_ path: String, _ folders: [String] = [], _ files: [String] = []) -> FolderContents {
    FolderContents(path: path, items: folders.map { .init(name: $0, isFolder: true) } + files.map { .init(name: $0, isFolder: false, size: 1200) })
}

private func miss(_ query: String, _ change: (inout Miss) -> Void = { _ in }) -> EmptyScreen {
    var miss = Miss(query: query)
    change(&miss)
    return builder.nothingFound(miss)
}

@Suite struct EmptyScreens {
    @Test func nothingNamedLikeThis() {
        let screen = miss("invoice 2027") { $0.fewer = ("invoice", 6) }
        #expect(screen.title == "\u{201C}invoice 2027\u{201D}" && screen.text == "No file or folder has this in its name.")
        #expect(screen.choices.map(\.action) == [.searchInFinder("invoice 2027"), .type("invoice")])
        #expect(screen.choices[1].detail == "6 found")
        #expect(miss("a b") { $0.fewer = ("a", 50) }.choices[1].detail == "50+ found")
    }

    @Test func finderGetsTheWordsWithoutFilters() {
        #expect(miss("sun .png").choices.map(\.action) == [.searchInFinder("sun")])
        #expect(miss("sun .png").text == "Nothing fits all of this.")
        #expect(miss(".png").choices.isEmpty)
    }

    @Test func aKindInTheWay() {
        let screen = miss("sunset") { ($0.kind, $0.others) = (.films, 4) }
        #expect(screen.title == "No films named \u{201C}sunset\u{201D}" && screen.text == "4 other things have this name.")
        #expect(screen.choices.map(\.action) == [.showAllTypes, .searchInFinder("sunset")])
        #expect(miss("a") { ($0.kind, $0.others) = (.code, 1) }.text == "1 other thing has this name.")
        #expect(miss("a") { ($0.kind, $0.others) = (.today, 1) }.title == "Nothing named \u{201C}a\u{201D} changed today")
        // Without the kind there is nothing either, so it is not the reason.
        #expect(miss("zz") { $0.kind = .films }.title == "\u{201C}zz\u{201D}")
        let alone = miss("") { $0.kind = .films }
        #expect(alone.title == "No films found" && alone.choices.map(\.action) == [.showAllTypes])
    }

    @Test func saysWhatWasNotSearched() {
        let folder = contents(home + "/P", ["build"])
        #expect(builder.unsearchedReason(in: home + "/P", contents: folder, searched: true) == "build is not searched.")
        #expect(builder.unsearchedReason(in: "/Applications", contents: nil, searched: false) == "Folders inside Applications are not searched.")
        #expect(miss("zz") { $0.reason = "build is not searched." }.text == "build is not searched.")
        let limited = miss("zz") { $0.hasFullDiskAccess = false }
        #expect(limited.text.contains("Full Disk Access") && limited.choices.first?.action == .systemSettings)
        #expect(miss("zz") { $0.index = .reading(1200) }.text.hasPrefix("Not found yet. "))
        #expect(miss("zz") { $0.index = .erased }.choices.map(\.action) == [.settings])
        #expect(miss("zz") { $0.index = .failed }.choices.map(\.action) == [.systemSettings])
    }

    @Test func anEmptyFolder() {
        let screen = builder.emptyFolder(contents(home + "/Lopper"), made: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(screen.title == "Lopper is empty" && screen.text.hasPrefix("Made on ") && screen.picture == .folder(home + "/Lopper"))
        #expect(screen.choices.map(\.action) == [.newFile, .openInFinder(home + "/Lopper")])
        #expect(screen.offering(copied: 0) == screen)
        #expect(screen.offering(copied: 2).choices.map(\.title) == ["New file", "Paste 2 files here", "Open in Finder"])
        #expect(screen.offering(copied: 1).choices[1].title == "Paste 1 file here")
        #expect(miss("zz").offering(copied: 2) == miss("zz"))
        // Finder's own hidden file does not count.
        #expect(builder.emptyFolder(contents(home + "/P", [".git"], [".env", ".DS_Store"])).text == "It only holds 2 hidden items.")
    }

    @Test func whileMoving() {
        let folder = contents(home + "/Documents/Studies", [], ["a", "b", ".c"])
        let screen = builder.noFolders(in: folder, putting: Putting(name: "Contract.pdf", isCopy: false))
        #expect(screen.title == "No folders in Studies" && screen.text == "It holds 2 files.")
        #expect(screen.choices.map(\.title) == ["Move Contract.pdf here", "Back to Documents"] && screen.choices[0].short == "Move here")
        #expect(builder.noFolders(in: contents(home), putting: Putting(name: "a", isCopy: true)).choices.map(\.title) == ["Copy a here"])
        let none = miss("zz") { $0.putting = Putting(name: "a", isCopy: false) }
        #expect(none.text == "No folder has this in its name." && none.choices.isEmpty)
    }

    @Test func nothingClosesThePanelWhileMoving() {
        let locked = builder.whileMoving(builder.unreadable(home + "/P/x", isForbidden: true), in: home + "/P/x")
        #expect(locked.choices.map(\.action) == [.goUp])
        #expect(builder.whileMoving(builder.closed(home + "/Documents"), in: home + "/Documents").choices.map(\.action) == [.searchEverywhere])
        #expect(builder.whileMoving(miss("zz") { $0.hasFullDiskAccess = false }, in: nil).choices.isEmpty)
    }

    @Test func aFolderThatIsGone() {
        let screen = builder.gone(home + "/P/Old site", isTyped: false, nearest: home + "/P")
        #expect(screen.title == "Old site is no longer here" && screen.choices.map(\.title) == ["Go to P", "Search everywhere"])
        #expect(builder.gone("/Volumes/USB/x", isTyped: false, nearest: nil).text == "Its drive is not connected.")
        let typed = builder.gone(home + "/nope", isTyped: true, nearest: home)
        #expect(typed.title == "No folder \u{201C}nope\u{201D}" && typed.text == "Nothing is at ~/nope." && typed.choices[0].title == "Go to Home")
    }

    @Test func theFirstStart() {
        #expect(!builder.reading(0).isCount)
        #expect(builder.reading(214_380).isCount && builder.reading(214_380).title == 214_380.formatted())
        #expect(builder.start(pinned: [], recent: []).empty == builder.nothingYet())
        #expect(builder.folders([]).empty?.title == "Type to find a folder")
    }

    @Test func fewerWords() {
        #expect(Miss.fewer(than: "invoice").isEmpty)
        #expect(Miss.fewer(than: "invoice 2027") == ["invoice", "2027"])
        #expect(Miss.fewer(than: "rent  march 2027") == ["rent march", "rent 2027", "march 2027", "march", "rent"])
        // The filter can be what is wrong, but it is no search on its own.
        #expect(Miss.fewer(than: "sunset .mov") == ["sunset"])
    }
}

@Suite struct OtherKeyboards {
    private static func layout(_ language: String, _ plain: [String], shifted: [String] = []) -> Keyboard {
        var writes: [Keyboard.Key: String] = [.init(49): " "]
        for (code, text) in plain.enumerated() { writes[.init(UInt16(code))] = text }
        for (code, text) in shifted.enumerated() { writes[.init(UInt16(code), isShifted: true)] = text }
        return Keyboard(language: language, writes: writes)
    }

    // p r o j e c t s b q a
    private let english = layout("English", ["p", "r", "o", "j", "e", "c", "t", "s", "b", "q", "a"], shifted: ["P", "R"])
    private let arabic = layout("Arabic", ["ح", "ق", "خ", "ت", "ث", "ؤ", "ف", "س", "لا", "ض", "ش"])
    private let french = layout("French", ["p", "r", "o", "j", "e", "c", "t", "s", "b", "a", "q"])

    @Test func theSameKeys() {
        #expect(Keyboard.readings(of: "حقختثؤفس", on: [english, arabic]) == [.init(language: "English", text: "projects")])
        #expect(Keyboard.readings(of: "projects", on: [english, arabic]) == [.init(language: "Arabic", text: "حقختثؤفس")])
        #expect(Keyboard.readings(of: "ؤخ حق", on: [english, arabic]).map(\.text) == ["co pr"])
    }

    @Test func oneKeyForTwoLetters() {
        #expect(Keyboard.readings(of: "لاث", on: [english, arabic]).map(\.text) == ["be"])
    }

    @Test func betweenLatinKeyboards() {
        #expect(Keyboard.readings(of: "qpr", on: [english, french]).map(\.text) == ["apr"])
        // Alike on both, there is nothing else to try.
        #expect(Keyboard.readings(of: "projects", on: [english, french]).isEmpty)
    }

    @Test func whatNoKeyWrites() {
        #expect(Keyboard.readings(of: "日本", on: [english, arabic]).isEmpty)
        #expect(Keyboard.readings(of: "P", on: [english, arabic]).isEmpty)
        #expect(Keyboard.readings(of: "projects", on: []).isEmpty)
    }
}
