import CoreGraphics
import FileIndex
import Foundation
import Testing
@testable import PathbarCore

private func folder(_ names: [String], folders: [String] = []) -> FolderContents {
    FolderContents(path: "/w", items: names.map { .init(name: $0, isFolder: false) } + folders.map { .init(name: $0, isFolder: true) })
}

@Suite struct PictureGridTests {
    @Test func suitsFoldersOfPictures() {
        let four = ["a.png", "b.JPG", "c.heic", "d.webp"]
        #expect(PictureGrid.suits(folder(four)))
        #expect(!PictureGrid.suits(folder(["a.png", "b.png", "c.png"])))
        // Folders and hidden files do not count.
        #expect(PictureGrid.suits(folder(four + [".DS_Store", ".a", ".b", ".c"], folders: ["x", "y", "z", "q"])))
        #expect(PictureGrid.suits(folder(four + ["e.png", "f.png", "1.txt", "2.txt", "3.txt", "4.txt"])))
        #expect(!PictureGrid.suits(folder(four + ["1.txt", "2.txt", "3.txt"])))
        #expect(!PictureGrid.suits(folder([".png", "png", "x.pngs", "a.txt", "b"])))
    }

    @Test func tellsSortsApart() {
        #expect(PictureGrid.sort(of: "a.PNG") == .picture && PictureGrid.sort(of: "a.b.mov") == .film && PictureGrid.sort(of: "a.ts") == .other)
        #expect(PictureGrid.sort(of: ".png") == .other && PictureGrid.sort(of: "png") == .other)
    }

    @Test func sizesAsDrawn() {
        func tile(_ size: Int, _ width: CGFloat = 852, beside: Bool = false, lines: Bool = false) -> PictureGrid.Tile { PictureGrid.tile(size: size, across: width, isBeside: beside, showsLines: lines) }
        for (size, drawn) in [3: 172, 4: 128, 5: 104, 6: 86, 7: 72, 8: 62] as [Int: CGFloat] {
            let one = tile(size)
            #expect(one.columns == size && abs(one.cell.height - drawn) <= 6 && one.isBare == (size > 6))
            #expect(one.width * CGFloat(size) + 2 * CGFloat(size - 1) <= 852)
        }
        #expect((3...8).map { tile($0, 314, beside: true).columns } == [2, 2, 3, 3, 4, 4])
        #expect(abs(tile(5, 314, beside: true).cell.height - 74) <= 2)
        #expect(tile(5, 600, beside: true).columns == 4 && tile(5, 1400, beside: true).columns == 5)
        #expect((3...8).map { tile($0, lines: true).columns } == [3, 3, 4, 5, 6, 6] && !tile(8, lines: true).isBare)
    }

    @Test func everyStepLooksAnotherWay() {
        func next(_ size: Int, _ larger: Bool, beside: Bool = false, lines: Bool = false) -> Int? { PictureGrid.size(after: size, larger: larger, across: beside ? 314 : 852, isBeside: beside, showsLines: lines) }
        #expect(next(5, true) == 4 && next(5, false) == 6 && next(3, true) == nil && next(8, false) == nil)
        // Two sizes look the same where there is little room.
        #expect(next(6, true, beside: true) == 4 && next(4, true, beside: true) == nil && next(3, false, beside: true) == 5)
        #expect(next(4, true, lines: true) == nil && next(3, false, lines: true) == 5)
    }

    /// Five in the first row, two in the second, then five again.
    private let places = (0..<12).map { index in
        let (row, column) = index < 5 ? (0, index) : index < 7 ? (1, index - 5) : (2, index - 7)
        return CGRect(x: CGFloat(column) * 100, y: CGFloat(row) * 80, width: 98, height: 78)
    }

    @Test func goesToTheNearest() {
        func next(_ index: Int, _ down: Bool, _ across: CGFloat? = nil) -> Int? { PictureGrid.next(from: index, down: down, across: across ?? places[index].midX, in: places) }
        #expect(next(0, true) == 5 && next(1, true) == 6 && next(4, true) == 6)
        // On from there to where it came from.
        #expect(next(6, true, places[4].midX) == 11 && next(6, true) == 8)
        #expect(next(11, false) == 6 && next(7, false) == 5 && next(5, false) == 0)
        #expect(next(2, false) == nil && next(9, true) == nil && next(-1, true, 0) == nil && next(12, true, 0) == nil)
    }

    @Test func leavesOutWhatNamesShare() {
        #expect(PictureGrid.captions([[shot("2026-12-26", "14.22.10"), shot("2026-12-26", "14.21.52")], [shot("2026-12-25", "11.08.15")]])
            == [["14.22.10", "14.21.52"], ["11.08.15"]])
        // Of several days at once, the day is what tells them apart.
        #expect(PictureGrid.captions([[shot("2026-12-04", "14.22.10"), shot("2026-11-30", "09.00.01")]]) == [["2026-12-04 at 14.22.10", "2026-11-30 at 09.00.01"]])
        #expect(PictureGrid.captions([[shot("2026-12-04", "14.22.10")], [shot("2026-11-30", "09.00.01")]]) == [["2026-12-04 at 14.22.10"], ["2026-11-30 at 09.00.01"]])
        // Before AM and PM macOS puts a space of its own.
        #expect(PictureGrid.captions([[shot("2026-12-26", "2.22.10\u{202F}PM"), shot("2026-12-26", "2.21.52\u{202F}PM")]]) == [["2.22.10\u{202F}PM", "2.21.52\u{202F}PM"]])
        // Others in between do not matter.
        #expect(PictureGrid.captions([[shot("2026-12-26", "14.22.10"), "logo.svg", shot("2026-12-26", "14.21.52"), "Edited"]]) == [["14.22.10", "logo.svg", "14.21.52", "Edited"]])
    }

    private func shot(_ day: String, _ time: String) -> String { "Screenshot \(day) at \(time).png" }

    @Test func shortensPicturesOfSeveralKinds() {
        let old = shot("2026-12-26", "14.22.10")
        #expect(PictureGrid.captions([["Screenshot 2026-12-26 at 14.22.10 small.jpg", old, shot("2026-12-26", "14.21.52")]]) == [["14.22.10 small", "14.22.10", "14.21.52"]])
        #expect(PictureGrid.captions([["Screenshot 2026-12-26 at 14.22.10.jpg", old, shot("2026-12-26", "14.21.52")]]) == [["14.22.10.jpg", "14.22.10.png", "14.21.52"]])
    }

    @Test func keepsOtherNamesWhole() {
        let names = ["IMG_2041.heic", "IMG_2042.heic", "Tickets.pdf", ".env", "a b.png", "a b.pdf", "", " "]
        #expect(PictureGrid.captions([names]) == [names])
        #expect(PictureGrid.captions([["Lisbon 1.png", "Lisbon.png"]]) == [["Lisbon 1.png", "Lisbon.png"]])
        #expect(PictureGrid.captions([]) == [] && PictureGrid.captions([[]]) == [[]])
    }

    @Test func saysTheDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func date(_ year: Int, _ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))! }
        func day(_ date: Date) -> String { DateGroups.day(date, now: self.date(year: 2026, 12, 26, calendar), calendar: calendar) }
        #expect(day(date(2026, 12, 26)) == "Today" && day(date(2026, 12, 25)) == "Yesterday" && day(date(2026, 12, 22)) == "22 December" && day(date(2025, 3, 4)) == "4 March 2025")
    }

    private func date(year: Int, _ month: Int, _ day: Int, _ calendar: Calendar) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 15))! }
}
