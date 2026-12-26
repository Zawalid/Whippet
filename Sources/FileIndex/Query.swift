import Foundation

/// How the text sits in a name, weakest first.
public enum MatchKind: Int, Comparable, Sendable {
    case swapped, inside, initials, wordStart, prefix, exact
    public static func < (a: MatchKind, b: MatchKind) -> Bool { a.rawValue < b.rawValue }
}

/// Typed text, ready to be compared with millions of names.
public struct Query: Sendable {
    /// Plain pointers: the scanning threads would otherwise spend their time counting references to shared arrays.
    struct Term {
        let bytes: UnsafePointer<UInt8>
        let count: Int
        let mask: UInt64
    }

    struct Raw: @unchecked Sendable {
        /// All of the text, spaces included.
        let whole: Term
        let terms: UnsafePointer<Term>
        let count: Int
        /// Every term's bit.
        let all: UInt8
    }

    private final class Storage: @unchecked Sendable {
        let raw: Raw
        private let bytes: UnsafeMutablePointer<UInt8>
        private let terms: UnsafeMutablePointer<Term>

        init(_ text: [UInt8]) {
            // The last word takes whatever is left, spaces included.
            let words = text.split(separator: 0x20, maxSplits: Query.wordLimit - 1)
            bytes = .allocate(capacity: max(text.count, 1))
            bytes.initialize(from: text, count: text.count)
            terms = .allocate(capacity: max(words.count, 1))
            for (index, word) in words.enumerated() {
                (terms + index).initialize(to: Term(bytes: bytes + word.startIndex, count: word.count, mask: Letters.mask(word)))
            }
            raw = Raw(
                whole: Term(bytes: bytes, count: text.count, mask: Letters.mask(text)), terms: terms, count: words.count,
                all: UInt8(truncatingIfNeeded: (1 << words.count) - 1))
        }

        deinit {
            bytes.deallocate()
            terms.deallocate()
        }
    }

    private static let wordLimit = 8

    let bytes: [UInt8]
    private let storage: Storage
    /// Valid while this query is.
    var raw: Raw { storage.raw }
    var wantsDot: Bool { bytes.first == 0x2E }

    public init(_ text: String) {
        self.init(folded: Letters.fold(text.split(whereSeparator: \.isWhitespace).joined(separator: " ")))
    }

    private init(folded: [UInt8]) {
        bytes = folded
        storage = Storage(folded)
    }

    public var isEmpty: Bool { bytes.isEmpty }

    /// The text with each pair of neighbouring letters swapped. Only for one word: more would be guessing.
    var swaps: [Query] {
        guard raw.count == 1, bytes.count >= 3 else { return [] }
        return (0..<bytes.count - 1).compactMap { index in
            guard bytes[index] != bytes[index + 1] else { return nil }
            var swapped = bytes
            swapped.swapAt(index, index + 1)
            return Query(folded: swapped)
        }
    }

    public func match(_ name: String) -> MatchKind? {
        guard !isEmpty else { return nil }
        let found = find(in: name, folded: Letters.fold(name))
        return found.held == raw.all ? found.kind : nil
    }

    func find(in name: String, folded: [UInt8]) -> Matcher.Found {
        var name = name
        return withExtendedLifetime(storage) {
            name.withUTF8 { original in
                folded.withUnsafeBufferPointer { Matcher.match(raw, $0, original, mask: Letters.mask($0)) }
            }
        }
    }
}

/// The inner loop. Works on folded bytes; the original is only looked at for camelCase humps.
enum Matcher {
    typealias Bytes = UnsafeBufferPointer<UInt8>

    struct Found {
        var kind: MatchKind
        /// Words of the text this name accounts for.
        var held: UInt8
        /// Those that start a word here, which is what counts when a folder's name helps its contents match.
        var starting: UInt8
        static let nothing = Found(kind: .swapped, held: 0, starting: 0)
    }

    @inline(__always)
    static func match(_ query: Query.Raw, _ name: Bytes, _ original: Bytes, mask: UInt64) -> Found {
        if mask & query.whole.mask == query.whole.mask, let kind = kind(of: query.whole, in: name, original),
            query.count == 1 || kind >= .wordStart {
            return Found(kind: kind, held: query.all, starting: kind >= .wordStart ? query.all : 0)
        }
        return query.count > 1 ? words(query, name, original, mask: mask) : .nothing
    }

    private static func words(_ query: Query.Raw, _ name: Bytes, _ original: Bytes, mask: UInt64) -> Found {
        var found = Found(kind: .prefix, held: 0, starting: 0)
        var anyPrefix = false
        for index in 0..<query.count {
            let term = query.terms[index]
            guard mask & term.mask == term.mask, let kind = kind(of: term, in: name, original) else { continue }
            found.held |= 1 << UInt8(index)
            if kind >= .wordStart { found.starting |= 1 << UInt8(index) }
            if kind >= .prefix { anyPrefix = true }
            found.kind = min(found.kind, kind)
        }
        if found.held == 0 { return .nothing }
        // Words in any order: one of them starting the name is as good as the text starting it.
        if found.kind == .wordStart, anyPrefix { found.kind = .prefix }
        return found
    }

    static func kind(of term: Query.Term, in name: Bytes, _ original: Bytes) -> MatchKind? {
        let count = term.count
        guard count <= name.count, count > 0 else { return nil }
        let start = name.baseAddress!, wanted = term.bytes
        if start[0] == wanted[0], memcmp(start, wanted, count) == 0 {
            return endsStem(name, at: count) ? .exact : .prefix
        }
        let first = wanted[0]
        var inside = false
        var at = 1
        while at + count <= name.count {
            if start[at] == first, count == 1 || memcmp(start + at, wanted, count) == 0 {
                if startsWord(name, original, at: at) { return .wordStart }
                inside = true
            }
            at += 1
        }
        if count >= 2, start[0] == first, areInitials(UnsafeBufferPointer(start: wanted, count: count), name, original) { return .initials }
        return inside ? .inside : nil
    }

    /// The whole name was typed, or all of it but the extension.
    private static func endsStem(_ name: Bytes, at count: Int) -> Bool {
        if name.count == count { return true }
        guard name[count] == 0x2E else { return false }
        for index in count + 1..<name.count where name[index] == 0x2E { return false }
        return true
    }

    @inline(__always)
    private static func startsWord(_ name: Bytes, _ original: Bytes, at index: Int) -> Bool {
        if index == 0 { return !Letters.isSeparator(name[0]) }
        if Letters.isSeparator(name[index - 1]) { return true }
        // The two only line up byte for byte when folding changed nothing but case.
        guard original.count == name.count else { return false }
        return original[index] &- 0x41 < 26 && original[index - 1] &- 0x61 < 26
    }

    private static func areInitials(_ text: Bytes, _ name: Bytes, _ original: Bytes) -> Bool {
        var next = 0
        for index in 0..<name.count where startsWord(name, original, at: index) && !Letters.isSeparator(name[index]) {
            guard name[index] == text[next] else { return false }
            next += 1
            if next == text.count { return true }
        }
        return false
    }
}
