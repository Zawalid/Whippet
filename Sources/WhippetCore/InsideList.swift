import FileIndex
import Foundation

/// How far reading what files say is, for the panel.
public enum InsideProgress: Equatable, Sendable {
    case ready
    /// In percent. `isWaiting` when the Mac runs on a battery that is not full enough.
    case reading(Int, isWaiting: Bool)
    case off, failed
}

/// What an only-inside search found, and what would help when it found nothing.
public struct InsideAnswer: Sendable {
    public var query: String
    public var found: InsideFound
    /// The folder looked in. Nil is everywhere.
    public var folder: String?
    public var progress: InsideProgress
    /// Fewer of the words, which do find something.
    public var fewer: (text: String, count: Int, isMore: Bool)?
    public var kind: KindFilter?
    /// Something typed is a filter, such as `.pdf`.
    public var isFiltered = false
    /// The person asked for what there is so far.
    public var showsSoFar = false

    public init(query: String, found: InsideFound, folder: String?, progress: InsideProgress) {
        (self.query, self.found, self.folder, self.progress) = (query, found, folder, progress)
    }
}

extension InsideFound {
    /// "All 31 files", or "All 150+ files" when there are more than were looked at.
    static func files(_ count: Int, isMore: Bool = false) -> String { count == 1 && !isMore ? "1 file" : "\(count.formatted())\(isMore ? "+" : "") files" }
}

extension ListBuilder {
    /// How many come after the names.
    public static let insideShown = 3

    private func row(_ hit: InsideHit) -> LauncherRow { LauncherRow(kind: .inside(hit), path: hit.path, name: (hit.path as NSString).lastPathComponent, isFolder: false) }

    private static func best(_ hits: [InsideHit]) -> [InsideHit] {
        hits.sorted { ($0.isTogether ? 1 : 0, $0.changed, $1.path) > ($1.isTogether ? 1 : 0, $1.changed, $0.path) }
    }

    /// Below the names, which stay where they are. Files that are among the names already are not said twice.
    /// The one that is highlighted stays, whatever is better.
    public func with(_ found: InsideFound?, after list: LauncherList, keeping path: String? = nil) -> LauncherList {
        var list = list
        list.sections.removeAll { section in section.rows.contains { $0.hit != nil || $0.kind == .allInside } }
        guard let found, !found.hits.isEmpty else { return list }
        let named = Set(list.rows.filter { $0.kind == .item }.map(\.path))
        let others = found.hits.filter { !named.contains($0.path) }
        var rows = Self.best(others).prefix(Self.insideShown).map(row)
        if let path, !rows.contains(where: { $0.path == path }), let hit = others.first(where: { $0.path == path }) { rows[rows.count - 1] = row(hit) }
        if found.isMore || found.hits.count > rows.count { rows.append(LauncherRow(kind: .allInside, path: "", name: "All " + InsideFound.files(found.hits.count, isMore: found.isMore), isFolder: false)) }
        list.sections.append(LauncherList.Section("Inside files", rows, counted: false))
        list.empty = nil
        return list
    }

    /// Only what files say.
    public func inside(_ answer: InsideAnswer) -> LauncherList {
        var list = LauncherList()
        let hits = answer.found.hits
        if answer.folder != nil {
            // Everything in a project is of one piece.
            list.sections = [LauncherList.Section("", Self.best(hits).map(row), counted: false)]
        } else {
            if case .reading(let percent, let isWaiting) = answer.progress {
                if !answer.showsSoFar || hits.isEmpty { list.empty = insideReading(percent, isWaiting: isWaiting, found: answer.found) }
                if answer.showsSoFar { list.note = "\(percent) % of your files are read so far." }
            }
            if list.empty == nil {
                list.sections = InsideKind.allCases.map { kind in
                    let rows = Self.best(hits.filter { $0.kind == kind }).map(row)
                    var section = LauncherList.Section(kind.title, rows)
                    section.count = InsideFound.files(rows.count)
                    return section
                }
            }
        }
        list.sections.removeAll(where: \.rows.isEmpty)
        if answer.found.isMore, list.note == nil, !list.sections.isEmpty { list.note = "There are more. Another word finds fewer." }
        if list.sections.isEmpty, list.empty == nil { list.empty = nothingInside(answer) }
        return list
    }

    private var names: EmptyScreen.Choice { EmptyScreen.Choice(.toggleInside, "Look for names instead", keys: ["⌘", "F"]) }

