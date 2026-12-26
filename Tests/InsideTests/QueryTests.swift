import Foundation
import Testing
@testable import Inside

@Suite struct FoldingTests {
    private func folded(_ text: String) -> String { String(decoding: Folding.fold(text), as: UTF8.self) }

    @Test func leavesOutCaseAndAccents() {
        #expect(folded("Résumé Été\nÇa") == "resume ete\nca" && folded("e\u{301}") == "e" && folded("ABC xyz 09_") == "abc xyz 09_")
        #expect(folded("أحمد مُحَمَّد") == "احمد محمد" && folded("日本 😀 ok") == "日本 😀 ok" && folded("") == "")
    }

    @Test func keepsEveryLine() {
        let text = "é\r\n\n\u{2028}Ünï\nﬁ\n"
        #expect(folded(text).utf8.count { $0 == 0x0A } == text.utf8.count { $0 == 0x0A })
    }
}

@Suite struct InsideQueryTests {
    private func match(_ query: String, _ text: String) -> InsideQuery.Match? {
        let folded = Folding.fold(text)
        return folded.withUnsafeBufferPointer { InsideQuery(query)?.match($0) }
    }

    @Test func takesWordsApart() {
        #expect(InsideQuery("late fee")?.words == ["late", "fee"] && InsideQuery("late fee")?.phrase == "late fee")
        #expect(InsideQuery("\"late fee\" rent")?.words == ["late fee", "rent"] && InsideQuery("\u{201C}late fee\u{201D}")?.phrase == nil)
        #expect(InsideQuery("fee Fee FÉE")?.words == ["fee"] && InsideQuery("\"late")?.words == ["late"])
        #expect(InsideQuery("ab") == nil && InsideQuery("a b c") == nil && InsideQuery("  ") == nil && InsideQuery("\"\"") == nil && InsideQuery("ab cde") != nil)
    }

    @Test func needsEveryWord() {
        #expect(match("late fee", "a late\nfee") == .init(count: 2, line: 0, isTogether: false, isWord: false))
        #expect(match("late fee", "late, not fees") != nil && match("late fee", "late only") == nil && match("\"late fee\"", "late\nfee") == nil)
    }

    @Test func prefersWordsTogether() {
        #expect(match("late fee", "fee\nlate\nThe Late Fée, a late fee") == .init(count: 2, line: 2, isTogether: true, isWord: true))
        #expect(match("rent march", "rent\nmarch\nfor March the rent\n") == .init(count: 4, line: 2, isTogether: false, isWord: false))
    }

    @Test func prefersWholeWords() {
        #expect(match("fee", "coffee\nfeet\na fee.") == .init(count: 3, line: 2, isTogether: false, isWord: true))
        #expect(match("fee", "coffee") == .init(count: 1, line: 0, isTogether: false, isWord: false))
        #expect(match("sparks(at", "x.sparks(at: 1)")?.isWord == true)
    }

    @Test func marksWhatWasFound() {
        func marked(_ query: String, _ text: String) -> [String] { InsideQuery(query)?.places(in: text).map { (text as NSString).substring(with: $0) } ?? [] }
        #expect(marked("late fee", "Late fée; late; fee") == ["Late fée"] && marked("late fee", "fee, Late") == ["fee", "Late"])
        #expect(marked("resume", "Mon re\u{301}sume\u{301}") == ["re\u{301}sume\u{301}"] && marked("fee feet", "feet fee") == ["feet", "fee"])
        #expect(marked("احمد", "السيد أحمد") == ["أحمد"])
    }
}
