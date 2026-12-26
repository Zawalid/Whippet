import FileIndex
import Foundation

/// One entry of the All types menu. It keeps what a typed filter word keeps, and also works with nothing typed.
public enum KindFilter: String, CaseIterable, Sendable {
    case folders, pictures, documents, code, films, today, week

    public var title: String {
        switch self {
        case .folders: "Folders"
        case .pictures: "Pictures"
        case .documents: "Documents"
        case .code: "Code"
        case .films: "Films"
        case .today: "Changed today"
        case .week: "This week"
        }
    }

    /// What can be typed for the same, or for one of them.
    public var word: String {
        switch self {
        case .folders: "folder"
        case .pictures: "image"
        case .documents: ".pdf"
        case .code: ".swift"
        case .films: ".mov"
        case .today: "today"
        case .week: "week"
        }
    }

    public var isDate: Bool { self == .today || self == .week }

    /// Said when nothing is found.
    var only: String {
        switch self {
        case .folders, .pictures, .documents, .films: "Only \(rawValue) are shown."
        case .code: "Only code is shown."
        case .today: "Only what changed today is shown."
        case .week: "Only what changed this week is shown."
        }
    }

    private static let documentsEndings = [
        "pdf", "doc", "docx", "odt", "rtf", "rtfd", "pages", "txt", "md", "markdown", "tex", "epub", "xls", "xlsx", "ods", "csv", "numbers", "ppt", "pptx", "odp", "key",
    ]
    private static let codeEndings = [
        "swift", "js", "jsx", "ts", "tsx", "mjs", "cjs", "py", "rb", "go", "rs", "c", "h", "cpp", "hpp", "m", "mm", "java", "kt", "cs", "php", "sh", "zsh", "sql", "html",
        "css", "scss", "vue", "svelte", "astro", "lua", "json", "yml", "yaml", "toml", "xml",
    ]
    private static let filmsEndings = ["mov", "mp4", "m4v", "mkv", "avi", "webm", "mpg", "mpeg"]

    public func filter(now: Date = .now, calendar: Calendar = .current) -> SearchFilter {
        func day(_ offset: Int) -> Date? { calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) }
        return switch self {
        case .folders: SearchFilter(isFolder: true)
        case .pictures: SearchFilter(isImage: true)
        case .documents: SearchFilter(endings: Self.documentsEndings)
        case .code: SearchFilter(endings: Self.codeEndings)
        case .films: SearchFilter(endings: Self.filmsEndings)
        case .today: SearchFilter(since: day(0))
        case .week: SearchFilter(since: day(-DateGroups.week))
        }
    }

    /// Together with what was typed, which wins where both say something.
    public func filter(with typed: SearchFilter?, now: Date = .now, calendar: Calendar = .current) -> SearchFilter {
        let own = filter(now: now, calendar: calendar)
        guard var typed else { return own }
        if isDate {
            if typed.since == nil, typed.before == nil { typed.since = own.since }
        } else if typed.endings.isEmpty, !typed.isFolder, !typed.isImage {
            (typed.endings, typed.isFolder, typed.isImage) = (own.endings, own.isFolder, own.isImage)
        }
        return typed
    }
}
