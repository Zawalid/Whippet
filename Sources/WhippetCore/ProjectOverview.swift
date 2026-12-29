import FileIndex
import Foundation

/// What the pane beside the list says of a project: the files changed last, what it can run and its latest commits.
public struct ProjectOverview: Equatable, Sendable {
    public struct File: Equatable, Sendable {
        public var path: String
        public var name: String
        /// Where in the project, and empty at its top.
        public var folder: String
        public var when: String
    }

    public struct Commit: Equatable, Sendable {
        public var hash: String
        public var subject: String
        public var when: String
    }

    public enum Group: String, Equatable, Sendable {
        case changes, scripts, history

        public var title: String {
            switch self {
            case .changes: "Changed last"
            case .scripts: "Scripts"
            case .history: "Latest commits"
            }
        }
    }

    /// One thing to click, or to stop at with the keyboard.
    public enum Item: Equatable, Sendable {
        case heading(Group)
        case file(File)
        case script(LauncherRow)
        case commit(Commit)

        public var isHeading: Bool { if case .heading = self { true } else { false } }
    }

    public static let mostFiles = 5, mostScripts = 4, mostCommits = 3

    /// Nil until it is known, and empty when there are none.
    public var files: [File]?
    public var scripts: [LauncherRow]?
    public var commits: [Commit]?

    public init(files: [File]? = nil, scripts: [LauncherRow]? = nil, commits: [Commit]? = nil) { (self.files, self.scripts, self.commits) = (files, scripts, commits) }

    /// Everything is known.
    public var isWhole: Bool { files != nil && scripts != nil && commits != nil }

    /// How many rows are seen without scrolling, below the name and with three headings, in a pane this high.
    public static func rows(in height: Double) -> Int { max(Int((height - 250) / 31), 0) }

    /// Only as much as is seen at once, with some of each group. What is not known yet takes no part, so nothing moves when it comes.
    public func fitting(_ rows: Int) -> ProjectOverview {
        let some = 2
        var fitted = self
        fitted.files = files.map { Array($0.prefix(rows > 8 ? Self.mostFiles : Self.mostFiles - 1)) }
        var left = rows - (fitted.files?.count ?? 0)
        fitted.scripts = scripts.map { Array($0.prefix(max(left - some, some))) }
        left -= fitted.scripts?.count ?? 0
        fitted.commits = commits.map { Array($0.prefix(max(left, some))) }
        return fitted
    }

    /// From top to bottom. A group only comes once all above it are known, so that nothing moves; an empty one is left out.
    public var items: [Item] {
        var items: [Item] = []
        guard let files else { return items }
        if !files.isEmpty { items += [.heading(.changes)] + files.map(Item.file) }
        guard let scripts else { return items }
        if !scripts.isEmpty { items += [.heading(.scripts)] + scripts.map(Item.script) }
        guard let commits, !commits.isEmpty else { return items }
        return items + [.heading(.history)] + commits.map(Item.commit)
    }

    /// Where the keyboard begins: the first thing that is not a heading.
    public static func start(_ items: [Item]) -> Int? { items.firstIndex { !$0.isHeading } }

    /// One step on, stopping at both ends.
    public static func step(_ place: Int, by step: Int, count: Int) -> Int { max(min(place + step, count - 1), 0) }

    // MARK: Its parts

    /// The newest of these, as they are on the disk now. `root` is the project's folder.
    public static func files(_ found: [(path: String, changed: Date)], root: String, now: Date = .now, calendar: Calendar = .current) -> [File] {
        found.sorted { $0.changed != $1.changed ? $0.changed > $1.changed : $0.path < $1.path }.prefix(mostFiles).map { one in
            let parent = PathForms.parent(one.path) ?? "/"
            return File(
                path: one.path, name: Shown.text((one.path as NSString).lastPathComponent),
                folder: parent.hasPrefix(root + "/") ? Shown.text(String(parent.dropFirst(root.count + 1))) : "", when: DateGroups.lately(one.changed, now: now, calendar: calendar))
        }
    }

    /// The last run first, then the project's own, in the order the scripts page has them.
    public static func scripts(_ found: ScriptFinder.Found, runs: ScriptRuns, builder: ListBuilder, now: Date = .now, calendar: Calendar = .current) -> [LauncherRow] {
        var seen: Set<Script.Key> = []
        let rows = builder.scripts(found, runs: runs, here: found.project).rows.filter { $0.script.map { seen.insert($0.script.key).inserted } ?? false }
        return rows.prefix(mostScripts).map { row in
            guard var script = row.script else { return row }
            script.when = runs[script.script.key].map { DateGroups.ran($0.date, now: now, calendar: calendar) } ?? ""
            var row = row
            row.kind = .script(script)
            return row
        }
    }

    public static func commits(_ log: GitLog, now: Date = .now, calendar: Calendar = .current) -> [Commit] {
        log.steps.prefix(mostCommits).map { Commit(hash: $0.hash, subject: $0.subject, when: DateGroups.lately($0.date, now: now, calendar: calendar)) }
    }

    /// Below the name: the branch, how far it is ahead or behind, and how much is changed. Nil is a project Git cannot read.
    public static func words(_ state: GitState?) -> [GitMark.Word] {
        guard let state else { return [.init(text: "Git cannot read it", tone: .quiet)] }
        var words = [GitMark.Word(text: state.branch ?? "No branch, an older commit", tone: .quiet)]
        if !state.hasCommits { words.append(.init(text: "No commit yet", tone: .quiet)) }
        if state.ahead > 0 { words.append(.init(text: "\(state.ahead.formatted()) to push", tone: .new)) }
        if state.behind > 0 { words.append(.init(text: "\(state.behind.formatted()) to pull", tone: .quiet)) }
        if !state.changes.isEmpty { words.append(.init(text: "\(state.changes.count.formatted()) changed", tone: .changed)) }
        if state.settings.remotes.isEmpty { words.append(.init(text: "Only on this Mac", tone: .quiet)) }
        return words
    }
}
