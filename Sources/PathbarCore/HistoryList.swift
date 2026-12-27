import FileIndex
import Foundation

/// A version of a file in a list.
public struct VersionRow: Equatable, Sendable {
    /// Nil for what is not committed yet.
    public var version: GitVersion?
    /// Below its words: when, and what else there is to say.
    public var said: String
    public var added: Int?
    public var removed: Int?
}

/// What a file has that is not in its last version.
public struct Uncommitted: Equatable, Sendable {
    public var changed: Date
    public var added: Int?
    public var removed: Int?

    public init(changed: Date, added: Int? = nil, removed: Int? = nil) { (self.changed, self.added, self.removed) = (changed, added, removed) }
}

/// The ways to look at a version.
public enum VersionLook: Int, CaseIterable, Sendable {
    case changes, since, whole

    public var title: String {
        switch self {
        case .changes: "What it changed"
        case .since: "Since then"
        case .whole: "Whole file"
        }
    }

    public var next: VersionLook { Self(rawValue: rawValue + 1) ?? .changes }
}

extension ListBuilder {
    /// All versions of a file by month, or those that say what was typed.
    public func history(_ history: GitHistory, of name: String, uncommitted: Uncommitted? = nil, named query: String = "", now: Date = .now, calendar: Calendar = .current) -> LauncherList {
        var list = LauncherList()
        guard let oldest = history.versions.last else {
            list.empty = EmptyScreen(
                "No history yet", "\(Shown.text(name)) was never committed, so there is only the version you have.", picture: .history,
                [.init(.goUp, "Back to your files", short: "Back", keys: ["\u{21A9}"])])
            return list
        }
        func folded(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let words = folded(query).split(whereSeparator: \.isWhitespace)
        func fits(_ parts: String...) -> Bool {
            let text = folded(parts.joined(separator: "\n"))
            return words.allSatisfy(text.contains)
        }
        var rows = history.versions.filter { fits($0.subject, $0.author, DateGroups.date($0.date, showsYear: true, calendar: calendar)) }.map { version in
            let when = history.hasSeveralPeople ? "\(DateGroups.day(version.date, now: now, calendar: calendar)), \(version.author)" : DateGroups.moment(version.date, now: now, calendar: calendar)
            let row = VersionRow(version: version, said: ([when] + [version.kind.word].compactMap(\.self)).joined(separator: ", "), added: version.added, removed: version.removed)
            return (month: calendar.dateComponents([.year, .month], from: version.date), row: LauncherRow(kind: .version(row), path: version.hash, name: version.subject, isFolder: false))
        }
        var present: [LauncherRow] = []
        if let uncommitted, fits(Self.uncommittedTitle) {
            let row = VersionRow(said: DateGroups.moment(uncommitted.changed, now: now, calendar: calendar), added: uncommitted.added, removed: uncommitted.removed)
            present = [LauncherRow(kind: .version(row), path: "", name: Self.uncommittedTitle, isFolder: false)]
        }
        let count = rows.count + present.count
        if count == 0 {
            list.empty = EmptyScreen(
                "No version with \u{201C}\(query)\u{201D}", history.versions.count == 1 ? "There is only one version." : "None of the \(history.count) says this, or was made then.",
                [.init(.type(""), "Show all", keys: ["\u{21A9}"])])
        } else if !words.isEmpty {
            list.sections = [LauncherList.Section("", present + rows.map(\.row))]
            list.foot = .init("\(count.formatted()) found", "")
        } else {
            // A commit can be older than the one before it, when work was put in another order later. It still belongs to its own month.
            rows = rows.enumerated().sorted { one, other in
                let (first, second) = (one.element.month, other.element.month)
                return (second.year ?? 0, second.month ?? 0, one.offset) < (first.year ?? 0, first.month ?? 0, other.offset)
            }.map(\.element)
            var months: [LauncherList.Section] = []
            for row in rows {
                let title = row.row.version?.version.map { DateGroups.month($0.date, now: now, calendar: calendar) } ?? ""
                if months.last?.title == title { months[months.count - 1].rows.append(row.row) } else { months.append(LauncherList.Section(title, [row.row], counted: false)) }
            }
            list.sections = (present.isEmpty ? [] : [LauncherList.Section("Now", present, counted: false)]) + months
            list.foot = .init(history.count, history.isCut ? "" : "since \(DateGroups.day(oldest.date, now: now, calendar: calendar))")
        }
        return list
    }

    static let uncommittedTitle = "Not committed yet"
}

extension GitVersion.Kind {
    fileprivate var word: String? {
        switch self {
        case .changed, .made: nil
        case .deleted: "deleted"
        case .renamed: "renamed"
        case .copied: "copied"
        }
    }
}

/// The right side: what a version is, and what is known about it.
public struct VersionSheet: Equatable, Sendable {
    public struct Fact: Equatable, Sendable {
        public var label: String
        public var value: String
    }

    public var title: String
    /// How much of the title only says which kind of change it is.
    public var start: String
    public var said: String
    public var added: Int?
    public var removed: Int?
    public var facts: [Fact]

    public init(_ row: VersionRow, title: String, in history: GitHistory, others: Int? = nil, now: Date = .now, calendar: Calendar = .current) {
        (self.title, added, removed, facts) = (title, row.added, row.removed, [])
        guard let version = row.version else {
            (start, said) = ("", "Changed " + row.said.prefix(1).lowercased() + row.said.dropFirst())
            if let last = history.versions.first { facts = [Fact(label: "Compared with", value: DateGroups.moment(last.date, now: now, calendar: calendar))] }
            return
        }
        start = GitVersion.start(of: title)
        var parts = [DateGroups.moment(version.date, now: now, calendar: calendar)]
        if history.hasSeveralPeople { parts.append(version.author) }
        facts = [Fact(label: "Version", value: version.short)]
        switch version.kind {
        case .renamed(let old):
            parts.append(((old as NSString).lastPathComponent == version.name ? "moved from " + Self.folder(old) : "renamed from " + Shown.text((old as NSString).lastPathComponent)))
            facts.append(Fact(label: "Name before", value: Shown.text(old)))
        case .copied(let old):
            parts.append("copied from " + Shown.text((old as NSString).lastPathComponent))
            facts.append(Fact(label: "Copied from", value: Shown.text(old)))
        case .deleted: parts.append("deleted")
        case .made, .changed: break
        }
        said = parts.joined(separator: ", ")
        if let others, others > 0 { facts.append(Fact(label: "Changed with it", value: others == 1 ? "1 other file" : "\(others.formatted()) other files")) }
    }

    private static func folder(_ path: String) -> String {
        let folder = (path as NSString).deletingLastPathComponent
        return folder.isEmpty ? "the project" : Shown.text((folder as NSString).lastPathComponent)
    }
}
