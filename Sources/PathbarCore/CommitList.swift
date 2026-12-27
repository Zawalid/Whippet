import FileIndex
import Foundation

/// A commit in a list.
public struct CommitRow: Equatable, Sendable {
    /// Nil for what is not committed yet.
    public var step: GitStep?
    /// Below its words: when, by whom, and how many files.
    public var said: String
    public var added: Int?
    public var removed: Int?
}

extension ListBuilder {
    /// All commits by month, or those that say what was typed or changed a file that is called so.
    public func commits(_ log: GitLog, of name: String, pending: PendingFiles = PendingFiles(), changed: Date? = nil, named query: String = "", now: Date = .now, calendar: Calendar = .current) -> LauncherList {
        var list = LauncherList()
        guard let oldest = log.steps.last else {
            list.empty = EmptyScreen("No history yet", "Nothing in \(Shown.text(name)) was ever committed.", picture: .history, [.init(.goUp, "Back to your files", short: "Back", keys: ["\u{21A9}"])])
            return list
        }
        let words = Names.words(query)
        var rows: [(date: Date, row: LauncherRow)] = []
        for (place, step) in log.steps.enumerated() where log.fits(place, words) {
            let count = log.found(words, place).map { Shown.text($0.first.name) + ($0.count > 1 ? " and \(($0.count - 1).formatted()) more" : "") } ?? Self.many(step)
            // The name comes last, where it is cut off first.
            let said = log.hasSeveralPeople ? "\(DateGroups.day(step.date, now: now, calendar: calendar)), \(count), \(step.author)" : "\(DateGroups.moment(step.date, now: now, calendar: calendar)), \(count)"
            let row = CommitRow(step: step, said: said, added: log.added(place), removed: log.removed(place))
            rows.append((step.date, LauncherRow(kind: .commit(row), path: step.hash, name: step.subject, isFolder: false)))
        }
        var present: [LauncherRow] = []
        let title = Names([Self.uncommittedTitle])
        if !pending.all.isEmpty, words.allSatisfy({ title.holds($0) || pending.names.holds($0) }) {
            let when = changed.map { DateGroups.moment($0, now: now, calendar: calendar) + ", " } ?? ""
            let row = CommitRow(said: when + Self.many(pending.all.count), added: pending.added, removed: pending.removed)
            present = [LauncherRow(kind: .commit(row), path: "", name: Self.uncommittedTitle, isFolder: false)]
        }
        let count = rows.count + present.count
        if count == 0 {
            list.empty = EmptyScreen(
                "No commit with \u{201C}\(query)\u{201D}", log.steps.count == 1 ? "There is only one commit." : "None of the \(log.count) says this, was made then, or changed a file with that name.",
                [.init(.type(""), "Show all", keys: ["\u{21A9}"])])
        } else if !words.isEmpty {
            list.sections = [LauncherList.Section("", present + rows.map(\.row))]
            list.foot = .init("\(count.formatted()) found", "")
        } else {
            list.sections = (present.isEmpty ? [] : [LauncherList.Section("Now", present, counted: false)]) + Self.months(rows, now: now, calendar: calendar)
            list.foot = .init(log.count, log.isCut ? "" : "since \(DateGroups.day(oldest.date, now: now, calendar: calendar))")
        }
        return list
    }

    /// More are not listed at once, but all of them can be found.
    static let mostFiles = 2000

    /// The files of one commit. `root` is the project they are in, and `first` a file that must be among them.
    public func files(of hash: String, in log: GitLog, root: String, first: String? = nil, named query: String = "", now: Date = .now, calendar: Calendar = .current) -> LauncherList {
        guard let place = log.place(of: hash) else { return files([], of: 0, count: "", named: query, about: "") }
        let (step, words) = (log.steps[place], Names.words(query))
        var found = words.isEmpty ? (count: step.files.count, places: Array(step.files.indices.prefix(Self.mostFiles))) : log.files(words, place, most: Self.mostFiles)
        if words.isEmpty, step.files.count > Self.mostFiles, let first, let index = step.files.firstIndex(where: { root + "/" + $0.path == first }), index >= Self.mostFiles { found.places.insert(index, at: 0) }
        let rows = found.places.map { Self.row(of: step.files[$0], root: root) }
        return files(rows, of: found.count, count: Self.many(step), named: query, about: DateGroups.moment(step.date, now: now, calendar: calendar))
    }

    /// The files that are not as they were committed last.
    public func files(pending: PendingFiles, root: String, named query: String = "") -> LauncherList {
        let words = Names.words(query)
        let found = words.isEmpty ? (count: pending.all.count, places: Array(pending.all.indices.prefix(Self.mostFiles))) : pending.names.places(of: words, most: Self.mostFiles)
        return files(found.places.map { Self.row(of: pending.all[$0], root: root) }, of: found.count, count: pending.all.isEmpty ? "" : Self.many(pending.all.count), named: query, about: "not committed yet")
    }

    /// `all` is how many there are of these, and `count` says how many the commit has, or nothing when it has none.
    private func files(_ rows: [LauncherRow], of all: Int, count: String, named query: String, about: String) -> LauncherList {
        var list = LauncherList()
        if count.isEmpty {
            list.empty = EmptyScreen("Nothing left here", "What was changed is committed now, or as it was.", picture: .history, [.init(.goUp, "Back to the commits", short: "Back", keys: ["\u{21A9}"])])
        } else if rows.isEmpty {
            list.empty = EmptyScreen("No file with \u{201C}\(query)\u{201D}", "None of the \(count) in this commit is called so.", [.init(.type(""), "Show all", keys: ["\u{21A9}"])])
        } else {
            list.sections = [LauncherList.Section("", rows)]
            list.foot = Names.words(query).isEmpty ? .init(count, about) : .init("\(all.formatted()) found", "")
            if all > Self.mostFiles { list.note = "The first \(Self.mostFiles.formatted()) of \(all.formatted()). Type to find the others." }
        }
        return list
    }

