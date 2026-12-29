import FileIndex
import Foundation
import WhippetCore

@MainActor
@Observable
final class Preferences {
    @ObservationIgnored private let store: UserDefaults
    @ObservationIgnored var changed: () -> Void = {}
    /// What Finder's right-click menu offers is another now.
    @ObservationIgnored var menuChanged: () -> Void = {}

    var shortcuts: [SavedShortcut] {
        didSet {
            guard shortcuts != oldValue else { return }
            store.set(try? JSONEncoder().encode(shortcuts), forKey: "shortcuts")
            shortcutsChanged()
        }
    }
    var refusedShortcuts: Set<SavedShortcut.ID> = []
    /// The line waiting for new keys. Meanwhile no shortcut may answer them.
    var recordingShortcut: SavedShortcut.ID? { didSet { if recordingShortcut != oldValue { shortcutsChanged() } } }
    @ObservationIgnored var shortcutsChanged: () -> Void = {}
    /// Command-C copies the path from the project, and Option-Command-C the whole one.
    var copiesFromProject: Bool { didSet { store.set(copiesFromProject, forKey: "copiesFromProject") } }
    /// The panel opens in the project open in the app in front, as it does over Finder. Off, it is only offered.
    var opensFrontProject: Bool { didSet { store.set(opensFrontProject, forKey: "opensFrontProject") } }
    /// As written in settings, finished or not.
    var savedCommands: [SavedCommand] {
        didSet {
            store.set(try? JSONEncoder().encode(savedCommands), forKey: "commands")
            commands = Self.offered(savedCommands)
            menuChanged()
        }
    }
    /// The ones that can be used.
    private(set) var commands: [Command]
    /// What is in Finder's right-click menu.
    var menuParts: FinderMenu.Parts {
        didSet {
            store.set(menuParts.rawValue, forKey: "menuParts")
            menuChanged()
        }
    }
    /// Looks for what files say too.
    var looksInside: Bool { didSet { store.set(looksInside, forKey: "looksInside") } }
    /// Folder names left out of searches.
    var skipped: [String] {
        didSet {
            guard skipped != oldValue else { return }
            store.set(skipped, forKey: "skipped")
            changed()
        }
    }

    /// Folders the person chose an order for. True is the last changed first.
    private var newestFolders: [String: Bool] { didSet { store.set(newestFolders, forKey: "newestFirst") } }

    /// Downloads starts that way: what is wanted there has nearly always just come in.
    func isNewestFirst(_ folder: String, home: String) -> Bool { newestFolders[folder] ?? (folder == home + "/Downloads") }
    func setNewestFirst(_ on: Bool, _ folder: String) { newestFolders[folder] = on }

    /// The one shown beside Open Whippet.
    var openShortcut: Shortcut? { shortcuts.first { $0.action == .open }?.keys }

    var askedFullDiskAccess: Bool {
        get { store.bool(forKey: "askedFullDiskAccess") }
        set { store.set(newValue, forKey: "askedFullDiskAccess") }
    }

    init(store: UserDefaults) {
        self.store = store
        func shortcut(_ key: String) -> Shortcut? {
            store.data(forKey: key).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
        }
        // Before there was a list, these were the two.
        shortcuts = store.data(forKey: "shortcuts").flatMap { try? JSONDecoder().decode([SavedShortcut].self, from: $0) }
            ?? ShortcutList.first(open: shortcut("barShortcut"), warp: shortcut("warpShortcut"))
        newestFolders = store.dictionary(forKey: "newestFirst") as? [String: Bool] ?? [:]
        copiesFromProject = store.bool(forKey: "copiesFromProject")
        opensFrontProject = store.bool(forKey: "opensFrontProject")
        let saved = store.data(forKey: "commands").flatMap { try? JSONDecoder().decode([SavedCommand].self, from: $0) }
            ?? CommandList.first(
                // Before commands could be edited, only editors were chosen.
                editors: store.stringArray(forKey: "editors") ?? ["com.microsoft.VSCode", "dev.zed.Zed"].first { Opener.appName($0) != nil }.map { [$0] } ?? [],
                name: Opener.appName)
        (savedCommands, commands) = (saved, Self.offered(saved))
        menuParts = (store.object(forKey: "menuParts") as? Int).map(FinderMenu.Parts.init) ?? .all
        looksInside = store.object(forKey: "looksInside") as? Bool ?? true
        skipped = store.stringArray(forKey: "skipped") ?? IndexRules.defaultSkipped.sorted()
    }

    private static func offered(_ saved: [SavedCommand]) -> [Command] {
        CommandList.commands(saved, name: Opener.appName)
    }
}
