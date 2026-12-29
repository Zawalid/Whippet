import FileIndex
import Foundation

public enum CopyForm: Equatable, Sendable, CaseIterable {
    case plain, quoted, fromProject
}

/// One entry of the Command-K list.
public enum ItemAction: Equatable, Sendable {
    case goIn, open
    /// Goes to a project that is open in the app in front.
    case front(path: String, name: String, app: String)
    case openInFinder, showInFinder
    case openWith
    /// Straight to AirDrop's own window, and the page with all the places.
    case airDrop, share
    case run(Command)
    case quickLook
    case folderSize
    /// Lists what is in a folder by the room it takes.
    case space
    /// Lists what a project can run.
    case scripts
    /// Goes to the top folder of the project, with its home beside the list.
    case overview
    /// Lists all versions of a file, or all commits of a folder.
    case history
    /// The same for the project it is in, by its name.
    case wholeHistory(String)
    /// For a commit.
    case showFiles, copyMessage
    /// For one of those.
    case openVersion, copyVersion, saveVersion, openCommit, copyCommit
    /// For a script: running it, with words behind it, and where it comes from.
    case runScript, addWords, copyCommand
    case editScript(app: String)
    case showScript, scriptFolder, forgetRun
    /// These have a page of their own, with what it would weigh.
    case smaller, convert, join
    /// What was copied, as a new file in this folder.
    case paste(Pasted.Kind)
    /// New files from it. The original stays.
    case make(Make)
    case copyPath(CopyForm)
    case copyItem(isFolder: Bool)
    /// The words in a picture.
    case copyText
    case pin(Bool)
    case openOnGitHub, copyGitHubLink
    case copyBranch(String)
    case rename
    case moveTo, copyTo
    case trash
    /// On the shelf, or off it again.
    case shelve(Bool)
    /// The highlighted one of the shelf, by its name.
    case takeOff(String)
    case showShelf, clearShelf
    /// Everything on the shelf, into the folder shown or the one named.
    case shelfHere(isCopy: Bool, what: String, folder: String?)

    public var title: String {
        switch self {
        case .goIn: "Go in"
        case .open: "Open"
        case .front(_, let name, _): "Go to \(name)"
        case .openInFinder: "Open in Finder"
        case .showInFinder: "Show in Finder"
        case .openWith: "Open with"
        case .airDrop: "AirDrop"
        case .share: "Share"
        case .run(let command): command.title
        case .quickLook: "Quick Look"
        case .folderSize: "Folder size"
        case .space: "What takes up space"
        case .scripts: "Run a script"
        case .overview: "Project overview"
        case .history: "History"
        case .wholeHistory(let name): "History of all of \(name)"
        case .showFiles: "Show its files"
        case .copyMessage: "Copy what it says"
        case .openVersion: "Open this version"
        case .copyVersion: "Copy its text"
        case .saveVersion: "Save a copy to\u{2026}"
        case .openCommit: "Open the commit on GitHub"
        case .copyCommit: "Copy the commit's number"
        case .runScript: "Run"
        case .addWords: "Add words"
        case .copyCommand: "Copy the command"
        case .editScript(let app): "Open it in \(app)"
        case .showScript: "Show in Finder"
        case .scriptFolder: "Show its folder here"
        case .forgetRun: "Forget that it was run"
        case .smaller: "Make smaller"
        case .convert: "Convert to"
        case .join: "Join PDFs"
        case .make(let make): make.title(count: 1)
        case .paste(let kind): kind.title ?? "Paste"
        case .copyPath(.plain): "Copy path"
        case .copyPath(.quoted): "Copy path for the shell"
        case .copyPath(.fromProject): "Copy path from the project"
        case .copyItem(let isFolder): isFolder ? "Copy folder" : "Copy file"
        case .copyText: "Copy the text"
        case .pin(let on): on ? "Pin" : "Unpin"
        case .openOnGitHub: "Open on GitHub"
        case .copyGitHubLink: "Copy GitHub link"
        case .copyBranch: "Copy branch name"
        case .rename: "Rename"
        case .moveTo: "Move to"
        case .copyTo: "Copy to"
        case .trash: "Move to Trash"
        case .shelve(let on): on ? "Put on the shelf" : "Take off the shelf"
        case .takeOff(let name): "Take \(name) off the shelf"
        case .showShelf: "Show the shelf"
        case .clearShelf: "Clear the shelf"
        case .shelfHere(let isCopy, let what, let folder): "\(isCopy ? "Copy" : "Move") \(what) from the shelf \(folder.map { "to " + $0 } ?? "here")"
        }
    }

    /// What to do with it, what to make of it, what to take or change, and throwing it away. A line is drawn between them.
    public var group: Int {
        switch self {
        case .goIn, .open, .front, .openInFinder, .showInFinder, .openWith, .airDrop, .share, .run, .quickLook, .folderSize, .space, .openOnGitHub, .scripts, .overview, .history, .wholeHistory, .showFiles, .openVersion, .copyVersion, .saveVersion, .runScript, .addWords, .shelfHere: 0
        case .smaller, .convert, .join, .make, .paste: 1
        case .copyPath, .copyItem, .copyText, .copyGitHubLink, .copyBranch, .pin, .rename, .moveTo, .copyTo, .copyCommand, .editScript, .showScript, .scriptFolder, .openCommit, .copyMessage, .copyCommit, .shelve, .takeOff, .showShelf, .clearShelf: 2
        case .trash, .forgetRun: 3
        }
    }

