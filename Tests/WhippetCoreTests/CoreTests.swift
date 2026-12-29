import Foundation
import Testing
@testable import WhippetCore

private let home = "/Users/w"
private let folder = "/Users/w/Projects"

@Suite struct Parsing {
    @Test(arguments: [
        ("~", home), ("~/a/", "/Users/w/a"), ("/tmp", "/tmp"), ("./warp", folder + "/warp"), ("..", "/Users/w"),
        ("docs/specs", folder + "/docs/specs"), ("'/a b/c'\n", "/a b/c"), ("\"/a b/c\"", "/a b/c"),
        ("/a\\ b/c", "/a b/c"), ("file:///a%20b/c", "/a b/c"), ("'/a/it'\\''s'", "/a/it's"),
    ])
    func paths(input: String, expected: String) {
        #expect(PathInput.absolute(PathInput.clean(input), folder: folder, home: home) == expected)
    }

    @Test func whatStartsAPath() {
        for text in ["/", "/a", "~", "~/a"] { #expect(PathInput.startsPath(text)) }
        for text in ["", "a/b", "~$draft", "./a"] { #expect(!PathInput.startsPath(text)) }
        #expect(PathInput.absolute("./a", folder: nil, home: home) == nil)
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

@Suite struct Places {
    @Test func askingPermission() throws {
        // A link is followed to where it leads.
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString).path(percentEncoded: false)
        try FileManager.default.createDirectory(atPath: root + "/Documents", withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: root) }
        try FileManager.default.createSymbolicLink(atPath: root + "/link", withDestinationPath: root + "/Documents")
        #expect(ProtectedPlaces.asksPermission(root + "/link", home: root))
        for path in [home + "/documents", home + "/DESKTOP/x", "/System/Volumes/Data" + home + "/Documents", home + "/Library/Containers/a", "/Volumes/USB"] {
            #expect(ProtectedPlaces.asksPermission(path, home: home), "\(path)")
        }
        #expect(!ProtectedPlaces.asksPermission(home + "/DocumentsOld", home: home))
    }

    @Test func trash() {
        #expect(ProtectedPlaces.isTrash(home + "/.Trash", home: home))
        #expect(ProtectedPlaces.isTrash("/Volumes/a/.Trashes/501", home: home))
        #expect(!ProtectedPlaces.isTrash(home + "/.Trashy", home: home))
    }

    @Test func whatMustStay() {
        for path in ["/", "/Users", home, home + "/Documents", home + "/.Trash/old", "/Volumes/USB"] {
            #expect(ProtectedPlaces.mustStay(path, home: home), "\(path)")
        }
        #expect(!ProtectedPlaces.mustStay(home + "/Documents/a.txt", home: home))
        #expect(!ProtectedPlaces.mustStay("/Volumes/USB/a.txt", home: home))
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
        #expect(Shortcut.oldOpen.display == "⌃⌥L")
        #expect(Shortcut.warp.display == "⌃⌥W" && Shortcut.warp.keys == ["⌃", "⌥", "W"])
        #expect(try JSONDecoder().decode(Shortcut.self, from: JSONEncoder().encode(Shortcut.oldOpen)) == .oldOpen)
    }

    private static let names = ["com.microsoft.VSCode": "Visual Studio Code", "dev.zed.Zed": "Zed"]
    private func name(_ id: String) -> String? { Self.names[id] }

    @Test func theFirstListKeepsTheEditorsChosenBefore() {
        let words = { (chosen: [String]) in CommandList.first(editors: chosen, name: name).map(\.word) }
        #expect(words(["com.microsoft.VSCode", "dev.zed.Zed"]) == ["warp", "code", "zed", "claude"])
        #expect(words(["dev.zed.Zed"]) == ["warp", "code", "claude"])
        #expect(words([]) == ["warp", "claude"])
        #expect(words(["not.installed", "dev.zed.Zed"]) == ["warp", "code", "claude"])
        #expect(CommandList.first(editors: [], name: name).last?.target == .shell("claude"))
    }

    @Test func onlyUsableCommandsAreOffered() throws {
        let saved = [
            SavedCommand(word: "z", target: .app(bundleID: "dev.zed.Zed")),
            SavedCommand(word: "dev", target: .shell("npm run dev")),
            SavedCommand(word: "Z", target: .warp),
            SavedCommand(word: "", target: .warp),
            SavedCommand(word: "two words", target: .warp),
            SavedCommand(word: "a/b", target: .warp),
            SavedCommand(word: "~x", target: .warp),
            SavedCommand(word: "New", target: .warp),
            SavedCommand(word: "gone", target: .app(bundleID: "not.installed")),
            SavedCommand(word: "nothing", target: .shell("  ")),
            // Warp would ask what to put there.
            SavedCommand(word: "blank", target: .shell("docker ps --format {{.Names}}")),
        ]
        let offered = CommandList.commands(saved, name: name)
        #expect(offered.map(\.word) == ["z", "dev"])
        #expect(offered.map(\.title) == ["Open in Zed", "Run npm run dev in Warp"])
        let problems = saved.map { CommandList.problem(with: $0, in: saved, name: name) }
        #expect(problems.prefix(2).allSatisfy { $0 == nil } && problems.dropFirst(2).allSatisfy { $0 != nil })
        #expect(problems[2]?.contains("already") == true)
        #expect(try JSONDecoder().decode([SavedCommand].self, from: JSONEncoder().encode(saved)) == saved)
    }

    @Test func spacesAroundAWordDoNotCount() {
        let saved = [SavedCommand(word: " z ", target: .warp)]
        #expect(CommandList.commands(saved, name: name).map(\.word) == ["z"])
    }

    @Test func warpTabFile() {
        #expect(WarpLink.tab(folder: "/a/it's \"b\" \\ #1\nx", command: "echo \"$HOME\" \\ é", title: "dev") == """
            name = "dev"

            [[panes]]
            id = "main"
            type = "terminal"
            directory = "/a/it's \\"b\\" \\\\ #1\\u000Ax"
            commands = ["echo \\"$HOME\\" \\\\ é"]

            """)
        // Warp would ask to fill this in.
        #expect(WarpLink.tab(folder: "/a/{{x}}", command: "ls", title: "x") == nil)
        #expect(WarpLink.openTab(named: "whippet-1")?.absoluteString == "warp://tab_config/whippet-1")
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
