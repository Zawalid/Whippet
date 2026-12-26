import Foundation

/// How what files say is compared: without case, accents or the marks written over letters. Lines stay as they are.
public enum Folding {
    /// Arabic letters that are typed for one another, which macOS tells apart.
    private static let alike: [UInt16: UInt16] = [0x0622: 0x0627, 0x0623: 0x0627, 0x0625: 0x0627, 0x0649: 0x064A]

    /// Of the same length, for macOS to compare.
    static func plain(_ text: String) -> NSString {
        guard text.utf16.contains(where: { alike[$0] != nil }) else { return text as NSString }
        let letters = text.utf16.map { alike[$0] ?? $0 }
        return NSString(characters: letters, length: letters.count)
    }

    /// For each letter from U+0080 to U+FFFF: how many bytes it becomes, in the lowest byte, and then those bytes.
    private static let table: [UInt64] = (0x80...0xFFFF).map { value -> UInt64 in
        guard let scalar = Unicode.Scalar(UInt32(alike[UInt16(value)] ?? UInt16(value))) else { return 0 }
        let folded = String(scalar).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var bytes = String(String.UnicodeScalarView(folded.unicodeScalars.filter { $0.properties.generalCategory != .nonspacingMark })).utf8.map { $0 }
        if bytes.count > 7 || bytes.contains(0x0A) { bytes = Array(String(scalar).utf8) }
        return bytes.reversed().reduce(0) { $0 << 8 | UInt64($1) } << 8 | UInt64(bytes.count)
    }

    /// Makes the table, which takes too long for the first accent someone types.
    public static func prepare() { _ = table.count }

    public static func fold(_ text: String) -> [UInt8] {
        var text = text
        return text.withUTF8(fold)
    }

    /// Of valid UTF-8.
    static func fold(_ bytes: UnsafeBufferPointer<UInt8>) -> [UInt8] {
        // Nothing becomes more than three and a half times as long.
        let isPlain = bytes.allSatisfy { $0 < 0x80 }
        return [UInt8](unsafeUninitializedCapacity: isPlain ? bytes.count : bytes.count * 7 / 2 + 8) { result, count in
            if isPlain {
                for index in bytes.indices { result[index] = lower(bytes[index]) }
                return count = bytes.count
            }
            table.withUnsafeBufferPointer { table in
                var (at, to) = (0, 0)
                while at < bytes.count {
                    let first = bytes[at]
                    if first < 0x80 {
                        result[to] = lower(first)
                        (at, to) = (at + 1, to + 1)
                        continue
                    }
                    let length = first >= 0xF0 ? 4 : first >= 0xE0 ? 3 : 2
                    guard at + length <= bytes.count else { break }
                    if length == 4 {
                        for offset in 0..<4 { result[to + offset] = bytes[at + offset] }
                        (at, to) = (at + 4, to + 4)
                        continue
                    }
                    var value = Int(first & (length == 3 ? 0x0F : 0x1F))
                    for offset in 1..<length { value = value << 6 | Int(bytes[at + offset] & 0x3F) }
                    var folded = value >= 0x80 ? table[value - 0x80] : 0
                    let size = Int(folded & 0xFF)
                    for offset in 0..<size {
                        folded >>= 8
                        result[to + offset] = UInt8(truncatingIfNeeded: folded)
                    }
                    (at, to) = (at + length, to + size)
                }
                count = to
            }
        }
    }

    @inline(__always)
    private static func lower(_ byte: UInt8) -> UInt8 { byte &- 0x41 < 26 ? byte | 0x20 : byte }
}
