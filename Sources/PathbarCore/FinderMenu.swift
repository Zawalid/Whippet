import FinderLink
import Foundation

/// The entries for something right-clicked in Finder, and what each of them does.
public struct FinderMenu: Sendable {
    public struct Item: Equatable, Sendable {
        public var path: String
        public var isFolder: Bool

        public init(path: String, isFolder: Bool) {
            (self.path, self.isFolder) = (path, isFolder)
        }
    }

    public enum Action: Equatable, Sendable {
        case new(folder: String, template: NewFile.Template?, ending: String)
        case run(Command, [Item])
        case copy(String)
    }

    /// What the owner wants in the menu.
    public struct Parts: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let newFile = Parts(rawValue: 1), openIn = Parts(rawValue: 2), copyPath = Parts(rawValue: 4)
        public static let all: Parts = [.newFile, .openIn, .copyPath]
    }

    public private(set) var entries: [MenuEntry] = []
    /// An entry's `choice` is a place in here.
    public private(set) var actions: [Action] = []

    /// `folder` is the one the window shows. A click beside the items is on that folder, whatever is still selected.
    public init(
        folder: String?, items: [Item], isBackground: Bool, parts: Parts, commands: [Command], templates: [NewFile.Template], home: String,
        hasGit: (String) -> Bool
    ) {
        let items = isBackground ? folder.map { [Item(path: $0, isFolder: true)] } ?? [] : items
        guard let first = items.first, !items.contains(where: { ProtectedPlaces.isTrash($0.path, home: home) }) else { return }

        if parts.contains(.newFile) {
            let isInside = items.count == 1 && first.isFolder
            let places = Set(items.map { isInside ? $0.path : PathForms.parent($0.path) ?? "/" })
            if places.count == 1, let place = places.first {
                let name = isInside && !isBackground ? " in " + Self.short((place as NSString).lastPathComponent) : ""
                let kinds = NewFile.kinds(templates)
                let titles = Dictionary(grouping: kinds, by: { $0.title.lowercased() })
                add("New file" + name, "doc.badge.plus", kinds.map { kind in
                    // Letter.md and Letter.docx.
                    let title = titles[kind.title.lowercased()]!.count > 1 ? kind.template?.name ?? kind.title : kind.title
                    return (title, nil, .new(folder: place, template: kind.template, ending: kind.ending))
                })
            }
        }
        if parts.contains(.openIn) {
            add("Open in", "arrow.up.forward.app", commands.compactMap { command in
                let icon: MenuEntry.Icon
                switch command.target {
                case .app(let bundleID): icon = .app(bundleID: bundleID)
                // One folder at a time.
                case .warp, .shell:
                    if items.count > 1 { return nil }
                    icon = .app(bundleID: WarpLink.bundleID)
                }
                let start = "Open in "
                return (command.title.hasPrefix(start) ? String(command.title.dropFirst(start.count)) : command.title, icon, .run(command, items))
            })
        }
        if parts.contains(.copyPath) {
            let paths = items.map(\.path)
            var forms: [(String, MenuEntry.Icon?, Action)] = [
                ("Plain", nil, .copy(paths.joined(separator: "\n"))),
                ("For the shell", nil, .copy(paths.map(PathForms.shellQuoted).joined(separator: " "))),
            ]
            let relative = paths.compactMap { PathForms.projectRelative($0, hasGit: hasGit) }
            if relative.count == paths.count { forms.append(("In the project", nil, .copy(relative.joined(separator: "\n")))) }
            add("Copy path", "link", forms)
        }
    }

    private mutating func add(_ title: String, _ symbol: String, _ lines: [(title: String, icon: MenuEntry.Icon?, action: Action)]) {
        if lines.isEmpty { return }
        let first = actions.count
        actions += lines.map(\.action)
        entries.append(MenuEntry(title: title, icon: .symbol(symbol), entries: lines.enumerated().map { index, line in
            MenuEntry(title: line.title, icon: line.icon, choice: first + index)
        }))
    }

    private static func short(_ name: String) -> String {
        name.count <= 32 ? name : name.prefix(20) + "\u{2026}" + name.suffix(10)
    }
}
