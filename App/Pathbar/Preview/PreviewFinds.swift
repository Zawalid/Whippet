import AppKit
import FileIndex
import Inside
import PathbarCore
import PDFKit

/// Every place in a file that says what was looked for, to mark and to go through.
struct PreviewFinds {
    /// Once in a document, on one line or more of a page.
    struct PagePlace {
        let page: PDFPage
        let lines: [CGRect]
    }

    /// Marking more takes too long, and nobody goes through them.
    static let mostMarked = 500

    enum Marks {
        case text([NSRange])
        case pages([PagePlace])
        /// Parts of the picture, from its lower left.
        case picture([CGRect])
    }

    var marks: Marks
    /// The line or page of each one, from 1. Empty where that means nothing.
    var numbers: [Int] = []
    /// How many pages there are.
    var pages: Int?
    /// Where to begin.
    var start = 0

    var count: Int {
        switch marks {
        case .text(let ranges): ranges.count
        case .pages(let places): places.count
        case .picture(let frames): frames.count
        }
    }

    /// In a text as it is shown. `hit` says which line to begin with.
    static func inText(_ text: String, _ query: InsideQuery, starts: [Int], hit: InsideHit?) -> PreviewFinds? {
        let ranges = query.places(in: text)
        guard !ranges.isEmpty else { return nil }
        var (numbers, line) = ([Int](), 0)
        for range in starts.isEmpty ? [] : ranges {
            while line < starts.count, starts[line] <= range.location { line += 1 }
            numbers.append(line)
        }
        let start = hit.flatMap { hit in numbers.firstIndex { $0 >= hit.line } } ?? 0
        return PreviewFinds(marks: .text(ranges), numbers: numbers, start: start)
    }

    /// Reading a long document takes a while, so it stops when it has enough.
    static func inPages(_ document: PDFDocument, _ query: InsideQuery, hit: InsideHit?) -> PreviewFinds? {
        var (places, numbers) = ([PagePlace](), [Int]())
        let end = ContinuousClock.now + .seconds(2)
        // The page that was found first, for a document that cannot be read to its end.
        let first = min(max((hit?.page ?? 1) - 1, 0), max(document.pageCount - 1, 0))
        var pages: [Int: [PagePlace]] = [:]
        var count = 0
        for index in [first] + (0..<document.pageCount).filter({ $0 != first }) {
            guard ContinuousClock.now < end, count < mostMarked else { break }
            autoreleasepool {
                guard let page = document.page(at: index), let text = page.string else { return }
                pages[index] = query.places(in: text, limit: mostMarked - count).compactMap { place in
                    page.selection(for: place).map { PagePlace(page: page, lines: $0.selectionsByLine().map { $0.bounds(for: page) }) }
                }.filter { !$0.lines.isEmpty }
                count += pages[index]?.count ?? 0
            }
        }
        for (index, found) in pages.sorted(by: { $0.key < $1.key }) {
            places += found
            numbers += found.map { _ in index + 1 }
        }
        guard !places.isEmpty else { return nil }
        return PreviewFinds(marks: .pages(places), numbers: numbers, pages: document.pageCount, start: numbers.firstIndex { $0 >= first + 1 } ?? 0)
    }
}
