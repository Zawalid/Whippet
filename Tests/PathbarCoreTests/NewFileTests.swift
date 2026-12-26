import FileIndex
import Foundation
import Testing
@testable import PathbarCore

private let home = "/Users/me"
private let folder = home + "/P"
private let builder = ListBuilder(home: home, rules: IndexRules(home: home))
private let invoice = NewFile.Template(path: "/T/Invoice.docx"), meeting = NewFile.Template(path: "/T/Meeting.md")

private func list(_ query: String, _ files: [String] = [], in place: String? = folder, chosen: NewFile.Template? = nil, results: SearchResults = SearchResults()) -> LauncherList {
    let contents = FolderContents(path: folder, items: files.map { FolderContents.Item(name: $0, isFolder: false, size: 1) })
    return builder.search(
        query, in: place, contents: place == nil ? nil : contents, results: results, command: nil, searched: true,
        new: NewFile.Offer(query, templates: [invoice, meeting], chosen: chosen))
}

@Suite struct NewFiles {
    @Test func whichWordsAskForAFile() {
        #expect(NewFile.request("new") == .kinds(stem: nil))
        #expect(NewFile.request("New") == .kinds(stem: nil))
        #expect(NewFile.request("new notes") == .kinds(stem: "notes"))
        #expect(NewFile.request("new notes.md") == .create(name: "notes.md"))
        #expect(NewFile.request("new my long name.txt") == .create(name: "my long name.txt"))
        #expect(NewFile.request("new .env") == .create(name: ".env"))
        #expect(NewFile.request("new archive.tar.gz") == .create(name: "archive.tar.gz"))
        // Not endings.
        #expect(NewFile.request("new Dr. Smith") == .kinds(stem: "Dr. Smith"))
        #expect(NewFile.request("new plan 2.0") == .kinds(stem: "plan 2.0"))
        #expect(NewFile.request("new york.") == .kinds(stem: "york"))
        #expect(NewFile.request("new .") == nil && NewFile.request("new ..") == nil)
        for other in ["news", "newnotes.md", "renew x.md", "", "ne", "new a/b.md"] { #expect(NewFile.request(other) == nil) }
    }

    @Test func aFullNameIsMadeFirst() {
        let rows = list("new notes.txt").rows
        #expect(rows.map(\.name) == ["Create notes.txt"] && rows[0].kind == .create(nil) && rows[0].path == folder + "/notes.txt")
    }

    @Test func templatesWithTheSameEndingFollow() {
        #expect(list("new notes.md").rows.map(\.kind) == [.create(nil), .create(meeting)])
        #expect(list("new notes.md", chosen: meeting).rows.map(\.kind) == [.create(meeting), .create(nil)])
        // Chosen, but another ending was typed since.
        #expect(list("new notes.txt", chosen: meeting).rows.map(\.kind) == [.create(nil)])
    }

    @Test func aTakenNameShowsWhatIsThere() {
        // The disk ignores case.
        let shown = list("new notes.md", ["Notes.md"])
        #expect(shown.rows.map(\.kind) == [.item] && shown.rows[0].path == folder + "/Notes.md" && shown.sections[0].title == "Already in P")
    }

    @Test func anItemReallyNamedThatComesFirst() {
        let hit = Hit(path: home + "/Q/new york.pdf", name: "new york.pdf", isFolder: false, kind: .prefix)
        var results = SearchResults()
        results.elsewhere = [hit]
        #expect(list("new york.pdf", results: results).rows.map(\.name) == ["new york.pdf", "Create york.pdf"])
        // Something merely similar does not.
        results.elsewhere = [Hit(path: home + "/Q/new york.pdf.zip", name: "new york.pdf.zip", isFolder: false, kind: .prefix)]
        #expect(list("new york.pdf", results: results).rows.map(\.name) == ["Create york.pdf", "new york.pdf.zip"])
    }

    @Test func accentsAndSeparatorsDoNotHideWhatIsThere() {
        for (typed, name) in [("new resume.pdf", "New Résumé.pdf"), ("new logo.png", "new-logo.png"), ("new site_map.md ", "New Site Map.md")] {
            var results = SearchResults()
            results.here = [Hit(path: folder + "/" + name, name: name, isFolder: false, kind: .prefix)]
            #expect(list(typed, results: results).rows.first?.name == name)
        }
    }

    @Test func aTemplateWithoutAnEndingKeepsItsName() {
        let make = NewFile.Template(path: "/T/Makefile"), license = NewFile.Template(path: "/T/LICENSE-2.0")
        #expect(license.ending == "" && license.title == "LICENSE-2.0")
        func offer(_ query: String, _ files: [String] = [], chosen: NewFile.Template?) -> LauncherList {
            builder.search(
                query, in: folder, contents: FolderContents(path: folder, items: files.map { FolderContents.Item(name: $0, isFolder: false, size: 1) }),
                results: SearchResults(), command: nil, searched: true, new: NewFile.Offer(query, templates: [make, license], chosen: chosen))
        }
        #expect(offer("new", chosen: nil).rows.map(\.detail) == ["untitled.txt", "untitled.md", "Makefile", "LICENSE-2.0"])
        #expect(offer("new", ["makefile"], chosen: nil).rows[2].detail == "Makefile 2")
        // Choosing it wrote its name, and that is the whole name.
        #expect(offer("new Makefile", chosen: make).rows.first?.kind == .create(make))
        #expect(offer("new Makefile", chosen: make).rows.first?.path == folder + "/Makefile")
        #expect(offer("new york", chosen: make).rows.first?.kind == .create(make))
        #expect(offer("new Makefile", ["Makefile"], chosen: make).rows.map(\.kind) == [.item])
        // Not chosen, it may be any search.
        #expect(offer("new york", chosen: nil).rows.first?.kind == .newKind(nil, name: "york.txt"))
        #expect(offer("new york.txt", chosen: make).rows.map(\.kind) == [.create(nil)])
    }

    @Test func kindsComeFirstOnlyForTheWordAlone() {
        let hit = Hit(path: folder + "/newest", name: "newest", isFolder: true, kind: .prefix)
        var results = SearchResults()
        results.elsewhere = [hit]
        let alone = list("new", results: results)
        #expect(alone.rows.map(\.name) == ["Text file", "Markdown file", "Invoice", "Meeting", "newest"])
        #expect(alone.rows.prefix(4).map(\.detail) == ["untitled.txt", "untitled.md", "untitled.docx", "untitled.md"])
        let named = list("new plan", results: results)
        #expect(named.rows.map(\.name) == ["newest", "Text file", "Markdown file", "Invoice", "Meeting"])
        #expect(named.rows[1].detail == "plan.txt")
        // Return on a kind only writes the name: nothing is made by accident.
        #expect(named.rows[1].kind == .newKind(nil, name: "plan.txt"))
    }

    @Test func aFreeNameIsSuggested() {
        #expect(list("new", ["untitled.txt", "Untitled 2.txt"]).rows[0].detail == "untitled 3.txt")
    }

    @Test func theStartScreenHasNoFolderToMakeItIn() {
        #expect(list("new notes.md", in: nil).rows.isEmpty)
        #expect(list("new notes.md", in: nil).note?.contains("Go into a folder first") == true)
    }

    @Test func rowsHaveDifferentIDs() {
        for query in ["new", "new notes.md"] { let ids = list(query).rows.map(\.id); #expect(Set(ids).count == ids.count) }
    }

    @Test func aRowThatIsNotThereYetHasNoActions() {
        for row in list("new").rows + list("new notes.md").rows {
            #expect(!row.exists && ItemAction.available(for: row, commands: [], isPinned: false, canChange: true).isEmpty)
        }
    }
}

@Suite struct MakingFiles {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "pathbar-new-\(UUID().uuidString)").path(percentEncoded: false)
    init() throws { try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }

    private func text(_ name: String) -> String? { try? String(contentsOfFile: folder + "/" + name, encoding: .utf8) }

    @Test func emptyAndFromATemplate() throws {
        defer { try? FileManager.default.removeItem(atPath: folder) }
        try "hello".write(toFile: folder + "/T.md", atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: folder + "/T.md")
        try NewFile.make(folder + "/été #1.txt", from: nil)
        try NewFile.make(folder + "/b.md", from: NewFile.Template(path: folder + "/T.md"))
        #expect(text("été #1.txt") == "" && text("b.md") == "hello")
        let date = try FileManager.default.attributesOfItem(atPath: folder + "/b.md")[.modificationDate] as? Date
        #expect(try #require(date).timeIntervalSinceNow > -60)
    }

    @Test func neverOverwrites() throws {
        defer { try? FileManager.default.removeItem(atPath: folder) }
        for name in ["a.md", "T.md"] { try name.write(toFile: folder + "/" + name, atomically: true, encoding: .utf8) }
        for template in [nil, NewFile.Template(path: folder + "/T.md")] {
            for name in ["a.md", "A.MD"] {
                #expect(throws: NewFile.Failure.taken) { try NewFile.make(folder + "/" + name, from: template) }
            }
        }
        #expect(text("a.md") == "a.md")
        // Not through a link that leads nowhere either.
        try FileManager.default.createSymbolicLink(atPath: folder + "/l.md", withDestinationPath: folder + "/gone.md")
        #expect(throws: NewFile.Failure.taken) { try NewFile.make(folder + "/l.md", from: nil) }
        #expect(text("gone.md") == nil)
    }

    @Test func aTemplateStoredAsAFolderIsCopiedWhole() throws {
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let template = NewFile.Template(path: folder + "/T.rtfd")
        try FileManager.default.createDirectory(atPath: template.path, withIntermediateDirectories: true)
        try "inside".write(toFile: template.path + "/TXT.rtf", atomically: true, encoding: .utf8)
        try NewFile.make(folder + "/b.rtfd", from: template)
        #expect(text("b.rtfd/TXT.rtf") == "inside")
        try "changed".write(toFile: folder + "/b.rtfd/TXT.rtf", atomically: true, encoding: .utf8)
        #expect(throws: NewFile.Failure.taken) { try NewFile.make(folder + "/B.rtfd", from: template) }
        #expect(text("b.rtfd/TXT.rtf") == "changed" && text("b.rtfd/T.rtfd/TXT.rtf") == nil)
        #expect(throws: NewFile.Failure.folderGone) { try NewFile.make(folder + "/no/b.rtfd", from: template) }
    }

    /// Pathbar may read what other programs may not, so a link must not make it hand that over.
    @Test func linksAreNoTemplates() throws {
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let files = FileManager.default
        for name in ["T", "secret", "out"] { try files.createDirectory(atPath: folder + "/" + name, withIntermediateDirectories: true) }
        try "secret".write(toFile: folder + "/secret/s.md", atomically: true, encoding: .utf8)
        try "ours".write(toFile: folder + "/T/a.md", atomically: true, encoding: .utf8)
        try files.createSymbolicLink(atPath: folder + "/T/l.md", withDestinationPath: folder + "/secret/s.md")
        try files.createSymbolicLink(atPath: folder + "/L", withDestinationPath: folder + "/secret")
        #expect(NewFile.templates(in: folder + "/T").map(\.title) == ["a"])
        #expect(NewFile.templates(in: folder + "/L").isEmpty)
        // Put there after it was offered.
        for source in ["T/l.md", "L/s.md"] {
            #expect(throws: NewFile.Failure.self) { try NewFile.make(folder + "/out/x.md", from: NewFile.Template(path: folder + "/" + source)) }
            #expect(text("out/x.md") == nil)
        }
    }

    @Test func aLockedTemplateMakesAFileThatCanBeChanged() throws {
        let template = folder + "/T.md"
        defer {
            for name in ["T.md", "b.md"] { chflags(folder + "/" + name, 0) }
            try? FileManager.default.removeItem(atPath: folder)
        }
        try "hello".write(toFile: template, atomically: true, encoding: .utf8)
        chmod(template, 0o444)
        chflags(template, UInt32(UF_IMMUTABLE))
        try NewFile.make(folder + "/b.md", from: NewFile.Template(path: template))
        let file = try FileHandle(forWritingTo: URL(filePath: folder + "/b.md"))
        try file.close()
        #expect(text("b.md") == "hello")
    }

    @Test func saysWhyItCannot() throws {
        defer {
            chmod(folder, 0o755)
            try? FileManager.default.removeItem(atPath: folder)
        }
        #expect(throws: NewFile.Failure.nameTooLong) { try NewFile.make(folder + "/" + String(repeating: "a", count: 300) + ".md", from: nil) }
        #expect(throws: NewFile.Failure.folderGone) { try NewFile.make(folder + "/no/a.md", from: nil) }
        chmod(folder, 0o555)
        #expect(throws: NewFile.Failure.notAllowed) { try NewFile.make(folder + "/a.md", from: nil) }
    }

    @Test func templatesAreTheVisibleFilesInTheirFolder() throws {
        defer { try? FileManager.default.removeItem(atPath: folder) }
        for name in ["b.md", "A.docx", ".DS_Store"] { FileManager.default.createFile(atPath: folder + "/" + name, contents: nil) }
        try FileManager.default.createDirectory(atPath: folder + "/sub", withIntermediateDirectories: true)
        #expect(NewFile.templates(in: folder).map(\.title) == ["A", "b"])
        #expect(NewFile.templates(in: folder + "/none").isEmpty)
    }
}
