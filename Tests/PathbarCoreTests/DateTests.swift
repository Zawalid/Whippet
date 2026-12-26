import FileIndex
import Foundation
import Testing

@testable import PathbarCore

private let home = "/Users/me"
private let calendar = { var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "Africa/Casablanca")!; return calendar }()
private func date(_ text: String) -> Date { try! Date(text + ":00Z", strategy: .iso8601) }
private let now = date("2026-12-26T14:00")

@Suite struct TypedSearches {
    private func typed(_ text: String) -> TypedSearch { TypedSearch(text, now: now, calendar: calendar) }

    @Test func endings() {
        #expect(typed("sun .png").filter == SearchFilter(endings: ["png"]) && typed("sun .png").words == "sun")
        #expect(typed(".PNG sun .jpg").filter == SearchFilter(endings: ["png", "jpg"]))
        #expect(typed("backup .tar.gz").filter == SearchFilter(endings: ["tar.gz"]))
        #expect(typed(".png").words.isEmpty && typed(".png").filter != nil)
    }

    @Test(arguments: ["plan 2.0", "sun", "today", "week", "folder", "today week", "..", ".", "a..b", "readme.md", "new .env", "new report today", "todayish x", "Dr. Smith"])
    func whatIsOnlyAName(_ text: String) {
        #expect(typed(text).filter == nil && typed(text).words == text && typed(text).ranges.isEmpty)
    }

    @Test func words() {
        #expect(typed("folder embers").filter == SearchFilter(isFolder: true) && typed("folder embers").words == "embers")
        #expect(typed("Image .png").filter == SearchFilter(endings: ["png"], isImage: true))
        #expect(typed("today report").filter == SearchFilter(since: date("2026-12-26T00:00")))
        #expect(typed("report yesterday").filter == SearchFilter(since: date("2026-12-25T00:00"), before: date("2026-12-26T00:00")))
        #expect(typed("report week").filter == SearchFilter(since: date("2026-12-20T00:00")))
        #expect(typed("folder embers").plain == "folder embers")
    }

    @Test func whereTheyAre() {
        #expect(typed("été .png  today").ranges == [NSRange(location: 4, length: 4), NSRange(location: 10, length: 5)])
    }
}

@Suite struct KindFilters {
    @Test func each() {
        #expect(KindFilter.folders.filter(now: now, calendar: calendar) == SearchFilter(isFolder: true))
        #expect(KindFilter.pictures.filter(now: now, calendar: calendar) == SearchFilter(isImage: true))
        #expect(KindFilter.today.filter(now: now, calendar: calendar) == SearchFilter(since: date("2026-12-26T00:00")))
        #expect(KindFilter.week.filter(now: now, calendar: calendar) == SearchFilter(since: date("2026-12-20T00:00")))
        for kind in [KindFilter.documents, .code, .films] { #expect(kind.filter(now: now, calendar: calendar).endings.contains(String(kind.word.dropFirst()))) }
    }

    /// The word beside each one does the same when it is typed.
    @Test func whatIsTypedWins() {
        let endings = SearchFilter(endings: ["png"])
        #expect(KindFilter.documents.filter(with: endings, now: now, calendar: calendar) == endings)
        #expect(KindFilter.today.filter(with: endings, now: now, calendar: calendar) == SearchFilter(endings: ["png"], since: date("2026-12-26T00:00")))
        #expect(KindFilter.pictures.filter(with: SearchFilter(since: now), now: now, calendar: calendar) == SearchFilter(isImage: true, since: now))
        #expect(KindFilter.folders.filter(with: nil, now: now, calendar: calendar) == SearchFilter(isFolder: true))
    }
}

@Suite struct NewestFirst {
    private let builder = ListBuilder(home: home, rules: IndexRules(home: home))

    private func item(_ name: String, _ changed: String, isFolder: Bool = false) -> FolderContents.Item {
        FolderContents.Item(name: name, isFolder: isFolder, size: 5, modified: date(changed))
    }

    private var contents: FolderContents {
        FolderContents(path: home + "/Downloads", items: [
            item("a.txt", "2026-12-21T10:00"), item("b.txt", "2026-12-26T09:00"), item("c", "2026-12-26T11:00", isFolder: true), item("d.txt", "2026-12-25T23:59"),
            item("e.txt", "2026-12-01T10:00"), item(".hidden", "2026-12-26T12:00"), item("f.txt", "2027-01-01T10:00"),
        ])
    }

    @Test func groups() {
        let list = builder.browse(contents, reveal: nil, searched: true, newest: now, calendar: calendar)
        #expect(list.sections.map(\.title) == ["Today", "Yesterday", "This week", "Earlier"])
        #expect(list.rows.map(\.name) == ["f.txt", "c", "b.txt", "d.txt", "a.txt", "e.txt"])
        #expect(list.initial == 0 && list.rows[1].date == date("2026-12-26T11:00"))
    }

    @Test func theItemJustLeftIsHighlighted() {
        #expect(builder.browse(contents, reveal: home + "/Downloads/d.txt", searched: true, newest: now, calendar: calendar).initial == 3)
    }

    @Test func byNameNothingChanges() {
        let list = builder.browse(contents, reveal: nil, searched: true)
        #expect(list.sections.map(\.title) == [""] && list.rows[0].name == "c" && list.rows.allSatisfy { $0.date == nil })
    }

