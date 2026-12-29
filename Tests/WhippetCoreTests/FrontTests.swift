import FileIndex
import Foundation
import SQLite3
import Testing

@testable import WhippetCore

/// A made-up home with projects, editors' data and processes.
private struct World {
    let home: String
    var support: String { home + "/Library/Application Support" }
    var processes: [FrontProcess] = []
    var folders: [Int32: String] = [:]
    var typed: [Int32: Date] = [:]

    init() throws {
        let made = URL.temporaryDirectory.appending(path: "whippet-front-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        home = IndexRules(home: made.path(percentEncoded: false)).home
    }

    /// A folder, with what makes it a project when `marker` says.
    @discardableResult
    func folder(_ name: String, _ marker: String? = nil) throws -> String {
        let path = home + "/" + name
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        if marker == ".git" { try FileManager.default.createDirectory(atPath: path + "/.git", withIntermediateDirectories: true) }
        else if let marker { try "{}".write(toFile: path + "/" + marker, atomically: true, encoding: .utf8) }
        return path
    }

    mutating func process(_ pid: Int32, under parent: Int32, _ name: String = "helper", terminal: Int32? = nil, in folder: String? = nil) {
        processes.append(FrontProcess(pid: pid, parent: parent, terminal: terminal, name: name))
        folders[pid] = folder
    }

    /// A shell in a terminal of its own, typed in `seconds` after the start.
    mutating func shell(_ pid: Int32, under parent: Int32, in folder: String?, at seconds: Double) {
        process(pid, under: parent, "zsh", terminal: pid, in: folder)
        typed[pid] = Date(timeIntervalSince1970: seconds)
    }

    func finder(hasAccess: Bool = true) -> FrontProjects {
        let (processes, folders, typed) = (processes, folders, typed)
        return FrontProjects(
            home: home, rules: IndexRules(home: home), hasAccess: hasAccess,
            facts: .init(processes: { processes }, folder: { folders[$0] }, typed: { typed[$0] }, support: support))
    }

    func found(_ bundleID: String? = "dev.warp.Warp-Stable", hasAccess: Bool = true) -> [String] {
        finder(hasAccess: hasAccess).find(app: 10, bundleID: bundleID).map { String($0.path.dropFirst(home.count + 1)) }
    }

    /// A workspace of a VS Code like editor, changed `seconds` after the start.
    func workspace(_ editor: String, _ name: String, json: String, at seconds: Double) throws {
        let folder = support + "/" + editor + "/User/workspaceStorage/" + name
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try json.write(toFile: folder + "/workspace.json", atomically: true, encoding: .utf8)
        FileManager.default.createFile(atPath: folder + "/state.vscdb", contents: nil)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: seconds)], ofItemAtPath: folder + "/state.vscdb")
    }

    func opened(_ editor: String, _ path: String, at seconds: Double) throws {
        try workspace(editor, UUID().uuidString, json: "{\n  \"folder\": \"\(URL(filePath: path, directoryHint: .notDirectory).absoluteString)\"\n}", at: seconds)
    }

    var zedPath: String { support + "/Zed/db/0-stable/db.sqlite" }

    /// Zed's database, left open for writing as Zed leaves it.
    func zed(_ statements: [String]) throws -> OpaquePointer {
        try FileManager.default.createDirectory(atPath: support + "/Zed/db/0-stable", withIntermediateDirectories: true)
        var database: OpaquePointer?
        try #require(sqlite3_open(zedPath, &database) == SQLITE_OK)
        let writer = try #require(database)
        for statement in ["PRAGMA journal_mode=WAL", "CREATE TABLE workspaces (paths TEXT, timestamp TEXT, remote_connection_id INTEGER)", "PRAGMA wal_checkpoint(TRUNCATE)"] + statements {
            try #require(sqlite3_exec(writer, statement, nil, nil, nil) == SQLITE_OK, "\(statement)")
        }
        return writer
    }

    /// Every file beside it, with its size and when it was changed.
    func besideZed() -> [String] {
        let folder = support + "/Zed/db/0-stable"
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted().map { name in
            var info = stat()
            stat(folder + "/" + name, &info)
            return "\(name) \(info.st_size) \(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec)"
        }
    }
}

private let code = "com.microsoft.VSCode"

