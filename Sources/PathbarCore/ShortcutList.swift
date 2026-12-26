import Foundation

/// One line of the shortcut list in settings.
public struct SavedShortcut: Codable, Equatable, Identifiable, Sendable {
    public enum Action: Codable, Equatable, Sendable {
        case open, warp
        /// By the command's own id, so its word can change.
        case command(UUID)
        /// Pathbar opens there.
        case folder(String)
        case newFile, copyPath
    }

    public var id = UUID()
    public var action: Action
    /// Nil until keys are chosen.
    public var keys: Shortcut?

    public init(action: Action, keys: Shortcut?) {
        (self.action, self.keys) = (action, keys)
    }
}

public enum ShortcutList {
    /// The list to begin with. Keys chosen before there was a list carry over; Control-Option-L was only the start value.
    public static func first(open: Shortcut?, warp: Shortcut?) -> [SavedShortcut] {
        [
            SavedShortcut(action: .open, keys: open.flatMap { $0.isSame(as: .oldOpen) ? nil : $0 } ?? .openPathbar),
            SavedShortcut(action: .warp, keys: warp ?? .warp),
        ]
    }

    /// Those to give to macOS: with keys, and only the first that has them.
    public static func usable(_ list: [SavedShortcut]) -> [SavedShortcut] {
        list.enumerated().filter { index, shortcut in shortcut.keys != nil && earlier(than: index, with: shortcut.keys, in: list) == nil }.map(\.element)
    }

    /// `name` returns an app's name, or nil when it is not installed.
    public static func title(_ action: SavedShortcut.Action, commands: [SavedCommand], home: String, name: (String) -> String?) -> String {
        switch action {
        case .open: "Open Pathbar"
        case .warp: CommandList.warp.title
        case .command(let id):
            commands.first { $0.id == id }.map { CommandList.title(of: $0, name: name) } ?? "Command"
        case .folder(let path): "Open \(PathForms.display(path, home: home))"
        case .newFile: "New file"
        case .copyPath: "Copy path"
        }
    }

    /// Why a shortcut does not work, for settings.
    public static func problem(
        with shortcut: SavedShortcut, in list: [SavedShortcut], commands: [SavedCommand], home: String, refused: Set<UUID>, name: (String) -> String?
    ) -> String? {
        if case .command(let id) = shortcut.action {
            guard let command = commands.first(where: { $0.id == id }) else { return "This command was removed." }
            if let problem = CommandList.problem(with: command, in: commands, name: name) { return problem }
        }
        if let index = list.firstIndex(where: { $0.id == shortcut.id }), let first = earlier(than: index, with: shortcut.keys, in: list) {
            return "Already used for \(title(first.action, commands: commands, home: home, name: name))."
        }
        return refused.contains(shortcut.id) ? "macOS refused these keys." : nil
    }

    private static func earlier(than index: Int, with keys: Shortcut?, in list: [SavedShortcut]) -> SavedShortcut? {
        guard let keys else { return nil }
        return list[..<index].first { $0.keys?.isSame(as: keys) == true }
    }
}

/// What a shortcut works on while Finder is in front.
public enum ActedOn {
    /// The folder for a new file: the selected one, or the one the window shows.
    public static func newFile(folder: String, selection: String?, isFolder: Bool) -> String {
        if let selection, isFolder { selection } else { folder }
    }
}
