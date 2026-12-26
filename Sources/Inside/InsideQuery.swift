import Foundation

/// Words that must all be in a file. Those in quotation marks must stand together.
public struct InsideQuery: Equatable, Sendable {
    /// As typed, to be marked.
    public let words: [String]
    let terms: [[UInt8]]
    /// Several words as they were typed, one after the other.
    public let phrase: String?
    let whole: [UInt8]?

    /// Fewer letters are in nearly every file.
    public static let shortest = 3

    /// Nil when there is too little to look for.
    public init?(_ text: String) {
        var words: [String] = []
        var isQuoted = false
        var hasQuotes = false
        for part in text.replacing(/[\u{201C}\u{201D}\u{00AB}\u{00BB}]/, with: "\"").split(separator: "\"", omittingEmptySubsequences: false) {
            let part = String(part)
            if isQuoted {
                let trimmed = part.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { words.append(trimmed) }
                hasQuotes = true
            } else {
                words += part.split(whereSeparator: \.isWhitespace).map(String.init)
            }
            isQuoted.toggle()
        }
        var seen = Set<[UInt8]>()
        let found = words.map { ($0, Folding.fold($0)) }.filter { !$0.1.isEmpty && seen.insert($0.1).inserted }.prefix(8)
        guard found.contains(where: { String(decoding: $0.1, as: UTF8.self).unicodeScalars.count >= Self.shortest }) else { return nil }
        self.words = found.map(\.0)
        terms = found.map(\.1)
        let together = words.joined(separator: " ")
        (phrase, whole) = found.count > 1 && !hasQuotes ? (together, Folding.fold(together)) : (nil, nil)
    }

    public struct Match: Equatable, Sendable {
        /// How many places are marked, up to a limit.
        public var count: Int
        /// The line that says it best, from 0.
        public var line: Int
        /// Several words, one after the other.
        public var isTogether: Bool
        /// Not only a part of a longer word.
        public var isWord: Bool
    }

    public static let mostCounted = 999

    /// Nil when a word is missing.
    func match(_ text: UnsafeBufferPointer<UInt8>) -> Match? {
        var firsts: [Int] = []
        for term in terms {
            guard let first = Self.find(term, in: text, from: 0) else { return nil }
            firsts.append(first)
        }
        if let whole, let first = Self.find(whole, in: text, from: 0) {
            return Match(count: Self.count(whole, in: text, from: first), line: Self.line(at: first, in: text), isTogether: true, isWord: isWord(whole, text, first))
        }
        var place = firsts[0]
        if terms.count > 1 {
            // The line with the most of the words. Looked for around where the rarest one is.
            let counts = zip(terms, firsts).map { Self.count($0, in: text, from: $1) }
            let rarest = counts.indices.min { counts[$0] < counts[$1] } ?? 0
            var (at, best) = (firsts[rarest] as Int?, 0)
            for _ in 0..<200 {
                guard let here = at else { break }
                let line = Self.bounds(of: here, in: text)
                let held = terms.count { Self.find($0, in: UnsafeBufferPointer(rebasing: text[line]), from: 0) != nil }
                if held > best { (best, place) = (held, here) }
                if best == terms.count { break }
                at = Self.find(terms[rarest], in: text, from: line.upperBound)
            }
            return Match(count: min(counts.reduce(0, +), Self.mostCounted), line: Self.line(at: place, in: text), isTogether: false, isWord: false)
        }
        // A whole word before a part of one.
        var at = place as Int?
        for _ in 0..<50 {
            guard let here = at else { break }
            if isWord(terms[0], text, here) {
                return Match(count: Self.count(terms[0], in: text, from: firsts[0]), line: Self.line(at: here, in: text), isTogether: false, isWord: true)
            }
            at = Self.find(terms[0], in: text, from: here + 1)
        }
        return Match(count: Self.count(terms[0], in: text, from: firsts[0]), line: Self.line(at: place, in: text), isTogether: false, isWord: false)
    }

    private func isWord(_ term: [UInt8], _ text: UnsafeBufferPointer<UInt8>, _ at: Int) -> Bool {
        func isLetter(_ byte: UInt8) -> Bool { byte >= 0x80 || byte &- 0x61 < 26 || byte &- 0x30 < 10 || byte == 0x5F }
        let end = at + term.count
        return !(at > 0 && isLetter(text[at - 1]) && isLetter(term[0])) && !(end < text.count && isLetter(text[end]) && isLetter(term[term.count - 1]))
    }

    static func find(_ term: [UInt8], in text: UnsafeBufferPointer<UInt8>, from start: Int) -> Int? {
        guard start < text.count, let base = text.baseAddress, let found = memmem(base + start, text.count - start, term, term.count) else { return nil }
        return UnsafeRawPointer(found) - UnsafeRawPointer(base)
    }

    private static func count(_ term: [UInt8], in text: UnsafeBufferPointer<UInt8>, from first: Int) -> Int {
        var (at, count) = (first as Int?, 0)
        while let here = at, count < mostCounted {
            count += 1
            at = find(term, in: text, from: here + term.count)
        }
        return count
    }

    private static func line(at place: Int, in text: UnsafeBufferPointer<UInt8>) -> Int { text[..<place].count { $0 == 0x0A } }

    private static func bounds(of place: Int, in text: UnsafeBufferPointer<UInt8>) -> Range<Int> {
        let start = text[..<place].lastIndex(of: 0x0A).map { $0 + 1 } ?? 0
        return start..<(text[place...].firstIndex(of: 0x0A) ?? text.count)
    }

    /// Every place to mark in a text, in order.
    public func places(in text: String, limit: Int = mostCounted) -> [NSRange] {
        func all(_ word: String) -> [NSRange] { Self.places(of: word, in: text, limit: limit) }
        if let phrase {
            let together = all(phrase)
            if !together.isEmpty { return together }
        }
        var (places, end) = ([NSRange](), 0)
        for place in words.flatMap(all).sorted(by: { ($0.location, $1.length) < ($1.location, $0.length) }) where place.location >= end {
            places.append(place)
            end = NSMaxRange(place)
        }
        return Array(places.prefix(limit))
    }

    static func places(of word: String, in text: String, limit: Int = mostCounted) -> [NSRange] {
        let (text, word) = (Folding.plain(text), Folding.plain(word) as String)
        var (found, start) = ([NSRange](), 0)
        while start < text.length, found.count < limit {
            let place = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], range: NSRange(location: start, length: text.length - start))
            guard place.length > 0 else { break }
            found.append(place)
            start = NSMaxRange(place)
        }
        return found
    }
}
