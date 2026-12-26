import Foundation

/// The sorts of file whose insides are read.
public enum InsideKind: Int, CaseIterable, Sendable {
    case document, code, screenshot

    public var title: String {
        switch self {
        case .document: "Documents"
        case .code: "Code"
        case .screenshot: "Screenshots"
        }
    }

    public static let plain: Set<String> = ["txt", "text", "md", "markdown", "mdx", "rst", "tex", "bib", "csv", "tsv", "log", "org", "adoc", "srt", "vtt"]
    public static let packed: Set<String> = ["pdf", "docx", "doc", "rtf", "odt", "xlsx", "pptx"]
    public static let coded: Set<String> = [
        "swift", "js", "jsx", "ts", "tsx", "mjs", "cjs", "mts", "cts", "py", "rb", "go", "rs", "c", "h", "cc", "cpp", "hpp", "m", "mm", "java", "kt", "kts", "scala", "cs", "php", "sh",
        "bash", "zsh", "fish", "sql", "html", "htm", "css", "scss", "sass", "less", "vue", "svelte", "astro", "lua", "dart", "ex", "exs", "r", "jl", "pl", "json", "jsonc", "yml", "yaml",
        "toml", "xml", "ini", "conf", "cfg", "plist", "graphql", "gql", "proto", "prisma", "tf", "gradle", "cmake", "ipynb", "dockerfile", "makefile",
    ]
    public static let pictures: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "webp"]

    public static let textEndings = plain.union(coded)

    /// By the ending of a name. Pictures are only read in the screenshots folder.
    public init?(_ path: String, isScreenshot: Bool = false) {
        let ending = (path as NSString).pathExtension.lowercased()
        if Self.plain.contains(ending) || Self.packed.contains(ending) { self = .document } else if Self.coded.contains(ending) { self = .code } else if isScreenshot, Self.pictures.contains(ending) { self = .screenshot } else { return nil }
    }

    /// Text files past this size are data.
    public static let largest = 2 << 20
}

/// A file that says what was looked for.
public struct InsideHit: Equatable, Sendable {
    public var path: String
    public var kind: InsideKind
    public var changed: Date
    /// How many places are marked.
    public var count: Int
    /// The line that says it best, from 1, and its page in a PDF.
    public var line: Int
    public var page: Int?
    /// That line, cut to be read in a row, and what to mark in it.
    public var text: String
    public var marks: [NSRange]
    /// The words stand together, as they were typed.
    public var isTogether: Bool
    /// Not only a part of a longer word.
    public var isWord: Bool

    public init(path: String, kind: InsideKind, changed: Date, count: Int, line: Int, page: Int? = nil, text: String, marks: [NSRange], isTogether: Bool = false, isWord: Bool = true) {
        (self.path, self.kind, self.changed, self.count, self.line, self.page) = (path, kind, changed, count, line, page)
        (self.text, self.marks, self.isTogether, self.isWord) = (text, marks, isTogether, isWord)
    }
}

public struct InsideFound: Equatable, Sendable {
    /// Apart by kind, in the order they are listed.
    public var hits: [InsideHit] = []
    /// There are more than were looked at.
    public var isMore = false
    /// How many files the index named, before they were read.
    public var possible = 0

    public init(hits: [InsideHit] = [], isMore: Bool = false, possible: Int = 0) { (self.hits, self.isMore, self.possible) = (hits, isMore, possible) }
}