@Suite struct FrontTerminals {
    @Test func theOneTypedInLastIsFirstAndThereAreAtMostThree() throws {
        var world = try World()
        for (number, name) in ["One", "Two", "Three", "Four"].enumerated() {
            try world.folder(name, ".git")
            world.shell(Int32(20 + number), under: 10, in: world.home + "/" + name, at: Double([5, 40, 10, 30][number]))
        }
        #expect(world.found() == ["Two", "Four", "Three"])
    }

    @Test func shellsSeveralLevelsDownAndThroughAnotherUsersProcess() throws {
        var world = try World()
        try world.folder("Work/Shop", "package.json")
        try world.folder("Work/Shop/src")
        world.process(11, under: 10)
        world.process(12, under: 11)
        // `login` is root's: nothing but its parent is told.
        world.process(13, under: 12, "", in: nil)
        world.shell(14, under: 13, in: world.home + "/Work/Shop/src", at: 1)
        #expect(world.found() == ["Work/Shop"])
    }

    @Test func otherAppsAndProgramsWithoutATerminalAreNotAsked() throws {
        var world = try World()
        let mine = try world.folder("Mine", ".git"), other = try world.folder("Other", ".git")
        world.shell(20, under: 99, in: other, at: 9)
        world.process(21, under: 10, "zsh", in: other)
        world.shell(22, under: 10, in: mine, at: 1)
        #expect(world.found() == ["Mine"])
    }

    @Test func theShellNotWhatItRunsAndTheFirstOfNestedShells() throws {
        var world = try World()
        let shop = try world.folder("Shop", ".git"), deep = try world.folder("Deep", ".git")
        world.shell(20, under: 10, in: shop, at: 1)
        // A script it runs, which went elsewhere, and a server.
        world.process(21, under: 20, "bash", terminal: 20, in: deep)
        world.process(22, under: 20, "node", terminal: 20, in: deep)
        #expect(world.found() == ["Shop"])
    }

    @Test func aShellThatIsGoneIsPassedOver() throws {
        var world = try World()
        let shop = try world.folder("Shop", ".git")
        world.shell(20, under: 10, in: nil, at: 9)
        world.shell(21, under: 10, in: shop, at: 1)
        // Its terminal is gone too.
        world.typed[21] = nil
        #expect(world.found() == ["Shop"])
    }

    @Test func aLoopOfProcessesEnds() throws {
        var world = try World()
        let shop = try world.folder("Shop", ".git")
        world.process(11, under: 10)
        world.process(12, under: 11)
        world.process(11, under: 12)
        world.process(10, under: 12)
        world.shell(13, under: 12, in: shop, at: 1)
        #expect(world.found() == ["Shop"])
    }

    @Test func foldersBecomeProjectsAndEachIsListedOnce() throws {
        var world = try World()
        try world.folder("A/Caf\u{E9} du coin \u{E0} c\u{F4}t\u{E9}", ".git")
        let name = "A/Caf\u{E9} du coin \u{E0} c\u{F4}t\u{E9}"
        try world.folder(name + "/web app")
        try world.folder("Loose/notes")
        world.shell(20, under: 10, in: world.home + "/" + name + "/web app", at: 3)
        world.shell(21, under: 10, in: world.home + "/" + name, at: 2)
        world.shell(22, under: 10, in: world.home + "/Loose/notes", at: 1)
        #expect(world.found() == [name, "Loose/notes"])
        let loose = world.finder().find(app: 10, bundleID: nil)
        #expect(loose.map(\.isProject) == [true, false])
    }

    @Test func neverHomeTheTopOrAFolderThatIsGone() throws {
        var world = try World()
        let gone = world.home + "/Gone"
        for (number, folder) in [world.home, "/", (world.home as NSString).deletingLastPathComponent, gone, world.home + "/.Trash/old"].enumerated() {
            world.shell(Int32(20 + number), under: 10, in: folder, at: Double(number))
        }
        try world.folder(".Trash/old")
        #expect(world.found() == [])
    }

    @Test func whatMacOSWouldAskAboutIsLeftWithoutFullDiskAccess() throws {
        var world = try World()
        try world.folder("Documents/Paper", ".git")
        world.shell(20, under: 10, in: world.home + "/Documents/Paper", at: 1)
        #expect(world.found(hasAccess: false) == [])
        #expect(world.found(hasAccess: true) == ["Documents/Paper"])
    }
}

