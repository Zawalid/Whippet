import Foundation

/// Where the person is and what they typed. Knows nothing about the disk or the screen.
public struct Navigator: Equatable, Sendable {
    public enum Place: Equatable, Sendable {
        case start
        case folder(String)
    }

    public enum Edit: Equatable, Sendable {
        case changed
        /// A slash after some text: go into the highlighted folder, if it is one. The text stays as it was.
        case enter
    }

    public let home: String
    public private(set) var place: Place
    public private(set) var text = ""
    /// The text is a whole path, not a search.
    public private(set) var isPath = false
    /// The path is the folder itself made into text, so taking the text away leaves the folder too.
    private var isWhole = false
    /// The item to highlight when the folder is shown.
    public private(set) var reveal: String?

    public init(home: String, place: Place = .start) {
        (self.home, self.place) = (home, place)
    }

    // MARK: Typing

    public mutating func edit(_ new: String) -> Edit {
        reveal = nil
        var new = new
        let cleaned = PathInput.clean(new)
        if PathInput.startsPath(cleaned) {
            // Quotes, escapes, file links and line ends come from pasting; anything else is kept as typed.
            if !PathInput.startsPath(new) || new.contains("\\ ") || new.contains(where: \.isNewline) { new = cleaned }
            (text, isPath) = (new, true)
            return .changed
        }
        if isPath {
            if isWhole { place = .start }
            (text, isPath, isWhole) = (new, false, false)
            return .changed
        }
        if new.hasSuffix("/"), new.count > 1, new != "./" {
            // Several names at once are pasted; one slash after what was already there is typed.
            if new.dropLast() == text[...] { return .enter }
        }
        let rest = new.hasPrefix("./") ? String(new.dropFirst(2)) : new
        if rest.contains("/") {
            let base = folder.map { PathForms.display($0, home: home) } ?? "~"
            (text, isPath) = ((base == "/" ? "" : base) + "/" + rest, true)
            return .changed
        }
        text = new
        return .changed
    }

    /// The current path as text to edit or replace. `withText` keeps what was typed at its end.
    public mutating func editPath(withText: Bool = false) -> Bool {
        guard !isPath, let folder else { return false }
        let path = PathForms.display(folder, home: home)
        let rest = withText && !text.isEmpty ? (path == "/" ? "" : "/") + text : ""
        (text, isPath, isWhole, reveal) = (path + rest, true, true, nil)
        return true
    }

    // MARK: Moving

    public mutating func goIn(_ path: String, reveal: String? = nil) {
        (place, text, isPath, isWhole, self.reveal) = (.folder(path), "", false, false, reveal)
    }

    /// The folder shown, or one above it, has another name now.
    public mutating func follow(_ now: (String) -> String) {
        if case .folder(let path) = place { place = .folder(now(path)) }
    }

    /// The folder arrives after the panel is already open, so what was typed meanwhile stays.
    public mutating func arrive(in path: String, reveal: String?) {
        guard case .start = place else { return }
        place = .folder(path)
        if text.isEmpty { self.reveal = reveal }
    }

    /// False on the start screen, where there is nowhere further up.
    public mutating func goUp() -> Bool {
        if isPath {
            guard let typed = typedPath else { return false }
            goIn(typed.folder)
            return true
        }
        guard let folder else { return false }
        if folder == home || Self.isTop(folder) {
            self = Navigator(home: home)
        } else {
            goIn(PathForms.parent(folder) ?? "/", reveal: folder)
        }
        return true
    }

    /// The top of the disk or of another drive.
    static func isTop(_ path: String) -> Bool {
        path == "/" || (path.hasPrefix("/Volumes/") && path.split(separator: "/").count == 2)
    }

    // MARK: Reading

    public var folder: String? {
        if case .folder(let path) = place { path } else { nil }
    }

    /// What is searched for; empty while browsing or typing a path.
    public var query: String {
        isPath ? "" : String(text.hasPrefix("./") ? text.dropFirst(2) : text[...]).trimmingCharacters(in: .whitespaces)
    }

    /// `./warp` means the item, not the command.
    public var allowsCommands: Bool { asksForFile && folder != nil }

    /// `./new notes.md` means the item, not a file to make.
    public var asksForFile: Bool { !isPath && !text.hasPrefix("./") }

    /// `git` alone lists the projects with unfinished work.
    public var asksForGit: Bool { asksForFile && query.lowercased() == "git" }

    /// For a typed path: the folder to list and the start of the name wanted in it.
    public var typedPath: (folder: String, name: String)? {
        guard isPath else { return nil }
        func absolute(_ text: String) -> String { PathInput.absolute(text, folder: folder, home: home) ?? home }
        guard text != "~", let slash = text.lastIndex(of: "/") else { return (home, "") }
        let name = String(text[text.index(after: slash)...])
        if name == ".." { return (absolute(text), "") }
        return (absolute(String(text[...slash])), name)
    }

    /// The folder whose contents are needed now.
    public var listed: String? { typedPath?.folder ?? folder }
}
