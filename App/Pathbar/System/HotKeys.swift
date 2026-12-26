import PathbarCore

/// All system-wide shortcuts from the list in settings.
@MainActor
final class HotKeys {
    private var keys: [SavedShortcut.ID: HotKey] = [:]
    private var list: [SavedShortcut] = []
    private let pressed: (SavedShortcut.Action) -> Void

    init(pressed: @escaping (SavedShortcut.Action) -> Void) { self.pressed = pressed }

    /// Returns those macOS refuses.
    func use(_ new: [SavedShortcut]) -> Set<SavedShortcut.ID> {
        // First let go of everything that changes, so that two shortcuts can swap their keys.
        for old in list where !new.contains(where: { $0.id == old.id && $0.keys == old.keys }) { keys.removeValue(forKey: old.id)?.unregister() }
        list = new
        return Set(new.filter { shortcut in
            guard let wanted = shortcut.keys else { return false }
            let key = keys[shortcut.id] ?? HotKey { [weak self] in self?.press(shortcut.id) }
            keys[shortcut.id] = key
            return !key.register(wanted)
        }.map(\.id))
    }

    private func press(_ id: SavedShortcut.ID) {
        if let shortcut = list.first(where: { $0.id == id }) { pressed(shortcut.action) }
    }
}
