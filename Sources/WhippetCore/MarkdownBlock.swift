import Foundation

/// One part of a Markdown file, for reading it as it was meant to look. What is inside a line (bold, links) stays as written.
public struct MarkdownBlock: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case heading(Int), text, quote, rule
        case item(String), task(isDone: Bool)
        /// Also tables and what stands above the text between two lines of dashes: they need every letter in its place.
        case code
    }

    public var kind: Kind
    public var text: String
    /// How far in, for lists inside lists.
    public var depth: Int

    public init(_ kind: Kind, _ text: String, depth: Int = 0) { (self.kind, self.text, self.depth) = (kind, text, depth) }

    public static func read(_ text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        /// The last block goes on with the next line.
        var isOpen = false
        /// How far in each list around this line starts.
        var lists: [Int] = []
        var lines = text.replacing("\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)[...]

        func upTo(_ isEnd: (Substring) -> Bool) -> String {
            let end = lines.firstIndex(where: isEnd) ?? lines.endIndex
            defer { lines = lines[min(end + 1, lines.endIndex)...] }
            return lines[..<end].joined(separator: "\n")
        }
        func add(_ kind: Kind, _ text: some StringProtocol, depth: Int = 0, isOpen goesOn: Bool = false) {
            blocks.append(MarkdownBlock(kind, String(text), depth: depth))
            isOpen = goesOn
        }

        if lines.first == "---", lines.dropFirst().contains("---") {
            lines.removeFirst()
            add(.code, upTo { $0 == "---" })
        }
        while let line = lines.popFirst() {
            let inside = line.drop { $0 == " " || $0 == "\t" }
            let indent = line[..<inside.startIndex].reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            let bare = inside.trimmingCharacters(in: .whitespaces)
            if bare.isEmpty {
                isOpen = false
            } else if let fence = fence(bare) {
                add(.code, upTo { $0.trimmingCharacters(in: .whitespaces).hasPrefix(fence) })
            } else if bare.hasPrefix("|") {
                if case .code = blocks.last?.kind, isOpen { blocks[blocks.count - 1].text += "\n" + bare } else { add(.code, bare, isOpen: true) }
            } else if let level = heading(bare) {
                add(.heading(level), title(bare.dropFirst(level)))
                lists = []
            } else if isOpen, blocks.last?.kind == .text, bare.allSatisfy({ $0 == "=" }) || bare.allSatisfy({ $0 == "-" }) {
                blocks[blocks.count - 1].kind = .heading(bare.hasPrefix("=") ? 1 : 2)
                isOpen = false
            } else if isRule(bare) {
                add(.rule, "")
                lists = []
            } else if let (kind, rest) = item(bare) {
                while let last = lists.last, last > indent { lists.removeLast() }
                if lists.last != indent { lists.append(indent) }
                add(kind, rest, depth: lists.count - 1, isOpen: true)
            } else if bare.hasPrefix(">") {
                let said = bare.dropFirst().trimmingCharacters(in: .whitespaces)
                if isOpen, blocks.last?.kind == .quote { blocks[blocks.count - 1].text += " " + said } else { add(.quote, said, isOpen: true) }
            } else if isOpen, let last = blocks.last, last.kind != .code {
                blocks[blocks.count - 1].text += " " + bare
            } else if indent >= 4, lists.isEmpty {
                if case .code = blocks.last?.kind, isOpen { blocks[blocks.count - 1].text += "\n" + line.dropFirst(4) } else { add(.code, line.dropFirst(4), isOpen: true) }
            } else {
                if indent == 0 { lists = [] }
                add(.text, bare, depth: lists.count, isOpen: true)
            }
        }
        return blocks
    }

    /// What opens a block of code, which only as many or more of the same close. With another one further on it is code
    /// inside a line.
    private static func fence(_ line: String) -> String? {
        guard let mark = line.first, mark == "`" || mark == "~" else { return nil }
        let fence = line.prefix { $0 == mark }
        return fence.count < 3 || mark == "`" && line.dropFirst(fence.count).contains(mark) ? nil : String(fence)
    }

    private static func heading(_ line: String) -> Int? {
        let level = line.prefix { $0 == "#" }.count
        return (1...6).contains(level) && line.dropFirst(level).first == " " ? level : nil
    }

    /// Without the marks some put at the end too.
    private static func title(_ text: Substring) -> String {
        let text = text.trimmingCharacters(in: .whitespaces)
        let end = text.reversed().prefix { $0 == "#" }.count
        guard end > 0, text.dropLast(end).last == " " else { return text }
        return text.dropLast(end).trimmingCharacters(in: .whitespaces)
    }

    private static func isRule(_ line: String) -> Bool {
        let marks = line.filter { $0 != " " }
        return marks.count >= 3 && ["-", "*", "_"].contains { mark in marks.allSatisfy { String($0) == mark } }
    }

    private static func item(_ line: String) -> (Kind, Substring)? {
        guard let space = line.firstIndex(of: " ") else { return nil }
        let (mark, rest) = (line[..<space], line[space...].drop { $0 == " " })
        if ["-", "*", "+"].contains(mark) {
            if rest.hasPrefix("[ ] ") { return (.task(isDone: false), rest.dropFirst(4)) }
            if rest.hasPrefix("[x] ") || rest.hasPrefix("[X] ") { return (.task(isDone: true), rest.dropFirst(4)) }
            return (.item("\u{2022}"), rest)
        }
        guard let end = mark.last, end == "." || end == ")", (2...5).contains(mark.count), mark.dropLast().allSatisfy(\.isASCII), mark.dropLast().allSatisfy(\.isNumber) else { return nil }
        return (.item(String(mark)), rest)
    }
}
