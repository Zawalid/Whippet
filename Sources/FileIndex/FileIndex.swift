import Darwin
import Foundation
import Synchronization

public struct Hit: Equatable, Sendable {
    public var path: String
    public var name: String
    public var isFolder: Bool
    public var kind: MatchKind
    /// When it changed, for a search that asked about dates.
    public var date: Date?
    var score: Int

    public init(path: String, name: String, isFolder: Bool, kind: MatchKind, score: Int = 0, date: Date? = nil) {
        (self.path, self.name, self.isFolder, self.kind, self.score, self.date) = (path, name, isFolder, kind, score, date)
    }
}

/// A file as the index knows it.
public struct IndexedFile: Equatable, Sendable {
    public var path: String
    /// In seconds since 1970.
    public var changed: UInt32

    public init(path: String, changed: UInt32) { (self.path, self.changed) = (path, changed) }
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
        var changed: UInt32
        var depth: Int

        init(folder: String, name: String, flags: ItemFlags, fileID: UInt64, changed: UInt32, home: String) {
            (self.folder, self.name, self.flags, self.fileID, self.changed) = (folder, name, flags, fileID, changed)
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
        /// Dates of entries that changed since.
        var dates: [Int: UInt32] = [:]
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
    /// With a filter the text may be empty; then the newest come first. `newestFirst` lets the date decide between
    /// matches of the same kind in `contents`.
    public func search(
        _ query: Query, in folder: String? = nil, contents: FolderContents? = nil, limit: Int = 50, usage: UsageSignal = UsageSignal(),
        filter: SearchFilter? = nil, newestFirst: Bool = false
    ) -> SearchResults {
        guard !query.isEmpty || filter != nil else { return SearchResults() }
        let filter = filter.map(NameFilter.init)
        let state = state.withLock { $0 }
        // Before anything has been read, the folder itself can still be searched.
        let snapshot = state.snapshot ?? Self.nothing
        let place = Place(folder, state: state, snapshot: snapshot)
        var tops = Self.scan([query], state: state, snapshot: snapshot, place: place, limit: limit, filter: filter)
        if let contents { tops[0] = Self.matches([query], in: contents, home: snapshot.home, limit: limit, filter: filter, newestFirst: newestFirst) }
        if !query.isEmpty { Self.merge(usage, query: query, state: state, snapshot: snapshot, place: place, filter: filter, into: &tops) }
        if tops.allSatisfy(\.isEmpty) {
            tops = Self.scan(query.swaps, swapped: true, state: state, snapshot: snapshot, place: place, limit: limit, filter: filter)
            if let contents { tops[0] = Self.matches(query.swaps, swapped: true, in: contents, home: snapshot.home, limit: limit, filter: filter, newestFirst: newestFirst) }
        }
        let isByDate = query.isEmpty
        for index in tops.indices {
            if isByDate || index == 0 && newestFirst {
                func isPicked(_ hit: Hit) -> Bool { hit.score >= Score.picked }
                tops[index].sort {
                    if !isByDate, isPicked($0) != isPicked($1) { return isPicked($0) }
                    if !isByDate, $0.kind != $1.kind { return $0.kind > $1.kind }
                    return ($0.date ?? .distantPast, $1.path) > ($1.date ?? .distantPast, $0.path)
                }
                tops[index].removeSubrange(min(limit, tops[index].count)...)
                continue
            }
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

    /// Every file it knows with one of these endings, in small letters. Nothing in the folders that `omits` names, by path.
    public func files(endingIn endings: Set<String>, omits: (String) -> Bool = { _ in false }) -> [IndexedFile] {
        let state = state.withLock { $0 }
        var found: [IndexedFile] = []
        func fits(_ name: [UInt8]) -> Bool {
            guard let dot = name.lastIndex(of: 0x2E), dot > 0, name.count - dot <= 12 else { return false }
            return endings.contains(String(decoding: name[(dot + 1)...], as: UTF8.self))
        }
        if let snapshot = state.snapshot {
            let names = (0..<snapshot.header.names).map { id in snapshot.foldedName(id).withMemoryRebound(to: UInt8.self) { fits(Array($0)) } }
            var entry = 1
            while entry < snapshot.header.entries {
                let flags = snapshot.itemFlags(entry)
                if flags.contains(.folder) {
                    entry = state.isDead(entry) || flags.contains(.closed) || omits(snapshot.path(entry)) ? max(Int(snapshot.end[entry]), entry + 1) : entry + 1
                    continue
                }
                if names[Int(snapshot.nameID[entry])], flags.isPlainFile, !state.isDead(entry) {
                    found.append(IndexedFile(path: snapshot.path(entry), changed: state.changed(entry, in: snapshot)))
                }
                entry += 1
            }
        }
        for item in state.added.values.flatMap(\.values) where item.flags.isPlainFile && fits(Letters.fold(item.name)) {
            var folder = item.folder
            while folder.count > (state.snapshot?.home.count ?? 0), !omits(folder) { folder = String(folder[..<(folder.lastIndex(of: "/") ?? folder.startIndex)]) }
            guard folder.count <= (state.snapshot?.home.count ?? 0) else { continue }
            found.append(IndexedFile(path: item.path, changed: item.changed))
        }
        return found
    }

    /// The files under a folder that changed or came there last, newest first, as far as the index knows. Hidden ones are left out, and what
    /// `omits` names: a folder with all that is in it, or one file.
    public func latest(under folder: String, limit: Int, omits: (_ path: String, _ isFolder: Bool) -> Bool) -> [IndexedFile] {
        let state = state.withLock { $0 }
        var found: [IndexedFile] = []
        var top = Top(limit: limit)
        if let snapshot = state.snapshot, let start = state.find(folder) {
            var entry = start + 1
            while entry < Int(snapshot.end[start]) {
                let flags = snapshot.itemFlags(entry)
                let isLeftOut = flags.contains(.dot) || state.isDead(entry)
                if flags.contains(.folder) {
                    entry = isLeftOut || flags.contains(.closed) || omits(snapshot.path(entry), true) ? max(Int(snapshot.end[entry]), entry + 1) : entry + 1
                    continue
                }
                let changed = Int(state.changed(entry, in: snapshot))
                // Only those that would be kept are asked about, which takes their whole path.
                if !isLeftOut, flags.isPlainFile, top.items.count < limit || changed > top.items[top.items.count - 1].score, !omits(snapshot.path(entry), false) { top.insert(changed, entry) }
                entry += 1
            }
            found = top.items.map { IndexedFile(path: snapshot.path($0.entry), changed: UInt32($0.score)) }
        }
        // What came since the index was made.
        for item in state.added.values.flatMap(\.values) where item.flags.isPlainFile && !item.flags.contains(.dot) && item.path.hasPrefix(folder + "/") {
            var above = item.folder
            while above.count > folder.count, !(above as NSString).lastPathComponent.hasPrefix("."), !omits(above, true) { above = String(above[..<(above.lastIndex(of: "/") ?? above.startIndex)]) }
            if above == folder, !omits(item.path, false) { found.append(IndexedFile(path: item.path, changed: item.changed)) }
        }
        return Array(found.sorted { $0.changed != $1.changed ? $0.changed > $1.changed : $0.path < $1.path }.prefix(limit))
    }

    /// The folders it knows that hold something with this name. That itself need not be in the index: the disk is asked.
    public func folders(holding name: String) -> [String] {
        let state = state.withLock { $0 }
        @Sendable func holds(_ path: String) -> Bool {
            var info = stat()
            return lstat(path + "/" + name, &info) == 0
        }
        let parts = Mutex<[Int: [String]]>([:])
        if let snapshot = state.snapshot {
            let count = snapshot.header.entries
            let step = count / 32 + 1
            // Asking the disk about every folder takes most of a second, one after another.
            DispatchQueue.concurrentPerform(iterations: 32) { part in
                var some: [String] = []
                for entry in max(part * step, 1)..<max(min((part + 1) * step, count), part * step, 1) {
                    let flags = snapshot.itemFlags(entry)
                    guard flags.contains(.folder), !flags.contains(.closed), !state.isDead(entry) else { continue }
                    let path = snapshot.path(entry)
                    if holds(path) { some.append(path) }
                }
                parts.withLock { $0[part] = some }
            }
        }
        var found = parts.withLock { parts in parts.sorted { $0.key < $1.key }.flatMap(\.value) }
        for item in state.added.values.flatMap(\.values) where item.flags.contains(.folder) && !item.flags.contains(.closed) && holds(item.path) { found.append(item.path) }
        return found
    }

    private static let nothing = {
        var builder = SnapshotBuilder()
        return builder.snapshot(rules: IndexRules(home: NSHomeDirectory()), eventID: 0)
    }()

    private static func matches(_ queries: [Query], swapped: Bool = false, in contents: FolderContents, home: String, limit: Int, filter: NameFilter?, newestFirst: Bool) -> [Hit] {
        guard let first = queries.first else { return [] }
        let base = contents.path == "/" ? "" : contents.path
        var hits: [Hit] = []
        for item in contents.items where first.wantsDot || !item.isHidden || filter?.isWhole(item.folded) == true {
            if let filter, !filter.fits(item.folded) || !filter.fits(isFolder: item.isFolder) || !filter.filter.contains(item.changed ?? .distantPast) { continue }
            for query in queries {
                guard let kind = query.isEmpty ? .inside : match(query, item.name, item.folded, item.mask, folder: contents.path, home: home),
                    !swapped || kind >= .wordStart else { continue }
                let shown = swapped ? .swapped : kind
                let score = Score.name(shown, extra: item.folded.count - query.bytes.count) + Score.place(depth: 1, isFolder: item.isFolder)
                hits.append(Hit(path: base + "/" + item.name, name: item.name, isFolder: item.isFolder, kind: shown, score: score, date: item.changed))
                break
            }
        }
        // Sorted by date later, when all of them are still needed.
        if newestFirst || first.isEmpty { return hits }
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
        _ queries: [Query], swapped: Bool = false, state: State, snapshot: Snapshot, place: Place, limit: Int, filter: NameFilter?
    ) -> [[Hit]] {
        var result: [[Hit]] = [[], [], []]
        guard let query = queries.first else { return result }
        let raw = queries.map(\.raw)
        let length = query.bytes.count
        // The index has the dates to the second, a moment behind the disk. The disk is asked about the few that are left.
        let needsDates = filter.map { query.isEmpty || $0.filter.since != nil || $0.filter.before != nil } ?? false
        let isByDate = query.isEmpty
        // By date the newest are the best. More are kept than wanted, since some may be gone.
        let found = !needsDates ? limit : isByDate ? limit * 4 : dateLimit
        let dates = needsDates ? state.dates(in: snapshot) : nil
        defer { dates?.free() }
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
                            // With only a filter every name matches. `held` may not be zero, which means no match.
                            let found = query.whole.count == 0 ? Matcher.Found(kind: .inside, held: 1, starting: 0) : Matcher.match(query, folded, snapshot.originalName(id), mask: mask)
                            guard found.held != 0, !swapped || found.kind >= .wordStart else { continue }
                            names[id] = Int16(Score.name(swapped ? .swapped : found.kind, extra: folded.count - length))
                            if several {
                                held[id] = found.held
                                starting[id] = found.starting
                            }
                            if let filter, !filter.fits(folded) { names[id] = 0 }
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
            var tops = (Top(limit: found), Top(limit: found), Top(limit: found))
            for entry in range {
                let id = Int(snapshot.nameID[entry])
                let base = names[id]
                if base == 0 { continue }
                let parent = Int(snapshot.parent[entry])
                if several, held[id] | inherited[parent] != everything { continue }
                let flags = snapshot.itemFlags(entry)
                if flags.contains(.dot), !wantsDot, filter?.isWhole(snapshot.foldedName(id)) != true { continue }
                if let filter, !filter.fits(isFolder: flags.contains(.folder)) { continue }
                if hasDead, state.isDead(entry) { continue }
                if let dates, let filter, !filter.fits(changed: dates[entry]) { continue }
                let score = isByDate ? Int(dates?[entry] ?? 0) : Int(base) + Score.place(depth: Int(snapshot.folderDepth[parent]) + 1, isFolder: flags.contains(.folder))
                if parent == here { tops.0.insert(score, entry) } else if under.contains(entry) { tops.1.insert(score, entry) } else { tops.2.insert(score, entry) }
            }
            gathered.withLock { $0 += [tops.0, tops.1, tops.2] }
        }
        let all = gathered.withLock { $0 }
        for group in 0..<3 {
            var top = Top(limit: found)
            for index in stride(from: group, to: all.count, by: 3) { all[index].items.forEach { top.insert($0.score, $0.entry) } }
            if needsDates, let filter {
                result[group] = dated(top.best, filter.filter, isByDate: isByDate, limit: limit) { snapshot.path($0) }.map { item in
                    Hit(path: item.path, name: snapshot.name(item.entry), isFolder: snapshot.itemFlags(item.entry).contains(.folder),
                        kind: isByDate ? .inside : kind(ofScore: item.score), score: isByDate ? 0 : item.score, date: item.date)
                }
                continue
            }
            result[group] = top.items.map { item in
                Hit(path: snapshot.path(item.entry), name: snapshot.name(item.entry), isFolder: snapshot.itemFlags(item.entry).contains(.folder),
                    kind: kind(ofScore: item.score), score: item.score)
            }
        }

        // Changes since the index was made. Like above, only the best become hits: building and sorting all of them is what costs.
        var changed: [(item: Added, kind: MatchKind)] = []
        var tops = [Top(limit: found), Top(limit: found), Top(limit: found)]
        for (folder, items) in state.added {
            let group = place.group(ofItemIn: folder)
            for item in items.values where wantsDot || !item.flags.contains(.dot) || filter?.isWhole(item.folded) == true {
                if let filter, !filter.fits(item.folded) || !filter.fits(isFolder: item.flags.contains(.folder)) || needsDates && !filter.fits(changed: item.changed) { continue }
                for query in queries where several || item.mask & query.raw.whole.mask == query.raw.whole.mask {
                    guard let kind = query.isEmpty ? .inside : match(query, item.name, item.folded, item.mask, folder: folder, home: snapshot.home),
                        !swapped || kind >= .wordStart else { continue }
                    let score = isByDate ? Int(item.changed) : Score.name(swapped ? .swapped : kind, extra: item.folded.count - length)
                        + Score.place(depth: item.depth, isFolder: item.flags.contains(.folder))
                    tops[group].insert(score, changed.count)
                    changed.append((item, swapped ? .swapped : kind))
                    break
                }
            }
        }
        for group in 0..<3 {
            if needsDates, let filter {
                let changed = changed
                result[group] += dated(tops[group].best, filter.filter, isByDate: isByDate, limit: limit) { changed[$0].item.path }.map { found in
                    let (item, kind) = changed[found.entry]
                    return Hit(path: found.path, name: item.name, isFolder: item.flags.contains(.folder), kind: kind, score: isByDate ? 0 : found.score, date: found.date)
                }
                continue
            }
            result[group] += tops[group].items.map { found in
                let (item, kind) = changed[found.entry]
                return Hit(path: item.path, name: item.name, isFolder: item.flags.contains(.folder), kind: kind, score: found.score)
            }
        }
        return result
    }

    /// More than this many names are not asked for their dates; the best of them are.
    private static let dateLimit = 20_000

    /// Asks the disk when each one changed and keeps the best few in time.
    private static func dated(
        _ items: [(score: Int, entry: Int)], _ filter: SearchFilter, isByDate: Bool, limit: Int, path: @Sendable (Int) -> String
    ) -> [(score: Int, entry: Int, path: String, date: Date)] {
        let gathered = Mutex<[(score: Int, entry: Int, path: String, date: Date)]>([])
        let size = max(256, (items.count + 31) / 32)
        DispatchQueue.concurrentPerform(iterations: (items.count + size - 1) / size) { part in
            var kept: [(score: Int, entry: Int, path: String, date: Date)] = []
            for item in items[part * size..<min((part + 1) * size, items.count)] {
                let path = path(item.entry)
                if let date = changedDate(path), filter.contains(date) { kept.append((item.score, item.entry, path, date)) }
            }
            gathered.withLock { $0 += kept }
        }
        let all = gathered.withLock { $0 }
        return Array((isByDate ? all.sorted { $0.date > $1.date } : all.sorted { $0.score > $1.score }).prefix(limit))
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
        _ usage: UsageSignal, query: Query, state: State, snapshot: Snapshot, place: Place, filter: NameFilter?, into tops: inout [[Hit]]
    ) {
        var items = usage.items
        if let picked = usage.picked, items[picked] == nil { items[picked] = 0 }
        for (path, use) in items {
            let (folder, name) = split(path)
            guard !name.isEmpty, query.wantsDot || !name.hasPrefix(".") else { continue }
            let folded = Letters.fold(name)
            guard let kind = match(query, name, folded, Letters.mask(folded), folder: folder, home: snapshot.home) else { continue }
            guard let flags = state.flags(path) ?? flagsOnDisk(path, home: snapshot.home) else { continue }
            var date: Date?
            if let filter {
                guard filter.fits(folded), filter.fits(isFolder: flags.contains(.folder)) else { continue }
                if filter.filter.since != nil || filter.filter.before != nil {
                    date = changedDate(path)
                    guard let date, filter.filter.contains(date) else { continue }
                }
            }
            let depth = folder.utf8.dropFirst(folder.hasPrefix(snapshot.home) ? snapshot.home.utf8.count : 0).count { $0 == 0x2F } + 1
            var score = Score.name(kind, extra: folded.count - query.bytes.count)
                + Score.place(depth: depth, isFolder: flags.contains(.folder)) + Int(Score.usage * min(max(use, 0), 1))
            if path == usage.picked { score += Score.picked }
            let group = place.group(ofItemIn: folder)
            date = date ?? tops[group].first { $0.path == path }?.date
            tops[group].removeAll { $0.path == path }
            tops[group].append(Hit(path: path, name: name, isFolder: flags.contains(.folder), kind: kind, score: score, date: date))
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
struct Column<Element: BitwiseCopyable>: @unchecked Sendable {
    let count: Int
    private let storage: UnsafeMutablePointer<Element>

    init(_ count: Int) {
        self.count = count
        storage = calloc(max(count, 1), MemoryLayout<Element>.stride)!.assumingMemoryBound(to: Element.self)
    }

    func free() { Darwin.free(storage) }

    init(copying source: UnsafePointer<Element>, _ count: Int) {
        self.init(count)
        storage.update(from: source, count: count)
    }

    @inline(__always)
    subscript(index: Int) -> Element {
        get { storage[index] }
        nonmutating set { storage[index] = newValue }
    }
}

/// The best few, best first. When many are wanted, keeping them in order would cost more than the search, so they are
/// only collected, and `best` sorts them.
struct Top: Sendable {
    let limit: Int
    private(set) var items: [(score: Int, entry: Int)] = []
    private let isMany: Bool

    init(limit: Int) { (self.limit, isMany) = (limit, limit > 1000) }

    /// Counts how often each score occurs, since sorting a million matches takes longer than finding them.
    var best: [(score: Int, entry: Int)] {
        if items.count <= limit { return items }
        let highest = Score.step * 10
        func place(_ score: Int) -> Int { min(max(score, 0), highest) }
        var counts = [Int](repeating: 0, count: highest + 1)
        for item in items { counts[place(item.score)] += 1 }
        var (lowest, room) = (highest, limit)
        while lowest > 0, counts[lowest] <= room {
            room -= counts[lowest]
            lowest -= 1
        }
        var kept: [(score: Int, entry: Int)] = []
        kept.reserveCapacity(limit)
        for item in items {
            let score = place(item.score)
            if score > lowest { kept.append(item) } else if score == lowest, room > 0 {
                kept.append(item)
                room -= 1
            }
        }
        return kept
    }

    @inline(__always)
    mutating func insert(_ score: Int, _ entry: Int) {
        if isMany { return items.append((score, entry)) }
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
