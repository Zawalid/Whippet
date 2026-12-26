import Foundation
import Testing

@testable import PathbarCore

@Suite struct TextFiles {
    private func file(_ data: Data) throws -> String {
        let url = FileManager.default.temporaryDirectory.appending(path: "pathbar-text-" + UUID().uuidString)
        try data.write(to: url)
        return url.path(percentEncoded: false)
    }

    private func read(_ data: Data, limit: Int = 2 << 20) throws -> TextFile? {
        let path = try file(data)
        defer { try? FileManager.default.removeItem(atPath: path) }
        return TextFile.read(path, limit: limit)
    }

    @Test func ordinaryText() throws {
        let text = try #require(try read(Data("Été à Fès\nsecond".utf8)))
        #expect(text.text == "Été à Fès\nsecond" && text.lines == 2 && !text.isCut)
    }

    @Test func otherEncodings() throws {
        #expect(try read(Data([0xFF, 0xFE]) + "né\n".data(using: .utf16LittleEndian)!)?.text == "né\n")
        #expect(try read(Data([0xFE, 0xFF]) + "né".data(using: .utf16BigEndian)!)?.text == "né")
        #expect(try read(Data([0xEF, 0xBB, 0xBF]) + Data("a".utf8))?.text == "a")
        #expect(try read("d\u{E9}j\u{E0} vu".data(using: .isoLatin1)!)?.text == "déjà vu")
    }

    @Test func whatIsNotText() throws {
        #expect(try read(Data([0x89, 0x50, 0x4E, 0x47, 0, 1, 2])) == nil)
        // No zero byte, and yet nothing one could read.
        #expect(try read(Data((0..<400).map { UInt8($0 % 9 + 1) })) == nil)
        #expect(TextFile.read("/nowhere/at/all") == nil)
    }

    @Test func empty() throws {
        let text = try #require(try read(Data()))
        #expect(text.text.isEmpty && text.lines == 0)
    }

    @Test func onlyTheStartOfALargeFile() throws {
        // The limit falls inside the second é.
        let text = try #require(try read(Data("ab\néé tail".utf8), limit: 6))
        #expect(text.text == "ab\né" && text.isCut)
        #expect(try read(Data("abcdef".utf8), limit: 6)?.isCut == false)
    }

    /// One line of megabytes would stop the text view for seconds.
    @Test func longLinesAreShortened() throws {
        let text = try #require(try read(Data((String(repeating: "x", count: 100_000) + "\nend").utf8)))
        #expect(text.isShortened && text.text.count == TextFile.lineLimit + 1 + 4 && text.text.hasSuffix("\u{2026}\nend"))
        #expect(text.lines == 2)
    }

    @Test func lineEnds() throws {
        #expect(try read(Data("a\r\nb\r\n".utf8))?.lines == 2)
        #expect(try read(Data("a\n\nb\n".utf8))?.lines == 3)
    }
}

@Suite struct Colours {
    private func words(_ text: String, _ ending: String, _ kind: CodeColors.Kind) -> [String] {
        CodeColors.spans(text, ending: ending).filter { $0.kind == kind }.map { (text as NSString).substring(with: $0.range) }
    }

    @Test func commentsAndStrings() {
        let text = "let a = \"// no\" // yes \"no\"\nlet b = 'x'"
        #expect(words(text, "js", .comment) == ["// yes \"no\""])
        #expect(words(text, "js", .string) == ["\"// no\"", "'x'"])
        #expect(words(text, "js", .keyword) == ["let", "let"])
    }

    @Test func escapesAndUnclosed() {
        #expect(words("a = \"x\\\"y\" + 1", "swift", .string) == ["\"x\\\"y\""])
        #expect(words("a /* never closed\nb", "c", .comment) == ["/* never closed\nb"])
        // A quote left open ends with its line.
        #expect(words("a = \"open\nreturn 1", "js", .keyword) == ["return"])
    }

    @Test func eachLanguage() {
        #expect(words("/* a /* b */ c */ func", "swift", .comment) == ["/* a /* b */ c */"])
        #expect(words("/* a /* b */ int c */", "c", .comment) == ["/* a /* b */"])
        #expect(words("x # y\n#if a", "py", .comment) == ["# y", "#if a"])
        #expect(words("#if DEBUG", "swift", .comment).isEmpty)
        #expect(words("select 1 -- one", "sql", .comment) == ["-- one"])
        #expect(words("SELECT a FROM b", "sql", .keyword) == ["SELECT", "FROM"])
        #expect(words("<!-- a --><p class=\"b\">it's</p>", "html", .comment) == ["<!-- a -->"])
        #expect(words("<p class=\"b\">it's</p>", "html", .string) == ["\"b\""])
        #expect(words("'''a\nb''' + `c`", "py", .string) == ["'''a\nb'''"])
        #expect(words("`a\nb`", "ts", .string) == ["`a\nb`"])
        #expect(words("\"\"\"\na \"b\"\n\"\"\"", "swift", .string) == ["\"\"\"\na \"b\"\n\"\"\""])
        #expect(words("{\"a\": true, \"b\": -1.5e3}", "json", .keyword) == ["true"])
        #expect(words("fn a<'b>(x: &'b str) {}", "rs", .string).isEmpty)
    }

