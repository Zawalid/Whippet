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
    fileprivate func snapshot(_ root: String) -> [String] {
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
            return try #require(place.reader.history(state, path: root + "/a.txt")).versions.map { place.reader.page(state, commit: $0.hash)?.absoluteString }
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

/// The commits of folders and whole projects.
extension GitReaderTests {
    @Test func everyCommit() throws {
        let place = Place(), lines = (1...20).map { "\($0)\n" }.joined()
        let root = place.project("Bloom", ["src/a é.txt": lines, "src/deep/b.txt": "b\n", "top.txt": "t\n"])
        func commit(_ words: String, _ date: String, by author: String = "Ada") {
            (place.date, place.author) = (date + "T10:00:00Z", author)
            place.git("Bloom", "add", "-A")
            place.git("Bloom", "commit", "-qm", words)
        }
        place.put("Bloom/top.txt", "t\nu\n")
        commit("fix: top\n\nThe first line of it\nwent on here.\n\n- one\n- two\n\nCo-Authored-By: Someone <a@b>", "2026-12-02")
        place.git("Bloom", "mv", "src/a é.txt", "src/new name.txt")
        place.put("Bloom/src/deep/b.txt", "b\nc\n")
        place.put("Bloom/-p.png", "\u{0}\u{1}")
        commit("feat: more", "2026-12-03", by: "Sara")
        let before = snapshot(root), state = try #require(place.reader.state(of: root))
        let quick = try #require(place.reader.log(state, folder: root, countsLines: false)), all = try #require(place.reader.log(state, folder: root, countsLines: true))
        #expect(all.steps.map(\.subject) == ["feat: more", "fix: top", "feat: one"] && quick.steps.map(\.subject) == all.steps.map(\.subject) && all.hasSeveralPeople && all.count == "3 commits" && !all.isCut)
        #expect(all.steps[1].words == ["The first line of it went on here.", "- one", "- two"] && all.steps[1].message == "fix: top\n\nThe first line of it went on here.\n\n- one\n\n- two")
        #expect(quick.steps[0].files.count == 4 && quick.steps[0].added == nil && all.steps[0].files.map(\.path) == ["-p.png", "src/deep/b.txt", "src/new name.txt"])
        #expect(all.steps[0].files.map(\.kind) == [.made, .changed, .renamed(from: "src/a é.txt")] && all.steps[0].files.map(\.added) == [nil, 1, 0] && all.steps[0].added == 1 && all.steps[2].added == 22)
        #expect(place.reader.content(state, all.steps[0].files[1], limit: 99)?.data == Data("b\nc\n".utf8) && place.reader.changes(state, all.steps[0].files[1])?.addedLines == [2])
        // Only what is in a folder.
        let src = try #require(place.reader.log(state, folder: root + "/src", countsLines: true))
        #expect(src.steps.map(\.subject) == ["feat: more", "feat: one"] && src.steps[0].files.count == 2 && src.steps[1].files.count == 2)
        #expect(place.reader.log(state, folder: root + "/nowhere", countsLines: false) == GitLog([]) && place.reader.log(state, folder: "/elsewhere", countsLines: false) == nil)
        #expect(place.reader.log(state, folder: root, countsLines: false, most: 2)?.isCut == true && place.reader.log(state, folder: root, countsLines: false, most: 3)?.isCut == false)
        // Not committed.
        #expect(place.reader.pending(state, folder: root, countsLines: true).isEmpty && snapshot(root) == before)
        place.put("Bloom/src/deep/b.txt", "b\n")
        place.put("Bloom/src/x.txt", "x")
        place.git("Bloom", "mv", "top.txt", "up.txt")
        try FileManager.default.removeItem(atPath: root + "/src/new name.txt")
        let now = try #require(place.reader.state(of: root)), pending = place.reader.pending(now, folder: root, countsLines: true)
        #expect(Set(pending.map { "\($0.change.path) \($0.added ?? -1) \($0.removed ?? -1)" }) == ["src/deep/b.txt 0 1", "src/x.txt -1 -1", "up.txt 0 0", "src/new name.txt 0 20"])
        #expect(place.reader.pending(now, folder: root + "/src/deep", countsLines: false) == [GitPending(GitChange("src/deep/b.txt", .changed))])
    }

    /// Merges, projects inside projects, and nothing at all.
    @Test func commitsThatAreOther() throws {
        let place = Place(), root = place.project("Knot", ["a.txt": "1\n"]), inner = place.project("Inner", ["i.txt": "i"])
        place.git("Knot", "checkout", "-qb", "side")
        place.put("Knot/b.txt", "b")
        place.git("Knot", "add", "-A")
        place.git("Knot", "commit", "-qm", "side")
        place.git("Knot", "checkout", "-q", "main")
        place.put("Knot/a.txt", "2\n")
        place.git("Knot", "commit", "-qam", "main")
        place.git("Knot", "merge", "-q", "--no-edit", "side")
        place.git("Knot", "commit", "-q", "--allow-empty", "-m", "nothing")
        place.git("", "clone", "-q", inner, "Knot/inner")
        place.git("Knot", "add", "inner")
        place.git("Knot", "commit", "-qm", "with inner")
        let state = try #require(place.reader.state(of: root)), log = try #require(place.reader.log(state, folder: root, countsLines: true))
        #expect(log.steps.map(\.subject).first == "with inner" && Set(log.steps.map(\.subject)) == ["with inner", "main", "side", "feat: one"])
        let one = try #require(log.steps[0].files.first)
        #expect(one.isProject && one.content == nil && one.kind == .made && one.added == nil && log.steps[0].added == nil)
        let empty = place.folder + "/Empty"
        try FileManager.default.createDirectory(atPath: empty, withIntermediateDirectories: true)
        place.git("Empty", "init", "-q")
        #expect(place.reader.state(of: empty).flatMap { place.reader.log($0, folder: empty, countsLines: true) } == GitLog([]))
    }
}

struct CommitListTests {
    private let builder = ListBuilder(home: "/Users/me", rules: IndexRules(home: "/Users/me")), now = time("2026-12-27T12:00:00Z")

    private func step(_ words: String, _ date: String, _ files: [(String, GitVersion.Kind, Int?, Int?)], by author: String = "Ada") -> GitStep {
        var step = GitStep(hash: String(repeating: String(words.count % 10), count: 40), date: time(date + ":00Z"), author: author, subject: words)
        step.files = files.map { path, kind, added, removed in
            var file = GitVersion(hash: step.hash, date: step.date, author: author, subject: words, path: path)
            (file.kind, file.added, file.removed) = (kind, added, removed)
            return file
        }
        return step
    }

    @Test func listsCommitsAndTheirFiles() throws {
        let log = GitLog([
            step("fix: a", "2026-12-20T10:00", [("src/app/Page.tsx", .changed, 3, 1), ("logo.png", .made, nil, nil)]),
            step("feat: bb", "2026-11-02T10:00", [("src/app/Page.tsx", .made, 10, 0), ("src/lib/été.ts", .renamed(from: "src/old.ts"), 0, 0), ("src/lib/z.ts", .deleted, 0, 4)], by: "Sara"),
            step("start", "2025-11-02T10:00", [("README.md", .made, 1, 0)]),
        ], calendar: utc)
        let pending = PendingFiles([GitPending(GitChange("src/x.ts", .changed), added: 2, removed: 1), GitPending(GitChange("new/", .new))])
        let list = builder.commits(log, of: "Bloom", pending: pending, changed: now, now: now, calendar: utc)
        #expect(list.sections.map(\.title) == ["Now", "December", "November", "November 2025"] && list.foot == .init("3 commits", "since 2 November 2025"))
        #expect(list.sections.flatMap(\.rows).compactMap(\.commit?.said) == ["Today at 12:00, 2 files", "20 December, 2 files, Ada", "2 November, 3 files, Sara", "2 November 2025, 1 file, Ada"])
        #expect(list.sections.flatMap(\.rows).map(\.id).prefix(1) == ["commit:"] && list.sections[1].rows[0].commit?.added == 3 && list.sections[0].rows[0].commit?.removed == 1)
        func said(_ query: String) -> [String] { builder.commits(log, of: "Bloom", pending: pending, named: query, now: now, calendar: utc).sections.flatMap(\.rows).map { $0.name + " | " + ($0.commit?.said ?? "") } }
        #expect(said("page") == ["fix: a | 20 December, Page.tsx, Ada", "feat: bb | 2 November, Page.tsx, Sara"] && said("ETE.ts") == ["feat: bb | 2 November, été.ts, Sara"])
        #expect(said("src/lib") == ["feat: bb | 2 November, été.ts and 1 more, Sara"] && said("sara november") == ["feat: bb | 2 November, 3 files, Sara"] && said("x.ts") == ["Not committed yet | 2 files"])
        #expect(builder.commits(log, of: "Bloom", named: "zz", now: now, calendar: utc).empty?.title == "No commit with \u{201C}zz\u{201D}" && builder.commits(GitLog([]), of: "a\nb").empty?.text == "Nothing in a b was ever committed.")
        // One of them.
        let files = builder.files(of: log.steps[1].hash, in: log, root: "/p/Bloom", now: now, calendar: utc)
        #expect(files.sections.flatMap(\.rows).map { $0.name + " | " + ($0.version?.said ?? "") } == ["Page.tsx | src/app, new", "été.ts | src/lib, renamed from old.ts", "z.ts | src/lib, deleted"])
        #expect(files.foot == .init("3 files", "2 November at 10:00") && Set(files.sections[0].rows.map(\.id)).count == 3 && files.sections[0].rows[0].path == "/p/Bloom/src/app/Page.tsx")
        #expect(builder.files(of: log.steps[1].hash, in: log, root: "/p", named: "lib z").sections.flatMap(\.rows).map(\.name) == ["z.ts"] && builder.files(of: log.steps[1].hash, in: log, root: "/p", named: "q").empty?.choices.map(\.title) == ["Show all"])
        let open = builder.files(pending: pending, root: "/p/Bloom").sections[0].rows
        #expect(open.map(\.name) == ["x.ts", "new"] && open.map(\.isFolder) == [false, true] && open.compactMap(\.version?.said) == ["src", "Bloom, new folder"] && builder.files(pending: PendingFiles(), root: "/p").empty?.choices.map(\.action) == [.goUp])
    }

    @Test func whatACommitSays() throws {
        var one = step("fix(app): a", "2026-12-20T10:00", (1...12).map { ("f\($0).txt", .changed, 1, 0) })
        one.words = GitStep.paragraphs("Long line\nbroken.\n\n  1. one\n    code\nSigned-off-by: A <a@b>\r\n\r\n\u{202E}x")
        #expect(one.words == ["Long line broken.", "1. one", "code", "x"])
        let log = GitLog([one, step("start", "2025-11-02T10:00", [("a", .made, 1, 0)])], calendar: utc), row = CommitRow(step: one, said: "", added: 12, removed: 0)
        let sheet = CommitSheet(row, title: one.subject, in: log, pending: PendingFiles(), root: "/p", now: now, calendar: utc)
        #expect(sheet.said == "20 December at 10:00" && sheet.files.count == 7 && sheet.count == "12 files" && sheet.hasMore && sheet.start == nil && sheet.facts.map(\.value) == [one.short])
        let present = CommitSheet(CommitRow(said: ""), title: "Not committed yet", in: log, pending: PendingFiles([GitPending(GitChange("a", .deleted))]), root: "/p", now: now, calendar: utc)
        #expect(present.hash == nil && present.files.map(\.name) == ["a"] && present.facts == [.init(label: "Last commit", value: "20 December at 10:00")])
        #expect(ItemAction.available(forCommit: true, in: "Bloom").map(\.title) == ["Show its files", "History of all of Bloom", "Copy what it says", "Open the commit on GitHub", "Copy the commit's number"] && ItemAction.available(forCommit: false) == [.showFiles, .copyMessage, .copyCommit])
    }

    /// Every key press goes through all of it.
    @Test func veryManyFiles() throws {
        var large = step("first of all", "2025-01-02T10:00", (0..<50_000).map { ("src/part \($0 / 100)/Number-\($0).ts", .made, 1, 0) })
        large.words = ["Everything"]
        let log = GitLog([step("later", "2025-02-02T10:00", [("a.ts", .made, 1, 0)]), large], calendar: utc)
        func rows(_ query: String) -> [LauncherRow] { builder.commits(log, of: "p", named: query, now: now, calendar: utc).sections.flatMap(\.rows) }
        #expect(rows("number-49999").compactMap(\.commit?.said) == ["2 January 2025 at 10:00, Number-49999.ts"] && rows("january number-4999").first?.commit?.said == "2 January 2025 at 10:00, Number-4999.ts and 10 more")
        #expect(rows("first").first?.commit?.said == "2 January 2025 at 10:00, 50,000 files".replacingOccurrences(of: "50,000", with: 50_000.formatted()) && log.found("number-49999", in: large.hash)?.name == "Number-49999.ts")
        let all = builder.files(of: large.hash, in: log, root: "/p", first: "/p/src/part 499/Number-49999.ts", now: now, calendar: utc)
        #expect(all.sections[0].rows.count == 2001 && all.sections[0].rows[0].name == "Number-49999.ts" && all.note?.hasSuffix("Type to find the others.") == true)
        let found = builder.files(of: large.hash, in: log, root: "/p", named: "499 number-49998")
        #expect(found.sections[0].rows.map(\.name) == ["Number-49998.ts"] && found.foot?.strong == "1 found" && found.note == nil)
        let clock = ContinuousClock(), took = clock.measure { _ = (rows("zzz"), rows("n"), builder.files(of: large.hash, in: log, root: "/p", named: "number 7")) }
        #expect(took < .milliseconds(1500), "\(took)")
    }

    @Test func longWords() {
        var one = step("a", "2026-12-20T10:00", [("a", .made, 1, 0)])
        one.words = (1...30).map { "- point \($0)" }
        let log = GitLog([one], calendar: utc), sheet = CommitSheet(CommitRow(step: one, said: ""), title: "a", in: log, pending: PendingFiles(), root: "/p", now: now, calendar: utc)
        #expect(sheet.start?.count == 9 && sheet.words.count == 30 && sheet.count == "1 file" && !sheet.hasMore)
    }

    @Test func looksThroughNames() {
        let names = Names(["Été/x.txt", "a\nb", "", "ab ab", "xb a"])
        #expect(names.places(of: Names.words("a B"), most: 2) == (3, [1, 3]) && names.places(of: Names.words("ete x"), most: 9) == (1, [0]) && names.places(of: [], most: 9) == (0, []))
        #expect(!names.holds(Array("zz".utf8)) && names.holds(Array("a b".utf8)) && Names([String]()).places(of: Names.words("a"), most: 1) == (0, []))
    }
}

/// What the review of folder history found.
extension GitReaderTests {
    @Test func foldersThatAreOther() throws {
        let place = Place(), root = place.project("Case", ["sub/a[1].txt": "1\n", "sub/b.txt": "b\n", "other/c.txt": "c\n"])
        #expect(rename(root + "/sub", root + "/Sub") == 0)
        place.put("Case/Sub/b.txt", "b\nc\n")
        let state = try #require(place.reader.state(of: root))
        #expect(place.reader.log(state, folder: root + "/Sub", countsLines: true)?.steps.map(\.files.count) == [2] && place.reader.pending(state, folder: root + "/Sub", countsLines: true).map(\.added) == [1])
        #expect(place.reader.history(state, path: root + "/Sub/a[1].txt")?.versions.count == 1 && place.reader.log(state, folder: root + "/nothing", countsLines: true)?.steps.isEmpty == true)
        // Moved to another folder.
        let moved = Place(), all = moved.project("Move", ["a/x.txt": "1\n2\n3\n", "b/y.txt": "y\n"])
        moved.git("Move", "mv", "a/x.txt", "b/x.txt")
        let after = try #require(moved.reader.state(of: all))
        #expect(moved.reader.pending(after, folder: all + "/a", countsLines: true).map(\.change) == [GitChange("a/x.txt", .deleted)] && moved.reader.pending(after, folder: all + "/b", countsLines: true).map(\.change.path) == ["b/x.txt"])
    }

    @Test func whatIsLeftOut() throws {
        let place = Place(), root = place.project("Left", ["src/a.txt": "a", "old/b.txt": "b", ".gitignore": "made/\n", "one[1]/c.txt": "c"])
        place.git("Left", "rm", "-rq", "--cached", "old")
        place.put("Left/.gitignore", "made/\nold/\n")
        place.git("Left", "commit", "-qam", "chore: leave it out")
        place.put("Left/made/deep/x.txt", "x")
        #expect(rename(root + "/src", root + "/Src") == 0)
        let state = try #require(place.reader.state(of: root))
        func was(_ name: String) -> Bool? { place.reader.wasCommitted(state, folder: root + name) }
        #expect(was("") == true && was("/Src") == true && was("/one[1]") == true && was("/old") == true)
        #expect(was("/made") == false && was("/made/deep") == false && place.reader.wasCommitted(state, folder: "/elsewhere") == nil)
    }

    @Test func mergesByHand() throws {
        let place = Place(), root = place.project("Hand", ["a.txt": "1\n"])
        place.git("Hand", "checkout", "-qb", "side")
        place.put("Hand/a.txt", "side\n")
        place.git("Hand", "commit", "-qam", "side")
        place.git("Hand", "checkout", "-q", "main")
        place.put("Hand/a.txt", "main\n")
        place.git("Hand", "commit", "-qam", "main")
        place.git("Hand", "merge", "-q", "-s", "ours", "--no-commit", "side")
        place.put("Hand/a.txt", "both\n")
        place.git("Hand", "commit", "-qam", "by hand")
        let state = try #require(place.reader.state(of: root)), log = try #require(place.reader.log(state, folder: root, countsLines: true))
        #expect(log.steps.first?.subject == "by hand" && log.steps.first?.files.map(\.added) == [1] && log.steps.first?.removed == 1)
    }

    /// Git had more to say than is read.
    @Test func logThatIsCut() {
        let hash = String(repeating: "a", count: 40), zero = String(repeating: "0", count: 40)
        func file(_ name: String) -> String { ":000000 100644 \(zero) \(hash) A\0\(name)\0" }
        let data = Data("\u{1}\(hash)\01\0A\0a@b\0one\0\0\n\(file("a"))\(file("b"))1\t0\ta\01\t0\tb\0".utf8), whole = GitLog.read(data)
        #expect(whole.steps[0].files.map(\.added) == [1, 1] && !whole.steps[0].isCut)
        let cut = GitLog.read(data.dropLast(3), isCut: true).steps
        #expect(cut[0].isCut && cut[0].files.map(\.path) == ["a"] && cut[0].added == nil)
        #expect(GitLog(whole.steps).filled(GitLog(cut)).steps[0].files.count == 2)
    }
}
