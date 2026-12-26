import FileIndex
import Foundation
import PathbarCore

@MainActor
@Observable
final class Preferences {
    @ObservationIgnored private let store: UserDefaults
    @ObservationIgnored var changed: () -> Void = {}
    /// What Finder's right-click menu offers is another now.
    @ObservationIgnored var menuChanged: () -> Void = {}

    var launcherShortcut: Shortcut { didSet { save(launcherShortcut, "barShortcut") } }
    var warpShortcut: Shortcut { didSet { save(warpShortcut, "warpShortcut") } }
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
    /// Folder names left out of searches.
    var skipped: [String] {
        didSet {
            guard skipped != oldValue else { return }
            store.set(skipped, forKey: "skipped")
            changed()
        }
    }
    var launcherShortcutRefused = false
    var warpShortcutRefused = false

    var askedFullDiskAccess: Bool {
        get { store.bool(forKey: "askedFullDiskAccess") }
        set { store.set(newValue, forKey: "askedFullDiskAccess") }
    }

    init(store: UserDefaults) {
        self.store = store
        func shortcut(_ key: String) -> Shortcut? {
            store.data(forKey: key).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
        }
        launcherShortcut = shortcut("barShortcut") ?? .bar
        warpShortcut = shortcut("warpShortcut") ?? .warp
        let saved = store.data(forKey: "commands").flatMap { try? JSONDecoder().decode([SavedCommand].self, from: $0) }
            ?? CommandList.first(
                // Before commands could be edited, only editors were chosen.
                editors: store.stringArray(forKey: "editors") ?? ["com.microsoft.VSCode", "dev.zed.Zed"].first { Opener.appName($0) != nil }.map { [$0] } ?? [],
                name: Opener.appName)
        (savedCommands, commands) = (saved, Self.offered(saved))
        menuParts = (store.object(forKey: "menuParts") as? Int).map(FinderMenu.Parts.init) ?? .all
        skipped = store.stringArray(forKey: "skipped") ?? IndexRules.defaultSkipped.sorted()
    }

    private static func offered(_ saved: [SavedCommand]) -> [Command] {
        CommandList.commands(saved, name: Opener.appName)
    }

    private func save(_ shortcut: Shortcut, _ key: String) {
        store.set(try? JSONEncoder().encode(shortcut), forKey: key)
        launcherShortcutRefused = false
        warpShortcutRefused = false
        changed()
    }
}
