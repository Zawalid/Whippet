import AppKit
import PathbarCore

/// The Command-K list for one row, or for all that are marked.
struct ActionMenu {
    struct Entry: Identifiable {
        enum Kind {
            case action(ItemAction)
            case app(URL)
        }

        var kind: Kind
        var title: String
        var id: String

        init(_ action: ItemAction, count: Int) {
            (kind, title, id) = (.action(action), action.title(count: count), "\(action)")
        }

        init(app: URL, isDefault: Bool) {
            let name = app.deletingPathExtension().lastPathComponent
            (kind, title, id) = (.app(app), isDefault ? name + " (default)" : name, app.path)
        }
    }

    let rows: [LauncherRow]
    private(set) var entries: [Entry]
    private(set) var isOpenWith = false
    private(set) var filter = ""
    private(set) var highlighted = 0
    /// Move to Trash was chosen once; the same Return again does it.
    private(set) var isConfirming = false

    init(rows: [LauncherRow], actions: [ItemAction]) {
        (self.rows, entries) = (rows, actions.map { Entry($0, count: rows.count) })
    }

    /// What it is about.
    var name: String { LauncherModel.name(rows) }

    var shown: [Entry] { entries.filter { ItemAction.matches($0.title, filter) } }
    var selected: Entry? { shown.indices.contains(highlighted) ? shown[highlighted] : nil }

    mutating func type(_ text: String) { (filter, highlighted, isConfirming) = (filter + text, 0, false) }

    /// False when there was nothing to erase.
    mutating func erase() -> Bool {
        if filter.isEmpty { return false }
        (filter, highlighted, isConfirming) = (String(filter.dropLast()), 0, false)
        return true
    }

    mutating func move(_ step: Int) {
        let count = shown.count
        guard count > 0 else { return }
        (highlighted, isConfirming) = ((highlighted + step + count) % count, false)
    }

    mutating func highlight(_ index: Int) {
        if index != highlighted { (highlighted, isConfirming) = (index, false) }
    }

    /// More is known about it now. What is highlighted stays so.
    mutating func offer(_ actions: [ItemAction]) {
        guard !isOpenWith else { return }
        let title = selected?.title
        entries = actions.map { Entry($0, count: rows.count) }
        highlighted = shown.firstIndex { $0.title == title } ?? 0
    }

    mutating func confirm() { isConfirming = true }

    mutating func showApps(_ apps: [URL], standard: URL?) {
        entries = apps.map { Entry(app: $0, isDefault: $0 == standard) }
        (isOpenWith, filter, highlighted, isConfirming) = (true, "", 0, false)
    }
}
