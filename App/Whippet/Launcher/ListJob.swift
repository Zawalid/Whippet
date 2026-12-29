import FileIndex
import Foundation
import WhippetCore

/// Everything needed to work out the next list away from the main thread.
struct ListJob: Sendable {
    struct Outcome: Sendable {
        var list = LauncherList()
        /// The folder's contents, kept for the next key press.
        var contents: FolderContents?
        /// What was really searched for: the typed keys on another keyboard.
        var reading: String?
    }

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
    /// Chosen in the All types menu.
    var kind: KindFilter?

    /// Every project, where the word `git` was typed.
    var projects: [GitProject]?
    var listsProjects = false

    /// What Return would put in a folder, while one is being chosen.
    var putting: Putting?
    /// The folder is listed by the room things take.
    var space: SpaceJob?
    /// To read what was typed with the wrong one.
    var keyboards: [Keyboard]
    /// Set once another key was pressed. Nobody waits for the answer then.
    var outdated = Flag()

    private var isOutdated: Bool { outdated.withLock { $0 } }

    private var onlyFolders: Bool { putting != nil }

    func run() -> Outcome {
        var outcome = Outcome(contents: known)
        var problem: EmptyScreen?
        if let folder = nav.listed, known == nil {
            if !hasFullDiskAccess, ProtectedPlaces.asksPermission(folder, home: nav.home) {
                problem = builder.closed(folder)
            } else {
                do {
                    outcome.contents = try FolderContents.read(folder)
                } catch {
                    problem = switch error {
                    case .missing: builder.gone(folder, isTyped: nav.isPath, nearest: nearest(to: folder))
                    case .notAllowed: builder.unreadable(folder, isForbidden: true)
                    case .unreadable: builder.unreadable(folder, isForbidden: false)
                    }
                }
            }
        }
        let query = nav.query
        if !query.isEmpty || kind != nil && !nav.isPath {
            search(query, &outcome)
            if listsProjects { outcome.list = builder.unfinished(projects, before: outcome.list) }
        } else if let all = outcome.contents {
            if let space {
                outcome.list = space.list(all, builder, reveal: nav.reveal)
                if all.items.isEmpty { outcome.list.empty = builder.emptyFolder(all, made: ItemFacts.read(all.path)?.created) }
                return outcome
            }
            let contents = onlyFolders ? FolderContents(path: all.path, items: all.items.filter(\.isFolder)) : all
            outcome.list = nav.typedPath.map { builder.typedPath(contents, name: $0.name) }
                ?? builder.browse(contents, reveal: nav.reveal, searched: index.searches(contents.path) || !isReady, newest: isNewest ? .now : nil)
            // Looking into a folder to put something there: Return puts it in this one.
            if onlyFolders, nav.reveal == nil, outcome.list.this != nil { outcome.list.initial = LauncherList.folderItself }
            if outcome.list.rows.isEmpty, !nav.isPath {
                outcome.list.empty = putting.map { builder.noFolders(in: all, putting: $0) } ?? builder.emptyFolder(all, made: ItemFacts.read(all.path)?.created)
            }
        }
        if let problem, outcome.list.rows.isEmpty { outcome.list.empty = problem }
        if onlyFolders, let empty = outcome.list.empty { outcome.list.empty = builder.whileMoving(empty, in: nav.listed) }
        return outcome
    }

    private var isReady: Bool { if case .ready = status { true } else { false } }

    /// The closest folder above that is still there. None when a whole drive is gone.
    private func nearest(to folder: String) -> String? {
        var path = folder
        while let parent = PathForms.parent(path), parent != "/Volumes", !parent.isEmpty {
            if isFolder(parent) { return parent }
            path = parent
        }
        return nil
    }

    private func find(_ words: String, _ filter: SearchFilter?, in contents: FolderContents?) -> SearchResults {
        index.search(Query(words), in: contents?.path ?? nav.folder, contents: contents, limit: ListBuilder.limit, usage: usage, filter: filter, newestFirst: isNewest)
    }

