import FileIndex
import Foundation

public struct LauncherRow: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case item
        /// The folder being browsed, which is not in the list: Return opens it in Finder.
        case thisFolder
        case command(Command)
        /// Writes `name` in the field, to be changed before anything is made.
        case newKind(NewFile.Template?, name: String)
        /// Makes the file at `path`.
        case create(NewFile.Template?)
        /// A file that says inside what was looked for.
        case inside(InsideHit)
        /// Goes on to all of those.
        case allInside
        /// Something a project can run.
        case script(ScriptRow)
        /// What can be written behind the script that is being run.
        case words(WordsRow)
        /// A file as it was once.
        case version(VersionRow)
        /// What was done to a folder or project at once.
        case commit(CommitRow)
        /// On the shelf, but not to be had now, and why.
        case lost(String)
    }

    public var kind: Kind
    public var path: String
    public var name: String
    public var isFolder: Bool
    /// Where it is, when that has to be said.
    public var detail: String
    /// Shown at the end of the row where dates matter.
    public var date: Date?
    /// The room it takes, where that is what is listed.
    public var space: SpaceFacts?
    /// Listed on the shelf, with a sign at its end that takes it off.
    public var takesOff = false

    public init(kind: Kind = .item, path: String, name: String, isFolder: Bool, detail: String = "", date: Date? = nil, space: SpaceFacts? = nil) {
        (self.kind, self.path, self.name, self.isFolder, self.detail, self.date, self.space) = (kind, path, name, isFolder, detail, date, space)
    }

    /// With a second line below the name.
    public var isTall: Bool { hit != nil || space?.place != nil || script?.place != nil || words != nil || version != nil || commit != nil }

    /// False for a file that would still have to be made, which nothing else can act on.
    public var exists: Bool {
        switch kind {
        case .item, .thisFolder, .command, .inside: true
        case .newKind, .create, .allInside, .script, .words, .version, .commit, .lost: false
        }
    }

    /// A file or folder of its own, found by its name or by what it says.
    public var isItem: Bool {
        switch kind {
        case .item, .inside: true
        default: false
        }
    }

    public var isLost: Bool { if case .lost = kind { true } else { false } }
    public var hit: InsideHit? { if case .inside(let hit) = kind { hit } else { nil } }
    public var script: ScriptRow? { if case .script(let script) = kind { script } else { nil } }
    public var version: VersionRow? { if case .version(let version) = kind { version } else { nil } }
    public var commit: CommitRow? { if case .commit(let commit) = kind { commit } else { nil } }
    public var words: WordsRow? { if case .words(let words) = kind { words } else { nil } }

    public var id: String {
        switch kind {
        case .item, .lost: path
        case .thisFolder: "this:" + path
        case .command(let command): "command:" + command.word
        case .newKind(let template, let name): "kind:" + (template?.path ?? name)
        case .create(let template): "create:" + (template?.path ?? "")
        case .inside: "inside:" + path
        case .allInside: "all inside"
        // The same one is also among those that were run before.
        case .script(let row): "script:\(row.isAgain ? "again:" : "")\(row.script.key.kind.rawValue):\(path):\(name)"
        case .words(let words): "words:\(words.words):\(words.note)"
        case .version(let row): row.file.map { Self.id(ofFile: $0, in: row.version?.hash) } ?? "version:" + (row.version?.hash ?? "")
        case .commit(let row): "commit:" + (row.step?.hash ?? "")
        }
    }
}

extension LauncherRow {
    /// Of a file as it is listed in a commit.
    public static func id(ofFile path: String, in hash: String?) -> String { "version:" + (hash ?? "") + ":" + path }
}

/// Everything the panel lists at one moment.
public struct LauncherList: Equatable, Sendable {
    public struct Section: Equatable, Sendable {
        public var title: String
        public var count: String
        public var rows: [LauncherRow]

        init(_ title: String, _ rows: [LauncherRow], counted: Bool = true, limit: Int = .max) {
            (self.title, self.rows) = (title, rows)
            count = !counted ? "" : rows.count >= limit ? "\(rows.count)+ items" : rows.count == 1 ? "1 item" : "\(rows.count) items"
        }

        func without(_ paths: Set<String>, limit: Int) -> Section {
            let kept = rows.filter { !paths.contains($0.path) }
            return kept.count == rows.count ? self : Section(title, kept, limit: limit)
        }
    }

    /// In place of a row's number: the folder shown is highlighted, not something in it.
    public static let folderItself = -1

