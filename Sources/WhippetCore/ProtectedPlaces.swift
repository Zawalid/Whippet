import Foundation

/// Folders that need care before they are read or acted on.
public enum ProtectedPlaces {
    /// The folders macOS asks about, one by one.
    public static func asking(home: String) -> [String] {
        [
            "Desktop", "Documents", "Downloads", "Library/Mobile Documents", "Library/CloudStorage",
            "Library/Containers", "Library/Group Containers", "Library/Calendars", "Library/Reminders", "Library/Application Support/AddressBook",
            "Pictures/Photos Library.photoslibrary",
        ].map { home + "/" + $0 }
    }

    /// Without Full Disk Access, reading these makes macOS ask for each one, so they are not read at all.
    public static func asksPermission(_ path: String, home: String) -> Bool {
        let folders = asking(home: home).map { $0.lowercased() }
        // The path as typed and where its links lead. The disk ignores case, and the data volume is a second name.
        return [path, URL(filePath: path).resolvingSymlinksInPath().path(percentEncoded: false)].contains { candidate in
            var lower = candidate.lowercased()
            if lower.hasPrefix("/system/volumes/data/") { lower.removeFirst("/system/volumes/data".count) }
            while lower.count > 1, lower.hasSuffix("/") { lower.removeLast() }
            if lower == "/volumes" || lower.hasPrefix("/volumes/") { return true }
            return folders.contains { lower == $0 || lower.hasPrefix($0 + "/") }
        }
    }

    public static func isTrash(_ path: String, home: String) -> Bool {
        let trash = home + "/.Trash"
        return path == trash || path.hasPrefix(trash + "/") || (path + "/").contains("/.Trashes/")
    }

    /// Things no key press here should ever move to the Trash.
    public static func mustStay(_ path: String, home: String) -> Bool {
        path == "/" || path == home || home.hasPrefix(path + "/") || Navigator.isTop(path) || isTrash(path, home: home)
            || ["Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public"].contains { path == home + "/" + $0 }
    }
}
