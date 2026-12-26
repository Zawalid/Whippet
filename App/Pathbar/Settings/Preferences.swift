import FileIndex
import Foundation
import PathbarCore

@MainActor
@Observable
final class Preferences {
    @ObservationIgnored private let store: UserDefaults
    @ObservationIgnored var changed: () -> Void = {}

    var launcherShortcut: Shortcut { didSet { save(launcherShortcut, "barShortcut") } }
    var warpShortcut: Shortcut { didSet { save(warpShortcut, "warpShortcut") } }
    var editors: [String] { didSet { store.set(editors, forKey: "editors") } }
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
        editors = store.stringArray(forKey: "editors")
            ?? ["com.microsoft.VSCode", "dev.zed.Zed"].first { Opener.appName($0) != nil }.map { [$0] } ?? []
        skipped = store.stringArray(forKey: "skipped") ?? IndexRules.defaultSkipped.sorted()
    }

    var commands: [Command] {
        Editors.commands(editors) { Opener.appName($0) }
    }

    private func save(_ shortcut: Shortcut, _ key: String) {
        store.set(try? JSONEncoder().encode(shortcut), forKey: key)
        launcherShortcutRefused = false
        warpShortcutRefused = false
        changed()
    }
}
