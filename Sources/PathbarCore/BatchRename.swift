import FileIndex
import Foundation
import ImageIO

/// The new names for many items at once, and what stands in the way of them. Nothing here changes a file: see
/// `FileWork.renameAll`.
public enum BatchRename {
    public enum Mode: CaseIterable, Sendable {
        case replace, number, date

        public var title: String {
            switch self {
            case .replace: "Replace"
            case .number: "Number"
            case .date: "Date"
            }
        }
    }

    public enum NumberPlace: CaseIterable, Sendable {
        case after, before, newName

        public var title: String {
            switch self {
            case .after: "After the name"
            case .before: "Before the name"
            case .newName: "New name"
            }
        }
    }

    public enum DatePlace: CaseIterable, Sendable {
        case before, after

        public var title: String { self == .before ? "Before the name" : "After the name" }
    }

    public enum Way: Equatable, Sendable {
        case replace(find: String, with: String)
        case number(NumberPlace, name: String)
        case date(DatePlace)
    }

    /// One marked item.
    public struct Item: Equatable, Sendable {
        public var path: String
        public var isFolder: Bool
        /// The folder it is in: the same for every way of writing its path.
        public var folder: String
        /// Such as 2026-12-27.
        public var date: String?

        public init(path: String, isFolder: Bool, folder: String? = nil, date: String? = nil) {
            (self.path, self.isFolder, self.date) = (path, isFolder, date)
            self.folder = folder ?? PathForms.parent(path) ?? "/"
        }

        public var name: String { (path as NSString).lastPathComponent }
    }

    public enum Problem: Equatable, Sendable, CaseIterable {
        case noName, noDate, gone, empty, badName, hidden, tooLong, duplicate, taken

        /// On the row.
        public var words: String {
            switch self {
            case .noName: "Type a name first"
            case .noDate: "Its date could not be read"
            case .gone: "It is no longer there"
            case .empty: "The name would be empty"
            case .badName: "A name cannot have a slash or a colon"
            case .hidden: "The name would start with a dot and hide it"
            case .tooLong: "The name is too long"
            case .duplicate: "Another one here would get the same name"
            case .taken: "Another file here has this name"
            }
        }

        /// At the bottom, when Return does not go on.
        public func words(count: Int) -> String {
            let what = count == 1 ? words + "." : "\(words) (\(count.formatted()) items)."
            return what + " Nothing was renamed."
        }
    }

    /// A stretch of a name, and whether the change is in it.
    public struct Part: Equatable, Sendable {
        public var text: String
        public var isChanged: Bool

        public init(_ text: String, _ isChanged: Bool = false) { (self.text, self.isChanged) = (text, isChanged) }
    }

    public struct Change: Equatable, Sendable {
        /// The new name, and the same as before when nothing about it changes.
        public var name: String
        public var old: [Part]
        public var new: [Part]
        public var isRenamed: Bool
        public var problem: Problem?
    }

    public static let longest = 255

    // MARK: Names

    /// The new name of each, in the order they were marked, with what is wrong with any of them. `taken` is what is in each
    /// folder now, by `Item.folder`.
    public static func changes(_ items: [Item], _ way: Way, taken: [String: [String]] = [:]) -> [Change] {
        let width = String(items.count).count
        var changes = items.enumerated().map { number, item in change(item, way, number: String(format: "%0*d", width, number + 1)) }
        let wanted = zip(items, changes).map { (folder: $0.folder, old: $0.name, new: $1.name) }
        for (index, problem) in collisions(wanted, taken: taken).enumerated() where changes[index].problem == nil { changes[index].problem = problem }
        return changes
    }

