import Foundation

/// Names of files, or other words, kept so that looking through tens of thousands takes no longer than a key press may.
struct Names: Equatable, Sendable {
    /// Each without case and accents, and a line end after it.
    private let text: [UInt8]

    init(_ names: some Sequence<String>) {
        var text: [UInt8] = []
        for name in names {
            for byte in Self.folded(name) { text.append(byte == 0x0A ? 0x20 : byte) }
            text.append(0x0A)
        }
        self.text = text
    }

    /// What was typed, taken apart.
    static func words(_ query: String) -> [[UInt8]] { query.split(whereSeparator: \.isWhitespace).map { folded(String($0)) }.filter { !$0.isEmpty } }

    private static func folded(_ text: String) -> [UInt8] {
        if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.utf8.map { (0x41...0x5A).contains($0) ? $0 + 0x20 : $0 } }
        return Array(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).precomposedStringWithCanonicalMapping.utf8)
    }

    func holds(_ word: [UInt8]) -> Bool { text.withUnsafeBytes { Self.find(word, in: $0[...]) != nil } }

    /// How many hold all of the words, and which ones those are, up to `most`.
    func places(of words: [[UInt8]], most: Int) -> (count: Int, places: [Int]) {
        guard let first = words.first else { return (0, []) }
        return text.withUnsafeBytes { all in
            var (count, places, start, line) = (0, [Int](), 0, 0)
            while start < all.count, let found = Self.find(first, in: all[start...]) {
                for place in start..<found where all[place] == 0x0A { (start, line) = (place + 1, line + 1) }
                var end = found
                while all[end] != 0x0A { end += 1 }
                if words.dropFirst().allSatisfy({ Self.find($0, in: all[start..<end]) != nil }) {
                    count += 1
                    if places.count < most { places.append(line) }
                }
                (start, line) = (end + 1, line + 1)
            }
            return (count, places)
        }
    }

    private static func find(_ word: [UInt8], in part: Slice<UnsafeRawBufferPointer>) -> Int? {
        let bytes = UnsafeRawBufferPointer(rebasing: part)
        guard let base = bytes.baseAddress, let found = memmem(base, bytes.count, word, word.count) else { return nil }
        return part.startIndex + (UnsafeRawPointer(found) - base)
    }
}
