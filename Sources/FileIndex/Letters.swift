import Foundation

/// How names are compared: without case or accents, as bytes.
enum Letters {
    static func fold(_ bytes: UnsafeBufferPointer<UInt8>, into result: inout [UInt8]) {
        result.removeAll(keepingCapacity: true)
        for byte in bytes {
            if byte >= 0x80 {
                let folded = String(decoding: bytes, as: UTF8.self)
                    .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
                result.removeAll(keepingCapacity: true)
                result.append(contentsOf: folded.utf8)
                return
            }
            result.append(byte &- 0x41 < 26 ? byte | 0x20 : byte)
        }
    }

    static func fold(_ text: String) -> [UInt8] {
        var (text, result) = (text, [UInt8]())
        text.withUTF8 { fold($0, into: &result) }
        return result
    }

    /// One bit for each letter and digit; the rest share what is left. A name lacking a bit of the text cannot match it.
    @inline(__always)
    static func bit(_ byte: UInt8) -> UInt64 {
        switch byte {
        case 0x61...0x7A: 1 << UInt64(byte - 0x61)
        case 0x30...0x39: 1 << UInt64(byte - 0x30 + 26)
        default: 1 << UInt64(36 + byte % 28)
        }
    }

    static func mask(_ bytes: some Sequence<UInt8>) -> UInt64 { bytes.reduce(0) { $0 | bit($1) } }

    @inline(__always)
    static func isSeparator(_ byte: UInt8) -> Bool {
        switch byte {
        case 0x20, 0x2D, 0x5F, 0x2E, 0x28, 0x29, 0x5B, 0x5D, 0x2B, 0x2C, 0x40, 0x7E, 0x23, 0x26, 0x27: true
        default: false
        }
    }
}
