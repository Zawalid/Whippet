import Foundation

/// How much room everything in a folder takes on this Mac, however deep, read from the disk once by several threads.
/// What shares its room, as copies and hard links do, counts once wherever it is looked at from. What a copy that was
/// changed since still shares with its original cannot be told, so it counts in full.
public final class SpaceWeigher: @unchecked Sendable {
    public struct Weight: Equatable, Sendable {
        /// Room really taken, which for what is only in the cloud is nothing.
        public var bytes: Int64 = 0
        /// What deleting it would give back.
        public var free: Int64 = 0
        /// With every copy counted in full, as Finder does.
        public var looks: Int64 = 0
        /// Kept by a snapshot of Time Machine until that is gone.
        public var held: Int64 = 0
        /// The size of what is only in the cloud, and whether there are folders of which the size is not known.
        public var cloud: Int64 = 0
        public var hasCloudFolders = false
        public var files = 0
        /// Folders that could not be read.
        public var unread = 0
        /// When a file in it last changed, but not one that a tool made or Git keeps.
        public var changed: Date?
        /// Everything in it is counted.
        public var isDone = true
        /// What comes free is known, which it is once everything was seen. Until then `free` is as much as `bytes`.
        public var isFreeKnown = true

        public init(bytes: Int64 = 0, free: Int64? = nil, looks: Int64? = nil, files: Int = 0) { (self.bytes, self.free, self.looks, self.files) = (bytes, free ?? bytes, looks ?? bytes, files) }

        /// Copies outside of it are why less comes free.
        public var isShared: Bool { bytes - free - held > max(bytes / 100, 100_000) }
        public var isInCloud: Bool { cloud > 0 || hasCloudFolders }
    }

    public struct Level: Equatable, Sendable {
        public var total: Weight
        /// Everything directly in the folder, by name.
        public var items: [String: Weight]

        public init(total: Weight, items: [String: Weight] = [:]) { (self.total, self.items) = (total, items) }
    }

    public struct Part: Equatable, Sendable {
        public var name: String
        public var bytes: Int64
        public var isFolder: Bool
    }

    public struct Largest: Equatable, Sendable {
        public struct File: Equatable, Sendable {
            public var path: String
            public var weight: Weight
            /// How many of the same file there are, which share their room. This is the first of them.
            public var copies = 1
        }

        /// No more than can be looked through.
        public var files: [File]
        /// How many there are of more than `over`.
        public var count: Int
        public var over: Int64
        public var isDone: Bool
    }

    struct Node {
        var parent: Int32
        var depth: Int32
        var first: Int32 = -1
        var next: Int32 = -1
        var name: String
        var id: UInt64
        var bytes: Int64 = 0
        var free: Int64 = 0
        var looks: Int64 = 0
        var held: Int64 = 0
        var cloud: Int64 = 0
        var files: Int32 = 0
        var changed: UInt32 = 0
        var signs: ProjectSigns = []
        var isOpen = true
        var isUnread = false
        var isCloudOnly = false
        /// No longer there.
        var isGone = false
        /// Its age says nothing about the project it is in.
        var isMade = false
        /// Part of a package that was installed, where nothing is a project's own.
        var isInstalled = false
        /// Room that is shared, here because one of those that share it was found here first. Only until all is known.
        var lent: Int64 = 0
    }

    struct Sum {
        var bytes: Int64 = 0, free: Int64 = 0, looks: Int64 = 0, held: Int64 = 0, cloud: Int64 = 0
        var files: Int32 = 0, unread: Int32 = 0, open: Int32 = 0
        var changed: UInt32 = 0
        var hasCloudFolders = false

        static func += (a: inout Sum, b: Sum) {
            (a.bytes, a.free, a.looks, a.held, a.cloud) = (a.bytes + b.bytes, a.free + b.free, a.looks + b.looks, a.held + b.held, a.cloud + b.cloud)
            (a.files, a.unread, a.open, a.hasCloudFolders) = (a.files + b.files, a.unread + b.unread, a.open + b.open, a.hasCloudFolders || b.hasCloudFolders)
        }
    }

    struct Large {
        var folder: Int32
        var file: SpaceListing.File
    }