    public var sections: [Section] = []
    /// The folder shown, to act on. Nil in searches.
    public var this: LauncherRow?
    /// The row highlighted first.
    public var initial = 0
    /// A quiet last line.
    public var note: String?
    /// Shown when there are no rows.
    public var empty: EmptyScreen?
    /// It says what takes up space, this way.
    public var view: SpaceView?
    /// What all of it comes to.
    public var foot: Foot?

    public init() {}

    /// Shows a new name at once, before the folder or the index is read again.
    public mutating func rename(_ path: String, to new: String) {
        for section in sections.indices {
            for row in sections[section].rows.indices where sections[section].rows[row].path == path && sections[section].rows[row].isItem {
                (sections[section].rows[row].path, sections[section].rows[row].name) = (new, (new as NSString).lastPathComponent)
                if var hit = sections[section].rows[row].hit {
                    hit.path = new
                    sections[section].rows[row].kind = .inside(hit)
                }
            }
        }
    }

    /// The same for many at once: `now` says where each item is. What is inside a renamed folder moves along.
    public mutating func rename(_ now: (String) -> String) {
        for section in sections.indices {
            for row in sections[section].rows.indices where sections[section].rows[row].isItem {
                let new = now(sections[section].rows[row].path)
                guard new != sections[section].rows[row].path else { continue }
                (sections[section].rows[row].path, sections[section].rows[row].name) = (new, (new as NSString).lastPathComponent)
                if var hit = sections[section].rows[row].hit {
                    hit.path = new
                    sections[section].rows[row].kind = .inside(hit)
                }
            }
        }
    }

    public mutating func remove(_ paths: Set<String>) {
        sections = sections.map { $0.without(paths, limit: ListBuilder.limit) }.filter { !$0.rows.isEmpty }
    }

    public var rows: [LauncherRow] { sections.flatMap(\.rows) }
}

/// Builds the list for each situation. Pure, so all of it can be tested.
public struct ListBuilder: Sendable {
    public static let limit = 50
    public let home: String
    public let rules: IndexRules

    public init(home: String, rules: IndexRules) {
        (self.home, self.rules) = (home, rules)
    }

    public func start(pinned: [Usage.Place], recent: [Usage.Place], arrived: [LauncherRow] = [], front: FrontFound? = nil, now: Date = .now) -> LauncherList {
        var list = LauncherList()
        // What is offered at the top is not listed again below.
        let offered = front?.projects.map(\.path) ?? []
        let (pinned, recent, arrived) = (pinned.filter { !offered.contains($0.path) }, recent.filter { !offered.contains($0.path) }, arrived.filter { !offered.contains($0.path) })
        let new = Set(arrived.map(\.path))
        list.sections = [
            LauncherList.Section("Open in \(front?.app ?? "")", offered.map { row(Usage.Place(path: $0, isFolder: true)) }, counted: false),
            LauncherList.Section("Pinned", pinned.map { LauncherRow(path: $0.path, name: title($0.path), isFolder: $0.isFolder) }),
            LauncherList.Section("Just arrived", arrived.map { row in
                LauncherRow(path: row.path, name: row.name, isFolder: row.isFolder, detail: row.date.map { DateGroups.ago($0, now: now) } ?? "")
            }, counted: false),
            LauncherList.Section("Recent", recent.filter { !new.contains($0.path) }.map(row)),
        ].filter { !$0.rows.isEmpty }
        if list.sections.isEmpty { list.empty = nothingYet() }
        return list
    }

    /// Where something can be moved to, before anything is typed.
    public func folders(_ places: [Usage.Place]) -> LauncherList {
        var list = LauncherList()
        list.sections = [LauncherList.Section("Folders", places.map(row))].filter { !$0.rows.isEmpty }
        if list.sections.isEmpty { list.empty = nothingYet(putting: Putting(name: "", isCopy: false)) }
        return list
    }

