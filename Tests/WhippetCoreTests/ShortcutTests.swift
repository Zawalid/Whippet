import Foundation
import Testing

@testable import WhippetCore

private let home = "/Users/me"
private let letterL = Shortcut(keyCode: 37, modifiers: Shortcut.control | Shortcut.option, key: "L")
private let letterE = Shortcut(keyCode: 14, modifiers: Shortcut.control | Shortcut.option, key: "E")
private let letterW = Shortcut(keyCode: 13, modifiers: Shortcut.control | Shortcut.option, key: "W")

@Suite struct Shortcuts {
    private let commands = [SavedCommand(word: "warp", target: .warp), SavedCommand(word: "claude", target: .shell("claude"))]

    private func problem(_ shortcut: SavedShortcut, _ list: [SavedShortcut], refused: Set<UUID> = []) -> String? {
        ShortcutList.problem(with: shortcut, in: list, commands: commands, home: home, refused: refused) { _ in "App" }
    }

    @Test func startsWithOptionSpaceAndWarp() {
        let list = ShortcutList.first(open: nil, warp: nil)
        #expect(list.map(\.action) == [.open, .warp])
        #expect(list.map { $0.keys?.display } == ["⌥Space", "⌃⌥W"])
    }

    @Test func earlierKeysCarryOverExceptTheOldStartValue() {
        #expect(ShortcutList.first(open: letterL, warp: letterE).map(\.keys) == [.openWhippet, letterE])
        #expect(ShortcutList.first(open: letterE, warp: nil).map(\.keys) == [letterE, letterW])
    }

    @Test func theSameKeysTwiceIsSaidOnTheLaterLine() {
        let list = [SavedShortcut(action: .open, keys: letterE), SavedShortcut(action: .warp, keys: letterE)]
        #expect(problem(list[0], list) == nil)
        #expect(problem(list[1], list) == "Already used for Open Whippet.")
        #expect(ShortcutList.usable(list).map(\.id) == [list[0].id])
    }

    /// Two keys can share a label, and one key can have two.
    @Test func keysAreComparedByWhatIsPressed() {
        var other = letterE
        other.key = "€"
        let list = [SavedShortcut(action: .open, keys: letterE), SavedShortcut(action: .warp, keys: other)]
        #expect(problem(list[1], list) != nil)
    }

    @Test func noKeysIsNoProblem() {
        let list = [SavedShortcut(action: .open, keys: nil), SavedShortcut(action: .copyPath, keys: nil)]
        #expect(list.allSatisfy { problem($0, list) == nil })
        #expect(ShortcutList.usable(list).isEmpty)
    }

    @Test func saysWhatIsRefusedOrRemoved() {
        let refused = SavedShortcut(action: .newFile, keys: letterE)
        #expect(problem(refused, [refused], refused: [refused.id]) == "macOS refused these keys.")
        let removed = SavedShortcut(action: .command(UUID()), keys: letterE)
        #expect(problem(removed, [removed]) == "This command was removed.")
    }

    @Test func names() {
        func title(_ action: SavedShortcut.Action) -> String {
            ShortcutList.title(action, commands: commands, home: home) { _ in "App" }
        }
        #expect(title(.open) == "Open Whippet")
        #expect(title(.command(commands[1].id)) == "Run claude in Warp")
        #expect(title(.folder(home + "/Downloads")) == "Open ~/Downloads")
        #expect(title(.newFile) == "New file")
        #expect(title(.copyPath) == "Copy path")
    }

    @Test func survivesBeingSaved() throws {
        let list = [SavedShortcut(action: .folder("/a"), keys: letterE), SavedShortcut(action: .command(commands[0].id), keys: nil)]
        #expect(try JSONDecoder().decode([SavedShortcut].self, from: JSONEncoder().encode(list)) == list)
    }

    @Test func aNewFileGoesInTheSelectedFolderOrBesideTheSelectedFile() {
        #expect(ActedOn.newFile(folder: "/p", selection: nil, isFolder: false) == "/p")
        #expect(ActedOn.newFile(folder: "/p", selection: "/p/sub", isFolder: true) == "/p/sub")
        #expect(ActedOn.newFile(folder: "/p", selection: "/p/a.txt", isFolder: false) == "/p")
    }

    @Test func copiedPaths() {
        let git: (String) -> Bool = { $0 == home + "/Projects/Embers" }
        let file = home + "/Projects/Embers/App/View.swift"
        #expect(PathForms.copied(file, fromProject: false, home: home, hasGit: git) == file)
        #expect(PathForms.copied(file, fromProject: true, home: home, hasGit: git) == "App/View.swift")
        #expect(PathForms.copied(home + "/Documents/a.pdf", fromProject: true, home: home, hasGit: git) == "~/Documents/a.pdf")
        #expect(PathForms.copied("/Applications", fromProject: true, home: home, hasGit: git) == "/Applications")
    }

    /// A home folder kept in git is not a project for everything in it that has one of its own.
    @Test func theNearestProjectCounts() {
        let git: (String) -> Bool = { $0 == home || $0 == home + "/Projects/Embers" }
        #expect(PathForms.copied(home + "/Projects/Embers/a", fromProject: true, home: home, hasGit: git) == "a")
    }
}
