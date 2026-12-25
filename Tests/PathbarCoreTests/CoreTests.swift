import Foundation
import Testing
@testable import PathbarCore

private let home = "/Users/w"
private let folder = "/Users/w/Projects"
private let code = Command(word: "code", title: "Open in VS Code", detail: "", target: .app(bundleID: "com.microsoft.VSCode"))
private let commands = [Editors.warp, code]

private func parse(_ text: String, folder: String? = folder) -> ParsedInput {
    PathInput.parse(text, folder: folder, home: home, commands: commands)
}

@Suite struct Parsing {
    @Test(arguments: [
        ("~", home), ("~/a/", "/Users/w/a"), ("/tmp", "/tmp"), ("./warp", folder + "/warp"), ("..", "/Users/w"),
        ("docs/specs", folder + "/docs/specs"), ("'/a b/c'\n", "/a b/c"), ("\"/a b/c\"", "/a b/c"),
        ("/a\\ b/c", "/a b/c"), ("file:///a%20b/c", "/a b/c"), ("'/a/it'\\''s'", "/a/it's"),
    ])
    func paths(input: String, expected: String) {
        #expect(parse(input) == .path(expected))
    }

    @Test func commandsAndQueries() {
        #expect(parse("warp") == .command(Editors.warp))
        #expect(parse(" Warp ") == .command(Editors.warp))
        #expect(parse("warpx") == .query("warpx"))
        #expect(parse("") == .empty)
        #expect(parse("   ") == .empty)
        #expect(parse("./a", folder: nil) == .query("./a"))
    }
}

@Suite struct Forms {
    @Test func display() {
        #expect(PathForms.display(home, home: home) == "~")
        #expect(PathForms.display("/Users/w/a", home: home) == "~/a")
        #expect(PathForms.display("/Users/wx", home: home) == "/Users/wx")
    }

    @Test func quotedSurvivesAShell() throws {
        #expect(PathForms.shellQuoted("/a/it's") == "'/a/it'\\''s'")
        let name = "/a b/it's $HOME `x` é \\ \"q\""
        #expect(try run("/bin/sh", ["-c", "printf %s " + PathForms.shellQuoted(name)]) == name)
    }

    @Test func projectRelative() {
        let git: (String) -> Bool = { $0 == "/p/r" }
        #expect(PathForms.projectRelative("/p/r/a/b", hasGit: git) == "a/b")
        #expect(PathForms.projectRelative("/p/r", hasGit: git) == ".")
        #expect(PathForms.projectRelative("/p/x", hasGit: git) == nil)
    }

    @Test func parent() {
        #expect(PathForms.parent("/") == nil)
        #expect(PathForms.parent("/a") == "/")
    }

    @Test func warpLink() throws {
        let path = "/a b/#?&+é%"
        let url = try #require(WarpLink.newTab(path: path))
        #expect(url.scheme == "warp")
        #expect(url.host() == "action")
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == path)
    }
}

@Suite struct Listing_ {
    let root: String

    init() throws {
        root = URL.temporaryDirectory.appending(path: UUID().uuidString).path(percentEncoded: false)
        let manager = FileManager.default
        for dir in ["docs", "Sources", "warp", ".git", "App.app"] {
            try manager.createDirectory(atPath: root + "/" + dir, withIntermediateDirectories: true)
        }
        manager.createFile(atPath: root + "/README.md", contents: nil)
    }

    private func list(_ path: String) -> Listing { Completion.list(path, home: home, hasFullDiskAccess: true) }

    private func build(_ input: String, pristine: Bool = false) -> RowList {
        Rows.build(
            input: input, pristine: pristine, folder: root, home: home, commands: commands, list: list,
            exists: { FileManager.default.fileExists(atPath: $0) })
    }

    @Test func foldersFirstAndHiddenOnRequest() {
        guard case .entries(let entries) = list(root) else { Issue.record("unreadable"); return }
        #expect(Completion.matches(entries, prefix: "").map(\.name) == ["docs", "Sources", "warp", "App.app", "README.md"])
        #expect(Completion.matches(entries, prefix: "s").map(\.name) == ["Sources"])
        #expect(Completion.matches(entries, prefix: ".g").map(\.name) == [".git"])
    }

    @Test func completed() {
        let done = { (input: String, entry: String, isFolder: Bool) in Completion.completed(input: input, entry: entry, isFolder: isFolder) }
        #expect(done("~/Pro", "Projects", true) == "~/Projects/")
        #expect(done("do", "docs", true) == "docs/")
        #expect(done("~", "a", true) == "~/a/")
        #expect(done("..", "a", true) == "../a/")
        #expect(done("REA", "README.md", false) == "./README.md")
    }

    @Test func protectedWithoutFullDiskAccess() {
        for path in [home + "/Desktop/x", home + "/Documents", "/Volumes/USB"] {
            #expect(Completion.list(path, home: home, hasFullDiskAccess: false) == .needsFullDiskAccess)
        }
        #expect(Completion.list("/nope-\(UUID())", home: home, hasFullDiskAccess: false) == .unreadable)
    }