    private func insideReading(_ percent: Int, isWaiting: Bool, found: InsideFound) -> EmptyScreen {
        var screen = EmptyScreen("\(percent) %", isWaiting
            ? "Reading your files goes on when your Mac is plugged in or its battery is more than half full.\nWhat is already read can be found now."
            : "Reading your files for the first time.\nWhat is already read can be found now.", [names])
        screen.isCount = true
        let count = found.hits.count
        if count > 0 { screen.choices.insert(EmptyScreen.Choice(.showSoFar, "Show the \(InsideFound.files(count, isMore: found.isMore)) found so far", short: "Show", keys: ["↩"]), at: 0) }
        return screen
    }

    /// Before enough was typed.
    public func insideStart(in folder: String?, progress: InsideProgress) -> EmptyScreen {
        if folder == nil, let problem = insideProblem(progress) { return problem }
        return EmptyScreen(
            folder.map { "Look inside \(title($0))" } ?? "Look inside your files",
            "Type at least three letters of what a file says.\nPut \u{201C}quotation marks\u{201D} around words that stand together.", picture: .page, [names])
    }

    private func insideProblem(_ progress: InsideProgress) -> EmptyScreen? {
        switch progress {
        case .off:
            EmptyScreen("Looking inside files is off", "Turn it on in Settings to look everywhere. Inside a folder it still works.", picture: .page, [
                EmptyScreen.Choice(.settings, "Open Settings", keys: ["⌘", ","]), names,
            ])
        case .failed: EmptyScreen("What files say could not be saved", "Look in Settings if this Mac has room left. Inside a folder it still works.", picture: .page, [names])
        default: nil
        }
    }

    private func nothingInside(_ answer: InsideAnswer) -> EmptyScreen {
        if answer.folder == nil, let problem = insideProblem(answer.progress) { return problem }
        var choices: [EmptyScreen.Choice] = []
        if let fewer = answer.fewer {
            choices.append(EmptyScreen.Choice(.type(fewer.text), "Files that say \u{201C}\(fewer.text)\u{201D}", short: "Show", detail: InsideFound.files(fewer.count, isMore: fewer.isMore)))
        }
        if answer.kind != nil { choices.append(EmptyScreen.Choice(.showAllTypes, "Show all types", keys: ["esc"])) }
        let typed = answer.query.trimmingCharacters(in: .whitespaces)
        // It gave up before the end, so nobody knows.
        if answer.found.isMore { return EmptyScreen("Too many files to look through", "Another word finds fewer of them.", picture: .page, choices + [names]) }
        // Already in quotation marks.
        let title = typed.contains(where: { "\"\u{201C}\u{201D}".contains($0) }) ? "No file says \(typed)" : "No file says \u{201C}\(typed)\u{201D}"
        let text = answer.isFiltered || answer.kind != nil ? "Nothing fits all of this."
            : answer.folder.map { "Looked inside the files in \(self.title($0)) and below." } ?? "Looked inside your documents, code and screenshots."
        return EmptyScreen(title, text, picture: .page, choices + [names])
    }
}

/// What was typed to look inside files, taken apart. Filters work as for names, but not between quotation marks.
public struct InsideTyped: Equatable, Sendable {
    public var words: String
    public var filter: SearchFilter?

    public init(_ text: String, now: Date = .now) {
        let parts = text.replacing(/[\u{201C}\u{201D}\u{00AB}\u{00BB}]/, with: "\"").split(separator: "\"", omittingEmptySubsequences: false).map(String.init)
        let plain = parts.indices.filter { $0.isMultiple(of: 2) }.map { parts[$0] }.joined(separator: " ")
        let quoted = parts.indices.filter { !$0.isMultiple(of: 2) }.map { "\"" + parts[$0] + "\"" }
        let typed = TypedSearch(parts.count == 1 ? text : plain, now: now)
        (words, filter) = (([typed.words] + quoted).joined(separator: " ").trimmingCharacters(in: .whitespaces), typed.filter)
    }

    /// What to try when nothing says all of it, the most promising first.
    public static func fewer(than text: String) -> [String] {
        let bare = text.replacing(/["\u{201C}\u{201D}\u{00AB}\u{00BB}]/, with: "").trimmingCharacters(in: .whitespaces)
        return (bare == text.trimmingCharacters(in: .whitespaces) ? [] : [bare]) + Miss.fewer(than: bare)
    }
}