    private static func change(_ item: Item, _ way: Way, number: String) -> Change {
        let name = item.name
        var (stem, ending) = item.isFolder ? (name, "") : FileWork.split(name)
        // A hidden file stays one: its first dot is not a part of what is changed.
        let dot = stem.hasPrefix(".") ? "." : ""
        if !dot.isEmpty { stem.removeFirst() }
        var old = [Part(stem)], new = [Part(stem)]
        var problem: Problem?
        switch way {
        case .replace(let find, let replacement):
            if !find.isEmpty { (old, new) = replaced(stem, find, replacement) }
        case .number(.after, _): new = [Part(stem), Part((stem.isEmpty ? "" : " ") + number, true)]
        case .number(.before, _): new = [Part(number + (stem.isEmpty ? "" : " "), true), Part(stem)]
        case .number(.newName, let wanted):
            if wanted.trimmingCharacters(in: .whitespaces).isEmpty {
                problem = .noName
            } else {
                (old, new) = ([Part(stem, true)], [Part(wanted + " " + number, true)])
            }
        case .date(let place):
            if let date = item.date {
                new = place == .before ? [Part(date + (stem.isEmpty ? "" : " "), true), Part(stem)] : [Part(stem), Part((stem.isEmpty ? "" : " ") + date, true)]
            } else {
                problem = .noDate
            }
        }
        let core = new.map(\.text).joined()
        let result = dot + core + ending
        let isRenamed = result != name
        if problem == nil, isRenamed { problem = self.problem(with: result, stem: core, was: name) }
        func whole(_ parts: [Part]) -> [Part] { ([Part(dot)] + parts + [Part(ending)]).filter { !$0.text.isEmpty } }
        return Change(name: result, old: whole(old), new: whole(new), isRenamed: isRenamed, problem: problem)
    }

    private static func replaced(_ stem: String, _ find: String, _ replacement: String) -> (old: [Part], new: [Part]) {
        var old: [Part] = [], new: [Part] = []
        var start = stem.startIndex
        while start < stem.endIndex, let found = stem.range(of: find, options: .caseInsensitive, range: start..<stem.endIndex), found.upperBound > start {
            let before = String(stem[start..<found.lowerBound]), match = String(stem[found])
            let isChanged = !match.unicodeScalars.elementsEqual(replacement.unicodeScalars)
            old += [Part(before), Part(match, isChanged)]
            new += [Part(before), Part(replacement, isChanged)]
            start = found.upperBound
        }
        let rest = Part(String(stem[start...]))
        return ((old + [rest]).filter { !$0.text.isEmpty }, (new + [rest]).filter { !$0.text.isEmpty })
    }

    /// What no disk, or not this one, would take as a name.
    static func problem(with name: String, stem: String, was old: String) -> Problem? {
        if stem.trimmingCharacters(in: .whitespaces).isEmpty || name == "." || name == ".." { return .empty }
        if name.contains("/") || name.contains(":") || name.contains("\0") { return .badName }
        if name.hasPrefix("."), !old.hasPrefix(".") { return .hidden }
        return name.utf8.count > longest ? .tooLong : nil
    }

    // MARK: What is taken

    /// Two names the disk takes for one: without case, and with accents written either way.
    public static func folded(_ name: String) -> String {
        if name.utf8.allSatisfy({ $0 < 0x80 }) { return name.lowercased() }
        return name.folding(options: .caseInsensitive, locale: nil).precomposedStringWithCanonicalMapping
    }

    /// For each, whether its new name is another's, on the disk or among the new ones. A name that is being left is free,
    /// so names can pass from one to another.
    static func collisions(_ wanted: [(folder: String, old: String, new: String)], taken: [String: [String]]) -> [Problem?] {
        var there: [String: [String: Int]] = [:]
        for (folder, names) in taken {
            var count: [String: Int] = [:]
            for name in names { count[folded(name), default: 0] += 1 }
            there[folder] = count
        }
        var given: [String: [String: Int]] = [:]
        for item in wanted {
            // One that keeps its name still has it.
            if item.old == item.new { continue }
            given[item.folder, default: [:]][folded(item.new), default: 0] += 1
            if let count = there[item.folder]?[folded(item.old)] { there[item.folder]?[folded(item.old)] = count - 1 }
        }
        // Also where the folder could not be listed, one that keeps its name is in the way.
        var kept: [String: Set<String>] = [:]
        for item in wanted where item.old == item.new { kept[item.folder, default: []].insert(folded(item.old)) }
        return wanted.map { item in
            guard item.old != item.new else { return nil }
            let key = folded(item.new)
            if given[item.folder]?[key] ?? 0 > 1 { return .duplicate }
            return there[item.folder]?[key] ?? 0 > 0 || kept[item.folder]?.contains(key) == true ? .taken : nil
        }
    }