    @Test func labels() {
        func label(_ text: String) -> String { DateGroups.label(date(text), now: now, calendar: calendar) }
        #expect(label("2026-12-26T09:05") == "09:05")
        #expect(label("2026-12-25T18:40") == "Yesterday 18:40")
        #expect(label("2026-12-21T10:00") == "Mon 10:00")
        #expect(label("2026-12-01T10:00") == "1 Dec")
        #expect(label("2024-02-29T10:00") == "29 Feb 2024")
    }

    @Test func inDetails() {
        func said(_ text: String) -> String { DateGroups.sentence(date(text), now: now, calendar: calendar) }
        #expect(said("2026-12-26T09:05") == "Today at 09:05")
        #expect(said("2026-12-25T18:40") == "Yesterday at 18:40")
        #expect(said("2026-12-03T10:00") == "3 December 2026")
        // A clock that was wrong when the file was made.
        #expect(said("2027-03-02T09:00") == "2 March 2027")
    }

    @Test func howLongAgo() {
        func said(_ text: String) -> String { DateGroups.ago(date(text), now: now) }
        #expect(said("2026-12-26T14:00") == "now" && said("2026-12-26T14:05") == "now")
        #expect(said("2026-12-26T13:56") == "4 min" && said("2026-12-26T12:01") == "1 h")
        #expect(said("2026-12-25T23:00") == "15 h" && said("2026-12-24T13:00") == "2 d")
    }
}

@Suite struct JustArrived {
    private func item(_ name: String, _ added: String?) -> FolderContents.Item {
        FolderContents.Item(name: name, isFolder: false, size: 1, modified: date("2020-01-01T00:00"), added: added.map(date))
    }

    @Test func theLastFourOfTheLastSevenDays() {
        let places = [
            FolderContents(path: home + "/Desktop", items: [item("one.png", "2026-12-26T13:00"), item("old.png", "2026-12-18T13:00"), item(".DS_Store", "2026-12-26T13:59")]),
            FolderContents(path: home + "/Downloads", items: [
                item("two.zip", "2026-12-25T13:00"), item("three.pdf", "2026-12-24T13:00"), item("four.pdf", "2026-12-23T13:00"), item("five.pdf", "2026-12-22T13:00"),
                item("film.mov.crdownload", "2026-12-26T13:58"), item("page.html.part", "2026-12-26T13:58"), item("x.download", "2026-12-26T13:58"), item("nodate", nil),
            ]),
        ]
        let found = Arrivals.pick(places, now: now)
        #expect(found.map(\.name) == ["one.png", "two.zip", "three.pdf", "four.pdf"])
        #expect(found[0].path == home + "/Desktop/one.png" && found[0].date == date("2026-12-26T13:00"))
    }

    @Test func comeAfterThePins() {
        let builder = ListBuilder(home: home, rules: IndexRules(home: home))
        let arrived = [LauncherRow(path: home + "/Desktop/one.png", name: "one.png", isFolder: false, date: now)]
        let recent = [Usage.Place(path: home + "/Desktop/one.png", isFolder: false), Usage.Place(path: home + "/a", isFolder: false)]
        let list = builder.start(pinned: [.init(path: home, isFolder: true)], recent: recent, arrived: arrived, now: now)
        #expect(list.sections.map(\.title) == ["Pinned", "Just arrived", "Recent"])
        // Once is enough.
        #expect(list.rows.map(\.name) == ["Home", "one.png", "a"])
        // Pins are known by name; what is recent can have the name of something else.
        #expect(list.rows.map(\.detail) == ["", "now", "~"] && list.rows[1].date == nil)
    }
}

@Suite struct FilteredLists {
    private let builder = ListBuilder(home: home, rules: IndexRules(home: home))
    private func hit(_ path: String, _ kind: MatchKind = .prefix, isFolder: Bool = false) -> Hit {
        Hit(path: home + "/" + path, name: (path as NSString).lastPathComponent, isFolder: isFolder, kind: kind)
    }

    @Test func plainMatchesComeAfter() {
        let list = builder.search(
            "folder embers", in: nil, contents: nil, results: SearchResults(elsewhere: [hit("x/Embers", isFolder: true)]), command: nil, searched: true,
            plain: SearchResults(elsewhere: [hit("embers folder.txt"), hit("x/Embers", isFolder: true)]))
        #expect(list.sections.map(\.title) == ["Results", "Named \u{201C}folder embers\u{201D}"])
        #expect(list.rows.map(\.name) == ["Embers", "embers folder.txt"])
    }

    @Test func aFileReallyNamedLikeAnEndingComesFirst() {
        let list = builder.search(
            ".env", in: nil, contents: nil, results: SearchResults(elsewhere: [hit("p/prod.env"), hit("p/.env")]), command: nil, searched: true,
            plain: SearchResults(elsewhere: [hit("p/.env", .exact), hit("q/.env.local", .exact)]))
        #expect(list.rows.map(\.name) == [".env", ".env.local", "prod.env"])
    }

    @Test func saysWhyThereIsNothing() {
        let list = builder.search("sun .png", in: nil, contents: nil, results: SearchResults(), command: nil, searched: true, plain: SearchResults())
        #expect(list.rows.isEmpty && list.note?.hasPrefix("Nothing named \u{201C}sun .png\u{201D}.") == true)
    }
}