    /// The folder all of it is in, as it was asked for.
    public let root: String
    private let real: String
    /// Folders that macOS would ask about.
    private let leavingOut: Set<String>
    /// What the folders around it say about projects.
    let around: ProjectSigns

    // Everything below is only touched while holding `lock`. Folders come after the one they are in.
    let lock = NSCondition()
    var nodes: [Node] = []
    private var members: [SpaceListing.Member] = []
    private var large: [Large] = []
    /// Folders that may be what a build left behind, with what is in them.
    var candidates: [Int32: [String]] = [:]
    var ignored: Set<Int32> = []
    /// Git was asked about these.
    var asked: Set<Int32> = []
    /// Folders that were gone when it was their turn. They may come back out of the Trash.
    private var missed: Set<Int32> = []
    private var waiting: [(node: Int32, path: String)] = []
    private var busy = 0
    /// How many are weighing, and how often something was read.
    private var rounds = 0
    private var version = 0
    /// Where the first of those that share their room was found.
    private var met: [UInt64: Int32] = [:]
    private var sums: [Sum] = []
    private var isSettled = false
    private var told = ContinuousClock.now - .seconds(1)
    private var isTelling = false

    public init(_ path: String, leavingOut: Set<String> = []) {
        func spelled(_ path: String) -> String {
            let found = realpath(path, nil)
            defer { Darwin.free(found) }
            return found.map { String(cString: $0) } ?? path
        }
        // Only the folder asked for may be a link.
        (root, real, self.leavingOut) = (path, spelled(path), Set(leavingOut.map(spelled)))
        around = ProjectSigns.around(real)
        nodes = [Node(parent: -1, depth: 0, name: (path as NSString).lastPathComponent, id: 0)]
        waiting = [(0, real)]
    }

    // MARK: Weighing

    /// `progress` is called now and then, from any thread but never from two at once. False when stopped; called again, it goes on.
    @discardableResult
    public func weigh(_ progress: @escaping @Sendable () -> Void = {}, isCancelled: @escaping @Sendable () -> Bool = { false }) -> Bool {
        locked { rounds += 1 }
        repeat {
            DispatchQueue.concurrentPerform(iterations: 6) { _ in withDownloads(allowed: false) { work(progress, isCancelled) } }
            if isCancelled() {
                locked { rounds -= 1 }
                return false
            }
            // Not when something was read again meanwhile.
        } while !settle()
        return true
    }

