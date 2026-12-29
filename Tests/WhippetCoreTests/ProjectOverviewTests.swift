import FileIndex
import Foundation
import Testing

@testable import WhippetCore

struct ProjectOverviewTests {
    private let now = Date(timeIntervalSince1970: 1_796_000_000)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test func wordsBelowTheName() {
        func words(_ state: GitState?) -> [String] { ProjectOverview.words(state).map(\.text) }
        var state = GitState(root: "/p", branch: "main", changes: [GitChange("a", .changed), GitChange("b", .new)], ahead: 3)
        state.behind = 1
        #expect(words(state) == ["main", "3 to push", "1 to pull", "2 changed", "Only on this Mac"])
        #expect(words(GitState(root: "/p", branch: nil)) == ["No branch, an older commit", "Only on this Mac"])
        #expect(words(nil) == ["Git cannot read it"])
    }

    @Test func statusSaysHowFarBehind() throws {
        let state = try #require(GitState(root: "/p", status: Data("# branch.oid 1\0# branch.head main\0# branch.upstream o/main\0# branch.ab +2 -5\0".utf8)))
        #expect(state.ahead == 2 && state.behind == 5)
    }

    @Test func theFilesChangedLast() {
        let found = (1...7).map { (path: "/w/p/src/f\($0).swift", changed: now.addingTimeInterval(Double($0 - 10) * 86_400)) } + [(path: "/w/p/top.md", changed: now)]
        let files = ProjectOverview.files(found, root: "/w/p", now: now, calendar: calendar)
        #expect(files.map(\.name) == ["top.md", "f7.swift", "f6.swift", "f5.swift", "f4.swift"])
        #expect(files.map(\.folder) == ["", "src", "src", "src", "src"])
        #expect(files.allSatisfy { !$0.when.isEmpty })
        #expect(ProjectOverview.files([], root: "/w/p", now: now).isEmpty)
    }

    @Test func theScriptsLastRunFirst() {
        func script(_ name: String) -> Script { Script(.init(.file, file: "/p/" + name, name: name), project: "/p", folder: "/p", place: "p") }
        let all = ["a.sh", "b.sh", "c.sh", "d.sh", "e.sh"].map(script)
        var runs = ScriptRuns()
        runs.record(all[4], words: "--quick", now: now)
        let rows = ProjectOverview.scripts(.init(project: "/p", scripts: all, isWhole: true), runs: runs, builder: ListBuilder(home: "/", rules: IndexRules(home: "/")), now: now, calendar: calendar)
        // Once each, though one that was run is listed again with the rest.
        #expect(rows.map(\.name) == ["e.sh", "a.sh", "b.sh", "c.sh"])
        #expect(rows.first?.script?.words == "--quick")
        #expect(rows.first?.script?.when.hasPrefix("Today at ") == true && rows.last?.script?.when == "")
    }

    @Test func aGroupOnlyComesOnceAllAboveItAreKnown() {
        let file = ProjectOverview.File(path: "/p/a", name: "a", folder: "", when: "")
        let commit = ProjectOverview.Commit(hash: "1", subject: "s", when: "")
        var home = ProjectOverview(commits: [commit])
        #expect(home.items.isEmpty && !home.isWhole)
        home.files = [file]
        #expect(home.items == [.heading(.changes), .file(file)])
        home.scripts = []
        #expect(home.items == [.heading(.changes), .file(file), .heading(.history), .commit(commit)] && home.isWhole)
        #expect(ProjectOverview(files: [], scripts: [], commits: []).items.isEmpty)
        // Without any files the next group is the first.
        #expect(ProjectOverview(files: [], scripts: [], commits: [commit]).items == [.heading(.history), .commit(commit)])
    }

    @Test func theKeyboardBeginsPastTheHeadingAndStopsAtBothEnds() {
        let items: [ProjectOverview.Item] = [.heading(.history), .commit(.init(hash: "1", subject: "s", when: ""))]
        #expect(ProjectOverview.start(items) == 1 && ProjectOverview.start([]) == nil)
        #expect(ProjectOverview.step(1, by: 1, count: 2) == 1 && ProjectOverview.step(0, by: -1, count: 2) == 0 && ProjectOverview.step(1, by: -1, count: 2) == 0)
    }

    @Test func someOfEachGroupIsSeenAtOnce() {
        func counts(_ files: Int, _ scripts: Int, _ commits: Int, _ height: Double) -> [Int] {
            let whole = ProjectOverview(
                files: (0..<files).map { .init(path: "/p/\($0)", name: "\($0)", folder: "", when: "") }, scripts: (0..<scripts).map { LauncherRow(path: "/p/s\($0)", name: "\($0)", isFolder: false) },
                commits: (0..<commits).map { .init(hash: "\($0)", subject: "", when: "") })
            let fitted = whole.fitting(ProjectOverview.rows(in: height))
            return [fitted.files?.count ?? -1, fitted.scripts?.count ?? -1, fitted.commits?.count ?? -1]
        }
        // As high as the panel is at first, then larger, and smaller than all of it could fit.
        #expect(counts(5, 4, 3, 498) == [4, 2, 2])
        #expect(counts(5, 4, 3, 625) == [5, 4, 3])
        #expect(counts(5, 4, 3, 300) == [4, 2, 2])
        // The room others leave is used.
        #expect(counts(5, 0, 3, 498) == [4, 0, 3] && counts(1, 4, 3, 498) == [1, 4, 3])
        let early = ProjectOverview(files: []).fitting(8)
        #expect(early.files == [] && early.scripts == nil && early.commits == nil)
    }

    @Test func threeCommits() {
        let steps = (1...5).map { GitStep(hash: "\($0)", date: now, author: "Ada", subject: "s\($0)") }
        #expect(ProjectOverview.commits(GitLog(steps), now: now, calendar: calendar).map(\.subject) == ["s1", "s2", "s3"])
    }

    @Test func whatTheTopOfAProjectIs() throws {
        let path = NSTemporaryDirectory() + "whippet-top-" + UUID().uuidString
        for file in ["g/.git/HEAD", "g/src/a.swift", "g/lib/.git", "g/web/package.json", "s/dev.sh", "s/notes/n.txt", "plain/a.txt"] {
            let full = path + "/" + file
            try FileManager.default.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try "#!/bin/sh\n# Goes.\n".write(toFile: full, atomically: true, encoding: .utf8)
        }
        defer { try? FileManager.default.removeItem(atPath: path) }
        let home = try #require(IndexRules.realPath(path))
        chmod(home + "/s/dev.sh", 0o755)
        let finder = ScriptFinder(home: home, rules: IndexRules(home: home), git: nil, hasAccess: true)
        #expect(finder.isTop(home + "/g") && !finder.isTop(home + "/g/src") && !finder.isTop(home + "/g/web"))
        // A submodule is a project of its own, and so is a folder that only holds script files.
        #expect(finder.isTop(home + "/g/lib") && finder.isTop(home + "/s") && !finder.isTop(home + "/plain") && !finder.isTop(home))
        #expect(finder.top(of: home + "/g/src/a.swift", isFolder: false) == home + "/g")
        #expect(finder.top(of: home + "/s/dev.sh", isFolder: false) == home + "/s")
        #expect(finder.top(of: home + "/plain/a.txt", isFolder: false) == nil)
    }
}