    /// Everything named like this, with the filters that were typed and the kind that was chosen.
    private func find(_ query: String, of kind: KindFilter?, in contents: FolderContents?) -> SearchResults {
        // `./today` is only a name, as `./warp` is.
        let typed = nav.asksForFile && !onlyFolders ? TypedSearch(query) : nil
        return find(typed?.words ?? query, onlyFolders ? SearchFilter(isFolder: true) : kind?.filter(with: typed?.filter) ?? typed?.filter, in: contents)
    }

    /// `makesFiles` is off for text that was not really typed.
    private func list(_ query: String, in contents: FolderContents?, makesFiles: Bool) -> LauncherList {
        let folder = contents?.path ?? nav.folder
        let command = nav.allowsCommands && !onlyFolders ? commands.first { $0.word.caseInsensitiveCompare(query) == .orderedSame } : nil
        let isFiltered = nav.asksForFile && !onlyFolders && TypedSearch(query).filter != nil
        // The Templates folder is only read once `new` was typed.
        let asksForFile = makesFiles && nav.asksForFile && !onlyFolders && NewFile.request(query) != nil
        return builder.search(
            query, in: folder, contents: contents, results: find(query, of: kind, in: contents), command: command,
            searched: folder.map(index.searches) ?? true || !isReady,
            new: asksForFile ? NewFile.Offer(query, templates: NewFile.templates(in: templatesFolder), chosen: chosen) : nil,
            plain: isFiltered ? find(query, kind?.filter(with: nil), in: contents) : nil, dated: isNewest || kind != nil && query.isEmpty)
    }

    private func search(_ query: String, _ outcome: inout Outcome) {
        let contents = outcome.contents
        outcome.list = list(query, in: contents, makesFiles: true)
        var others = 0
        if outcome.list.rows.isEmpty, !isErased, kind != nil, !query.isEmpty, !isOutdated { others = count(query, of: nil, in: contents) }
        // With others of this name, the kind is what is in the way.
        if outcome.list.rows.isEmpty, !isErased, others == 0 {
            for reading in Keyboard.readings(of: query, on: keyboards) {
                if isOutdated { return }
                var other = list(reading.text, in: contents, makesFiles: false)
                guard !other.sections.isEmpty else { continue }
                other.sections[0].title = "Same keys in \(reading.language): \(reading.text)"
                (outcome.list, outcome.reading) = (other, reading.text)
                break
            }
        }
        if outcome.list.rows.isEmpty { return outcome.list.empty = builder.nothingFound(miss(query, contents, others: others)) }
        if isErased { return outcome.list.note = "The list of your files was deleted. Read it again in Settings." }
        if !hasFullDiskAccess { outcome.list.note = "Without Full Disk Access, Desktop, Documents, Downloads and cloud folders are left out." }
        switch status {
        case .ready: break
        case .reading(let count): outcome.list.note = "Still reading your files, \(count.formatted()) so far."
        case .failed: outcome.list.note = "Whippet could not read your home folder."
        }
    }

    private func count(_ query: String, of kind: KindFilter?, in contents: FolderContents?) -> Int {
        find(query, of: kind, in: contents).groups.reduce(0) { $0 + $1.hits.count }
    }

    private func miss(_ query: String, _ contents: FolderContents?, others: Int) -> Miss {
        let folder = contents?.path ?? nav.folder
        var miss = Miss(query: query)
        (miss.kind, miss.others, miss.putting, miss.hasFullDiskAccess) = (kind, others, putting, hasFullDiskAccess)
        miss.index = switch status {
        case _ where isErased: .erased
        case .ready: .ready
        case .reading(let count): .reading(count)
        case .failed: .failed
        }
        guard miss.index != .erased, miss.index != .failed else { return miss }
        // Nothing is offered then but the kinds.
        if miss.others > 0 || query.isEmpty { return miss }
        for fewer in Miss.fewer(than: query) where !isOutdated {
            let found = count(fewer, of: kind, in: contents)
            if found > 0 {
                miss.fewer = (fewer, found)
                break
            }
        }
        let wantsFile = nav.asksForFile && !onlyFolders && nav.folder == nil && NewFile.request(query) != nil
        miss.reason = wantsFile ? "Go into a folder first to make a file there."
            : builder.unsearchedReason(in: folder, contents: contents, searched: folder.map(index.searches) ?? true || !isReady)
        return miss
    }
}
