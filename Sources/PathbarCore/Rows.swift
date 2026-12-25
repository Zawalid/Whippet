import Foundation

public struct Row: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable {
        case folder(path: String)
        case file(path: String)
        case command(Command)
    }

    public var id: String
    public var title: String
    public var detail: String
    public var kind: Kind

    public init(title: String, detail: String = "", kind: Kind) {
        switch kind {
        case .folder(let path), .file(let path): id = path
        case .command(let command): id = "command:" + command.word
        }
        self.title = title
        self.detail = detail
        self.kind = kind
    }
}

public struct RowList: Equatable, Sendable {
    public var header: String
    public var rows: [Row]
    /// Shown under "Also".
    public var others: [Row]
    public var notice: String?
    /// False when Return goes to the typed path rather than the highlighted row.
    public var returnRunsSelection: Bool
    public var loading = false

    public var all: [Row] { rows + others }

    public init(header: String = "", rows: [Row] = [], others: [Row] = [], notice: String? = nil, returnRunsSelection: Bool = false) {
        self.header = header
        self.rows = rows
        self.others = others
        self.notice = notice
        self.returnRunsSelection = returnRunsSelection
    }
}

public enum Rows {
    /// More rows than this are never useful to arrow through.
    static let limit = 200

    public static func build(
        input: String, pristine: Bool, folder: String?, home: String, commands: [Command],
        list: (String) -> Listing, exists: (String) -> Bool
    ) -> RowList {
        if pristine {
            guard let folder else { return RowList() }
            return children(of: folder, matching: "", header: "In this folder", list: list)
        }
        switch PathInput.parse(input, folder: folder, home: home, commands: commands) {
        case .empty:
            guard let folder else { return RowList() }
            return children(of: folder, matching: "", header: "In this folder", list: list)

        case .command(let command):
            let name = folder.map { ($0 as NSString).lastPathComponent } ?? ""
            return RowList(
                header: "Command",
                rows: [Row(title: command.title, detail: name, kind: .command(command))],
                others: commands.filter { $0 != command }.map { Row(title: $0.word, detail: $0.detail, kind: .command($0)) },
                returnRunsSelection: true)

        case .path(let path):
            let text = PathInput.clean(input)
            // A trailing "/." asks for the hidden items.
            let hidden = text.hasSuffix("/.")
            let listsInside = hidden || ["~", ".", ".."].contains(text) || text.hasSuffix("/") || text.hasSuffix("/..")
            let parent = listsInside ? path : PathForms.parent(path) ?? "/"
            let prefix = hidden ? "." : listsInside ? "" : (path as NSString).lastPathComponent
            var result = children(of: parent, matching: prefix, header: "Folders", list: list)
            result.returnRunsSelection = !exists(path) && !result.rows.isEmpty
            return result

        case .query(let query):
            guard let folder else { return RowList(header: "Matches") }
            var result = children(of: folder, matching: query, header: "Matches", list: list)
            result.rows = commands
                .filter { $0.word.range(of: query, options: [.anchored, .caseInsensitive]) != nil }
                .map { Row(title: $0.title, detail: $0.detail, kind: .command($0)) }
                + result.rows.filter { if case .folder = $0.kind { true } else { false } }
            result.returnRunsSelection = !result.rows.isEmpty
            return result
        }
    }

    private static func children(of folder: String, matching prefix: String, header: String, list: (String) -> Listing) -> RowList {
        switch list(folder) {
        case .entries(let entries):
            let base = folder == "/" ? "" : folder
            let rows = Completion.matches(entries, prefix: prefix).prefix(limit).map { entry in
                let path = base + "/" + entry.name
                return Row(title: entry.name, kind: entry.isFolder ? .folder(path: path) : .file(path: path))
            }
            return RowList(header: header, rows: Array(rows))
        case .loading:
            var waiting = RowList(header: header)
            waiting.loading = true
            return waiting
        case .needsFullDiskAccess:
            return RowList(header: header, notice: "Full Disk Access is needed to list this folder.")
        case .unreadable:
            return RowList(header: header, notice: "This folder cannot be read.")
        }
    }
}