    /// `searched` is whether search looks below this folder. With `newest`, which is now, the last changed come first.
    public func browse(_ contents: FolderContents, reveal: String?, searched: Bool, newest: Date? = nil, calendar: Calendar = .current) -> LauncherList {
        var list = LauncherList()
        list.this = LauncherRow(kind: .thisFolder, path: contents.path, name: title(contents.path), isFolder: true)
        // A hidden item stays out, unless it is the one just left.
        var items = rows(contents, dated: newest != nil) { !$0.isHidden || contents.path.appending("/" + $0.name) == reveal }
        // The sort keeps the order by name for equal dates.
        if newest != nil { items = items.enumerated().sorted { ($0.element.date ?? .distantPast, $1.offset) > ($1.element.date ?? .distantPast, $0.offset) }.map(\.element) }
        let groups = newest.map { DateGroups.sections(items, now: $0, calendar: calendar) } ?? [LauncherList.Section("", items)]
        list.sections = groups.filter { !$0.rows.isEmpty }
        list.initial = items.isEmpty ? LauncherList.folderItself : reveal.flatMap { reveal in items.firstIndex { same($0.path, reveal) } } ?? 0
        if items.isEmpty { list.empty = emptyFolder(contents) } else if searched { list.note = unsearched(in: contents) }
        return list
    }

