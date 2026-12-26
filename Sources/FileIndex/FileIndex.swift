import Darwin
import Foundation
import Synchronization

public struct Hit: Equatable, Sendable {
    public var path: String
    public var name: String
    public var isFolder: Bool
    public var kind: MatchKind
    var score: Int

    public init(path: String, name: String, isFolder: Bool, kind: MatchKind, score: Int = 0) {
        (self.path, self.name, self.isFolder, self.kind, self.score) = (path, name, isFolder, kind, score)
    }
}

/// What the person's past choices say about this search.
public struct UsageSignal: Sendable {
    /// From 0 to 1 for each item used, by path.
    public var items: [String: Double]
    /// What was chosen before for this same text.
    public var picked: String?

    public init(items: [String: Double] = [:], picked: String? = nil) {
        self.items = items
        self.picked = picked
    }
}

public struct SearchResults: Sendable {
    public enum Group: Sendable { case here, deeper, elsewhere }

    public var here: [Hit] = []
    public var deeper: [Hit] = []
    public var elsewhere: [Hit] = []

    public init(here: [Hit] = [], deeper: [Hit] = [], elsewhere: [Hit] = []) {
        (self.here, self.deeper, self.elsewhere) = (here, deeper, elsewhere)
    }

    /// Nearest first, except that an obvious match further away beats only weak ones nearby.
    public var groups: [(group: Group, hits: [Hit])] {
        var result: [(group: Group, hits: [Hit])] = [(.here, here), (.deeper, deeper), (.elsewhere, elsewhere)].filter { !$0.1.isEmpty }
        func isPicked(_ hit: Hit) -> Bool { hit.score >= Score.picked }
        if let index = result.firstIndex(where: { isPicked($0.hits[0]) })
            ?? (result.first.map { $0.hits[0].kind < .wordStart } == true ? result.firstIndex { $0.hits[0].kind >= .prefix } : nil),
            result[..<index].allSatisfy({ $0.hits[0].kind < .wordStart || isPicked(result[index].hits[0]) }) {
            result.insert(result.remove(at: index), at: 0)
        }
        return result
    }

    public var isEmpty: Bool { here.isEmpty && deeper.isEmpty && elsewhere.isEmpty }
}

enum Score {
    /// Each kind of match is worth more than everything below it can add up to.
    static let step = 1000
    static let picked = 100_000
    static let usage = 700.0
    static let folder = 12

    /// `extra` is how many letters the name has beyond the text. An exact match may only add the extension, which costs nothing.
    static func name(_ kind: MatchKind, extra: Int) -> Int { (kind.rawValue + 1) * step - (kind == .exact ? 0 : min(max(extra, 0), 40) * 3) }
    static func place(depth: Int, isFolder: Bool) -> Int { (isFolder ? folder : 0) - min(depth, 14) * 8 }
}

/// The names on this Mac and the changes since they were read.
public final class FileIndex: Sendable {
    struct Added: Sendable {
        var folder: String
        var name: String
        var folded: [UInt8]
        var mask: UInt64
        var flags: ItemFlags
        var fileID: UInt64
        var depth: Int

        init(folder: String, name: String, flags: ItemFlags, fileID: UInt64, home: String) {
            (self.folder, self.name, self.flags, self.fileID) = (folder, name, flags, fileID)
            folded = Letters.fold(name)
            mask = Letters.mask(folded)
            depth = folder.utf8.dropFirst(home.utf8.count).count { $0 == 0x2F } + 1
        }

        var path: String { folder + "/" + name }
    }

    struct State: Sendable {
        var snapshot: Snapshot?
        /// One bit for each entry that is gone.
        var dead: [UInt64] = []
        var deadCount = 0
        /// By folder, then by name.
        var added: [String: [String: Added]] = [:]
        var addedCount = 0

        @inline(__always)
        func isDead(_ entry: Int) -> Bool { dead[entry >> 6] & (1 << UInt64(entry & 63)) != 0 }

        /// The entry of something still there.
        func find(_ path: String) -> Int? {
            guard let entry = snapshot?.find(path), !isDead(entry) else { return nil }
            return entry
        }

        func flags(_ path: String) -> ItemFlags? {
            if let entry = find(path) { return snapshot?.itemFlags(entry) }
            let (folder, name) = split(path)
            return added[folder]?[name]?.flags
        }
    }

    let state = Mutex(State())

    public init() {}

    public var count: Int {
        state.withLock { state in (state.snapshot?.count ?? 0) - state.deadCount + state.addedCount }
    }