    public func title(count: Int) -> String {
        switch self {
        case .open where count > 1: "Open \(count) items"
        case .rename where count > 1: "Rename \(count) items"
        case .copyPath where count > 1: "Copy paths"
        case .copyItem where count > 1: "Copy files"
        default: title
        }
    }

    /// `hasOverview` says that it is in a project, `canChange` is false for the folders macOS needs where they are, `git` is the project it is in, `isProject` says that it likely has something to run, and `hasHistory` that it was committed, and `copied` what could be pasted from here, and `shelved` whether it is on the shelf, or nil where it cannot go on it. What can be done with a row, in the order it is shown.
    public static func available(for row: LauncherRow, commands: [Command], isPinned: Bool, canChange: Bool, git: GitState? = nil, isProject: Bool = false, hasHistory: Bool = false, hasOverview: Bool = false, copied: Pasted.Kind? = nil, shelved: Bool? = nil) -> [ItemAction] {
        if !row.exists { return [] }
        if case .command(let command) = row.kind { return [.run(command)] }
        var list: [ItemAction] = row.kind == .thisFolder ? [.openInFinder] : row.isFolder ? [.goIn, .openInFinder] : [.open, .showInFinder]
        if hasHistory { list.append(.history) }
        if isProject { list.append(.scripts) }
        if hasOverview { list.append(.overview) }
        list += [.openWith, .airDrop, .share]
        list += commands.map(ItemAction.run)
        list += row.isFolder ? [.space, .folderSize] : [.quickLook]
        // What was made since the last commit cannot be there.
        let isOnGitHub = git?.github != nil && git?.mark(for: row.path, isFolder: row.isFolder) != .file(.new)
        if isOnGitHub { list.append(.openOnGitHub) }
        // Into the folder itself, or for a file into the one it is shown in.
        if let copied, copied.title != nil { list.append(.paste(copied)) }
        list += Make.actions(for: [row], canZip: row.isItem ? row.path != "/" : row.kind == .thisFolder && canChange)
        list += [.copyPath(.plain), .copyPath(.quoted), .copyPath(.fromProject), .copyItem(isFolder: row.isFolder)]
        if !row.isFolder, InsideKind.pictures.contains((row.name as NSString).pathExtension.lowercased()) { list.append(.copyText) }
        if isOnGitHub { list.append(.copyGitHubLink) }
        if let branch = git?.branch { list.append(.copyBranch(branch)) }
        if let shelved { list.append(.shelve(!shelved)) }
        list.append(.pin(!isPinned))
        if row.isItem { list += canChange ? [.rename, .moveTo, .copyTo, .trash] : [.copyTo] }
        return list
    }

    /// With a way to each project of the app in front, after the first two, which are about the item itself.
    public static func offering(_ front: FrontFound, in folder: String?, among actions: [ItemAction], title: (String) -> String) -> [ItemAction] {
        if actions.isEmpty { return actions }
        var all = actions
        all.insert(contentsOf: front.offered(in: folder).map { .front(path: $0.path, name: title($0.path), app: front.app) }, at: min(2, actions.count))
        return all
    }

    /// For something a project can run. `editor` is the app that would show it.
    public static func available(forScriptIn editor: String?, wasRun: Bool) -> [ItemAction] {
        [.runScript, .addWords, .copyCommand] + (editor.map { [.editScript(app: $0)] } ?? []) + [.showScript, .scriptFolder] + (wasRun ? [.forgetRun] : [])
    }

    /// For a commit. `project` is the name of the whole project, where only a part of it is listed.
    public static func available(forCommit isPushed: Bool, in project: String? = nil) -> [ItemAction] {
        [.showFiles] + (project.map { [.wholeHistory($0)] } ?? []) + [.copyMessage] + (isPushed ? [.openCommit] : []) + [.copyCommit]
    }

    /// For an old version of a file.
    public static func available(for version: GitVersion, isText: Bool, isPushed: Bool, in project: String? = nil) -> [ItemAction] {
        let copy: [ItemAction] = version.content == nil ? [] : [.openVersion] + (isText ? [.copyVersion] : []) + [.saveVersion]
        return copy + (project.map { [.wholeHistory($0)] } ?? []) + (isPushed ? [.openCommit] : []) + [.copyCommit]
    }

    /// Only what makes sense for all of them at once. Warp and command lines take one folder.
    public static func available(forSeveral rows: [LauncherRow], commands: [Command], canChange: Bool, shelved: Bool? = nil) -> [ItemAction] {
        let apps = commands.filter { if case .app = $0.target { true } else { false } }
        return [.open, .showInFinder, .airDrop, .share] + apps.map(ItemAction.run) + Make.actions(for: rows, canZip: true) + [.copyPath(.plain), .copyItem(isFolder: false)] + (shelved.map { [ItemAction.shelve(!$0)] } ?? []) + (canChange ? [.rename, .moveTo, .copyTo, .trash] : [.copyTo])
    }

    /// Keeps the order; every typed word must be in the title.
    public static func matches(_ title: String, _ typed: String) -> Bool {
        let query = Query(typed)
        return query.isEmpty || query.match(title) != nil
    }
}
