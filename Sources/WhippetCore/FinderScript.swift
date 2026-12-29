import Foundation

/// A window on screen, as the window server reports it.
public struct ScreenWindow: Equatable, Sendable {
    public var number: Int
    public var owner: String
    public var layer: Int

    public init(number: Int, owner: String, layer: Int) {
        self.number = number
        self.owner = owner
        self.layer = layer
    }
}

/// The AppleScript sent to Finder.
public enum FinderScript {
    public static func literal(_ string: String) -> String {
        let escaped = string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
        return "\"" + escaped + "\""
    }

    /// Uses the first of `candidates` that is a Finder window, and the Desktop when none is.
    /// Returns `{window id or 0, folder path or "", selection paths}`. The path is "" for Recents, search results
    /// and the like.
    public static func read(candidates: [Int]) -> String {
        let list = "{" + candidates.map(String.init).joined(separator: ", ") + "}"
        return wrap("""
        set chosenID to 0
        repeat with candidate in \(list)
            if exists Finder window id (contents of candidate) then
                set chosenID to (contents of candidate)
                exit repeat
            end if
        end repeat
        set folderPath to ""
        try
            if chosenID is 0 then
                set folderPath to POSIX path of (desktop as alias)
            else
                set folderPath to POSIX path of ((target of Finder window id chosenID) as alias)
            end if
        end try
        set picked to {}
        try
            set chosen to selection
            if (count of chosen) is 1 then set picked to {POSIX path of ((item 1 of chosen) as alias)}
        end try
        return {chosenID, folderPath, picked}
        """)
    }

    /// Returns the id of the window that shows the folder.
    public static func go(windowID: Int?, path: String, activate: Bool = true) -> String {
        let folder = "((POSIX file \(literal(path))) as alias)"
        let move = windowID.map { "set target of Finder window id \($0) to \(folder)\nset shownID to \($0)" }
            ?? "set shownID to id of (make new Finder window to \(folder))"
        return wrap([move, activate ? "activate" : "", "return shownID"].joined(separator: "\n"))
    }

    public static func reveal(windowID: Int?, path: String) -> String {
        let parent = PathForms.parent(path) ?? "/"
        let folder = "((POSIX file \(literal(parent))) as alias)"
        let move = windowID.map { "set target of Finder window id \($0) to \(folder)" } ?? "make new Finder window to \(folder)"
        return wrap("""
        \(move)
        activate
        select ((POSIX file \(literal(path))) as alias)
        """)
    }

    private static func wrap(_ body: String) -> String {
        """
        with timeout of 3 seconds
        tell application "Finder"
        \(body)
        end tell
        end timeout
        """
    }
}

/// Finder's windows on the current Space, front first. `windows` is in front to back order.
public func finderCandidates(_ windows: [ScreenWindow]) -> [Int] {
    windows.filter { $0.owner == "Finder" && $0.layer == 0 }.map(\.number)
}

/// The one selected item, only if it is inside the folder the window shows.
public func actingSelection(_ selection: [String], folder: String) -> String? {
    guard selection.count == 1 else { return nil }
    var path = selection[0]
    while path.count > 1, path.hasSuffix("/") { path.removeLast() }
    let base = folder == "/" ? "/" : folder + "/"
    return path.hasPrefix(base) && path != folder ? path : nil
}
