import FileIndex
import Foundation
import Testing

@testable import PathbarCore

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

private func time(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

private func version(_ subject: String, _ date: String, by author: String = "Ada", _ change: (inout GitVersion) -> Void = { _ in }) -> GitVersion {
    var version = GitVersion(hash: String(repeating: "a", count: 33) + String(date.filter(\.isNumber).prefix(7)), date: time(date + ":00Z"), author: author, subject: subject, path: "src/Panel.swift")
    (version.content, version.added, version.removed) = ("1", 2, 1)
    change(&version)
    return version
}

struct HistoryTests {
    private let builder = ListBuilder(home: "/h", rules: IndexRules(home: "/h"))
    private let now = time("2026-12-27T12:00:00Z")

    private func list(_ history: GitHistory, _ query: String = "", uncommitted: Uncommitted? = nil) -> LauncherList {
        builder.history(history, of: "Panel.swift", uncommitted: uncommitted, named: query, now: now, calendar: utc)
    }

    private let three = GitHistory([
        version("fix: keep the micro quiet", "2026-12-06T00:37"),
        version("feat(ui): new name", "2026-11-15T22:43") { $0.kind = .renamed(from: "src/Old panel.swift") },
        version("Première version", "2025-11-08T17:54") { $0.kind = .made },
    ])

    @Test func listsByMonth() {
        let all = list(three)
        #expect(all.sections.map(\.title) == ["December", "November", "November 2025"] && all.sections.allSatisfy { $0.count.isEmpty })
        #expect(all.rows.map { $0.version!.said } == ["6 December at 00:37", "15 November at 22:43, renamed", "8 November 2025 at 17:54"])
        #expect(all.foot == .init("3 versions", "since 8 November 2025") && all.rows.allSatisfy { $0.isTall && !$0.exists && !$0.isItem } && Set(all.rows.map(\.id)).count == 3)
        #expect(list(GitHistory([three.versions[0]])).foot == .init("1 version", "since 6 December") && list(GitHistory(three.versions, isCut: true)).foot == .init("3+ versions", ""))
        let open = list(three, uncommitted: Uncommitted(changed: time("2026-12-27T11:20:00Z"), added: 3, removed: 1))
        #expect(open.sections.map(\.title) == ["Now", "December", "November", "November 2025"] && open.rows[0].name == "Not committed yet" && open.rows[0].version?.said == "Today at 11:20")
        #expect(open.rows[0].version?.version == nil && open.rows[0].version?.added == 3 && open.foot?.strong == "3 versions")
    }

    /// Work that was put in another order later has dates that go back and forth.
    @Test func everyMonthOnce() {
        let mixed = GitHistory([version("d", "2026-11-02T10:00"), version("c", "2026-12-02T10:00"), version("b", "2026-11-09T10:00"), version("a", "2025-12-01T10:00")])
        #expect(list(mixed).sections.map(\.title) == ["December", "November", "December 2025"] && list(mixed).rows.map(\.name) == ["c", "d", "b", "a"])
    }

    @Test func findsVersions() {
        func names(_ query: String) -> [String] { list(three, query, uncommitted: Uncommitted(changed: now)).rows.map(\.name) }
        #expect(names("MICRO") == ["fix: keep the micro quiet"] && names("premiere") == ["Première version"] && names("november") == ["feat(ui): new name", "Première version"])
        #expect(names("nov 2025") == ["Première version"] && names("name ui") == ["feat(ui): new name"] && names("committed") == ["Not committed yet"] && names("ada") .count == 3)
        #expect(list(three, "micro").foot == .init("1 found", "") && list(three, "micro").sections.map(\.title) == [""])
        let none = list(three, "zzz")
        #expect(none.rows.isEmpty && none.empty?.title == "No version with \u{201C}zzz\u{201D}" && none.empty?.choices.map(\.action) == [.type("")])
    }

    @Test func neverCommitted() {
        let none = list(GitHistory([]), uncommitted: Uncommitted(changed: now))
        #expect(none.rows.isEmpty && none.empty?.title == "No history yet" && none.empty?.text == "Panel.swift was never committed, so there is only the version you have.")
        #expect(none.empty?.choices.map(\.action) == [.goUp] && none.empty?.picture == .history)
    }

    @Test func namesOnlyWhenThereAreSeveral() {
        func several(_ people: [(String, String)]) -> Bool {
            GitHistory(people.map { name, email in version("x", "2026-12-01T10:00", by: name) { $0.email = email } }).hasSeveralPeople
        }
        #expect(!several([("Ada", "ada@home.org"), ("ada", "ada@work.com"), ("A. Lovelace", "ADA@work.com")]))
        // The third says that the first two are the same.
        #expect(!several([("Ada", "a@home.org"), ("Ada L", "a@work.com"), ("Ada", "a@work.com")]))
        #expect(several([("Ada", "ada@home.org"), ("Sara", "sara@home.org")]) && !several([]))
        let both = GitHistory([version("a", "2026-12-01T10:00"), version("b", "2026-11-01T10:00", by: "Sara")])
        #expect(list(both).rows.map { $0.version!.said } == ["1 December, Ada", "1 November, Sara"] && list(both, "sara").rows.map(\.name) == ["b"])
        #expect(VersionSheet(list(both).rows[1].version!, title: "b", in: both, now: now, calendar: utc).said == "1 November at 10:00, Sara")
    }

    @Test func theRightSide() {
        func sheet(_ index: Int, others: Int? = nil) -> VersionSheet { VersionSheet(list(three).rows[index].version!, title: list(three).rows[index].name, in: three, others: others, now: now, calendar: utc) }
        #expect(sheet(0).start == "fix: " && sheet(1).start == "feat(ui): " && sheet(2).start.isEmpty && sheet(0).said == "6 December at 00:37")
        #expect(sheet(0, others: 14).facts == [.init(label: "Version", value: "aaaaaaa"), .init(label: "Changed with it", value: "14 other files")])
        #expect(sheet(0, others: 1).facts.last?.value == "1 other file" && sheet(0, others: 0).facts.count == 1)
        #expect(sheet(1).said == "15 November at 22:43, renamed from Old panel.swift" && sheet(1).facts.last == .init(label: "Name before", value: "src/Old panel.swift"))
        let open = VersionSheet(VersionRow(said: "Today at 11:20", added: 3), title: "Not committed yet", in: three, now: now, calendar: utc)
        #expect(open.said == "Changed today at 11:20" && open.facts == [.init(label: "Compared with", value: "6 December at 00:37")] && open.start.isEmpty)
    }

    @Test(arguments: [("fix: a", "fix: "), ("feat(app)!: b", "feat(app)!: "), ("Merge x: y", ""), ("fix:", ""), ("http://x", ""), ("A long sentence", "")])
    func startsOfWords(_ subject: String, _ start: String) { #expect(GitVersion.start(of: subject) == start) }

    @Test func namesOfCopies() {
        #expect(version("x", "2026-11-15T22:43").copyName(calendar: utc) == "Panel (15 November 2026 22.43).swift")
        #expect(version("x", "2026-01-05T02:03") { $0.path = ".gitignore" }.copyName(calendar: utc) == ".gitignore (5 January 2026 02.03)")
    }

    @Test func actionsOfVersions() {
        let one = version("x", "2026-11-15T22:43"), gone = version("x", "2026-11-15T22:43") { $0.content = nil }
        #expect(ItemAction.available(for: one, isText: true, isPushed: true).map(\.title) == ["Open this version", "Copy its text", "Save a copy to\u{2026}", "Open the commit on GitHub", "Copy the commit's number"])
        #expect(ItemAction.available(for: one, isText: false, isPushed: false) == [.openVersion, .saveVersion, .copyCommit] && ItemAction.available(for: gone, isText: true, isPushed: false) == [.copyCommit])
        let row = LauncherRow(path: "/p/a.txt", name: "a.txt", isFolder: false)
        #expect(ItemAction.available(for: row, commands: [], isPinned: false, canChange: true, hasHistory: true).prefix(4) == [.open, .showInFinder, .history, .openWith])
    }

    @Test func whereItChanged() throws {
        let diff = try #require(GitDiff(Data("@@ -9,4 +10,5 @@ final class Panel {\n one\n-two\n+TWO\n+more\n three\n four\n@@ -40 +42 @@ import AppKit\n-x\n+y\n@@ -50,2 +51 @@\n z\n-gone\n".utf8)))
        #expect(diff.parts.map(\.about) == ["final class Panel", "", ""] && diff.addedLines == [11, 12, 42] && diff.firstChange == 11)
        #expect(diff.parts.map { $0.title(inCode: true) } == ["Line 10, final class Panel", "Line 42", "Line 51"] && diff.parts[0].title(inCode: false) == "Lines 10 to 14")
        #expect(GitDiff(Data("@@ -1 +0,0 @@\n-x\n".utf8))?.firstChange == 1)
        let all = GitDiff(all: try #require(TextFile(Data("a\r\nb".utf8), isCut: false)), .added)
        #expect(all.parts.map(\.lines) == [[.init(kind: .added, text: "a"), .init(kind: .added, text: "b")]] && all.addedLines == [1, 2] && !all.isCut)
        let long = GitDiff(all: try #require(TextFile(Data(String(repeating: "a\n", count: 7000).utf8), isCut: false)), .added)
        #expect(long.isCut && long.count(.added) == GitDiff.mostLines)
    }

    /// Nothing here is what Git says.
    @Test func strangeAnswers() {
        #expect(GitHistory.read(Data()).isEmpty && GitHistory.read(Data("fatal: bad\0\0\u{1}abc\0".utf8)).isEmpty)
        let start = "\u{1}" + String(repeating: "a", count: 40)
        #expect(GitHistory.read(Data("\(start)\0001\0Ada".utf8)).isEmpty && GitHistory.read(Data("\(start)\0001\0Ada\0a@b\0x\0\n:100644 100644 1 2 M".utf8)).isEmpty)
        #expect(GitHistory.read(Data("\(start)\0001\0Ada\0a@b\0x\0\n:100644 100644 1 2 R100\0old".utf8)).isEmpty)
        let odd = GitHistory.read(Data("\(start)\0no\0A\u{202E}da\0a@b\0a\u{202E}b\tc\0\n:100644 100644 1 2 M\0p\0-\t-\tp\0".utf8))
        #expect(odd.map(\.subject) == ["ab c"] && odd.first?.author == "Ada" && odd.first?.added == nil && odd.first?.date == Date(timeIntervalSince1970: 0))
    }
}

extension HistoryTests {
    /// A copy never takes the place of something, and what it is made of may not be written to.
    @Test func savesBesideWhatIsThere() throws {
        let folder = URL.temporaryDirectory.appending(path: "pathbar-save-\(UUID().uuidString)").path(percentEncoded: false), files = FileManager.default
        try files.createDirectory(atPath: folder + "/to", withIntermediateDirectories: true)
        defer { try? files.removeItem(atPath: folder) }
        let old = folder + "/été (1 May).txt"
        try "old".write(toFile: old, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o444], ofItemAtPath: old)
        #expect(try FileWork.save(old, into: folder + "/to") == folder + "/to/été (1 May).txt")
        try "mine".write(toFile: folder + "/to/été (1 May).txt", atomically: true, encoding: .utf8)
        // Also not the place of a link that leads nowhere.
        try files.createSymbolicLink(atPath: folder + "/to/été (1 May) 2.txt", withDestinationPath: folder + "/nowhere")
        #expect(try FileWork.save(old, into: folder + "/to", isProgram: true) == folder + "/to/été (1 May) 3.txt")
        #expect(try String(contentsOfFile: folder + "/to/été (1 May).txt", encoding: .utf8) == "mine" && !files.fileExists(atPath: folder + "/nowhere"))
        func mode(_ name: String) throws -> Int? { try files.attributesOfItem(atPath: folder + "/to/" + name)[.posixPermissions] as? Int }
        #expect(try mode("été (1 May) 3.txt") == 0o755 && FileWork.save(old, into: folder + "/to").hasSuffix(" 4.txt") && mode("été (1 May) 4.txt") == 0o644)
        #expect(throws: FileWork.Problem.folderGone) { try FileWork.save(old, into: folder + "/none") }
        #expect(throws: FileWork.Problem.gone) { try FileWork.save(folder + "/none.txt", into: folder + "/to") }
        #expect(GitVersion.isElsewhere(Data("version https://git-lfs.github.com/spec/v1\noid sha256:1\nsize 2\n".utf8)) && !GitVersion.isElsewhere(Data("version 2".utf8)))
    }
}

/// With the real Git, on projects made for it.
extension GitReaderTests {
    @Test func everyVersion() throws {
        let place = Place(), name = "old é name.txt", lines = (1...30).map { "\($0)\n" }
        let root = place.project("Embers", [name: lines.joined(), "other.txt": "x"])
        func commit(_ words: String, _ date: String, by author: String = "Ada") {
            (place.date, place.author) = (date + "T10:00:00Z", author)
            place.git("Embers", "add", "-A")
            place.git("Embers", "commit", "-qm", words)
        }
        place.put("Embers/other.txt", "y")
        commit("not this one", "2026-12-02")
        place.git("Embers", "mv", name, "docs name.txt")
        place.put("Embers/docs name.txt", "zero\n" + lines.joined())
        commit("feat: a name", "2026-12-03", by: "Sara")
        place.put("Embers/docs name.txt", "zero\n" + lines.dropLast().joined())
        place.put("Embers/other.txt", "z")
        place.put("Embers/third.txt", "3")
        commit("fix: one less", "2026-12-04")
        let path = root + "/docs name.txt", before = snapshot(root)
        var state = try #require(place.reader.state(of: root))
        let history = try #require(place.reader.history(state, path: path)), all = history.versions
        #expect(all.map(\.subject) == ["fix: one less", "feat: a name", "feat: one"] && history.hasSeveralPeople && !history.isCut)
        #expect(all.map(\.kind) == [.changed, .renamed(from: name), .made] && all.map(\.path) == ["docs name.txt", "docs name.txt", name])
        #expect(all.map(\.added) == [0, 1, 30] && all.map(\.removed) == [1, 0, 0] && all.map(\.author) == ["Ada", "Sara", "Ada"])
        #expect(all[1].date == time("2026-12-03T10:00:00Z") && place.reader.history(state, path: path, most: 2)?.isCut == true && place.reader.history(state, path: path, most: 3)?.isCut == false)
        // One of them.
        #expect(all.map { place.reader.others(state, $0) } == [2, 0, 1])
        #expect(place.reader.content(state, all[2], limit: 1 << 20)?.data == Data(lines.joined().utf8) && place.reader.content(state, all[2], limit: 10)?.isCut == true)
        let changes = try #require(place.reader.changes(state, all[1]))
        #expect(changes.addedLines == [1] && changes.count(.removed) == 0 && changes.firstChange == 1 && place.reader.changes(state, all[2])?.count(.added) == 30)
        // What is different now, with what is not committed.
        #expect(place.reader.since(state, all[0], path: path) == .nothing)
        guard case .lines(let since)? = place.reader.since(state, all[2], path: path) else { throw CocoaError(.featureUnsupported) }
        #expect(since.count(.added) == 1 && since.count(.removed) == 1)
        #expect(snapshot(root) == before)
        place.put("Embers/docs name.txt", "zero\n")
        state = try #require(place.reader.state(of: root))
        guard case .lines(let now)? = place.reader.since(state, all[0], path: path) else { throw CocoaError(.featureUnsupported) }
        #expect(now.count(.removed) == 29 && place.reader.history(state, path: path)?.versions == all)
        // A new name that is not committed yet.
        place.git("Embers", "checkout", "-q", "--", ".")
        place.git("Embers", "mv", "docs name.txt", "new.txt")
        state = try #require(place.reader.state(of: root))
        #expect(place.reader.history(state, path: root + "/new.txt")?.versions == all)
        // Asked about one file only, as for its history.
        #expect(place.reader.state(of: root, for: root + "/new.txt")?.changes == [GitChange("new.txt", .new)])
        place.put("Embers/other.txt", "changed")
        #expect(place.reader.state(of: root, for: root + "/other.txt")?.changes == [GitChange("other.txt", .changed)] && place.reader.state(of: root, for: root + "/third.txt")?.changes == [])
        place.put("Embers/never.txt", "x")
        #expect(place.reader.history(state, path: root + "/never.txt") == GitHistory([]) && place.reader.history(state, path: root) == nil)
    }

    /// The names, sizes and dates of everything in a project, and in Git's own folder.
    private func snapshot(_ root: String) -> [String] {
        (FileManager.default.enumerator(atPath: root)?.allObjects as? [String] ?? []).sorted().map { name in
            var info = stat()
            lstat(root + "/" + name, &info)
            return "\(name) \(info.st_size) \(info.st_ino) \(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec) \(info.st_mode)"
        }
    }

    @Test func mergesPicturesAndWhatIsGone() throws {
        let place = Place(), root = place.project("Merge", ["a.txt": "1\n2\n3\n4\n5\n6\n7\n"])
        func commit(_ words: String) {
            place.git("Merge", "add", "-A")
            place.git("Merge", "commit", "-qm", words)
        }
        for (branch, line) in [("one", "ONE"), ("two", "TWO")] {
            place.git("Merge", "checkout", "-qb", branch, "main")
            place.put("Merge/a.txt", "1\n2\n\(line)\n4\n5\n6\n7\n")
            place.put("Merge/\(branch).txt", branch)
            commit(branch)
        }
        place.git("Merge", "merge", "-q", "one")
        place.put("Merge/a.txt", "1\n2\nBOTH\n4\n5\n6\n7\n")
        commit("by hand")
        // One that changed nothing in it.
        place.git("Merge", "checkout", "-qb", "side")
        place.put("Merge/side.txt", "s")
        commit("side")
        place.git("Merge", "checkout", "-q", "two")
        place.put("Merge/b.txt", "b")
        commit("b")
        place.git("Merge", "merge", "-q", "--no-edit", "side")
        var state = try #require(place.reader.state(of: root))
        let all = try #require(place.reader.history(state, path: root + "/a.txt")).versions
        #expect(all.map(\.subject).first == "by hand" && Set(all.map(\.subject)) == ["by hand", "one", "two", "feat: one"] && all.count == 4)
        #expect(place.reader.changes(state, all[0])?.count(.added) == 1 && place.reader.content(state, all[0], limit: 100)?.data == Data("1\n2\nBOTH\n4\n5\n6\n7\n".utf8))
        // Deleted, and back later. And one made from another.
        place.git("Merge", "rm", "-q", "a.txt")
        commit("gone")
        place.put("Merge/a.txt", "again\n")
        commit("again")
        let long = (1...40).map { "line \($0)\n" }.joined()
        place.put("Merge/long.txt", long)
        commit("long")
        place.put("Merge/copy.txt", long)
        commit("a copy")
        try Data([0x89, 0x50, 0x4E, 0x47, 0, 1, 2]).write(to: URL(filePath: root + "/p.png"))
        commit("picture")
        try Data([0x89, 0x50, 0x4E, 0x47, 0, 1, 3, 4]).write(to: URL(filePath: root + "/p.png"))
        commit("picture again")
        state = try #require(place.reader.state(of: root))
        let gone = try #require(place.reader.history(state, path: root + "/a.txt")).versions
        #expect(gone.prefix(3).map(\.kind) == [.made, .deleted, .changed] && gone[1].content == nil && gone[1].path == "a.txt")
        #expect(place.reader.changes(state, gone[1])?.count(.removed) == 7 && place.reader.since(state, gone[1], path: root + "/a.txt") == nil)
        let copy = try #require(place.reader.history(state, path: root + "/copy.txt")).versions
        #expect(copy.map(\.kind) == [.copied(from: "long.txt")] && copy[0].content != nil)
        let pictures = try #require(place.reader.history(state, path: root + "/p.png")).versions
        #expect(pictures.count == 2 && pictures.allSatisfy { $0.added == nil && $0.removed == nil } && place.reader.changes(state, pictures[0]) == nil)
        #expect(place.reader.since(state, pictures[1], path: root + "/p.png") == .other && place.reader.content(state, pictures[1], limit: 100)?.data.count == 7)
    }

    @Test func whichCommitsArePushed() throws {
        let place = Place(), root = place.project("Lopper", ["a.txt": "one\n"])
        place.git("", "init", "-q", "--bare", "there.git")
        place.git("Lopper", "remote", "add", "origin", place.folder + "/there.git")
        place.git("Lopper", "push", "-qu", "origin", "main")
        place.put("Lopper/a.txt", "two\n")
        place.git("Lopper", "commit", "-qam", "two")
        func pages() throws -> [String?] {
            let state = try #require(place.reader.state(of: root))
            return try #require(place.reader.history(state, path: root + "/a.txt")).versions.map { place.reader.page(state, $0)?.absoluteString }
        }
        // Not on GitHub at all.
        #expect(try pages() == [nil, nil])
        place.git("Lopper", "config", "remote.origin.url", "git@github.com:me/lopper.git")
        let first = place.git("Lopper", "rev-parse", "HEAD~1").trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(try pages() == [nil, "https://github.com/me/lopper/commit/\(first)"])
    }

    /// Settings and attributes of a project that would run programs or hide lines.
    @Test func historyRunsNothing() throws {
        let place = Place(), root = place.project("Evil", ["-a.txt": "one\n", ".gitattributes": "*.txt filter=evil diff=evil merge=evil\n"])
        place.put("Evil/-a.txt", "two\n")
        place.git("Evil", "commit", "-qam", "two")
        place.put("Evil/-a.txt", "three\n")
        for key in ["filter.evil.clean", "filter.evil.smudge", "filter.evil.process", "core.fsmonitor", "diff.evil.textconv", "diff.evil.command", "diff.external", "core.pager", "gpg.program"] {
            place.git("Evil", "config", key, "sh -c 'echo \(key) >> \(place.folder)/ran; cat'")
        }
        for (key, value) in [("log.showSignature", "true"), ("log.showRoot", "false"), ("diff.renames", "false"), ("diff.noprefix", "true"), ("log.diffMerges", "on"), ("diff.wordRegex", "."), ("color.ui", "always"), ("log.date", "relative")] { place.git("Evil", "config", key, value) }
        let before = snapshot(root), state = try #require(place.reader.state(of: root)), path = root + "/-a.txt"
        let all = try #require(place.reader.history(state, path: path)).versions
        #expect(all.map(\.subject) == ["two", "feat: one"] && all.map(\.added) == [1, 1] && place.reader.others(state, all[1]) == 1)
        #expect(place.reader.changes(state, all[0])?.count(.added) == 1 && place.reader.changes(state, all[1])?.count(.added) == 1 && place.reader.content(state, all[1], limit: 99) != nil)
        guard case .lines(let since)? = place.reader.since(state, all[1], path: path) else { throw CocoaError(.featureUnsupported) }
        #expect(since.parts.first?.lines.map(\.text) == ["one", "three"])
        #expect(snapshot(root) == before && !FileManager.default.fileExists(atPath: place.folder + "/ran"))
    }

    /// Git LFS is set up for the whole account, not by the project, and would put files in it.
    @Test func leavesLargeFilesToThemselves() throws {
        let place = Place(), pointer = "version https://git-lfs.github.com/spec/v1\noid sha256:1\nsize 4\n"
        let root = place.project("Large", ["a.csv": "before\n", ".gitattributes": "*.csv filter=lfs diff=lfs merge=lfs -text\n"])
        place.put("Large/a.csv", pointer)
        place.git("Large", "commit", "-qam", "kept elsewhere")
        place.put("Large/a.csv", "now\n")
        place.put(".gitconfig", "[filter \"lfs\"]\n\tclean = \"sh -c 'echo x >> \(place.folder)/ran; cat'\"\n\trequired = true\n")
        var reader = place.reader
        (reader.own["HOME"], reader.own["XDG_CONFIG_HOME"]) = (place.folder, nil)
        let state = try #require(reader.state(of: root)), path = root + "/a.csv", all = try #require(reader.history(state, path: path)).versions
        try? FileManager.default.removeItem(atPath: place.folder + "/ran")
        let before = snapshot(root)
        #expect(all.map(\.subject) == ["kept elsewhere", "feat: one"] && reader.diff(state, path: path) == nil && reader.since(state, all[0], path: path) == .other)
        guard case .lines(let since)? = reader.since(state, all[1], path: path) else { throw CocoaError(.featureUnsupported) }
        #expect(since.parts.first?.lines.map(\.text) == ["before", "now"])
        #expect(snapshot(root) == before && !FileManager.default.fileExists(atPath: place.folder + "/ran"))
        // It would have run otherwise.
        _ = reader.run(["diff", "HEAD", "--", "a.csv"], in: root, state.settings)
        #expect(FileManager.default.fileExists(atPath: place.folder + "/ran"))
    }

    /// Old files that were never downloaded are left where they are.
    @Test func withoutTheOldFiles() throws {
        let place = Place(), root = place.project("Far", ["a.txt": "one\n"])
        let old = place.git("Far", "rev-parse", "HEAD:a.txt").trimmingCharacters(in: .whitespacesAndNewlines)
        place.put("Far/a.txt", "two\n")
        place.git("Far", "commit", "-qam", "two")
        try FileManager.default.removeItem(atPath: "\(root)/.git/objects/\(old.prefix(2))/\(old.dropFirst(2))")
        let state = try #require(place.reader.state(of: root)), history = try #require(place.reader.history(state, path: root + "/a.txt"))
        #expect(history.versions.map(\.subject) == ["two", "feat: one"] && history.versions.allSatisfy { $0.added == nil })
        #expect(place.reader.content(state, history.versions[1], limit: 100) == nil && place.reader.changes(state, history.versions[0]) == nil && place.reader.since(state, history.versions[1], path: root + "/a.txt") == nil)
    }
}
