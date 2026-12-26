import FileIndex
import Foundation

/// What was typed, taken apart: the words to look for in names, and what else the results must be.
public struct TypedSearch: Equatable, Sendable {
    /// Without the filters.
    public var words: String
    /// Nil when nothing typed is one.
    public var filter: SearchFilter?
    /// All of it, which a name can still really contain.
    public var plain: String
    /// Where the filters are in the text.
    public var ranges: [NSRange] = []

    public init(_ text: String, now: Date = .now, calendar: Calendar = .current) {
        (words, plain) = (text, text)
        // Everything after `new` is the name of a file to make.
        guard text.contains(where: { !$0.isWhitespace }), NewFile.request(text) == nil else { return }
        enum Part { case name, ending(String), word(String) }
        let parts = text.split(whereSeparator: \.isWhitespace).map { part -> (text: Substring, part: Part) in
            let folded = part.lowercased()
            if let ending = Self.ending(folded) { return (part, .ending(ending)) }
            return (part, ["today", "yesterday", "week", "image", "folder"].contains(folded) ? .word(folded) : .name)
        }
        // On its own, `today` is a name like any other.
        guard parts.contains(where: { if case .word = $0.part { false } else { true } }) else { return }
        var filter = SearchFilter()
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }
        var names: [Substring] = []
        for (text, part) in parts {
            switch part {
            case .name:
                names.append(text)
                continue
            case .ending(let ending): filter.endings.append(ending)
            case .word("today"): (filter.since, filter.before) = (today, nil)
            case .word("yesterday"): (filter.since, filter.before) = (day(-1), today)
            case .word("week"): (filter.since, filter.before) = (day(-DateGroups.week), nil)
            case .word("image"): filter.isImage = true
            case .word: filter.isFolder = true
            }
            ranges.append(NSRange(text.startIndex..<text.endIndex, in: plain))
        }
        if ranges.isEmpty { return }
        self.filter = filter
        words = names.joined(separator: " ")
    }

    /// `.png` and `.tar.gz`, but not `..` or `.5`.
    private static func ending(_ part: String) -> String? {
        guard part.hasPrefix("."), (2...12).contains(part.utf8.count) else { return nil }
        let pieces = part.dropFirst().split(separator: ".", omittingEmptySubsequences: false)
        let isEnding = pieces.allSatisfy { !$0.isEmpty && $0.utf8.allSatisfy { ($0 | 0x20) &- 0x61 < 26 || $0 &- 0x30 < 10 } }
        return isEnding && part.contains(where: \.isLetter) ? String(part.dropFirst()) : nil
    }
}
