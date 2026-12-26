import Foundation

/// What the keys of one keyboard layout write. Used to read text that was typed with the wrong one.
public struct Keyboard: Equatable, Sendable {
    /// A key, with or without Shift.
    public struct Key: Hashable, Sendable {
        public var code: UInt16
        public var isShifted: Bool

        public init(_ code: UInt16, isShifted: Bool = false) { (self.code, self.isShifted) = (code, isShifted) }
    }

    /// Text as the same keys would have written it.
    public struct Reading: Equatable, Sendable {
        public var language: String
        public var text: String
    }

    public let language: String
    private let writes: [Key: String]
    /// The other way around. A few keys write more than one letter.
    private let keys: [String: Key]
    private let longest: Int

    public init(language: String, writes: [Key: String]) {
        (self.language, self.writes) = (language, writes)
        keys = Dictionary(writes.map { ($1, $0) }) { a, b in (a.isShifted ? 1 : 0, a.code) < (b.isShifted ? 1 : 0, b.code) ? a : b }
        longest = keys.keys.map(\.unicodeScalars.count).max() ?? 0
    }

    /// The keys that write this text here. Nil when they cannot.
    func keys(for text: String) -> [Key]? {
        let letters = Array(text.precomposedStringWithCanonicalMapping.unicodeScalars)
        var (place, found): (Int, [Key]) = (0, [])
        while place < letters.count {
            var length = min(longest, letters.count - place)
            while length > 0 {
                var part = String.UnicodeScalarView()
                part.append(contentsOf: letters[place..<place + length])
                if let key = keys[String(part)] {
                    found.append(key)
                    break
                }
                length -= 1
            }
            if length == 0 { return nil }
            place += length
        }
        return found
    }

    func text(for pressed: [Key]) -> String? {
        var text = ""
        for key in pressed {
            guard let part = writes[key] else { return nil }
            text += part
        }
        return text
    }

    /// The same keys on the other layouts.
    public static func readings(of text: String, on keyboards: [Keyboard]) -> [Reading] {
        var (seen, found): (Set<String>, [Reading]) = ([text], [])
        for typed in keyboards {
            guard let pressed = typed.keys(for: text) else { continue }
            for other in keyboards where other != typed {
                if let text = other.text(for: pressed), !text.trimmingCharacters(in: .whitespaces).isEmpty, seen.insert(text).inserted {
                    found.append(Reading(language: other.language, text: text))
                }
            }
        }
        return Array(found.prefix(4))
    }
}
