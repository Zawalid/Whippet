import FileIndex
import Foundation
import PathbarCore

/// Everything needed to work out the next list away from the main thread.
struct ListJob: Sendable {
    struct Outcome: Sendable {
        var list = LauncherList()
        /// The folder's contents, kept for the next key press.
        var contents: FolderContents?
        var help: Help?
        /// The folder does not exist.
        var isMissing = false
    }

    enum Help { case fullDiskAccess, settings }

    var nav: Navigator
    var builder: ListBuilder
    var index: FileIndex
    var usage: UsageSignal
    var commands: [Command]
    var templatesFolder: String
    var chosen: NewFile.Template?
    var known: FolderContents?
    var hasFullDiskAccess: Bool
    var status: IndexStatus
    var isErased: Bool
    /// The folder shows what changed last first.
    var isNewest: Bool
    /// The person is choosing where to put something.
    var onlyFolders: Bool
    /// Chosen in the All types menu.
    var kind: KindFilter?

    func run() -> Outcome {
        var outcome = Outcome(contents: known)
        var problem: String?
        if let folder = nav.listed, known == nil {
            if !hasFullDiskAccess, ProtectedPlaces.asksPermission(folder, home: nav.home) {
                outcome.help = .fullDiskAccess
                problem = "Pathbar needs Full Disk Access to read this folder."
            } else {
                do {
                    outcome.contents = try FolderContents.read(folder)
                } catch {
                    outcome.isMissing = error == .missing
                    problem = switch error {
                    case .missing: "\(PathForms.display(folder, home: nav.home)) is not there."
                    case .notAllowed: "macOS does not let Pathbar read this folder."
                    case .unreadable: "This folder cannot be read."
                    }
                }
            }
        }
        let query = nav.query
        if !query.isEmpty || kind != nil && !nav.isPath {
            search(query, &outcome)
        } else if var contents = outcome.contents {
            if onlyFolders { contents = FolderContents(path: contents.path, items: contents.items.filter(\.isFolder)) }
            outcome.list = nav.typedPath.map { builder.typedPath(contents, name: $0.name) }
                ?? builder.browse(contents, reveal: nav.reveal, searched: index.searches(contents.path) || !isReady, newest: isNewest ? .now : nil)
            // Looking into a folder to put something there: Return puts it in this one.
            if onlyFolders, nav.reveal == nil, outcome.list.this != nil { outcome.list.initial = LauncherList.folderItself }
        }
        if let problem, outcome.list.rows.isEmpty { outcome.list.note = problem }
        return outcome
    }

    private var isReady: Bool { if case .ready = status { true } else { false } }

    private func search(_ query: String, _ outcome: inout Outcome) {
        let folder = outcome.contents?.path ?? nav.folder
        let command = nav.allowsCommands && !onlyFolders ? commands.first { $0.word.caseInsensitiveCompare(query) == .orderedSame } : nil
        // `./today` is only a name, as `./warp` is.
        let typed = nav.asksForFile && !onlyFolders ? TypedSearch(query) : nil
        func find(_ words: String, _ filter: SearchFilter?) -> SearchResults {
            index.search(Query(words), in: folder, contents: outcome.contents, limit: ListBuilder.limit, usage: usage, filter: filter, newestFirst: isNewest)
        }
        // A file to make is not looked for.
        let kind = nav.asksForFile && NewFile.request(query) != nil ? nil : kind
        let results = find(typed?.words ?? query, onlyFolders ? SearchFilter(isFolder: true) : kind?.filter(with: typed?.filter) ?? typed?.filter)
        let plain = typed?.filter == nil ? nil : find(query, nil)
        // The Templates folder is only read once `new` was typed.
        let asksForFile = nav.asksForFile && !onlyFolders && NewFile.request(query) != nil
        outcome.list = builder.search(
            query, in: folder, contents: outcome.contents, results: results, command: command,
            searched: folder.map(index.searches) ?? true || !isReady,
            new: asksForFile ? NewFile.Offer(query, templates: NewFile.templates(in: templatesFolder), chosen: chosen) : nil, plain: plain, dated: isNewest || kind != nil && query.isEmpty, kind: kind)
        func say(_ reason: String, _ help: Help) {
            if outcome.list.rows.isEmpty {
                outcome.help = help
                outcome.list.note = (query.isEmpty ? "Nothing found" : "Nothing named \u{201C}\(query)\u{201D}") + " where Pathbar can look.\n" + reason
            } else {
                outcome.list.note = reason
            }
        }
        if isErased { return say("The list of your files was deleted. Read it again in Settings.", .settings) }
        if !hasFullDiskAccess { say("Without Full Disk Access, Desktop, Documents, Downloads and cloud folders are left out.", .fullDiskAccess) }
        switch status {
        case .ready: break
        case .reading(let count):
            let reading = "Still reading your files, \(count.formatted()) so far."
            outcome.list.note = outcome.list.rows.isEmpty ? (outcome.list.note.map { $0 + "\n" } ?? "") + reading : reading
        case .failed: outcome.list.note = "Pathbar could not read your home folder."
        }
    }
}
