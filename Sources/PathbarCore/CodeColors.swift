import Foundation

/// Finds the parts of code that get a colour: comments, strings, numbers and the words of the language. It knows how
/// text is quoted and commented, not what it means, which is enough to read by and fast enough for large files.
public enum CodeColors {
    public enum Kind: Sendable { case comment, string, number, keyword }

    public struct Span: Equatable, Sendable {
        public var range: NSRange
        public var kind: Kind
    }

    /// In order, without overlaps. Empty for plain text and for endings that are not known.
    public static func spans(_ text: String, ending: String) -> [Span] {
        guard let language = Language.all[ending.lowercased()] else { return [] }
        var scanner = Scanner(Array(text.utf16), language)
        scanner.run()
        return scanner.spans
    }

    struct Quote: Sendable {
        var open: [UInt16]
        var close: [UInt16]
        var isLong: Bool
        var escapes: Bool

        init(_ mark: String, isLong: Bool = false, escapes: Bool = true) {
            (open, close, self.isLong, self.escapes) = (Array(mark.utf16), Array(mark.utf16), isLong, escapes)
        }
    }

    struct Language: Sendable {
        var line: [[UInt16]] = []
        var block: (open: [UInt16], close: [UInt16])?
        var nests = false
        /// The longer marks first.
        var quotes: [Quote] = []
        var words: Set<String> = []
        var ignoresCase = false
        /// Only what is inside a tag is code.
        var isMarkup = false

        init(line: [String] = [], block: (String, String)? = nil, nests: Bool = false, quotes: [Quote] = [], words: String = "", ignoresCase: Bool = false, isMarkup: Bool = false) {
            self.line = line.map { Array($0.utf16) }
            self.block = block.map { (Array($0.0.utf16), Array($0.1.utf16)) }
            (self.nests, self.quotes, self.ignoresCase, self.isMarkup) = (nests, quotes, ignoresCase, isMarkup)
            self.words = Set(words.split(separator: " ").map(String.init))
        }

        static let all: [String: Language] = {
            var all: [String: Language] = [:]
            func add(_ endings: String, _ language: Language) { for ending in endings.split(separator: " ") { all[String(ending)] = language } }
            let (double, single, tick) = (Quote("\""), Quote("'"), Quote("`", isLong: true))
            let (triple, triples) = (Quote("\"\"\"", isLong: true), Quote("'''", isLong: true))
            let c = ("/*", "*/")
            add("swift", Language(line: ["//"], block: c, nests: true, quotes: [triple, double], words: """
                actor any as associatedtype async await break case catch class continue convenience default defer deinit do else enum extension fallthrough \
                false fileprivate final for func get guard if import in indirect infix init inout internal is isolated lazy let mutating nil nonisolated open \
                operator override package postfix precedencegroup prefix private protocol public repeat required rethrows return self Self set some static \
                struct subscript super switch throw throws true try typealias unowned var weak where while
                """))
            add("js jsx mjs cjs ts tsx mts cts vue svelte astro", Language(line: ["//"], block: c, quotes: [double, single, tick], words: """
                abstract any as async await boolean break case catch class const continue debugger declare default delete do else enum export extends false \
                finally for from function get if implements import in infer instanceof interface keyof let namespace never new null number of private protected \
                public readonly return satisfies set static string super switch this throw true try type typeof undefined unknown var void while with yield
                """))
            add("c h cc cpp cxx hpp hh m mm", Language(line: ["//"], block: c, quotes: [double, single], words: """
                auto bool break case catch char class const constexpr continue default delete do double else enum explicit extern false float for friend goto if \
                inline int long mutable namespace new nil NO noexcept NULL nullptr operator override private protected public register return self short signed \
                sizeof static struct super switch template this throw true try typedef typename union unsigned using virtual void volatile while YES
                """))
            add("java kt kts scala groovy gradle dart cs", Language(line: ["//"], block: c, quotes: [triple, double, single], words: """
                abstract as async await base bool boolean break byte case catch char class companion const continue data def default do double else enum extends \
                false final finally float for foreach fun get if implements import in instanceof int interface internal is lateinit let long namespace new null \
                object out override package private protected public readonly record return sealed set short static string struct super suspend switch this throw \
                throws trait true try using val var virtual void when where while with yield
                """))
            add("go", Language(line: ["//"], block: c, quotes: [double, single, Quote("`", isLong: true, escapes: false)], words: """
                break case chan const continue default defer else fallthrough false for func go goto if import interface map nil package range return select \
                struct switch true type var
                """))
            // A single quote also begins a lifetime.
            add("rs", Language(line: ["//"], block: c, nests: true, quotes: [double], words: """
                as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self \
                static struct super trait true type unsafe use where while
                """))
            add("php", Language(line: ["//", "#"], block: c, quotes: [double, single], words: """
                abstract and array as break case catch class clone const continue declare default do echo else elseif empty enum extends false final finally fn \
                for foreach function global if implements include instanceof interface isset list match namespace new null or print private protected public \
                readonly require return static switch throw trait true try unset use var while yield
                """))
            add("py pyi", Language(line: ["#"], quotes: [triple, triples, double, single], words: """
                False None True and as assert async await break case class continue def del elif else except finally for from global if import in is lambda \
                match nonlocal not or pass raise return self try while with yield
                """))
            add("rb rake gemspec", Language(line: ["#"], quotes: [double, single], words: """
                alias and begin break case class def defined do else elsif end ensure false for if in module next nil not or redo require rescue retry return \
                self super then true undef unless until when while yield
                """))
            add("sh bash zsh fish command env", Language(line: ["#"], quotes: [double, Quote("'", isLong: true, escapes: false)], words: """
                case do done elif else esac exit export fi for function if in local readonly return select set shift source then unset until while
                """))
            add("yml yaml toml ini conf cfg", Language(line: ["#"], quotes: [triple, triples, double, Quote("'", escapes: false)], words: "true false null yes no on off"))
            add("sql", Language(line: ["--"], block: c, quotes: [Quote("'", isLong: true, escapes: false), double], words: """
                add all alter and as asc begin between by case check column commit constraint create cross database default delete desc distinct drop else end \
                exists false foreign from full grant group having if in index inner insert into is join key left like limit not null offset on or order outer \
                primary references returning right rollback select set table then transaction true union unique update using values view when where with
                """, ignoresCase: true))
            add("lua", Language(line: ["--"], block: ("--[[", "]]"), quotes: [double, single], words: """
                and break do else elseif end false for function goto if in local nil not or repeat return then true until while
                """))
            add("css", Language(block: c, quotes: [double, single]))
            add("scss less sass", Language(line: ["//"], block: c, quotes: [double, single]))
            add("json jsonc json5 webmanifest", Language(line: ["//"], block: c, quotes: [double], words: "true false null"))
            add("html htm xml svg plist xhtml xsd xsl storyboard xib entitlements", Language(block: ("<!--", "-->"), quotes: [Quote("\"", isLong: true, escapes: false), Quote("'", isLong: true, escapes: false)], isMarkup: true))
            return all
        }()
    }

