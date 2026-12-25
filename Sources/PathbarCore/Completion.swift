import Foundation

public struct Entry: Equatable, Sendable {
    public var name: String
    public var isFolder: Bool

    public init(name: String, isFolder: Bool) {
        self.name = name
        self.isFolder = isFolder
    }
}

public enum Listing: Equatable, Sendable {
    case entries([Entry])
    /// Still being read.
    case loading
    case needsFullDiskAccess
    case unreadable
}

public enum Completion {
    /// Without Full Disk Access, reading these makes macOS ask for each one, so they are not read at all.
    public static func isProtected(_ path: String, home: String) -> Bool {
        let folders = [
            "Desktop", "Documents", "Downloads", "Library/Mobile Documents", "Library/CloudStorage",
            "Library/Containers", "Library/Group Containers",
        ].map { (home + "/" + $0).lowercased() }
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

    public static func list(_ folder: String, home: String, hasFullDiskAccess: Bool) -> Listing {
        if !hasFullDiskAccess, isProtected(folder, home: home) { return .needsFullDiskAccess }
        let url = URL(filePath: folder, directoryHint: .isDirectory)
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        guard let children = try? FileManager.default.contentsOfDirectory(at: url.resolvingSymlinksInPath(), includingPropertiesForKeys: keys) else {
            return .unreadable
        }
        let entries = children.map { child in
            var values = try? child.resourceValues(forKeys: Set(keys))
            if values?.isDirectory != true {
                // A link to a folder behaves as a folder.
                values = try? child.resolvingSymlinksInPath().resourceValues(forKeys: Set(keys))
            }
            return Entry(name: child.lastPathComponent, isFolder: values?.isDirectory == true && values?.isPackage != true)
        }
        return .entries(sorted(entries))
    }

    /// Folders first, then by name. Done once when a folder is read, not on every keystroke.
    static func sorted(_ entries: [Entry]) -> [Entry] {
        entries.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// Keeps the order. Case and accents are ignored; hidden items show only when asked for with a dot.
    public static func matches(_ entries: [Entry], prefix: String) -> [Entry] {
        entries.filter { entry in
            if entry.name.hasPrefix("."), !prefix.hasPrefix(".") { return false }
            return prefix.isEmpty
                || entry.name.range(of: prefix, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    /// The input with its last component replaced by `entry`, ready for the next one.
    public static func completed(input: String, entry: String, isFolder: Bool) -> String {
        let end = isFolder ? "/" : ""
        if input == "~" || input == "." || input == ".." || input.hasSuffix("/..") { return input + "/" + entry + end }
        if let slash = input.lastIndex(of: "/") { return input[...slash] + entry + end }
        // A bare file name would read as a search, so it is written as a path.
        return (isFolder ? "" : "./") + entry + end
    }
}
