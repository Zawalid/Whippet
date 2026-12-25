import Foundation
import PathbarCore

@MainActor
@Observable
final class Preferences {
    @ObservationIgnored private let store = UserDefaults.standard
    @ObservationIgnored var changed: () -> Void = {}

    var barShortcut: Shortcut { didSet { save(barShortcut, "barShortcut") } }
    var warpShortcut: Shortcut { didSet { save(warpShortcut, "warpShortcut") } }
    var editors: [String] { didSet { store.set(editors, forKey: "editors") } }
    var barShortcutRefused = false
    var warpShortcutRefused = false

    var askedFullDiskAccess: Bool {
        get { store.bool(forKey: "askedFullDiskAccess") }
        set { store.set(newValue, forKey: "askedFullDiskAccess") }
    }

    init() {
        let stored = UserDefaults.standard
        func shortcut(_ key: String) -> Shortcut? {
            stored.data(forKey: key).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
        }
        barShortcut = shortcut("barShortcut") ?? .bar
        warpShortcut = shortcut("warpShortcut") ?? .warp
        editors = stored.stringArray(forKey: "editors")
            ?? ["com.microsoft.VSCode", "dev.zed.Zed"].first { Opener.appName($0) != nil }.map { [$0] } ?? []
    }

    var commands: [Command] {
        Editors.commands(editors) { Opener.appName($0) }
    }

    private func save(_ shortcut: Shortcut, _ key: String) {
        store.set(try? JSONEncoder().encode(shortcut), forKey: key)
        barShortcutRefused = false
        warpShortcutRefused = false
        changed()
    }
}
