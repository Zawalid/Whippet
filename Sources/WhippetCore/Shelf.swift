import FileIndex
import Foundation

/// Files and folders gathered from several places, to be moved, copied or shared together. It only remembers where they
/// are: putting something on it changes nothing on the disk.
public struct Shelf: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable {
        public var path: String
        public var isFolder: Bool

        public init(path: String, isFolder: Bool) { (self.path, self.isFolder) = (path, isFolder) }

        public var name: String { (path as NSString).lastPathComponent }
    }

    /// What was taken off and from where in the order, to put it back.
    public struct Memory: Equatable, Sendable {
        var entries: [(index: Int, item: Item)] = []

        public init() {}
        public var isEmpty: Bool { entries.isEmpty }
        public var paths: [String] { entries.map(\.item.path) }

        public static func == (a: Memory, b: Memory) -> Bool { a.entries.elementsEqual(b.entries) { $0 == $1 } }

        /// Only those at or inside one of these.
        public func only(_ paths: [String]) -> Memory {
            var memory = Memory()
            memory.entries = entries.filter { entry in paths.contains { Shelf.isInside(entry.item.path, $0) } }
            return memory
        }

        /// Where they are now.
        public func moved(_ path: (String) -> String) -> Memory {
            var memory = Memory()
            memory.entries = entries.map { ($0.index, Item(path: path($0.item.path), isFolder: $0.item.isFolder)) }
            return memory
        }
    }

    public static let limit = 500

    /// In the order they were added, each once.
    public private(set) var items: [Item] = []

    public init() {}

    public var isEmpty: Bool { items.isEmpty }
    public func contains(_ path: String) -> Bool { items.contains { $0.path == path } }
    /// Whether every one of these is on it.
    public func holds(_ paths: [String]) -> Bool {
        let all = Set(items.map(\.path))
        return !paths.isEmpty && paths.allSatisfy(all.contains)
    }

    /// Whether a path is that one or something in it.
    public static func isInside(_ path: String, _ folder: String) -> Bool { path == folder || path.hasPrefix(folder == "/" ? "/" : folder + "/") }

    /// What became of those asked for.
    public struct Added: Equatable, Sendable {
        public var paths: [String] = []
        /// How many were on it before.
        public var already = 0
        /// How many there was no room for.
        public var left = 0
    }

    public mutating func add(_ new: [Item]) -> Added {
        var added = Added(), known = Set(items.map(\.path)), asked: Set<String> = []
        for item in new where asked.insert(item.path).inserted {
            if known.contains(item.path) { added.already += 1; continue }
            guard items.count < Self.limit else { added.left += 1; continue }
            known.insert(item.path)
            items.append(item)
            added.paths.append(item.path)
        }
        return added
    }

    /// Exactly these, not what is in them.
    @discardableResult
    public mutating func take(_ paths: [String]) -> Memory {
        let gone = Set(paths)
        return take { gone.contains($0) }
    }

    /// These and everything on it that is in them: they went to the Trash, or were moved from here.
    @discardableResult
    public mutating func leave(_ paths: [String]) -> Memory { take { path in paths.contains { Self.isInside(path, $0) } } }

    private mutating func take(where isGone: (String) -> Bool) -> Memory {
        var memory = Memory()
        memory.entries = items.enumerated().filter { isGone($0.element.path) }.map { ($0.offset, $0.element) }
        items.removeAll { isGone($0.path) }
        return memory
    }

    /// Back where they were in the order, unless they are on it again.
    public mutating func restore(_ memory: Memory) {
        for entry in memory.entries where !contains(entry.item.path) && items.count < Self.limit {
            items.insert(entry.item, at: min(entry.index, items.count))
        }
    }

    /// Renamed or moved: `path` says where something is now.
    public mutating func moved(_ path: (String) -> String) {
        var seen: Set<String> = []
        items = items.map { Item(path: path($0.path), isFolder: $0.isFolder) }.filter { seen.insert($0.path).inserted }
    }

    // MARK: What is there

    /// What the disk says about one of them.
    public enum State: Equatable, Sendable {
        case there(isFolder: Bool, changed: Date)
        case gone
        /// It is on a disk that is not connected.
        case noDisk
        /// macOS would ask before letting it be looked at.
        case closed

        public var isThere: Bool { if case .there = self { true } else { false } }

        /// Said on its row. Nothing when it is there.
        public var words: String? {
            switch self {
            case .there: nil
            case .gone: "No longer there"
            case .noDisk: "Its disk is not connected"
            case .closed: "macOS keeps it closed"
            }
        }
    }

    /// The other disk a path is on, or nothing for the one the Mac started from. Each is asked on its own, since one may be
    /// slow to answer.
    public static func disk(of path: String) -> String {
        let parts = path.split(separator: "/", maxSplits: 2)
        return parts.count > 1 && parts[0] == "Volumes" ? "/Volumes/" + parts[1] : ""
    }

    /// Never on the main thread.
    public static func look(at path: String, home: String, hasAccess: Bool) -> State {
        if !hasAccess, ProtectedPlaces.asksPermission(path, home: home) { return .closed }
        var info = stat()
        guard lstat(path, &info) == 0 else {
            let disk = disk(of: path)
            return !disk.isEmpty && lstat(disk, &info) != 0 ? .noDisk : .gone
        }
        var target = stat()
        let isFolder = stat(path, &target) == 0 && target.st_mode & S_IFMT == S_IFDIR && !IndexRules.isPackage((path as NSString).lastPathComponent)
        return .there(isFolder: isFolder, changed: Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)))
    }

    // MARK: Words

    /// After putting on it. `names` is the name of the only one asked for, or how many.
    public func words(_ added: Added, of name: String) -> (text: String, detail: String?) {
        if added.paths.isEmpty {
            if added.left > 0 { return ("The shelf holds \(Self.limit). Nothing was added.", nil) }
            return (added.already == 1 ? "\(name) is on the shelf already." : "All \(added.already) are on the shelf already.", nil)
        }
        let what = added.paths.count == 1 ? (added.paths[0] as NSString).lastPathComponent : "\(added.paths.count)"
        // How many are on it now, unless that is what was just said.
        let count = items.count == added.paths.count ? nil : "\(items.count) on it"
        let full = added.left > 0 ? "no room for \(added.left)" : nil
        let detail = [count, full].compactMap(\.self).joined(separator: ", ")
        return ("Put \(what) on the shelf.", detail.isEmpty ? nil : detail)
    }

    /// After taking off.
    public func words(taken: Memory) -> (text: String, detail: String?) {
        let what = taken.entries.count == 1 ? taken.entries[0].item.name : "\(taken.entries.count)"
        return ("Took \(what) off the shelf.", "\(items.count) on it")
    }
}