@Suite struct FrontEditors {
    @Test func theFoldersChangedLastComeBeforeTheTerminals() throws {
        var world = try World()
        for name in ["My Shop", "Old", "Term"] { try world.folder(name, ".git") }
        try world.opened("Code", world.home + "/Old", at: 100)
        try world.opened("Code", world.home + "/My Shop", at: 200)
        world.shell(20, under: 10, in: world.home + "/Term", at: 300)
        #expect(world.found(code) == ["My Shop", "Old", "Term"])
        // Its data is only read when it is the app in front.
        #expect(world.found() == ["Term"])
        #expect(world.found("com.todesktop.230313mzl4w4u92") == ["Term"])
    }

    @Test func eachEditorHasItsOwnFolder() throws {
        let world = try World()
        for (editor, name) in [("Cursor", "Caf\u{E9}"), ("Windsurf", "Surf")] {
            try world.folder(name, ".git")
            try world.opened(editor, world.home + "/" + name, at: 1)
        }
        #expect(world.found("com.todesktop.230313mzl4w4u92") == ["Caf\u{E9}"])
        #expect(world.found("com.exafunction.windsurf") == ["Surf"])
    }

    @Test func remoteBrokenAndFolderlessWorkspacesArePassedOver() throws {
        let world = try World()
        let good = try world.folder("Good", ".git")
        try world.workspace("Code", "remote", json: #"{"folder": "vscode-remote://ssh-remote%2Bbox/home/me/x"}"#, at: 9)
        try world.workspace("Code", "far", json: "{\"folder\": \"file://server\(good)\"}", at: 8)
        try world.workspace("Code", "several", json: #"{"workspace": "file:///x.code-workspace"}"#, at: 7)
        try world.workspace("Code", "broken", json: #"{"folder": "file:///"#, at: 6)
        try world.workspace("Code", "odd", json: #"["folder"]"#, at: 5)
        try world.workspace("Code", "gone", json: "{\"folder\": \"file://\(world.home)/Nowhere\"}", at: 4)
        try world.opened("Code", good, at: 3)
        #expect(world.found(code) == ["Good"])
    }

    @Test func zedIsReadWithWhatIsOnlyInItsLogAndNothingBesideItChanges() throws {
        let world = try World()
        for name in ["It's a shop", "Second", "Third", "Far"] { try world.folder(name, ".git") }
        let home = world.home.replacingOccurrences(of: "'", with: "''")
        let writer = try world.zed([
            "INSERT INTO workspaces VALUES ('\(home)/Third', '2026-01-01 10:00:00', NULL)",
            "INSERT INTO workspaces VALUES ('\(home)/It''s a shop\n\(home)/Second', '2026-03-01 10:00:00', NULL)",
            "INSERT INTO workspaces VALUES ('\(home)/Far', '2026-04-01 10:00:00', 1)",
        ])
        defer { sqlite3_close(writer) }
        let before = world.besideZed()
        #expect(world.found("dev.zed.Zed") == ["It's a shop", "Second", "Third"])
        #expect(world.besideZed() == before)
        // In the middle of a write, what was there before is read at once.
        sqlite3_exec(writer, "BEGIN EXCLUSIVE; DELETE FROM workspaces", nil, nil, nil)
        #expect(world.found("dev.zed.Zed") == ["It's a shop", "Second", "Third"])
    }

    @Test func aDamagedLockedOrMissingDatabaseIsLeft() throws {
        var world = try World()
        try world.folder("Term", ".git")
        world.shell(20, under: 10, in: world.home + "/Term", at: 1)
        #expect(world.found("dev.zed.Zed") == ["Term"])
        #expect(!FileManager.default.fileExists(atPath: world.zedPath))
        try world.folder("Library/Application Support/Zed/db/0-stable")
        try String(repeating: "not a database ", count: 400).write(toFile: world.zedPath, atomically: true, encoding: .utf8)
        let before = world.besideZed()
        #expect(world.found("dev.zed.Zed") == ["Term"])
        #expect(world.besideZed() == before)
        try FileManager.default.removeItem(atPath: world.zedPath)
        // Held by a writer without a log.
        let writer = try world.zed(["PRAGMA journal_mode=DELETE", "BEGIN EXCLUSIVE", "INSERT INTO workspaces VALUES ('\(world.home)/Term', '1', NULL)"])
        defer { sqlite3_close(writer) }
        let held = world.besideZed()
        #expect(world.found("dev.zed.Zed") == ["Term"])
        #expect(world.besideZed() == held)
    }

    @Test func aDatabaseClosedWithoutItsLogIsReadAndGetsNone() throws {
        let world = try World()
        try world.folder("Shut", ".git")
        let writer = try world.zed(["INSERT INTO workspaces VALUES ('\(world.home)/Shut', '1', NULL)", "PRAGMA wal_checkpoint(TRUNCATE)"])
        sqlite3_close(writer)
        for end in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: world.zedPath + end) }
        let before = world.besideZed()
        #expect(world.found("dev.zed.Zed") == ["Shut"])
        #expect(world.besideZed() == before)
    }
}

@Suite struct FrontOffers {
    private let found = FrontFound(app: "Warp", projects: [FrontProject(path: "/h/A"), FrontProject(path: "/h/A/inner"), FrontProject(path: "/h/Loose", isProject: false)])

    @Test func theKeyGoesToTheFirstThenTheNext() {
        #expect(found.next(after: nil)?.path == "/h/A")
        #expect(found.next(after: "/h/Elsewhere")?.path == "/h/A")
        #expect(found.next(after: "/h/A/src")?.path == "/h/A/inner")
        #expect(found.next(after: "/h/A/inner/deep")?.path == "/h/Loose")
        #expect(found.next(after: "/h/Loose")?.path == "/h/A")
        // A folder that is no project does not count what is inside.
        #expect(found.next(after: "/h/Loose/more")?.path == "/h/A")
    }

    @Test func nothingIsOfferedInTheOnlyOne() {
        let one = FrontFound(app: "Warp", projects: [FrontProject(path: "/h/A")])
        #expect(one.offered(in: "/h/A/src").isEmpty)
        #expect(one.next(after: "/h/A") == nil)
        #expect(one.offered(in: "/h/AB").count == 1)
        #expect(one.offered(in: nil).count == 1)
        #expect(FrontFound(app: "Warp").next(after: nil) == nil)
    }

    @Test func theStartScreenHasThemFirstAndOnce() {
        let builder = ListBuilder(home: "/h", rules: IndexRules(home: "/h"))
        let place = Usage.Place(path: "/h/A", isFolder: true)
        let list = builder.start(pinned: [place], recent: [place, Usage.Place(path: "/h/B", isFolder: true)], front: FrontFound(app: "Warp", projects: [FrontProject(path: "/h/A")]))
        #expect(list.sections.map(\.title) == ["Open in Warp", "Recent"])
        #expect(list.rows.map(\.path) == ["/h/A", "/h/B"])
        #expect(builder.start(pinned: [], recent: [], front: FrontFound(app: "Warp")).empty != nil)
    }

    @Test func theActionsHaveAWayToEach() {
        let actions = ItemAction.offering(found, in: "/h/B", among: [.goIn, .openInFinder, .openWith]) { ($0 as NSString).lastPathComponent }
        #expect(actions.map(\.title) == ["Go in", "Open in Finder", "Go to A", "Go to inner", "Go to Loose", "Open with"])
        #expect(ItemAction.offering(found, in: nil, among: []) { $0 }.isEmpty)
    }
}

/// The real system, asked about nothing but a shell this test starts.
@Suite struct FrontOnThisMac {
    @Test func aShellInAPseudoTerminalIsFound() throws {
        let world = try World()
        let folder = try world.folder("Caf\u{E9} real", ".git")
        var master: Int32 = 0
        let arguments = [strdup("/bin/sh"), nil], directory = strdup(folder)
        defer { free(arguments[0]); free(directory) }
        let child = forkpty(&master, nil, nil, nil)
        if child == 0 {
            // Only what may be called between fork and exec.
            chdir(directory)
            execv(arguments[0], arguments)
            _exit(127)
        }
        try #require(child > 0)
        defer {
            // The terminal first: a shell that ends waits for what it printed to be read.
            close(master)
            kill(child, SIGKILL)
            var status: Int32 = 0
            waitpid(child, &status, 0)
        }
        let finder = FrontProjects(home: world.home, rules: IndexRules(home: world.home), hasAccess: true, facts: .mac(support: world.support))
        var found: [FrontProject] = []
        for _ in 0..<200 where found.isEmpty {
            usleep(10_000)
            found = finder.find(app: getpid(), bundleID: nil)
        }
        #expect(found == [FrontProject(path: folder)])
        let shell = try #require(FrontProjects.Facts.mac(support: world.support).processes().first { $0.pid == child })
        #expect(shell.parent == getpid())
        #expect(FrontProjects.Facts.mac(support: world.support).typed(try #require(shell.terminal)) != nil)
    }
}
