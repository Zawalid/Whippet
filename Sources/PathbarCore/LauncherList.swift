import FileIndex
import Foundation

public struct LauncherRow: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case item
        /// The folder being browsed: Return opens it in Finder.
        case thisFolder
        case command(Command)
        /// Writes `name` in the field, to be changed before anything is made.
        case newKind(NewFile.Template?, name: String)
        /// Makes the file at `path`.
        case create(NewFile.Template?)
    }

    public var kind: Kind
    public var path: String
    public var name: String
    public var isFolder: Bool
    private var note: String
    private var size: Int64?

    /// A folder can hold thousands of files, so a size is only written out for the rows that are drawn.
    public var detail: String { size?.formatted(.byteCount(style: .file, spellsOutZero: false)) ?? note }

    public init(kind: Kind = .item, path: String, name: String, isFolder: Bool, detail: String = "", size: Int64? = nil) {
        (self.kind, self.path, self.name, self.isFolder, note, self.size) = (kind, path, name, isFolder, detail, size)
    }

    /// False for a file that would still have to be made, which nothing else can act on.
    public var exists: Bool {
        switch kind {
        case .item, .thisFolder, .command: true
        case .newKind, .create: false
        }
    }

    public var id: String {
        switch kind {
        case .item: path
        case .thisFolder: "this:" + path
        case .command(let command): "command:" + command.word
        case .newKind(let template, let name): "kind:" + (template?.path ?? name)
        case .create(let template): "create:" + (template?.path ?? "")
        }
    }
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
    }

    public var sections: [Section] = []
    /// The row highlighted first.
    public var initial = 0
    /// A quiet last line, or what is said when there are no rows.
    public var note: String?

    public init() {}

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

    public func start(pinned: [Usage.Place], recent: [Usage.Place]) -> LauncherList {
        var list = LauncherList()
        list.sections = [LauncherList.Section("Pinned", pinned.map(row)), LauncherList.Section("Recent", recent.map(row))].filter { !$0.rows.isEmpty }
        if list.sections.isEmpty { list.note = "Type to find a file or folder." }
        return list
    }

    /// `searched` is whether search looks below this folder.
    public func browse(_ contents: FolderContents, reveal: String?, searched: Bool) -> LauncherList {
        var list = LauncherList()
        let this = LauncherRow(kind: .thisFolder, path: contents.path, name: title(contents.path), isFolder: true, detail: "This folder")
        // A hidden item stays out, unless it is the one just left.
        let items = rows(contents) { !$0.isHidden || contents.path.appending("/" + $0.name) == reveal }
        list.sections = [LauncherList.Section("", [this], counted: false), LauncherList.Section("In \(title(contents.path))", items)].filter { !$0.rows.isEmpty }
        list.initial = reveal.flatMap { reveal in items.firstIndex { same($0.path, reveal) } }.map { $0 + 1 } ?? min(1, items.count)
        list.note = items.isEmpty ? "This folder is empty." : searched ? unsearched(in: contents) : nil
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
        if !items.isEmpty { list.sections.append(LauncherList.Section("In \(title(contents.path))", items)) }
        if list.sections.isEmpty { list.note = "Nothing in \(title(contents.path)) starts with \u{201C}\(name)\u{201D}." }
        return list
    }

    public func search(
        _ query: String, in folder: String?, contents: FolderContents?, results: SearchResults, command: Command?, searched: Bool,
        new offer: NewFile.Offer? = nil
    ) -> LauncherList {
        var list = LauncherList()
        let made = offer.flatMap { offer in contents.map { newFile(offer, in: $0) } }
        if let command, let folder {
            list.sections.append(LauncherList.Section(
                "Command", [LauncherRow(kind: .command(command), path: folder, name: command.title, isFolder: true, detail: PathForms.display(folder, home: home))],
                counted: false))
        }
        var sizes: [String: Int64] = [:]
        if !results.here.isEmpty { for item in contents?.items ?? [] { sizes[item.name] = item.size } }
        for (group, hits) in results.groups {
            let rows = hits.filter { hit in made?.rows.contains { $0.exists && $0.path == hit.path } != true }.map { hit in
                let near = group == .here
                return LauncherRow(
                    path: hit.path, name: hit.name, isFolder: hit.isFolder,
                    detail: near ? "" : detail(hit.path), size: near && !hit.isFolder ? sizes[hit.name] : nil)
            }
            let title = switch group {
            case .here: "In \(folder.map(self.title) ?? "Home")"
            case .deeper: "Deeper in \(folder.map(self.title) ?? "Home")"
            case .elsewhere: folder == nil ? "Results" : "Everywhere else"
            }
            if !rows.isEmpty { list.sections.append(LauncherList.Section(title, rows, limit: Self.limit)) }
        }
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
        if let folder, !searched {
            list.note = "Folders inside \(title(folder)) are not searched."
        }
        if list.sections.isEmpty {
            let reason = offer != nil && folder == nil ? "Go into a folder first to make a file there." : list.note ?? contents.flatMap(unsearched) ?? "Build folders such as node_modules are not searched."
            list.note = "Nothing named \u{201C}\(query)\u{201D}.\n" + reason
        }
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

    private func rows(_ contents: FolderContents, where include: (FolderContents.Item) -> Bool) -> [LauncherRow] {
        let base = contents.path == "/" ? "/" : contents.path + "/"
        return contents.items.filter(include).map {
            LauncherRow(path: base + $0.name, name: $0.name, isFolder: $0.isFolder, size: $0.size)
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