    /// The folder of each path, and what is in those folders. One that cannot be listed, or that `skips`, is left out:
    /// renaming never overwrites whatever this says.
    public static func look(at paths: [String], skips: (String) -> Bool = { _ in false }) -> (folders: [String], taken: [String: [String]]) {
        var keys: [String: String] = [:], taken: [String: [String]] = [:]
        let folders = paths.map { path in
            let parent = PathForms.parent(path) ?? "/"
            if let key = keys[parent] { return key }
            // By which folder it is, since there may be several ways to one.
            var info = stat()
            let key = stat(parent, &info) == 0 ? "\(info.st_dev):\(info.st_ino)" : parent
            keys[parent] = key
            if taken[key] == nil, !skips(parent) { taken[key] = try? FileManager.default.contentsOfDirectory(atPath: parent) }
            return key
        }
        return (folders, taken)
    }

    // MARK: Paths

    /// Where something is once these have their new names. `names` are by the whole path as it was; an item inside a
    /// renamed folder goes along with it.
    public static func moved(_ path: String, _ names: [String: String]) -> String {
        guard !names.isEmpty, path.hasPrefix("/") else { return path }
        var old = "", new = ""
        for part in path.split(separator: "/") {
            old += "/" + part
            new += "/" + (names[old] ?? String(part))
        }
        return new.isEmpty ? path : new
    }

    /// The parts cut down to about this many letters. What did not change gives way first, from its middle, so the change
    /// stays in sight.
    public static func shortened(_ parts: [Part], to most: Int) -> [Part] {
        var parts = parts
        var over = parts.reduce(0) { $0 + $1.text.count } - most
        while over > 0 {
            guard let index = parts.indices.filter({ !parts[$0].isChanged && parts[$0].text.count > 9 }).max(by: { parts[$0].text.count < parts[$1].text.count }) else { break }
            let text = parts[index].text, keep = max(text.count - over - 1, 8)
            parts[index].text = text.prefix((keep + 1) / 2) + "\u{2026}" + text.suffix(keep / 2)
            over -= text.count - parts[index].text.count
        }
        return parts
    }

    // MARK: Dates

    /// The date a photo was taken, when that can be read here, and else the date the item was made. Nothing is downloaded.
    public static func date(of path: String, calendar: Calendar = .current) -> String? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        let isFile = info.st_mode & S_IFMT == S_IFREG
        if isFile, info.st_flags & UInt32(SF_DATALESS) == 0, PreviewKind.of((path as NSString).lastPathComponent) == .picture, let taken = dateTaken(path) { return taken }
        let parts = calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: TimeInterval(info.st_birthtimespec.tv_sec)))
        return written(parts.year, parts.month, parts.day)
    }

    private static func dateTaken(_ path: String) -> String? {
        withDownloads(allowed: false) {
            guard let source = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, nil),
                let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                let exif = facts[kCGImagePropertyExifDictionary] as? [CFString: Any],
                let taken = exif[kCGImagePropertyExifDateTimeOriginal] as? String
            else { return nil }
            // As the camera wrote it, `2026:12:27 10:20:00`, which is the date where it was taken.
            let numbers = taken.prefix(10).split(separator: ":").map { Int($0) }
            return numbers.count == 3 ? written(numbers[0], numbers[1], numbers[2]) : nil
        }
    }

    private static func written(_ year: Int?, _ month: Int?, _ day: Int?) -> String? {
        guard let year, let month, let day, year > 0, (1...12).contains(month), (1...31).contains(day) else { return nil }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
}