    @Test func numbers() {
        #expect(words("a1 = 0xFF + 1_000.5 - x2 ... 3", "swift", .number) == ["0xFF", "1_000.5", "3"])
    }

    @Test func plainTextHasNone() {
        for ending in ["txt", "md", "log", "", "unknown"] { #expect(CodeColors.spans("let it be \"5\"", ending: ending).isEmpty) }
    }

    @Test func rangesAreInTheTextViewsUnits() {
        let text = "\"\u{1F600}\u{E9}\" let"
        #expect(words(text, "swift", .string) == ["\"\u{1F600}\u{E9}\""] && words(text, "swift", .keyword) == ["let"])
    }
}

@Suite struct Facts {
    @Test func aFile() throws {
        let path = FileManager.default.temporaryDirectory.appending(path: "pathbar-facts-" + UUID().uuidString).path(percentEncoded: false)
        try Data("hello".utf8).write(to: URL(filePath: path))
        defer { try? FileManager.default.removeItem(atPath: path) }
        let facts = try #require(ItemFacts.read(path))
        #expect(facts.size == 5 && !facts.isFolder && !facts.isCloudOnly && abs(facts.changed.timeIntervalSinceNow) < 60 && abs(facts.created.timeIntervalSinceNow) < 60)
        #expect(ItemFacts.read(path + "-gone") == nil)
    }
}

@Suite struct PreviewKinds {
    @Test(arguments: [
        ("a.png", PreviewKind.picture), ("a.HEIC", .picture), ("a.svg", .quickLook), ("a.pdf", .pdf), ("a.swift", .text), ("a.md", .text), ("a.html", .text),
        ("Makefile", .text), ("a.weird", .text), ("a.mov", .quickLook), ("a.mp3", .quickLook), ("a.docx", .quickLook), ("a.rtf", .quickLook), ("a.ttf", .quickLook),
        ("a.key", .quickLook), ("a.zip", .archive), ("a.tar.gz", .archive), ("a.7z", .icon), ("a.dmg", .icon), ("Some.app", .icon),
    ])
    func byName(_ name: String, _ kind: PreviewKind) { #expect(PreviewKind.of(name) == kind) }
}

@Suite struct KindNames {
    @Test func inWords() {
        #expect(PreviewKind.words("a.png") == "PNG image" && PreviewKind.words("a.pdf") == "PDF document")
        // To macOS this is a kind of video.
        #expect(PreviewKind.words("a.ts") == "TypeScript source")
        #expect(PreviewKind.words("a.weird") == "WEIRD file" && PreviewKind.words("Makefile") == "File" && PreviewKind.words(".env") == "File")
    }
}

@Suite struct MarkdownPages {
    private func read(_ text: String) -> [MarkdownBlock] { MarkdownBlock.read(text) }

    @Test func headingsAndParagraphs() {
        #expect(read("# One\nfirst\nline\n\nsecond\n## Two ##") == [
            .init(.heading(1), "One"), .init(.text, "first line"), .init(.text, "second"), .init(.heading(2), "Two"),
        ])
        #expect(read("Title\n===\nSub\n---") == [.init(.heading(1), "Title"), .init(.heading(2), "Sub")])
        #expect(read("#notatitle") == [.init(.text, "#notatitle")])
    }

    @Test func lists() {
        #expect(read("- a\n  more\n  - b\n- [x] c\n- [ ] d\n2. e") == [
            .init(.item("\u{2022}"), "a more"), .init(.item("\u{2022}"), "b", depth: 1), .init(.task(isDone: true), "c"), .init(.task(isDone: false), "d"), .init(.item("2."), "e"),
        ])
    }

    @Test func codeIsKeptAsItIs() {
        #expect(read("```swift\n# not a title\n\n  - x\n```\nafter") == [.init(.code, "# not a title\n\n  - x"), .init(.text, "after")])
        // Never closed.
        #expect(read("```\na") == [.init(.code, "a")])
        // Code inside a line, though it starts like a block.
        #expect(read("```npm install```\n\nafter") == [.init(.text, "```npm install```"), .init(.text, "after")])
        // A longer fence holds shorter ones.
        #expect(read("````md\n```\na\n```\n````\nafter") == [.init(.code, "```\na\n```"), .init(.text, "after")])
        #expect(read("| a | b |\n|---|---|\n| 1 | 2 |") == [.init(.code, "| a | b |\n|---|---|\n| 1 | 2 |")])
        #expect(read("---\ntitle: x\n---\nafter") == [.init(.code, "title: x"), .init(.text, "after")])
    }

    @Test func quotesAndRules() {
        #expect(read("> a\n> b\n\n***\nend") == [.init(.quote, "a b"), .init(.rule, ""), .init(.text, "end")])
        #expect(read("a\r\n\r\nb") == [.init(.text, "a"), .init(.text, "b")] && read("").isEmpty)
    }
}