    static func row(of file: GitVersion, root: String) -> LauncherRow {
        let path = root + "/" + file.path
        let row = VersionRow(version: file, said: said(file.path, file.kind.inCommit, root), added: file.added, removed: file.removed, file: path)
        return LauncherRow(kind: .version(row), path: path, name: Shown.text(file.name), isFolder: false)
    }

    static func row(of one: GitPending, root: String) -> LauncherRow {
        // A new folder ends with a slash.
        let isFolder = one.change.path.hasSuffix("/"), inside = isFolder ? String(one.change.path.dropLast()) : one.change.path
        let kind: String? = switch one.change.kind {
        case .new: isFolder ? "new folder" : "new"
        case .changed: nil
        case .renamed: "renamed"
        case .deleted: "deleted"
        case .conflict: "conflict"
        }
        let row = VersionRow(said: said(inside, kind, root), added: one.added, removed: one.removed, file: root + "/" + inside, change: one.change.kind)
        return LauncherRow(kind: .version(row), path: root + "/" + inside, name: Shown.text((inside as NSString).lastPathComponent), isFolder: isFolder)
    }

    /// Where it is, and what became of it when it was not only changed.
    private static func said(_ path: String, _ kind: String?, _ root: String) -> String {
        let folder = (path as NSString).deletingLastPathComponent
        return Shown.text(folder.isEmpty ? (root as NSString).lastPathComponent : folder) + (kind.map { ", " + $0 } ?? "")
    }

    public static func many(_ files: Int) -> String { files == 1 ? "1 file" : "\(files.formatted()) files" }

    /// With a sign when Git had more to say than could be read.
    static func many(_ step: GitStep) -> String { step.isCut ? "\(step.files.count.formatted())+ files" : many(step.files.count) }

    /// A commit can be older than the one before it, when work was put in another order later. It still belongs to its own month.
    static func months(_ rows: [(date: Date, row: LauncherRow)], now: Date, calendar: Calendar) -> [LauncherList.Section] {
        let sorted = rows.enumerated().map { (month: calendar.dateComponents([.year, .month], from: $0.element.date), place: $0.offset, one: $0.element) }.sorted {
            ($1.month.year ?? 0, $1.month.month ?? 0, $0.place) < ($0.month.year ?? 0, $0.month.month ?? 0, $1.place)
        }
        var months: [LauncherList.Section] = []
        for (_, _, one) in sorted {
            let title = DateGroups.month(one.date, now: now, calendar: calendar)
            if months.last?.title == title { months[months.count - 1].rows.append(one.row) } else { months.append(LauncherList.Section(title, [one.row], counted: false)) }
        }
        return months
    }
}

extension GitVersion.Kind {
    fileprivate var inCommit: String? {
        switch self {
        case .changed: nil
        case .made: "new"
        case .deleted: "deleted"
        case .renamed(let old): "renamed from " + (old as NSString).lastPathComponent
        case .copied(let old): "copied from " + (old as NSString).lastPathComponent
        }
    }
}

/// The right side: what a commit says, and the files in it.
public struct CommitSheet: Equatable, Sendable {
    /// Nil for what is not committed yet.
    public var hash: String?
    public var title: String
    public var said: String
    /// What was written below its first line.
    public var words: [String]
    /// The first of them, and how many there are.
    public var files: [LauncherRow]
    public var count: String
    public var hasMore: Bool
    public var added: Int?
    public var removed: Int?
    public var facts: [VersionSheet.Fact]

    /// More would push the details out of sight.
    static let most = 7
    /// How much of the words is shown at first, in letters.
    static let mostWords = 480

    /// The beginning of what was written, when all of it would push the files out of sight.
    public var start: [String]? {
        guard words.count > 1 || words.first.map({ $0.count > Self.mostWords }) == true else { return nil }
        var (left, start) = (Self.mostWords, [String]())
        for text in words {
            // Even a short line takes one.
            left -= max(text.count, 50)
            if left < 0, !start.isEmpty { break }
            start.append(left < 0 ? String(text.prefix(Self.mostWords)) + "\u{2026}" : text)
            if left < 0 { break }
        }
        return start == words ? nil : start
    }

    public init(_ row: CommitRow, title: String, in log: GitLog, pending: PendingFiles, root: String, now: Date = .now, calendar: Calendar = .current) {
        (self.title, added, removed, hash) = (title, row.added, row.removed, row.step?.hash)
        let total: Int
        func some(_ count: Int) -> Int { count <= Self.most + 1 ? count : Self.most }
        if let step = row.step {
            total = step.files.count
            files = step.files.prefix(some(total)).map { ListBuilder.row(of: $0, root: root) }
            count = ListBuilder.many(step)
            said = DateGroups.moment(step.date, now: now, calendar: calendar) + (log.hasSeveralPeople ? ", " + step.author : "")
            (words, facts) = (step.words, [.init(label: "Version", value: step.short)])
        } else {
            total = pending.all.count
            files = pending.all.prefix(some(total)).map { ListBuilder.row(of: $0, root: root) }
            count = ListBuilder.many(total)
            (said, words) = ("Changed since the last commit", [])
            facts = log.steps.first.map { [.init(label: "Last commit", value: DateGroups.moment($0.date, now: now, calendar: calendar))] } ?? []
        }
        hasMore = total > files.count
    }
}
