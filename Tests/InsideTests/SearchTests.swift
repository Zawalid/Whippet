import Foundation
import PathbarCore
import Testing
@testable import Inside

@Suite struct InsideHitTests {
    private func hit(_ query: String, _ text: String, _ path: String = "/a.md") throws -> InsideHit? {
        try InsideSearch.hit(path, .document, .now, text, #require(InsideQuery(query)))
    }

    private func marked(_ hit: InsideHit?) -> [String] { hit.map { hit in hit.marks.map { (hit.text as NSString).substring(with: $0) } } ?? [] }

    @Test func showsTheLine() throws {
        let found = try hit("late fee", "One\n  - When it comes later than five days,\ta Late   fee; a late fee of 2 % is added\nEnd")
        #expect(found?.line == 2 && found?.count == 1 && found?.text == "\u{2026}five days, a Late fee; a late fee of 2 % is added" && marked(found) == ["Late fee", "late fee"])
        #expect(try hit("two", "One\ntwo")?.text == "two" && hit("three", "One\ntwo") == nil)
    }

    @Test func saysThePage() throws {
        let text = "One\n\u{0C}two\nmore\n\u{0C}three"
        #expect(try hit("one", text, "/a.pdf")?.page == 1 && hit("two", text, "/a.PDF")?.page == 2 && hit("more", text, "/a.pdf")?.page == 2)
        #expect(try hit("three", text, "/a.pdf")?.page == 3 && hit("three", text)?.page == nil && hit("three", text)?.text == "three")
    }

    @Test func joinsTheLinesOfAPage() throws {
        let text = "Two\n\u{0C}When it is\nlate a fee\nis added\n\u{0C}Three"
        #expect(try hit("late", text, "/a.pdf")?.text == "When it is late a fee is added" && hit("late", text)?.text == "late a fee")
        #expect(try hit("when", text, "/a.pdf")?.text == "When it is late a fee" && hit("three", text, "/a.pdf")?.text == "Three" && hit("added", text, "/a.pdf")?.text == "late a fee is added")
    }

    @Test func leavesOutSignsOfALine() throws {
        #expect(try ["- [ ] A fee", "  * A fee", "## A fee", "12. A fee", "> A fee"].allSatisfy { try hit("fee", $0)?.text == "A fee" })
        #expect(try hit("fee", "#fee")?.text == "#fee" && hit("fee", "# A fee", "/a.py")?.text == "# A fee")
    }

    @Test func staysForMoreLetters() throws {
        let found = try #require(try hit("fee", "the late fees are due"))
        let more = try found.says(#require(InsideQuery("late fees")))
        #expect(more?.text == found.text && marked(more) == ["late fees"])
        #expect(try found.says(#require(InsideQuery("feest"))) == nil)
    }

    @Test func leavesOutFoldersAtAnyDepth() {
        let rules = InsideRules(home: "/h")
        #expect(rules.leavesOut("/h/w/vendor/a/b") && rules.leavesOut("/h/w/vendor") && !rules.leavesOut("/h/w/src") && !rules.leavesOut("/h"))
    }

    @Test func passwordsAreLeftOut() {
        #expect(["/h/bitwarden_export_2026.json", "/h/LastPass export.csv", "/h/Passwords/bank.txt", "/h/w/secrets/db.yml", "/h/my-passwords.txt"].allSatisfy(InsideRules.isSecret))
        #expect(!["/h/w/PasswordView.swift", "/h/secrets/a.swift", "/h/notes.md"].contains(where: InsideRules.isSecret))
        #expect(InsideRules.holdsKey("-----BEGIN PGP PRIVATE KEY BLOCK-----") && InsideRules.holdsKey("-----BEGIN RSA PRIVATE KEY-----") && !InsideRules.holdsKey("a private key"))
    }

    @Test func linesOfMillionsOfLetters() throws {
        let long = String(repeating: "é{\"a\":1},", count: 20_000)
        let clock = ContinuousClock()
        var found: InsideHit?
        let time = try clock.measure { found = try hit("needle here", long + " the needle here " + long) }
        #expect(marked(found) == ["needle here"] && (found?.text.count ?? 999) <= 160 && time < .seconds(5))
        #expect(try marked(hit("needle", String(repeating: "x", count: 4090) + "needle" + String(repeating: "y", count: 9000))) == ["needle"])
    }
}