    private struct Scanner {
        let text: [UInt16]
        let language: Language
        var spans: [Span] = []
        var at = 0

        init(_ text: [UInt16], _ language: Language) { (self.text, self.language) = (text, language) }

        mutating func run() {
            // Whether the last letter belongs to a word, so that the 2 in x2 is not a number.
            var isInTag = !language.isMarkup
            while at < text.count {
                let letter = text[at]
                if let block = language.block, has(block.open) { comment(block) } else if isInTag, language.line.contains(where: has) { line() } else if language.isMarkup, letter == 0x3C {
                    isInTag = true
                    at += 1
                    if at < text.count, text[at] == 0x2F || text[at] == 0x3F || text[at] == 0x21 { at += 1 }
                    let start = at
                    while at < text.count, Self.isWord(text[at]) || text[at] == 0x2D || text[at] == 0x3A { at += 1 }
                    add(start, .keyword)
                } else if language.isMarkup, letter == 0x3E {
                    isInTag = false
                    at += 1
                } else if isInTag, let quote = language.quotes.first(where: { has($0.open) }) { string(quote) } else if isInTag, Self.isDigit(letter), !language.isMarkup { number() } else if Self.isWord(letter) { word() } else { at += 1 }
            }
        }

        private func has(_ mark: [UInt16]) -> Bool {
            guard at + mark.count <= text.count else { return false }
            for index in mark.indices where text[at + index] != mark[index] { return false }
            return true
        }

        private mutating func add(_ start: Int, _ kind: Kind) {
            if at > start { spans.append(Span(range: NSRange(location: start, length: at - start), kind: kind)) }
        }

        private mutating func comment(_ block: (open: [UInt16], close: [UInt16])) {
            let start = at
            var depth = 1
            at += block.open.count
            while at < text.count, depth > 0 {
                if has(block.close) {
                    depth -= 1
                    at += block.close.count
                } else if language.nests, has(block.open) {
                    depth += 1
                    at += block.open.count
                } else {
                    at += 1
                }
            }
            add(start, .comment)
        }

        private mutating func line() {
            let start = at
            while at < text.count, text[at] != 0x0A { at += 1 }
            add(start, .comment)
        }

        private mutating func string(_ quote: Quote) {
            let start = at
            at += quote.open.count
            while at < text.count {
                if quote.escapes, text[at] == 0x5C {
                    at = min(at + 2, text.count)
                } else if has(quote.close) {
                    at += quote.close.count
                    break
                } else if !quote.isLong, text[at] == 0x0A {
                    break
                } else {
                    at += 1
                }
            }
            add(start, .string)
        }

        private mutating func number() {
            let start = at
            let isHex = at + 1 < text.count && text[at] == 0x30 && (text[at + 1] | 0x20) == 0x78
            while at < text.count {
                let letter = text[at]
                let isPoint = letter == 0x2E && at + 1 < text.count && Self.isDigit(text[at + 1])
                let isSign = !isHex && (letter == 0x2B || letter == 0x2D) && (text[at - 1] | 0x20) == 0x65 && at > start
                guard Self.isWord(letter) || isPoint || isSign else { break }
                at += 1
            }
            add(start, .number)
        }

        private mutating func word() {
            let start = at
            while at < text.count, Self.isWord(text[at]) { at += 1 }
            // No language has a longer word of its own.
            guard at - start <= 16, !language.words.isEmpty else { return }
            let word = String(decoding: text[start..<at], as: UTF16.self)
            if language.words.contains(language.ignoresCase ? word.lowercased() : word) { add(start, .keyword) }
        }

        private static func isDigit(_ letter: UInt16) -> Bool { letter &- 0x30 < 10 }
        private static func isWord(_ letter: UInt16) -> Bool { (letter | 0x20) &- 0x61 < 26 || isDigit(letter) || letter == 0x5F || letter == 0x24 || letter >= 0x80 }
    }
}