    /// `name` is the start of the name being typed; empty after a slash.
    public func typedPath(_ contents: FolderContents, name: String) -> LauncherList {
        var list = LauncherList()
        let wanted = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        func folded(_ name: String) -> String { name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        var items = rows(contents) { (wanted.hasPrefix(".") || !$0.isHidden) && (wanted.isEmpty || folded($0.name).hasPrefix(wanted)) }
        if let exact = items.firstIndex(where: { $0.name == name }) ?? items.firstIndex(where: { folded($0.name) == wanted }) {
            items.insert(items.remove(at: exact), at: 0)
        }
        if name.isEmpty {
            // Return goes to the path as typed, not to the first thing in it.
            let here = LauncherRow(path: contents.path, name: title(contents.path), isFolder: true, detail: detail(contents.path))
            list.sections = [LauncherList.Section("", [here], counted: false)]
        }
        if !items.isEmpty { list.sections.append(LauncherList.Section("", items)) }
        if list.sections.isEmpty { list.empty = noneStarting(with: name, in: contents.path) }
        return list
    }

    public func search(
        _ query: String, in folder: String?, contents: FolderContents?, results: SearchResults, command: Command?, searched: Bool,
        new offer: NewFile.Offer? = nil, plain: SearchResults? = nil, dated: Bool = false
    ) -> LauncherList {
        var list = LauncherList()
        let made = offer.flatMap { offer in contents.map { newFile(offer, in: $0) } }
        if let command, let folder {
            list.sections.append(LauncherList.Section(
                "Command", [LauncherRow(kind: .command(command), path: folder, name: command.title, isFolder: true, detail: PathForms.display(folder, home: home))],
                counted: false))
        }
        // Dates are said where they were asked for.
        let showsDates = dated || plain != nil
        for (group, hits) in results.groups {
            let rows = hits.filter { hit in made?.rows.contains { $0.exists && $0.path == hit.path } != true }.map { hit in
                LauncherRow(path: hit.path, name: hit.name, isFolder: hit.isFolder, detail: group == .here ? "" : detail(hit.path), date: showsDates ? hit.date : nil)
            }
            let title = switch group {
            case .here: "In \(folder.map(self.title) ?? "Home")"
            case .deeper: "Deeper in \(folder.map(self.title) ?? "Home")"
            case .elsewhere: folder == nil ? "Results" : "Everywhere else"
            }
            if !rows.isEmpty { list.sections.append(LauncherList.Section(title, rows, limit: Self.limit)) }
        }
        if let plain { add(plain, for: query, to: &list) }
        if let made, let offer {
            // Something really named like this is more likely wanted, and a name without an ending may be any search.
            func plain(_ name: String) -> String {
                let folded = name.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
                return String(folded.map { $0 == "-" || $0 == "_" ? " " : $0 })
            }
            let wanted = plain(query)
            let isNamed = results.groups.contains { $0.hits.contains { plain($0.name) == wanted } }
            let isFirst = if case .kinds(.some) = offer.request { false } else { !isNamed }
            list.sections.insert(made, at: isFirst ? 0 : list.sections.count)
        }
        if folder != nil, !searched { list.note = unsearchedReason(in: folder, contents: contents, searched: searched) }
        return list
    }

    /// Names that really contain what was taken for a filter.
    private func add(_ plain: SearchResults, for query: String, to list: inout LauncherList) {
        func row(_ hit: Hit) -> LauncherRow { LauncherRow(path: hit.path, name: hit.name, isFolder: hit.isFolder, detail: detail(hit.path)) }
        let hits = plain.groups.flatMap(\.hits)
        let title = "Named \u{201C}\(query)\u{201D}"
        // A file called just like that, such as .env, is what is wanted.
        let exact = query.hasPrefix(".") ? hits.filter { $0.kind == .exact && $0.name.hasPrefix(".") } : []
        if !exact.isEmpty {
            let first = Set(exact.map(\.path))
            for index in list.sections.indices { list.sections[index] = list.sections[index].without(first, limit: Self.limit) }
            list.sections.removeAll(where: \.rows.isEmpty)
            return list.sections.insert(LauncherList.Section(title, exact.map(row)), at: 0)
        }
        let known = Set(list.rows.map(\.path))
        let others = hits.filter { !known.contains($0.path) }
        if !others.isEmpty { list.sections.append(LauncherList.Section(title, others.map(row), limit: Self.limit)) }
    }

    // MARK: Git

    /// Every project with work that is not finished, before what is really named `git`. Nil while they are being looked at.
    public func unfinished(_ projects: [GitProject]?, before list: LauncherList) -> LauncherList {
        var list = list
        guard let projects else {
            list = LauncherList()
            list.empty = EmptyScreen("Looking at your projects", "Every one with work that is not committed or pushed will be here.")
            return list
        }
        let sorted = projects.filter(\.isUnfinished).sorted { ($1.touched, $0.state.root) < ($0.touched, $1.state.root) }
        let names = Dictionary(grouping: sorted) { title($0.state.root) }
        func rows(_ projects: [GitProject]) -> [LauncherRow] {
            projects.map { project in
                let (root, name) = (project.state.root, title(project.state.root))
                // Where it is, when another has the same name.
                return LauncherRow(path: root, name: name, isFolder: true, detail: names[name, default: []].count > 1 ? detail(root) : "")
            }
        }
        let sections = [
            LauncherList.Section("Not committed", rows(sorted.filter { !$0.state.changes.isEmpty })),
            LauncherList.Section("Not pushed", rows(sorted.filter(\.state.changes.isEmpty))),
        ].filter { !$0.rows.isEmpty }
        guard !sections.isEmpty else {
            let title = projects.isEmpty ? "No projects with Git" : "Nothing left to commit or push"
            let text = projects.isEmpty ? "None of your folders has one." : projects.count == 1 ? "Your one project is up to date." : "All \(projects.count) projects are up to date."
            if list.rows.isEmpty { list.empty = EmptyScreen(title, text) } else { list.note = [title + ". " + text, list.note].compactMap(\.self).joined(separator: " ") }
            return list
        }
        let shown = Set(sorted.map(\.state.root))
        list.sections = list.sections.map { $0.without(shown, limit: Self.limit) }.filter { !$0.rows.isEmpty }
        // A command of this name was typed too.
        let place = list.sections.first?.rows.contains { if case .command = $0.kind { true } else { false } } == true ? 1 : 0
        list.sections.insert(contentsOf: sections, at: place)
        list.empty = nil
        return list
    }

    // MARK: Parts

    /// Names what is in plain sight here but left out of searches.
    func unsearched(in contents: FolderContents) -> String? {
        let names = contents.items.filter { $0.isFolder && !$0.isHidden && !rules.searches($0.name, in: contents.path) }.map(\.name)
        switch names.count {
        case 0: return nil
        case 1: return "\(names[0]) is not searched."
        case 2, 3: return names.dropLast().joined(separator: ", ") + " and \(names.last!) are not searched."
        default: return names.prefix(2).joined(separator: ", ") + " and \(names.count - 2) more folders are not searched."
        }
    }

    private func rows(_ contents: FolderContents, dated: Bool = false, where include: (FolderContents.Item) -> Bool) -> [LauncherRow] {
        let base = contents.path == "/" ? "/" : contents.path + "/"
        return contents.items.filter(include).map {
            LauncherRow(path: base + $0.name, name: $0.name, isFolder: $0.isFolder, date: dated ? $0.changed : nil)
        }
    }

    private func row(_ place: Usage.Place) -> LauncherRow {
        LauncherRow(path: place.path, name: title(place.path), isFolder: place.isFolder, detail: place.path == home ? "~" : detail(place.path))
    }

    public func title(_ path: String) -> String {
        path == home ? "Home" : path == "/" ? "Macintosh HD" : (path as NSString).lastPathComponent
    }

    /// The folder an item is in.
    private func detail(_ path: String) -> String {
        path == home ? "~" : PathForms.display(PathForms.parent(path) ?? "/", home: home)
    }

    private func same(_ a: String, _ b: String) -> Bool { a == b || a.compare(b, options: .caseInsensitive) == .orderedSame }
}
