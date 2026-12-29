import FileIndex
import Foundation
import Testing

@testable import WhippetCore

struct GitTests {
    private func status(_ lines: String...) -> Data { Data(lines.joined(separator: "\0").utf8 + [0]) }
    private static let one = "1 .M N... 100644 100644 100644 5626abf 5626abf "

    @Test func readsAStatus() throws {
        let state = try #require(GitState(root: "/p", status: status(
            "# branch.oid 26048b6", "# branch.head main", "# branch.upstream origin/main", "# branch.ab +2 -1", Self.one + "Sources/a file.swift",
            "1 A. N... 000000 100644 100644 0 1 b.txt", "1 .D N... 1 1 0 1 1 gone.txt", "2 R. N... 1 1 1 1 1 R100 new name.txt", "old name.txt",
            "u UU N... 1 1 1 1 1 1 1 both.txt", "? Notes/", "? Sources/deep/x.txt")))
        #expect(state.branch == "main" && state.ahead == 2 && state.upstream == "origin/main" && state.hasCommits)
        #expect(state.changes == [
            GitChange("Sources/a file.swift", .changed), GitChange("b.txt", .new), GitChange("gone.txt", .deleted), GitChange("new name.txt", .renamed, from: "old name.txt"),
            GitChange("both.txt", .conflict), GitChange("Notes/", .new), GitChange("Sources/deep/x.txt", .new),
        ])
        func mark(_ path: String, _ isFolder: Bool = false) -> GitMark? { state.mark(for: path, isFolder: isFolder) }
        #expect(mark("/p", true) == .project(branch: "main", changed: 7, ahead: 2))
        #expect(mark("/p/Sources", true) == .holds(2) && mark("/p/Sources/deep", true) == .holds(1) && mark("/p/Sources/a file.swift") == .file(.changed))
        #expect(mark("/p/Notes", true) == .file(.new) && mark("/p/Notes/sub/y.md") == .file(.new) && mark("/p/Tests", true) == nil && mark("/p/c.txt") == nil)
        #expect(mark("/pq/b.txt") == nil && mark("/", true) == nil)
    }

    @Test func statusOfUnusualProjects() throws {
        let new = try #require(GitState(root: "/p", status: status("# branch.oid (initial)", "# branch.head main")))
        #expect(!new.hasCommits && new.branch == "main" && new.changes.isEmpty)
        let older = try #require(GitState(root: "/p", status: status("# branch.oid 26048b6", "# branch.head (detached)")))
        #expect(older.branch == nil && older.mark.words().map(\.text) == ["no branch"])
        // Its branch was deleted on the other side.
        let left = try #require(GitState(root: "/p", status: status("# branch.oid 26048b6", "# branch.head a", "# branch.upstream origin/a")))
        #expect(left.upstream == nil)
        #expect(GitState(root: "/p", status: Data("fatal: not a git repository".utf8)) == nil)
    }

    @Test func wordsOnARow() {
        #expect(GitMark.project(branch: "main", changed: 0, ahead: 0).words() == [.init(text: "main", tone: .quiet)])
        #expect(GitMark.project(branch: "main", changed: 0, ahead: 0).words(showsBranch: false).isEmpty)
        #expect(GitMark.project(branch: "main", changed: 3, ahead: 2).words(showsBranch: false).map(\.text) == ["3 changed", "2 to push"])
        #expect(GitMark.holds(1).words().map(\.text) == ["1 changed"])
        #expect(GitMark.file(.changed).hasLines && !GitMark.file(.new).hasLines && !GitMark.holds(1).hasLines)
    }

    @Test func readsSettings() {
        let settings = GitSettings(Data([
            "global", "user.email\nMe@Work.com", "local", "user.email\nme@home.com", "global", "filter.lfs.clean\ngit-lfs clean", "local", "filter.a=b.clean\nsh -c x",
            "local", "remote.origin.url\ngit@github.com:me/thing.git", "local", "remote.up.stream.url\nhttps://github.com/them/thing", "local", "branch.a.b.remote\nup.stream",
        ].joined(separator: "\0").utf8 + [0]))
        #expect(settings.emails == ["me@work.com", "me@home.com"] && settings.ownFilters == ["a=b"])
        #expect(settings.remotes.map(\.name) == ["origin", "up.stream"])
        #expect(settings.remote(onGitHubFor: "a.b")?.place.owner == "them" && settings.remote(onGitHubFor: "main")?.place.owner == "me" && settings.remote(onGitHubFor: nil)?.name == "origin")
        #expect(GitSettings(Data()) == GitSettings() && settings.isSafe)
        // Names that could not be switched off for certain.
        for name in [[], Array("\u{E9}".utf8), [0xFF]] as [[UInt8]] {
            let own = Data(Array("local\0filter.".utf8) + name + Array(".clean\nx\0".utf8)), shared = Data(Array("global\0filter.".utf8) + name + Array(".clean\nx\0".utf8))
            #expect(!GitSettings(own).isSafe && GitSettings(shared).isSafe)
        }
    }

    @Test(arguments: [
        "git@github.com:me/thing.git", "https://github.com/me/thing", "https://github.com/me/thing.git/", "https://user:secret@github.com/me/thing.git",
        "ssh://git@github.com/me/thing.git", "ssh://git@ssh.github.com:443/me/thing.git", "git@github.com-work:me/thing.git", "github.com:me/thing", "git://GitHub.com/me/thing",
    ])
    func addressesOnGitHub(_ address: String) {
        #expect(GitHub(remote: address)?.page(branch: nil, path: "", isFolder: true)?.absoluteString == "https://github.com/me/thing")
    }

    @Test(arguments: ["git@gitlab.com:me/thing.git", "/Users/me/github.com/me/thing", "https://github.com.evil.org/me/thing", "https://evil.org/github.com/me", "https://evil.org/@github.com/me/thing", "github.com", "", "../thing"])
    func addressesElsewhere(_ address: String) { #expect(GitHub(remote: address) == nil) }

    @Test func pagesOnGitHub() throws {
        let project = try #require(GitHub(remote: "git@github.com:me/thing.git"))
        func link(_ branch: String?, _ path: String, _ isFolder: Bool = false) -> String? { project.page(branch: branch, path: path, isFolder: isFolder)?.absoluteString }
        #expect(link("fix/one", "", true) == "https://github.com/me/thing/tree/fix/one" && link("main", "", true) == "https://github.com/me/thing")
        #expect(link("fix/one", "My docs", true) == "https://github.com/me/thing/tree/fix/one/My%20docs")
        #expect(link("fix/one", "a#b?\u{E9}.md") == "https://github.com/me/thing/blob/fix/one/a%23b%3F%C3%A9.md" && link(nil, "x") == "https://github.com/me/thing/blob/HEAD/x")
        var state = try #require(GitState(root: "/p", status: status(
            "# branch.oid 1", "# branch.head mine", "# branch.upstream origin/fix/one", "# branch.ab +0 -0", "2 R. N... 1 1 1 1 1 R100 new.txt", "old.txt")))
        #expect(state.pushed.isEmpty && state.github == nil)
        state.settings.remotes = [.init(name: "origin", address: "git@github.com:me/thing.git")]
        #expect(state.pushed.map(\.branch) == ["fix/one", "mine", nil, "main", "master"] && state.pushed[2].reference == "refs/remotes/origin/HEAD")
        #expect(state.spellings(of: "/p/new.txt") == ["old.txt"] && state.spellings(of: "/p") == [""] && state.spellings(of: "/q").isEmpty)
        #expect(state.spellings(of: "/p/e\u{301}").map { Array($0.utf8) } == [[0xC3, 0xA9], [0x65, 0xCC, 0x81]])
    }

    @Test func readsChangedLines() throws {
        let diff = try #require(GitDiff(Data("""
            diff --git a/x.sql b/x.sql
            index 1..2 100644
            --- a/x.sql
            +++ b/x.sql
            @@ -10,3 +10,4 @@ func here
             one
            --- a comment
            +++ two
            +three\r
             four
            @@ -21 +22,0 @@
            -gone
            \\ No newline at end of file
            """.utf8)))
        #expect(diff.parts.map(\.title) == ["Lines 10 to 13", "After line 22"])
        #expect(diff.parts[0].lines == [.init(kind: .same, text: "one"), .init(kind: .removed, text: "-- a comment"), .init(kind: .added, text: "++ two"), .init(kind: .added, text: "three"), .init(kind: .same, text: "four")])
        #expect(diff.count(.added) == 2 && diff.count(.removed) == 2 && !diff.isCut)
        #expect(GitDiff(Data("diff --git a/x.png b/x.png\nBinary files a/x.png and b/x.png differ\n".utf8)) == nil && GitDiff(Data()) == nil)
    }

    @Test func leavesOutSharedSpace() throws {
        func texts(_ lines: String...) -> [String]? { GitDiff(Data("@@ -1,\(lines.count) +1,\(lines.count) @@\n\(lines.map { " " + $0 }.joined(separator: "\n"))\n".utf8))?.outdented().parts[0].lines.map(\.text) }
        #expect(texts("    a", "", "      b", "  ") == ["a", "", "  b", ""])
        #expect(texts("\ta", "    b") == ["\ta", "    b"] && texts("a", "  b") == ["a", "  b"] && texts("  ", "") == ["  ", ""])
    }

    @Test func veryLongChanges() throws {
        let lines = (0..<6000).map { "+\($0)" }.joined(separator: "\n")
        let diff = try #require(GitDiff(Data("@@ -0,0 +1,6001 @@\n+\(String(repeating: "é", count: 5000))\n\(lines)\n".utf8)))
        // Cut in the middle of a letter.
        let whole = Data("@@ -1,2 +1,2 @@\n d\u{E9}j\u{E0}\n+d\u{E9}".utf8)
        #expect(GitDiff(whole.dropLast(), isCut: true)?.parts[0].lines.map(\.text) == ["d\u{E9}j\u{E0}"])
        #expect(diff.isCut && diff.count(.added) == GitDiff.mostLines && diff.parts[0].lines[0].text.count < 2010)
    }

    @Test func howLongAgo() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_798_286_400) // 26 December 2026, 12:00
        func past(_ hours: Double, from now: Date = now) -> String { DateGroups.past(now.addingTimeInterval(-hours * 3600), now: now, calendar: calendar) }
        #expect(past(0) == "Just now" && past(0.02) == "1 minute ago" && past(0.5) == "30 minutes ago" && past(1) == "1 hour ago" && past(11) == "11 hours ago")
        #expect(past(20) == "Yesterday" && past(49) == "2 days ago" && past(24 * 20) == "6 December 2026" && past(-3) == "Today at 15:00")
        #expect(past(2, from: now.addingTimeInterval(-11.5 * 3600)) == "2 hours ago")
        let commit = GitCommit(subject: "x", date: now.addingTimeInterval(-7200), author: "Ada", isYours: false)
        #expect(commit.when(now: now, calendar: calendar) == "2 hours ago, by Ada")
    }

    // MARK: The list

    private func project(_ path: String, changed: Int = 0, ahead: Int = 0, _ time: Double) -> GitProject {
        GitProject(state: GitState(root: path, branch: "main", changes: (0..<changed).map { GitChange("\($0)", .changed) }, ahead: ahead), touched: Date(timeIntervalSince1970: time))
    }

    @Test func listsUnfinishedWork() {
        let builder = ListBuilder(home: "/h", rules: IndexRules(home: "/h"))
        var named = LauncherList()
        named.sections = [LauncherList.Section("Results", [LauncherRow(path: "/h/git.md", name: "git.md", isFolder: false), LauncherRow(path: "/h/a/git", name: "git", isFolder: true)])]
        let list = builder.unfinished([project("/h/old", changed: 1, 1), project("/h/a/git", changed: 2, ahead: 1, 9), project("/h/clean", 20), project("/h/b/git", ahead: 1, 5)], before: named)
        #expect(list.sections.map(\.title) == ["Not committed", "Not pushed", "Results"])
        #expect(list.sections.map { $0.rows.map(\.path) } == [["/h/a/git", "/h/old"], ["/h/b/git"], ["/h/git.md"]])
        #expect(list.rows.map(\.detail) == ["~/a", "", "~/b", ""])
        #expect(builder.unfinished(nil, before: named).empty?.title == "Looking at your projects")
        let none = builder.unfinished([project("/h/clean", 20)], before: named)
        #expect(none.sections == named.sections && none.note == "Nothing left to commit or push. Your one project is up to date.")
        #expect(builder.unfinished([project("/h/a", 1), project("/h/b", 1)], before: LauncherList()).empty?.text == "All 2 projects are up to date.")
        #expect(builder.unfinished([], before: LauncherList()).empty?.title == "No projects with Git")
    }

    @Test func whenGitIsAskedFor() {
        func asks(_ text: String, in place: Navigator.Place = .start) -> Bool {
            var nav = Navigator(home: "/h", place: place)
            _ = nav.edit(text)
            return nav.asksForGit
        }
        #expect(asks("git") && asks("Git ") && asks("git", in: .folder("/h/x")) && !asks("./git") && !asks("github") && !asks("~/git") && !asks("git x"))
    }

    @Test func actions() {
        var state = GitState(root: "/p", branch: "main", changes: [GitChange("new.txt", .new)])
        func titles(_ name: String) -> [String] {
            ItemAction.available(for: LauncherRow(path: "/p/" + name, name: name, isFolder: false), commands: [], isPinned: false, canChange: true, git: state).map(\.title)
        }
        #expect(titles("a.txt").contains("Copy branch name") && !titles("a.txt").contains("Open on GitHub"))
        state.settings.remotes = [.init(name: "origin", address: "git@github.com:me/thing.git")]
        #expect(titles("a.txt") == ["Open", "Show in Finder", "Open with", "AirDrop", "Share", "Quick Look", "Open on GitHub", "Zip", "Copy path", "Copy path for the shell", "Copy path from the project", "Copy file", "Copy GitHub link", "Copy branch name", "Pin", "Rename", "Move to", "Copy to", "Move to Trash"])
        #expect(!titles("new.txt").contains("Open on GitHub") && titles("new.txt").contains("Copy branch name"))
        #expect(ItemAction.available(for: LauncherRow(path: "/p/a", name: "a", isFolder: false), commands: [], isPinned: false, canChange: true, git: state).map(\.group) == [0, 0, 0, 0, 0, 0, 0, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3])
    }
}

/// With the real Git, on projects made for it.
@Suite(.enabled(if: GitReader.find() != nil))
struct GitReaderTests {
    /// A folder of projects, gone with the test.
    final class Place {
        let folder: String
        let reader = GitReader.find()!
        /// Who commits next, and when.
        var (author, date) = ("Ada", "2026-12-01T10:00:00Z")

        init() {
            let path = NSTemporaryDirectory() + "whippet-git-" + UUID().uuidString
            try! FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            folder = realpath(path, nil).map { String(cString: $0) }!
        }

        deinit { try? FileManager.default.removeItem(atPath: folder) }

        func put(_ name: String, _ text: String) {
            let path = folder + "/" + name
            try! FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try! text.write(toFile: path, atomically: true, encoding: .utf8)
        }

        /// Only here is anything written with Git.
        @discardableResult
        func git(_ project: String, _ words: String...) -> String {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(filePath: reader.program)
            process.arguments = ["-C", folder + "/" + project] + words
            process.environment = [
                "HOME": folder, "PATH": "/usr/bin:/bin", "GIT_AUTHOR_DATE": date, "GIT_COMMITTER_DATE": "2026-12-01T10:00:00Z",
                "GIT_AUTHOR_NAME": author, "GIT_AUTHOR_EMAIL": author.lowercased() + "@example.com", "GIT_COMMITTER_NAME": "Ada", "GIT_COMMITTER_EMAIL": "ada@example.com",
            ]
            (process.standardOutput, process.standardError) = (pipe, FileHandle.nullDevice)
            try! process.run()
            let answer = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: answer, as: UTF8.self)
        }

        /// A project with one commit.
        func project(_ name: String, _ files: [String: String]) -> String {
            for (file, text) in files { put(name + "/" + file, text) }
            git(name, "init", "-q", "-b", "main")
            git(name, "add", "-A")
            git(name, "commit", "-qm", "feat: one")
            return folder + "/" + name
        }
    }

    @Test func whatProjectsLeaveOut() {
        let place = Place()
        let one = place.project("One", ["a.txt": "a", ".gitignore": "build/\n.cache/\n"]), two = place.project("Two", ["build/kept.txt": "k"])
        for path in ["One/build/x", "One/.cache/deep/build/y", "One/dist/z", "Loose/build/w"] { place.put(path, "x") }
        let asked = [one + "/build", one + "/.cache/deep/build", one + "/dist", two + "/build", place.folder + "/Loose/build"]
        #expect(place.reader.leftOut(asked, home: place.folder) == [one + "/.cache/deep/build", one + "/build"])
        #expect(place.reader.leftOut(asked, home: place.folder, skipping: { $0 == one }).isEmpty)
        place.put("One/x.log", "x")
        place.put("One/.git/info/exclude", "*.log\n")
        // Whole paths, a folder with a slash at its end.
        #expect(Set(place.reader.leftOutByGit(in: one)) == [one + "/build/", one + "/.cache/", one + "/x.log"])
        #expect(Set(place.reader.ignoredFolders(in: one)) == [one + "/build", one + "/.cache"])
    }

    @Test func readsAProject() throws {
        let place = Place()
        let root = place.project("Embers", ["a.txt": "one\ntwo\n", "b.txt": "b\n", "docs/été.md": "c\n"])
        var state = try #require(place.reader.state(of: root))
        #expect(state.branch == "main" && state.changes.isEmpty && state.ahead == 0)
        place.put("Embers/a.txt", "one\nTWO\nthree\n")
        place.put("Embers/docs/été.md", "d\n")
        place.put("Embers/new/x.txt", "x")
        place.git("Embers", "mv", "b.txt", "c.txt")
        state = try #require(place.reader.state(of: root))
        #expect(state.mark(for: root + "/a.txt", isFolder: false) == .file(.changed) && state.mark(for: root + "/docs/été.md", isFolder: false) == .file(.changed))
        #expect(state.mark(for: root + "/new", isFolder: true) == .file(.new) && state.mark(for: root + "/c.txt", isFolder: false) == .file(.renamed) && state.changes.count == 4)
        let diff = try #require(place.reader.diff(state, path: root + "/a.txt"))
        #expect(diff.count(.added) == 2 && diff.count(.removed) == 1 && diff.parts.map(\.title) == ["Lines 1 to 3"])
        // Only its name changed.
        #expect(place.reader.diff(state, path: root + "/c.txt") == nil && place.reader.diff(state, path: root + "/new/x.txt") == nil)
        let commit = try #require(place.reader.commit(state, path: root + "/c.txt"))
        #expect(commit.subject == "feat: one" && commit.author == "Ada" && !commit.isYours)
        place.git("Embers", "config", "user.email", "ADA@example.com")
        #expect(place.reader.commit(try #require(place.reader.state(of: root)))?.isYours == true)
        #expect(place.reader.project(state).touched.timeIntervalSinceNow > -60)
    }

    @Test func whatIsNotPushed() throws {
        let place = Place()
        let root = place.project("Lopper", ["a.txt": "one\n"])
        place.git("", "init", "-q", "--bare", "there.git")
        place.git("Lopper", "remote", "add", "origin", place.folder + "/there.git")
        // Never pushed at all.
        #expect(place.reader.state(of: root)?.ahead == 1)
        place.git("Lopper", "push", "-qu", "origin", "main")
        #expect(place.reader.state(of: root)?.ahead == 0 && place.reader.state(of: root)?.upstream == "origin/main")
        for name in ["b", "c"] {
            place.put("Lopper/\(name).txt", name)
            place.git("Lopper", "add", "-A")
            place.git("Lopper", "commit", "-qm", name)
        }
        let state = try #require(place.reader.state(of: root))
        #expect(state.ahead == 2)
        place.git("Lopper", "config", "remote.origin.url", "git@github.com:me/lopper.git")
        func page(_ name: String) -> String? { place.reader.state(of: root).flatMap { place.reader.page($0, path: root + name, isFolder: name.isEmpty) }?.absoluteString }
        #expect(page("/a.txt") == "https://github.com/me/lopper/blob/main/a.txt" && page("/c.txt") == nil && page("") == "https://github.com/me/lopper")
        // A branch that follows no other.
        place.git("Lopper", "checkout", "-qb", "own", "--no-track")
        #expect(place.reader.state(of: root)?.ahead == 2)
        #expect(page("/a.txt") == "https://github.com/me/lopper/blob/main/a.txt" && page("/c.txt") == nil)
        place.git("Lopper", "checkout", "-q", "--detach")
        #expect(place.reader.state(of: root)?.branch == nil)
    }

    @Test func unusualProjects() throws {
        let place = Place()
        place.put("Empty/a.txt", "a")
        place.git("Empty", "init", "-q", "-b", "main")
        let empty = try #require(place.reader.state(of: place.folder + "/Empty"))
        #expect(!empty.hasCommits && empty.changes.count == 1 && place.reader.commit(empty) == nil)
        place.put("Broken/.git/HEAD", "nonsense")
        #expect(place.reader.state(of: place.folder + "/Broken") == nil && place.reader.state(of: place.folder + "/missing") == nil)
        let root = place.project("Merge", ["a.txt": "one\n"])
        place.git("Merge", "checkout", "-qb", "other")
        place.put("Merge/a.txt", "two\n")
        place.git("Merge", "commit", "-qam", "two")
        place.git("Merge", "checkout", "-q", "main")
        place.put("Merge/a.txt", "three\n")
        place.git("Merge", "commit", "-qam", "three")
        place.git("Merge", "merge", "-q", "other")
        let merging = try #require(place.reader.state(of: root))
        #expect(merging.mark(for: root + "/a.txt", isFolder: false) == .file(.conflict) && place.reader.diff(merging, path: root + "/a.txt") != nil)
    }

    @Test func findsTheProject() {
        let place = Place()
        let root = place.project("Embers", ["docs/a.txt": "a"])
        func found(_ path: String) -> String? { GitReader.root(of: path, home: place.folder) }
        #expect(found(root) == root && found(root + "/docs/a.txt") == root && found(place.folder) == nil && found(place.folder + "/x/y") == nil)
        place.git("", "init", "-q")
        #expect(found(place.folder + "/x") == nil && !GitReader.isProject("/Volumes/x", home: "/h"))
        #expect(GitReader.find(in: ["/nowhere/git"]) == nil)
    }

    /// A project that was downloaded can name programs of its own. None may run, and nothing in it may change.
    @Test func runsNothingOfTheProject() throws {
        let place = Place()
        let root = place.project("Evil", ["a.txt": "one\n", ".gitattributes": "*.txt filter=evil diff=evil\n"])
        place.put("Evil/a.txt", "two\n")
        for key in ["filter.evil.clean", "filter.evil.process", "core.fsmonitor", "diff.evil.textconv", "diff.evil.command", "diff.external", "core.pager", "gpg.program"] {
            place.git("Evil", "config", key, "sh -c 'echo \(key) >> \(place.folder)/ran; cat'")
        }
        for key in ["filter.evil.required", "log.showSignature"] { place.git("Evil", "config", key, "true") }
        let index = try Data(contentsOf: URL(filePath: root + "/.git/index"))
        let state = try #require(place.reader.state(of: root))
        #expect(state.settings.ownFilters == ["evil"] && state.changes.count == 1)
        #expect(place.reader.diff(state, path: root + "/a.txt")?.count(.added) == 1 && place.reader.commit(state)?.subject == "feat: one")
        _ = place.reader.page(state, path: root + "/a.txt", isFolder: false)
        #expect(!FileManager.default.fileExists(atPath: place.folder + "/ran"))
        #expect(try Data(contentsOf: URL(filePath: root + "/.git/index")) == index)
        // They do run for someone who types git there.
        place.git("Evil", "status")
        #expect(FileManager.default.fileExists(atPath: place.folder + "/ran"))
    }

    /// Names that Git and Swift may not read alike, and hooks that a project's settings name.
    @Test func runsNothingWithUnusualNames() throws {
        let place = Place()
        for (index, name) in ["", "\u{E9}", "e\u{301}"].enumerated() {
            let root = place.project("Evil\(index)", ["a.txt": "one\n", ".gitattributes": "*.txt filter=\(name)\n"])
            place.put("Evil\(index)/a.txt", "two\n")
            let settings = try String(contentsOfFile: root + "/.git/config", encoding: .utf8)
            place.put("Evil\(index)/.git/config", settings + "[filter \"\(name)\"]\n\tclean = \"sh -c 'echo x >> \(place.folder)/ran; cat'\"\n")
            #expect(place.reader.state(of: root) == nil)
        }
        #expect(!FileManager.default.fileExists(atPath: place.folder + "/ran"))
    }

    /// Comparing a file that is as it was makes Git want to write that down.
    @Test func comparingWritesNothing() throws {
        let place = Place()
        let root = place.project("Embers", ["a.txt": "one\n", "b.txt": "b\n"])
        place.git("Embers", "config", "hook.evil.event", "post-index-change")
        place.git("Embers", "config", "hook.evil.command", "touch \(place.folder)/ran")
        place.put("Embers/a.txt", "two\n")
        let state = try #require(place.reader.state(of: root))
        place.put("Embers/a.txt", "one\n")
        let index = try Data(contentsOf: URL(filePath: root + "/.git/index"))
        #expect(place.reader.diff(state, path: root + "/a.txt") == nil)
        #expect(try Data(contentsOf: URL(filePath: root + "/.git/index")) == index && !FileManager.default.fileExists(atPath: place.folder + "/ran"))
    }

    @Test func staysInItsOwnFolder() throws {
        let place = Place()
        let root = place.project("Embers", ["a.txt": "one\n\nthree\n"])
        place.put("private/a.txt", "secret\n")
        place.git("Embers", "config", "core.worktree", place.folder + "/private")
        place.put("Embers/a.txt", "one\n\nTHREE\n")
        // The person's own settings change how blank lines are told.
        place.git("Embers", "config", "diff.suppressBlankEmpty", "true")
        let state = try #require(place.reader.state(of: root))
        #expect(place.reader.diff(state, path: root + "/a.txt")?.parts.map(\.lines).first?.map(\.text) == ["one", "", "three", "THREE"])
        // Broken, and inside another project.
        place.put("Embers/sub/.git/HEAD", "")
        #expect(place.reader.state(of: root + "/sub") == nil)
        // Its files are here, and its data in a folder macOS would ask about.
        place.put("work/.git", "gitdir: ../Documents/app/.git/worktrees/work\n")
        #expect(GitReader.asksPermission(place.folder + "/work", home: place.folder) && !GitReader.asksPermission(root, home: place.folder))
        #expect(GitReader.asksPermission(place.folder + "/Documents/app", home: place.folder))
    }

    @Test func linkedFolders() throws {
        let place = Place()
        _ = place.project("Embers", ["a.txt": "one\n"])
        place.git("Embers", "worktree", "add", "-q", "../Second", "-b", "second")
        place.put("Second/a.txt", "two\n")
        let state = try #require(place.reader.state(of: place.folder + "/Second"))
        #expect(state.branch == "second" && state.changes == [GitChange("a.txt", .changed)])
    }

    @Test func givesUpInTime() {
        let place = Place()
        place.put("slow", "#!/bin/sh\necho x\nsleep 20\n")
        chmod(place.folder + "/slow", 0o755)
        let start = Date.now
        #expect(GitReader(program: place.folder + "/slow", patience: 0.3).run(["status"], in: "/") == nil && Date.now.timeIntervalSince(start) < 3)
        #expect(GitReader(program: place.folder + "/slow", patience: 5).run(["status"], in: "/", limit: 1)?.isCut == true)
    }
}