extension ListBuilder {
    /// The page of the shelf. `states` holds what the disk has said so far, and `typed` narrows it by name.
    public func shelf(_ shelf: Shelf, states: [String: Shelf.State], typed: String) -> LauncherList {
        var list = LauncherList()
        let rows = shelf.items.filter { ItemAction.matches($0.name, typed) }.map { item in
            let folder = PathForms.display(PathForms.parent(item.path) ?? "/", home: home)
            var row = LauncherRow(path: item.path, name: title(item.path), isFolder: item.isFolder, detail: folder)
            switch states[item.path] {
            case .there(let isFolder, let changed): (row.isFolder, row.date) = (isFolder, changed)
            case let state?: row.kind = .lost(state.words ?? "")
            // Another disk may take long to answer, and until then nothing is done with what is on it.
            case nil: if !Shelf.disk(of: item.path).isEmpty { row.kind = .lost("Looking for its disk") }
            }
            row.takesOff = true
            return row
        }
        if !rows.isEmpty { list.sections = [LauncherList.Section("On the shelf", rows)] }
        if rows.isEmpty {
            let back = EmptyScreen.Choice(.goUp, "Back to the files", keys: ["esc"])
            list.empty = shelf.isEmpty
                ? EmptyScreen("Nothing on the shelf", "Gather files from different folders, then move, copy, share or drag them all at once. Put one on with \u{2318}B or from the actions, \u{2318}K.", [back])
                : EmptyScreen("Nothing on the shelf is named \u{201C}\(typed)\u{201D}", "Typing here only narrows what is on it.", [back])
        }
        return list
    }
}
