import Foundation

/// The lines of a file that are not as they were at the last commit, with a few around them.
public struct GitDiff: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public enum Kind: Sendable { case same, added, removed }
        public var kind: Kind
        public var text: String
    }

    public struct Part: Equatable, Sendable {
        /// The first line and how many there are, in the file as it is now.
        public var start: Int
        public var count: Int
        public var lines: [Line] = []

        public var title: String {
            switch count {
            case 0: start == 0 ? "Now empty" : "After line \(start.formatted())"
            case 1: "Line \(start.formatted())"
            default: "Lines \(start.formatted()) to \((start + count - 1).formatted())"
            }
        }
    }

    public var parts: [Part] = []
    /// There is more than is shown.
    public var isCut: Bool

    static let mostLines = 5000
    static let longestLine = 2000

    public func count(_ kind: Line.Kind) -> Int { parts.reduce(0) { $0 + $1.lines.count { $0.kind == kind } } }

    /// Without the space that all lines of a part begin with: the preview is narrow.
    public func outdented() -> GitDiff {
        var diff = self
        for index in parts.indices {
            var shared: Substring?
            for line in parts[index].lines where line.text.contains(where: { !$0.isWhitespace }) {
                shared = shared.map { Substring(line.text.commonPrefix(with: $0)) } ?? line.text.prefix { $0 == " " || $0 == "\t" }
            }
            guard let shared, !shared.isEmpty else { continue }
            for line in diff.parts[index].lines.indices {
                let text = diff.parts[index].lines[line].text
                diff.parts[index].lines[line].text = text.hasPrefix(shared) ? String(text.dropFirst(shared.count)) : String(text.drop { $0 == " " || $0 == "\t" })
            }
        }
        return diff
    }

    /// Reads `git diff`. Nil without any lines, as for pictures.
    public init?(_ data: Data, isCut: Bool = false) {
        self.isCut = isCut
        // The end of what was read can be the middle of a letter.
        let data = isCut ? data.prefix((data.lastIndex(of: 0x0A) ?? data.startIndex) - data.startIndex) : data
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1) else { return nil }
        // How many lines of each side the part still has. A line of the file can look like a heading too.
        var (old, new, all) = (0, 0, 0)
        for line in text.utf8.split(separator: 0x0A, omittingEmptySubsequences: false) {
            if old <= 0, new <= 0 {
                guard let numbers = Self.heading(line) else { continue }
                (old, new) = (numbers.old, numbers.count)
                parts.append(Part(start: numbers.start, count: numbers.count))
                continue
            }
            let kind: Line.Kind
            switch line.first {
            case 0x2B: (kind, new) = (.added, new - 1)
            case 0x2D: (kind, old) = (.removed, old - 1)
            case 0x20: (kind, old, new) = (.same, old - 1, new - 1)
            default: continue
            }
            all += 1
            if all > Self.mostLines {
                self.isCut = true
                break
            }
            var rest = Substring(line.dropFirst())
            if rest.utf8.last == 0x0D { rest = Substring(rest.utf8.dropLast()) }
            let shown = rest.utf8.count > Self.longestLine ? String(rest.prefix(Self.longestLine)) + "\u{2026}" : String(rest)
            parts[parts.count - 1].lines.append(Line(kind: kind, text: shown))
        }
        guard parts.contains(where: { !$0.lines.isEmpty }) else { return nil }
    }

    /// `@@ -10,7 +10,8 @@`
    private static func heading(_ line: Substring.UTF8View) -> (old: Int, start: Int, count: Int)? {
        let fields = Substring(line).split(separator: " ", maxSplits: 4)
        guard fields.count >= 4, fields[0] == "@@", fields[1].first == "-", fields[2].first == "+", fields[3] == "@@" else { return nil }
        func numbers(_ field: Substring) -> (Int, Int)? {
            let parts = field.dropFirst().split(separator: ",")
            guard let start = parts.first.flatMap({ Int($0) }) else { return nil }
            return (start, parts.count > 1 ? Int(parts[1]) ?? 1 : 1)
        }
        guard let old = numbers(fields[1]), let new = numbers(fields[2]) else { return nil }
        return (old.1, new.0, new.1)
    }
}