    /// Reads these folders again after something in them changed, and all that is new in them.
    public func refresh(_ folders: some Sequence<String>, isCancelled: @escaping @Sendable () -> Bool = { false }) {
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: Self.room, alignment: 8)
        defer { buffer.deallocate() }
        for folder in Set(folders) {
            guard let (node, path) = locked({ find(folder).map { ($0, realPath($0)) } }) else { continue }
            let listing = withDownloads(allowed: false) { read(path, isMade: locked { mayBeMade(node) }, buffer) }
            locked { put(listing, in: node, path, isAgain: true) }
        }
        let isUnderWay = locked {
            lock.broadcast()
            return rounds > 0
        }
        // Whoever is weighing takes up what is new.
        if !isUnderWay { weigh(isCancelled: isCancelled) }
    }

    private func mayBeMade(_ index: Int32) -> Bool { !nodes[Int(index)].isInstalled && BuildFolder.names.contains(nodes[Int(index)].name) }

    private static let room = 128 * 1024

    private func locked<T>(_ work: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return work()
    }

    private func work(_ progress: () -> Void, _ isCancelled: () -> Bool) {
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: Self.room, alignment: 8)
        defer { buffer.deallocate() }
        lock.lock()
        while true {
            while waiting.isEmpty, busy > 0 { lock.wait() }
            guard !isCancelled(), let folder = waiting.popLast() else { break }
            busy += 1
            let mayBeMade = mayBeMade(folder.node)
            lock.unlock()
            let listing = read(folder.path, isMade: mayBeMade, buffer)
            lock.lock()
            // Unless it was read again before its turn came.
            if nodes[Int(folder.node)].isOpen { put(listing, in: folder.node, folder.path) }
            if !isTelling, ContinuousClock.now - told > .milliseconds(250) {
                isTelling = true
                // The others go on meanwhile, and asking how far it is takes the lock.
                lock.unlock()
                progress()
                lock.lock()
                (told, isTelling) = (.now, false)
            }
            // Not before, or the others would think that all is done.
            busy -= 1
            lock.broadcast()
        }
        lock.broadcast()
        lock.unlock()
    }

    private func read(_ path: String, isMade: Bool, _ buffer: UnsafeMutableRawBufferPointer) -> Result<SpaceListing, SpaceReader.Failure> {
        let first = SpaceReader.list(path, .large, buffer)
        guard case .success(var listing) = first, isMade || listing.signs.contains(.xcodeMade) else { return first }
        // Few folders need this, and naming every file of all others would take long.
        if case .success(let named) = SpaceReader.list(path, .names, buffer) { listing.names = named.names }
        return .success(listing)
    }

    private func put(_ result: Result<SpaceListing, SpaceReader.Failure>, in index: Int32, _ path: String, isAgain: Bool = false) {
        let at = Int(index)
        nodes[at].isOpen = false
        version += 1
        let known = isAgain ? forget(index) : [:]
        guard case .success(let listing) = result else {
            // One that went away while the others were read is not missing from the sum.
            if case .failure(.missing) = result, index != 0 { (nodes[at].isGone, _) = (true, missed.insert(index)) } else { nodes[at].isUnread = true }
            return
        }
        (nodes[at].isUnread, nodes[at].bytes, nodes[at].free, nodes[at].looks) = (false, listing.bytes, listing.free, listing.looks)
        (nodes[at].held, nodes[at].cloud, nodes[at].files) = (listing.held, listing.cloud, listing.count)
        (nodes[at].changed, nodes[at].signs) = (listing.changed, listing.signs)
        large += listing.files.map { Large(folder: index, file: $0) }
        for member in listing.members {
            var member = member
            member.folder = index
            members.append(member)
            if !isSettled, met[member.group] == nil { (met[member.group], nodes[at].lent) = (index, nodes[at].lent + member.size) }
        }
        if !nodes[at].isInstalled, BuildFolder.names.contains(nodes[at].name) && index != 0 || listing.signs.contains(.xcodeMade) {
            candidates[index] = listing.names + listing.folders.map(\.name)
            nodes[at].isMade = true
        }
        if nodes[at].name == ".git" { nodes[at].isMade = true }
        let base = path == "/" ? "/" : path + "/", isInstalled = nodes[at].isInstalled || nodes[at].name == "node_modules"
        for folder in listing.folders {
            if let old = known[folder.name], nodes[Int(old)].id == folder.id {
                nodes[Int(old)].isGone = false
                let back = missed.filter { isIn(old, $0) }
                missed.subtract(back)
                // With one of them comes all that is in it.
                for one in back where !back.contains(where: { $0 != one && isIn($0, one) }) {
                    (nodes[Int(one)].isGone, nodes[Int(one)].isOpen) = (false, true)
                    waiting.append((one, realPath(one)))
                }
                continue
            }
            var node = Node(parent: index, depth: nodes[at].depth + 1, next: nodes[at].first, name: folder.name, id: folder.id)
            node.isInstalled = isInstalled
            let place = base + folder.name
            if folder.isCloudOnly { (node.isOpen, node.isCloudOnly) = (false, true) } else if leavingOut.contains(place) { (node.isOpen, node.isUnread) = (false, true) }
            let new = Int32(nodes.count)
            nodes.append(node)
            nodes[at].first = new
            if node.isOpen { waiting.append((new, place)) }
        }
    }

    /// Takes away what a folder said about itself, and returns the folders that were in it.
    private func forget(_ index: Int32) -> [String: Int32] {
        for member in members where member.folder == index && met[member.group] == index { met[member.group] = nil }
        nodes[Int(index)].lent = 0
        members.removeAll { $0.folder == index }
        large.removeAll { $0.folder == index }
        candidates[index] = nil
        var known: [String: Int32] = [:]
        for child in children(index) {
            nodes[Int(child)].isGone = true
            // The latest of the same name comes first.
            if known[nodes[Int(child)].name] == nil { known[nodes[Int(child)].name] = child }
        }
        return known
    }

    // MARK: Adding up

    /// Room that is shared belongs to every folder that has some of those that share it, and comes free with the last of them.
    /// So it is added at each of them and taken away again where the ways up from one and the next meet.
    /// False when there is more to read by now. It takes a moment, in which others can go on asking.
    private func settle() -> Bool {
        let (nodes, members, version, isAll) = locked { (nodes, members, version, waiting.isEmpty && busy == 0) }
        guard isAll else { return false }
        let count = nodes.count
        var sizes = [Int32](repeating: 1, count: count), order = [Int32](repeating: 0, count: count), next = [Int32](repeating: 1, count: count)
        var isThere = [Bool](repeating: true, count: count)
        for index in stride(from: count - 1, to: 0, by: -1) { sizes[Int(nodes[index].parent)] += sizes[index] }
        isThere[0] = !nodes[0].isGone
        for index in 1..<max(count, 1) {
            let parent = Int(nodes[index].parent)
            isThere[index] = isThere[parent] && !nodes[index].isGone
            order[index] = next[parent]
            next[parent] += sizes[index]
            next[index] = order[index] + 1
        }
        var added = [(bytes: Int64, free: Int64)](repeating: (0, 0), count: count)
        func meet(_ a: Int32, _ b: Int32) -> Int32 {
            var (a, b) = (a, b)
            while a != b { if nodes[Int(a)].depth >= nodes[Int(b)].depth { a = nodes[Int(a)].parent } else { b = nodes[Int(b)].parent } }
            return a
        }
        let shared = members.indices.filter { isThere[Int(members[$0].folder)] }.sorted {
            let (a, b) = (members[$0], members[$1])
            return (a.group, order[Int(a.folder)]) < (b.group, order[Int(b.folder)])
        }
        var start = 0
        while start < shared.count {
            let group = members[shared[start]].group
            var end = start, (size, own): (Int64, Int64) = (0, 0), names = 0, files: Set<UInt64> = []
            while end < shared.count, members[shared[end]].group == group {
                let member = members[shared[end]]
                (size, own) = (max(size, member.size), max(own, member.own))
                if files.insert(member.file).inserted { names += Int(member.links) }
                end += 1
            }
            let (first, last) = (members[shared[start]], members[shared[end - 1]])
            added[Int(first.folder)].bytes += size
            for index in start + 1..<max(end, start + 1) {
                let (before, this) = (members[shared[index - 1]].folder, members[shared[index]].folder)
                added[Int(this)].bytes += size
                added[Int(meet(before, this))].bytes -= size
            }
            if files.count >= Int(first.copies), end - start >= names { added[Int(meet(first.folder, last.folder))].free += own }
            start = end
        }
        let sums = Self.add(nodes) { (added[$0].bytes, added[$0].free) }
        return locked {
            guard version == self.version, waiting.isEmpty else { return false }
            (self.sums, isSettled, met) = (sums, true, [:])
            rounds -= 1
            return true
        }
    }

    /// Every folder with all that is in it.
    private static func add(_ nodes: [Node], _ more: (Int) -> (bytes: Int64, free: Int64)) -> [Sum] {
        var sums = [Sum](repeating: Sum(), count: nodes.count)
        for index in nodes.indices.reversed() where !nodes[index].isGone {
            let (node, extra) = (nodes[index], more(index))
            sums[index] += Sum(
                bytes: node.bytes + extra.bytes, free: node.free + extra.free, looks: node.looks, held: node.held, cloud: node.cloud,
                files: node.files, unread: node.isUnread ? 1 : 0, open: node.isOpen ? 1 : 0, hasCloudFolders: node.isCloudOnly)
            sums[index].changed = max(sums[index].changed, node.changed)
            guard node.parent >= 0 else { continue }
            sums[Int(node.parent)] += sums[index]
            if !node.isMade { sums[Int(node.parent)].changed = max(sums[Int(node.parent)].changed, sums[index].changed) }
        }
        return sums
    }

    /// As far as it is known.
    var known: [Sum] { isSettled ? sums : Self.add(nodes) { (nodes[$0].lent, 0) } }

    func weight(_ index: Int32, _ sums: [Sum]) -> Weight {
        guard sums.indices.contains(Int(index)) else { return Weight() }
        let sum = sums[Int(index)]
        var weight = Weight(bytes: max(sum.bytes, 0), free: isSettled ? min(max(sum.free, 0), max(sum.bytes, 0)) : sum.bytes, looks: sum.looks, files: Int(sum.files))
        (weight.held, weight.cloud, weight.hasCloudFolders, weight.unread) = (sum.held, sum.cloud, sum.hasCloudFolders, Int(sum.unread))
        weight.changed = sum.changed == 0 ? nil : Date(timeIntervalSince1970: Double(sum.changed))
        (weight.isDone, weight.isFreeKnown) = (sum.open == 0, isSettled)
        return weight
    }

    // MARK: Finding folders

    func children(_ index: Int32) -> some Sequence<Int32> {
        sequence(state: nodes[Int(index)].first) { [nodes] child in
            guard child >= 0 else { return nil }
            defer { child = nodes[Int(child)].next }
            return child
        }
    }

    /// Nil for what is not in it, or no longer.
    func find(_ path: String) -> Int32? {
        guard path != root else { return 0 }
        let base = root == "/" ? "/" : root + "/"
        guard path.hasPrefix(base) else { return nil }
        var index: Int32 = 0
        for name in path.dropFirst(base.count).split(separator: "/") {
            guard let child = children(index).first(where: { !nodes[Int($0)].isGone && nodes[Int($0)].name == name }) else { return nil }
            index = child
        }
        return index
    }

    private func names(_ index: Int32) -> [String] {
        var (names, index) = ([String](), index)
        while index > 0 { (names, index) = (names + [nodes[Int(index)].name], nodes[Int(index)].parent) }
        return names.reversed()
    }

    func path(_ index: Int32) -> String { ([root == "/" ? "" : root] + names(index)).joined(separator: "/") }
    private func realPath(_ index: Int32) -> String { index == 0 ? real : ([real == "/" ? "" : real] + names(index)).joined(separator: "/") }

    func isIn(_ folder: Int32, _ index: Int32) -> Bool {
        var index = index
        while index > folder { index = nodes[Int(index)].parent }
        return index == folder
    }

    func isThere(_ index: Int32) -> Bool {
        var index = index
        while index >= 0 {
            if nodes[Int(index)].isGone { return false }
            index = nodes[Int(index)].parent
        }
        return true
    }

    // MARK: Asking

    public var isDone: Bool { locked { isSettled && waiting.isEmpty } }

    public func has(_ folder: String) -> Bool { locked { find(folder) != nil } }

    /// A folder and what is directly in it. Reads that folder once more, for its small files, so never on the main thread.
    public func level(of folder: String) -> Level? {
        guard let path = locked({ find(folder).map(realPath) }) else { return nil }
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: Self.room, alignment: 8)
        defer { buffer.deallocate() }
        let listing = withDownloads(allowed: false) { try? SpaceReader.list(path, .eachFile, buffer).get() }
        return locked {
            guard let index = find(folder) else { return nil }
            let sums = known
            var items: [String: Weight] = [:]
            for file in listing?.files ?? [] { items[file.name] = Weight(file, isSettled) }
            for child in children(index) where !nodes[Int(child)].isGone { items[nodes[Int(child)].name] = weight(child, sums) }
            return Level(total: weight(index, sums), items: items)
        }
    }

    /// One folder with all that is in it.
    public func weight(of folder: String) -> Weight? { locked { find(folder).map { weight($0, known) } } }

    /// The largest things directly in a folder.
    public func parts(of folder: String, _ most: Int) -> [Part] {
        locked {
            guard let index = find(folder) else { return [] }
            let sums = known
            var parts = children(index).filter { !nodes[Int($0)].isGone }.map { Part(name: nodes[Int($0)].name, bytes: weight($0, sums).bytes, isFolder: true) }
            parts += large.filter { $0.folder == index }.map { Part(name: $0.file.name, bytes: $0.file.size, isFolder: false) }
            return Array(parts.filter { $0.bytes > 0 }.sorted { ($1.bytes, $0.name) < ($0.bytes, $1.name) }.prefix(most))
        }
    }

    /// What deleting all of these gives back, which with copies among them is more than each of them would. None of them is in
    /// another. Nil while it is not known.
    public func free(of paths: [String]) -> Int64? {
        struct Place: Hashable { var folder: Int32, file: UInt64 }
        return locked {
            guard isSettled else { return nil }
            var (all, folders, files): (Int64, [Int32: Int], [Place: Int]) = (0, [:], [:])
            for (number, path) in paths.enumerated() {
                if let index = find(path) {
                    folders[index] = number
                    all += weight(index, sums).free
                } else if let parent = find((path as NSString).deletingLastPathComponent) {
                    var info = stat()
                    guard lstat(realPath(parent) + "/" + (path as NSString).lastPathComponent, &info) == 0 else { return nil }
                    files[Place(folder: parent, file: info.st_ino)] = number
                    all += SpaceReader.ownRoom(realPath(parent), (path as NSString).lastPathComponent)
                } else {
                    return nil
                }
            }
            // Which of them each folder is in. Folders come after the one they are in.
            var within = [Int32](repeating: -1, count: nodes.count)
            for index in nodes.indices {
                let parent = nodes[index].parent
                within[index] = folders[Int32(index)].map(Int32.init) ?? (parent < 0 ? -1 : within[Int(parent)])
            }
            var shared: [(member: SpaceListing.Member, within: Int32)] = []
            for member in members where isThere(member.folder) {
                let place = files[Place(folder: member.folder, file: member.file)].map(Int32.init) ?? within[Int(member.folder)]
                if place >= 0 { shared.append((member, place)) }
            }
            for group in Dictionary(grouping: shared, by: \.member.group).values where Set(group.map(\.within)).count > 1 {
                let kept = Dictionary(group.map { ($0.member.file, Int($0.member.links)) }) { first, _ in first }
                // What is all in one of them is in the sum already.
                if kept.count >= Int(group[0].member.copies), group.count >= kept.values.reduce(0, +) { all += group.map(\.member.own).max() ?? 0 }
            }
            return all
        }
    }

    /// What is known of these by now, wherever they are. Never on the main thread.
    public func weights(of paths: [String]) -> [String: Weight] {
        var found: [String: Weight] = [:]
        for (folder, paths) in Dictionary(grouping: paths, by: { ($0 as NSString).deletingLastPathComponent }) {
            guard let level = level(of: folder) else { continue }
            for path in paths { found[path] = level.items[(path as NSString).lastPathComponent] }
        }
        return found
    }

    private static let steps: [Int64] = [100_000_000, 10_000_000, SpaceReader.largeFile]
    private static let mostFiles = 1000

    /// The largest files anywhere in a folder. "Large" is what leaves enough of them to look at.
    public func largest(in folder: String) -> Largest? {
        locked {
            guard let index = find(folder) else { return nil }
            let all = large.filter { isIn(index, $0.folder) && isThere($0.folder) }.sorted { ($1.file.size, $0.file.name) < ($0.file.size, $1.file.name) }
            // Copies that share their room are one file here, or one of them would fill the list.
            var copies: [UInt64: Int] = [:]
            for one in all { if let group = one.file.group { copies[group, default: 0] += 1 } }
            var seen: Set<UInt64> = []
            let found = all.filter { one in one.file.group.map { seen.insert($0).inserted } ?? true }
            let over = Self.steps.first { step in found.count { $0.file.size > step } >= 10 } ?? SpaceReader.largeFile
            let these = found.filter { $0.file.size > over }
            var places: [Int32: String] = [:]
            let files = these.prefix(Self.mostFiles).map { one in
                let place = places[one.folder] ?? path(one.folder)
                places[one.folder] = place
                return Largest.File(path: (place == "/" ? "" : place) + "/" + one.file.name, weight: Weight(one.file, isSettled), copies: one.file.group.flatMap { copies[$0] } ?? 1)
            }
            return Largest(files: files, count: these.count, over: over, isDone: isSettled)
        }
    }
}

extension SpaceWeigher.Weight {
    init(_ file: SpaceListing.File, _ isFreeKnown: Bool) {
        self.init(bytes: file.size, free: file.own, files: 1)
        (held, cloud, self.isFreeKnown) = (file.held, file.cloud, isFreeKnown)
        changed = file.changed == 0 ? nil : Date(timeIntervalSince1970: Double(file.changed))
    }
}