    @Test func protectedUnderAnyName() throws {
        // A link is followed to where it leads.
        try FileManager.default.createDirectory(atPath: root + "/Documents", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: root + "/link", withDestinationPath: root + "/Documents")
        #expect(Completion.isProtected(root + "/link", home: root))
        for path in [home + "/documents", home + "/DESKTOP/x", "/System/Volumes/Data" + home + "/Documents", home + "/Library/Containers/a"] {
            #expect(Completion.isProtected(path, home: home), "\(path)")
        }
        #expect(!Completion.isProtected(home + "/DocumentsOld", home: home))
    }

    @Test func trash() {
        #expect(Completion.isTrash(home + "/.Trash", home: home))
        #expect(Completion.isTrash("/Volumes/a/.Trashes/501", home: home))
        #expect(!Completion.isTrash(home + "/.Trashy", home: home))
    }

    @Test func dotsListTheRightFolder() {
        #expect(build(".").rows.count == 5)
        #expect(build(root + "/.").rows.map(\.title) == [".git"])
    }

    @Test func pristineShowsTheFolder() {
        let result = build("~/anything", pristine: true)
        #expect(result.header == "In this folder")
        #expect(result.rows.count == 5)
        #expect(!result.returnRunsSelection)
    }

    @Test func partialPathRunsTheHighlightedRow() {
        let result = build(root + "/do")
        #expect(result.rows.map(\.title) == ["docs"])
        #expect(result.returnRunsSelection)
    }

    @Test func existingPathIsGoneTo() {
        #expect(!build(root + "/docs").returnRunsSelection)
        #expect(build(root + "/").rows.count == 5)
    }

    @Test func command() {
        let result = build("warp")
        #expect(result.header == "Command")
        #expect(result.rows.map(\.title) == ["Open Warp here"])
        #expect(result.others.map(\.title) == ["code"])
        #expect(result.returnRunsSelection)
    }

    @Test func folderNamedLikeACommand() {
        let result = build("./warp")
        #expect(result.header == "Folders")
        #expect(!result.returnRunsSelection)
    }

    @Test func queryMatchesCommandsThenFolders() {
        #expect(build("so").rows.map(\.title) == ["Sources"])
        #expect(build("w").rows.map(\.title) == ["Open Warp here", "warp"])
        #expect(!build("zzz").returnRunsSelection)
    }
}

@Suite struct Finder {
    @Test(arguments: ["/a/\"q\"", "/a\\b\\", "/a\nb", "/é à/#?&", "\\\""])
    func literalRoundTrips(value: String) throws {
        let output = try run("/usr/bin/osascript", ["-e", "return " + FinderScript.literal(value)])
        #expect(output == value + "\n")
    }

    @Test func frontWindow() {
        let windows = [
            ScreenWindow(number: 1, owner: "Warp", layer: 0), ScreenWindow(number: 2, owner: "Finder", layer: 25),
            ScreenWindow(number: 3, owner: "Finder", layer: 0), ScreenWindow(number: 4, owner: "Finder", layer: 0),
        ]
        #expect(finderCandidates(windows) == [3, 4])
        #expect(finderCandidates([]) == [])
    }

    @Test func selection() {
        #expect(actingSelection(["/a/b"], folder: "/a") == "/a/b")
        #expect(actingSelection(["/a/b/"], folder: "/a") == "/a/b")
        #expect(actingSelection(["/a"], folder: "/") == "/a")
        #expect(actingSelection(["/a/b", "/a/c"], folder: "/a") == nil)
        #expect(actingSelection([], folder: "/a") == nil)
        #expect(actingSelection(["/ab/c"], folder: "/a") == nil)
    }

    @Test(arguments: [Int?.none, 7])
    func scriptsCompile(window: Int?) throws {
        for source in [FinderScript.read(candidates: window.map { [$0] } ?? []), FinderScript.go(windowID: window, path: "/a\"b"), FinderScript.reveal(windowID: window, path: "/a/b")] {
            var error: NSDictionary?
            #expect(NSAppleScript(source: source)?.compileAndReturnError(&error) == true, "\(String(describing: error))")
        }
    }
}

@Suite struct Settings {
    @Test func shortcuts() throws {
        #expect(Shortcut.bar.display == "⌃⌥L")
        #expect(Shortcut.warp.display == "⌃⌥W")
        #expect(try JSONDecoder().decode(Shortcut.self, from: JSONEncoder().encode(Shortcut.bar)) == .bar)
    }

    @Test func editorCommands() {
        let names = ["com.microsoft.VSCode": "Visual Studio Code", "dev.zed.Zed": "Zed"]
        let words = { (chosen: [String]) in Editors.commands(chosen) { names[$0] }.map(\.word) }
        #expect(words(["com.microsoft.VSCode", "dev.zed.Zed"]) == ["warp", "code", "zed"])
        #expect(words(["dev.zed.Zed"]) == ["warp", "code"])
        #expect(words([]) == ["warp"])
        #expect(words(["not.installed", "dev.zed.Zed"]) == ["warp", "code"])
    }
}

private func run(_ tool: String, _ arguments: [String]) throws -> String {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(filePath: tool)
    process.arguments = arguments
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}
