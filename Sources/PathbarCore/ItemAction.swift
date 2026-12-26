import FileIndex

public enum CopyForm: Equatable, Sendable, CaseIterable {
    case plain, quoted, fromProject
}

/// One entry of the Command-K list.
public enum ItemAction: Equatable, Sendable {
    case goIn, open
    case openInFinder, showInFinder
    case openWith
    case run(Command)
    case quickLook
    case folderSize
    case copyPath(CopyForm)
    case copyItem(isFolder: Bool)
    case pin(Bool)
    case trash

    public var title: String {
        switch self {
        case .goIn: "Go in"
        case .open: "Open"
        case .openInFinder: "Open in Finder"
        case .showInFinder: "Show in Finder"
        case .openWith: "Open with"
        case .run(let command): command.title
        case .quickLook: "Quick Look"
        case .folderSize: "Folder size"
        case .copyPath(.plain): "Copy path"
        case .copyPath(.quoted): "Copy path for the shell"
        case .copyPath(.fromProject): "Copy path from the project"
        case .copyItem(let isFolder): isFolder ? "Copy folder" : "Copy file"
        case .pin(let on): on ? "Pin" : "Unpin"
        case .trash: "Move to Trash"
        }
    }

    /// What can be done with a row, in the order it is shown.
    public static func available(for row: LauncherRow, commands: [Command], isPinned: Bool, canTrash: Bool) -> [ItemAction] {
        if !row.exists { return [] }
        if case .command(let command) = row.kind { return [.run(command)] }
        var list: [ItemAction] = row.kind == .thisFolder ? [.openInFinder] : row.isFolder ? [.goIn, .openInFinder] : [.open, .showInFinder]
        list.append(.openWith)
        list += commands.map(ItemAction.run)
        list.append(row.isFolder ? .folderSize : .quickLook)
        list += [.copyPath(.plain), .copyPath(.quoted), .copyPath(.fromProject), .copyItem(isFolder: row.isFolder), .pin(!isPinned)]
        if canTrash { list.append(.trash) }
        return list
    }

    /// Keeps the order; every typed word must be in the title.
    public static func matches(_ title: String, _ typed: String) -> Bool {
        let query = Query(typed)
        return query.isEmpty || query.match(title) != nil
    }
}
