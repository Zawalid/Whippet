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
        /// What it is a part of, such as the start of a function, where Git found that.
        public var about = ""
        public var lines: [Line] = []

        public var title: String {
            switch count {
            case 0: start == 0 ? "Now empty" : "After line \(start.formatted())"
            case 1: "Line \(start.formatted())"
            default: "Lines \(start.formatted()) to \((start + count - 1).formatted())"
            }
        }

        /// In code it also says what it is a part of. In other text that is just some line before it.
        public func title(inCode: Bool) -> String { inCode && !about.isEmpty && count > 0 ? "Line \(start.formatted()), \(about)" : title }
    }

    public var parts: [Part] = []

    /// All of a file, as when it was made.
    public init(all file: TextFile, _ kind: Line.Kind) {
        // By bytes: Swift takes the two that end a line in Windows for one letter.
        let lines = file.text.utf8.split(separator: 0x0A, maxSplits: Self.mostLines, omittingEmptySubsequences: false).prefix(min(file.lines, Self.mostLines))
        isCut = file.isCut || file.lines > lines.count
        parts = lines.isEmpty ? [] : [Part(start: 1, count: kind == .removed ? 0 : file.lines, lines: lines.map { Line(kind: kind, text: Self.shortened(Substring($0.last == 0x0D ? $0.dropLast() : $0))) })]
    }

    private static func shortened(_ text: Substring) -> String { text.utf8.count > longestLine ? String(text.prefix(longestLine)) + "\u{2026}" : String(text) }

    /// The numbers of the lines that are new, in the file as it is after them.
    public var addedLines: [Int] {
        parts.flatMap { part in
            var (number, found) = (part.start, [Int]())
            for line in part.lines where line.kind != .removed {
                if line.kind == .added { found.append(number) }
                number += 1
            }
            return found
        }
    }

    /// The first line that is not as it was, or the one after what went.
    public var firstChange: Int? {
        guard let part = parts.first else { return nil }
        return max(part.start + part.lines.prefix { $0.kind == .same }.count, 1)
    }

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
                parts.append(Part(start: numbers.start, count: numbers.count, about: numbers.about))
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
            parts[parts.count - 1].lines.append(Line(kind: kind, text: Self.shortened(rest)))
        }
        guard parts.contains(where: { !$0.lines.isEmpty }) else { return nil }
    }

    /// `@@ -10,7 +10,8 @@ final class Panel {`
    private static func heading(_ line: Substring.UTF8View) -> (old: Int, start: Int, count: Int, about: String)? {
        let fields = Substring(line).split(separator: " ", maxSplits: 4)
        guard fields.count >= 4, fields[0] == "@@", fields[1].first == "-", fields[2].first == "+", fields[3] == "@@" else { return nil }
        func numbers(_ field: Substring) -> (Int, Int)? {
            let parts = field.dropFirst().split(separator: ",")
            guard let start = parts.first.flatMap({ Int($0) }) else { return nil }
            return (start, parts.count > 1 ? Int(parts[1]) ?? 1 : 1)
        }
        guard let old = numbers(fields[1]), let new = numbers(fields[2]) else { return nil }
        return (old.1, new.0, new.1, fields.count > 4 ? about(fields[4]) : "")
    }

    private static func about(_ text: Substring) -> String {
        let text = Shown.text(String(text.prefix(200))).trimmingCharacters(in: CharacterSet(charactersIn: " {"))
        // The last thing before the change that was not indented, which near the top says nothing.
        return ["import ", "#include", "using ", "use ", "from "].contains(where: text.hasPrefix) ? "" : String(text.prefix(60))
    }
}

extension GitDiff {
    /// What was there is only a note about where Git LFS keeps the file, which has no lines in common with it.
    var isElsewhere: Bool { parts.first?.lines.first { $0.kind == .removed }?.text.hasPrefix(GitVersion.elsewhere) == true }
}