    public func replace(with snapshot: Snapshot?) {
        state.withLock {
            $0 = State(snapshot: snapshot, dead: [UInt64](repeating: 0, count: ((snapshot?.header.entries ?? 0) + 63) / 64))
        }
    }

    // MARK: Search

    /// `folder` is where the person is: what is in it, and under it, comes back apart from the rest.
    /// With `contents`, what is directly in the folder comes from the disk and not from the index, which leaves some out.
    public func search(
        _ query: Query, in folder: String? = nil, contents: FolderContents? = nil, limit: Int = 50, usage: UsageSignal = UsageSignal()
    ) -> SearchResults {
        guard !query.isEmpty else { return SearchResults() }
        let state = state.withLock { $0 }
        // Before anything has been read, the folder itself can still be searched.
        let snapshot = state.snapshot ?? Self.nothing
        let place = Place(folder, state: state, snapshot: snapshot)
        var tops = Self.scan([query], state: state, snapshot: snapshot, place: place, limit: limit)
        if let contents { tops[0] = Self.matches([query], in: contents, home: snapshot.home, limit: limit) }
        Self.merge(usage, query: query, state: state, snapshot: snapshot, place: place, into: &tops)
        if tops.allSatisfy(\.isEmpty) {
            tops = Self.scan(query.swaps, swapped: true, state: state, snapshot: snapshot, place: place, limit: limit)
            if let contents { tops[0] = Self.matches(query.swaps, swapped: true, in: contents, home: snapshot.home, limit: limit) }
        }
        for index in tops.indices {
            tops[index].sort { $0.score != $1.score ? $0.score > $1.score : $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            tops[index].removeSubrange(min(limit, tops[index].count)...)
        }
        return SearchResults(here: tops[0], deeper: tops[1], elsewhere: tops[2])
    }

    /// Whether what is under a folder can be found. False for skipped folders, other drives and anything outside home.
    public func searches(_ folder: String) -> Bool {
        state.withLock { state in
            guard let snapshot = state.snapshot else { return false }
            if folder == snapshot.home { return true }
            guard let flags = state.flags(folder) else { return false }
            return flags.contains(.folder) && !flags.contains(.closed)
        }
    }

    private static let nothing = {
        var builder = SnapshotBuilder()
        return builder.snapshot(rules: IndexRules(home: NSHomeDirectory()), eventID: 0)
    }()

    private static func matches(_ queries: [Query], swapped: Bool = false, in contents: FolderContents, home: String, limit: Int) -> [Hit] {
        guard let first = queries.first else { return [] }
        let base = contents.path == "/" ? "" : contents.path
        var hits: [Hit] = []
        for item in contents.items where first.wantsDot || !item.isHidden {
            for query in queries {
                guard let kind = match(query, item.name, item.folded, item.mask, folder: contents.path, home: home),
                    !swapped || kind >= .wordStart else { continue }
                let shown = swapped ? .swapped : kind
                let score = Score.name(shown, extra: item.folded.count - query.bytes.count) + Score.place(depth: 1, isFolder: item.isFolder)
                hits.append(Hit(path: base + "/" + item.name, name: item.name, isFolder: item.isFolder, kind: shown, score: score))
                break
            }
        }
        hits.sort { $0.score > $1.score }
        return Array(hits.prefix(limit))
    }

    private struct Place {
        let folder: String?
        /// The folder's number, when the index has it.
        var number = -1
        var range = 0..<0

        init(_ folder: String?, state: State, snapshot: Snapshot) {
            self.folder = folder
            guard let folder, let entry = state.find(folder), let number = snapshot.folderNumber(entry) else { return }
            self.number = number
            range = entry + 1..<Int(snapshot.end[entry])
        }

        func group(ofItemIn parent: String) -> Int {
            guard let folder else { return 2 }
            return parent == folder ? 0 : parent.hasPrefix(folder + "/") ? 1 : 2
        }
    }

    private static func scan(
        _ queries: [Query], swapped: Bool = false, state: State, snapshot: Snapshot, place: Place, limit: Int
    ) -> [[Hit]] {
        var result: [[Hit]] = [[], [], []]
        guard let query = queries.first else { return result }
        let raw = queries.map(\.raw)
        let length = query.bytes.count
        // Only with several words can a folder's name help.
        let several = query.raw.count > 1
        let names = Column<Int16>(snapshot.header.names)
        let held = Column<UInt8>(several ? names.count : 0)
        let starting = Column<UInt8>(several ? names.count : 0)
        let inherited = Column<UInt8>(several ? snapshot.header.folders : 0)
        defer {
            names.free()
            held.free()
            starting.free()
            inherited.free()
        }

        withExtendedLifetime(queries) {
            parallel(names.count) { range in
                raw.withUnsafeBufferPointer { raw in
                    for id in range {
                        let mask = snapshot.masks[id]
                        for query in raw {
                            if !several, mask & query.whole.mask != query.whole.mask { continue }
                            let folded = snapshot.foldedName(id)
                            if folded.isEmpty { continue }
                            let found = Matcher.match(query, folded, snapshot.originalName(id), mask: mask)
                            guard found.held != 0, !swapped || found.kind >= .wordStart else { continue }
                            names[id] = Int16(Score.name(swapped ? .swapped : found.kind, extra: folded.count - length))
                            if several {
                                held[id] = found.held
                                starting[id] = found.starting
                            }
                            break
                        }
                    }
                }
            }
        }

        // A folder passes on the words it and the folders above it account for. Parents come first, so once is enough.
        if several {
            for number in 1..<max(snapshot.header.folders, 1) {
                let entry = Int(snapshot.folderEntry[number])
                inherited[number] = inherited[Int(snapshot.parent[entry])] | starting[Int(snapshot.nameID[entry])]
            }
        }

        let gathered = Mutex<[Top]>([])
        let everything = query.raw.all
        let wantsDot = query.wantsDot
        let hasDead = state.deadCount > 0
        let (here, under) = (place.number, place.range)
        parallel(snapshot.header.entries) { range in
            var tops = (Top(limit: limit), Top(limit: limit), Top(limit: limit))
            for entry in range {
                let id = Int(snapshot.nameID[entry])
                let base = names[id]
                if base == 0 { continue }
                let parent = Int(snapshot.parent[entry])
                if several, held[id] | inherited[parent] != everything { continue }
                let flags = snapshot.itemFlags(entry)
                if flags.contains(.dot), !wantsDot { continue }
                if hasDead, state.isDead(entry) { continue }
                let score = Int(base) + Score.place(depth: Int(snapshot.folderDepth[parent]) + 1, isFolder: flags.contains(.folder))
                if parent == here { tops.0.insert(score, entry) } else if under.contains(entry) { tops.1.insert(score, entry) } else { tops.2.insert(score, entry) }
            }
            gathered.withLock { $0 += [tops.0, tops.1, tops.2] }
        }
        let all = gathered.withLock { $0 }
        for group in 0..<3 {
            var top = Top(limit: limit)
            for index in stride(from: group, to: all.count, by: 3) { all[index].items.forEach { top.insert($0.score, $0.entry) } }
            result[group] = top.items.map { item in
                Hit(path: snapshot.path(item.entry), name: snapshot.name(item.entry), isFolder: snapshot.itemFlags(item.entry).contains(.folder),
                    kind: kind(ofScore: item.score), score: item.score)
            }
        }

        // Changes since the index was made. Like above, only the best become hits: building and sorting all of them is what costs.
        var changed: [(item: Added, kind: MatchKind)] = []
        var tops = [Top(limit: limit), Top(limit: limit), Top(limit: limit)]
        for (folder, items) in state.added {
            let group = place.group(ofItemIn: folder)
            for item in items.values where wantsDot || !item.flags.contains(.dot) {
                for query in queries where several || item.mask & query.raw.whole.mask == query.raw.whole.mask {
                    guard let kind = match(query, item.name, item.folded, item.mask, folder: folder, home: snapshot.home),
                        !swapped || kind >= .wordStart else { continue }
                    let score = Score.name(swapped ? .swapped : kind, extra: item.folded.count - length)
                        + Score.place(depth: item.depth, isFolder: item.flags.contains(.folder))
                    tops[group].insert(score, changed.count)
                    changed.append((item, swapped ? .swapped : kind))
                    break
                }
            }
        }
        for group in 0..<3 {
            result[group] += tops[group].items.map { found in
                let (item, kind) = changed[found.entry]
                return Hit(path: item.path, name: item.name, isFolder: item.flags.contains(.folder), kind: kind, score: found.score)
            }
        }
        return result
    }

    private static func kind(ofScore score: Int) -> MatchKind {
        // Penalties stay below one step, so rounding up gives the kind back.
        MatchKind(rawValue: min((score - Score.folder + Score.step - 1) / Score.step - 1, MatchKind.exact.rawValue)) ?? .inside
    }

    /// One name with the folders above it, for the few items outside the main loop.
    private static func match(_ query: Query, _ name: String, _ folded: [UInt8], _ mask: UInt64, folder: String, home: String) -> MatchKind? {
        let all = query.raw.all
        if query.raw.count == 1, mask & query.raw.whole.mask != query.raw.whole.mask { return nil }
        let found = query.find(in: name, folded: folded)
        if found.held == 0 { return nil }
        if found.held == all { return found.kind }
        var held = found.held
        for part in folder.dropFirst(folder.hasPrefix(home) ? home.count : 0).split(separator: "/") {
            let part = String(part)
            held |= query.find(in: part, folded: Letters.fold(part)).starting
        }
        return held == all ? found.kind : nil
    }

    /// Used items are few, so they are matched one by one, whether or not they made the lists.
    private static func merge(
        _ usage: UsageSignal, query: Query, state: State, snapshot: Snapshot, place: Place, into tops: inout [[Hit]]
    ) {
        var items = usage.items
        if let picked = usage.picked, items[picked] == nil { items[picked] = 0 }
        for (path, use) in items {
            let (folder, name) = split(path)
            guard !name.isEmpty, query.wantsDot || !name.hasPrefix(".") else { continue }
            let folded = Letters.fold(name)
            guard let kind = match(query, name, folded, Letters.mask(folded), folder: folder, home: snapshot.home) else { continue }
            guard let flags = state.flags(path) ?? flagsOnDisk(path, home: snapshot.home) else { continue }
            let depth = folder.utf8.dropFirst(folder.hasPrefix(snapshot.home) ? snapshot.home.utf8.count : 0).count { $0 == 0x2F } + 1
            var score = Score.name(kind, extra: folded.count - query.bytes.count)
                + Score.place(depth: depth, isFolder: flags.contains(.folder)) + Int(Score.usage * min(max(use, 0), 1))
            if path == usage.picked { score += Score.picked }
            let group = place.group(ofItemIn: folder)
            tops[group].removeAll { $0.path == path }
            tops[group].append(Hit(path: path, name: name, isFolder: flags.contains(.folder), kind: kind, score: score))
        }
    }

    /// For used items the index does not cover. Never on another drive, which may not answer.
    private static func flagsOnDisk(_ path: String, home: String) -> ItemFlags? {
        var info = stat()
        guard !path.hasPrefix("/Volumes/"), lstat(path, &info) == 0 else { return nil }
        let isFolder = info.st_mode & S_IFMT == S_IFDIR
        return !isFolder ? [] : IndexRules.isPackage(split(path).name) ? .package : .folder
    }

    /// Splits the work across the cores; small jobs stay on this one.
    private static func parallel(_ count: Int, _ body: @Sendable (Range<Int>) -> Void) {
        let size = max(16_384, (count + 31) / 32)
        let chunks = (count + size - 1) / size
        if chunks <= 1 { return body(0..<count) }
        DispatchQueue.concurrentPerform(iterations: chunks) { body($0 * size..<min(($0 + 1) * size, count)) }
    }
}

func split(_ path: String) -> (folder: String, name: String) {
    guard let slash = path.utf8.lastIndex(of: 0x2F) else { return ("", path) }
    return (String(path[..<slash]), String(path[path.utf8.index(after: slash)...]))
}

/// A zeroed column the scanning threads write to, each in its own range. Freed by hand, so no thread counts references.
private struct Column<Element: BitwiseCopyable>: @unchecked Sendable {
    let count: Int
    private let storage: UnsafeMutablePointer<Element>

    init(_ count: Int) {
        self.count = count
        storage = calloc(max(count, 1), MemoryLayout<Element>.stride)!.assumingMemoryBound(to: Element.self)
    }

    func free() { Darwin.free(storage) }

    @inline(__always)
    subscript(index: Int) -> Element {
        get { storage[index] }
        nonmutating set { storage[index] = newValue }
    }
}

/// The best few, best first.
private struct Top: Sendable {
    let limit: Int
    private(set) var items: [(score: Int, entry: Int)] = []

    init(limit: Int) { self.limit = limit }

    @inline(__always)
    mutating func insert(_ score: Int, _ entry: Int) {
        if items.count == limit {
            guard let last = items.last, score > last.score else { return }
            items.removeLast()
        }
        var low = 0, high = items.count
        while low < high {
            let middle = (low + high) / 2
            if items[middle].score >= score { low = middle + 1 } else { high = middle }
        }
        items.insert((score, entry), at: low)
    }
}
