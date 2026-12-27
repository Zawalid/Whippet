import FileIndex
import Foundation

/// Renames, moves and copies. Nothing is ever overwritten, and whatever fails leaves the original where it was.
/// All of it can take long, so never on the main thread.
public enum FileWork {
    public enum Problem: Error, Equatable, Sendable {
        case taken, notAllowed, gone, folderGone, badName, nameTooLong, insideItself, full
        /// Something else has this place now.
        case changed
        case cloudOnly, stopped
        /// The Trash was emptied, or it was taken out.
        case notInTrash
        case other(String)

        public func words(_ name: String) -> String {
            switch self {
            case .taken: "\(name) is already there."
            case .notAllowed: "\(name) is locked, or macOS does not allow it."
            case .gone: "\(name) is no longer there."
            case .folderGone: "The folder for \(name) is no longer there."
            case .badName: "A name cannot be empty, only dots, or have a slash in it."
            case .nameTooLong: "That name is too long."
            case .insideItself: "\(name) cannot go into itself."
            case .full: "There is no room for \(name) on that disk."
            case .changed: "\(name) has changed since."
            case .cloudOnly: "\(name) is only in the cloud. Download it first."
            case .stopped: "\(name) was left out, since this was stopped."
            case .notInTrash: "\(name) is no longer in the Trash."
            case .other(let reason): "\(name) could not be done: \(reason)."
            }
        }
    }

    /// Which file it is, whatever its name.
    struct Identity: Equatable, Sendable {
        var device: Int32
        var number: UInt64
    }

    /// Enough to put it back.
    public struct Done: Equatable, Sendable {
        public let from: String
        public let to: String
        let identity: Identity
        /// Where the original is, after a move to another disk.
        var trashed: String?
        /// What the copy on the other disk was like then.
        var stamp: Int?

        /// The same, now that a folder above it has another name.
        public func at(_ path: String) -> Done { Done(from: from, to: path, identity: identity, trashed: trashed, stamp: stamp) }
    }

    public struct Result: Sendable {
        public var done: [Done] = []
        public var refused: [(path: String, problem: Problem)] = []
        public init() {}

        /// What happened, in a line.
        public func words(isCopy: Bool, into folder: String) -> String {
            let verb = isCopy ? "copied" : "moved"
            func name(_ path: String) -> String { (path as NSString).lastPathComponent }
            let all = done.count + refused.count
            let what = switch (done.count, refused.count) {
            case (0, _): "Nothing was \(verb)."
            case (1, 0): "\(verb.capitalized) \(name(done[0].from)) to \(folder)."
            case (let count, 0): "\(verb.capitalized) \(count) items to \(folder)."
            case (let count, _): "\(verb.capitalized) \(count) of \(all) to \(folder)."
            }
            let reasons = refused.filter { $0.problem != .stopped }
            guard let first = reasons.first else { return refused.isEmpty ? what : "Stopped. " + what }
            let reason = first.problem.words(name(first.path)) + (refused.count == 1 ? "" : refused.count == 2 ? " 1 more was left." : " \(refused.count - 1) more were left.")
            return done.isEmpty ? reason + " " + what : what + " " + reason
        }
    }

    // MARK: Renaming

    public static func rename(_ path: String, to name: String) throws(Problem) -> Done {
        guard !["", ".", ".."].contains(name), !name.contains("/"), !name.contains("\0") else { throw .badName }
        let folder = PathForms.parent(path) ?? "/"
        let target = join(folder, name)
        guard identity(path) != nil else { throw .gone }
        if target != path { try place(path, target) }
        guard let identity = identity(target) else { throw .gone }
        return Done(from: path, to: target, identity: identity)
    }

    // MARK: Renaming many

    /// What came of renaming several.
    public struct Renamed: Sendable {
        /// Those that do not have their old names now: from where each was to where it is. All of them when it went through,
        /// and after a failure only those that could not be given their old names back.
        public var done: [Done] = []
        /// What stopped it, or nil.
        public var refused: (path: String, problem: Problem)?
        public init() {}
    }

    /// Gives each its new name, or none of them. Names may pass between them, and one may be inside another. Should one fail,
    /// those renamed before it get their old names back.
    public static func renameAll(
        _ wanted: [(path: String, name: String)], isStopped: () -> Bool = { false }, place other: ((String, String) throws(Problem) -> Void)? = nil
    ) -> Renamed {
        withDownloads(allowed: false) {
            func move(_ from: String, _ to: String) throws(Problem) {
                if let other { try other(from, to) } else { try place(from, to) }
            }
            var result = Renamed()
            let items = wanted.map { (path: $0.path, folder: PathForms.parent($0.path) ?? "/", old: ($0.path as NSString).lastPathComponent, new: $0.name) }
                .filter { !$0.old.unicodeScalars.elementsEqual($0.new.unicodeScalars) }
            // Looked at before anything changes.
            for item in items {
                if ["", ".", ".."].contains(item.new) || item.new.contains("/") || item.new.contains("\0") { result.refused = (item.path, .badName) }
                else if item.new.utf8.count > BatchRename.longest { result.refused = (item.path, .nameTooLong) }
                else if identity(item.path) == nil { result.refused = (item.path, .gone) }
                if result.refused != nil { return result }
            }
            let (folders, taken) = BatchRename.look(at: items.map(\.path))
            let collisions = BatchRename.collisions(items.indices.map { (folders[$0], items[$0].old, items[$0].new) }, taken: taken)
            if let index = collisions.firstIndex(where: { $0 != nil }) {
                result.refused = (join(items[index].folder, items[index].new), .taken)
                return result
            }

            // The deepest first, so the folders above are still called what the paths say.
            let depths = items.map { $0.path.split(separator: "/").count }
            var current = items.map(\.old)
            var steps: [(item: Int, from: String, to: String)] = []
            func renamed() -> [String: String] {
                Dictionary(items.indices.compactMap { current[$0] == items[$0].old ? nil : (items[$0].path, current[$0]) }) { first, _ in first }
            }
            func step(_ index: Int, _ name: String) -> Bool {
                let folder = items[index].folder
                do throws(Problem) {
                    if isStopped() { throw .stopped }
                    try move(join(folder, current[index]), join(folder, name))
                } catch {
                    result.refused = (join(folder, current[index]), error)
                    return false
                }
                steps.append((index, current[index], name))
                current[index] = name
                return true
            }
            levels: for depth in Set(depths).sorted(by: >) {
                let level = items.indices.filter { depths[$0] == depth }
                var wantedHere: [String: Set<String>] = [:]
                for index in level { wantedHere[folders[index], default: []].insert(BatchRename.folded(items[index].new)) }
                // One whose name another is to have steps aside first.
                for index in level {
                    let key = BatchRename.folded(items[index].old)
                    if key != BatchRename.folded(items[index].new), wantedHere[folders[index]]?.contains(key) == true,
                        !step(index, ".pathbar-renaming-" + UUID().uuidString) { break levels }
                }
                for index in level where !step(index, items[index].new) { break levels }
            }

            if result.refused != nil {
                // Back the way they came. A folder above may have kept its new name, so where each is now is asked for.
                for done in steps.reversed() where current[done.item].unicodeScalars.elementsEqual(done.to.unicodeScalars) {
                    let folder = BatchRename.moved(items[done.item].folder, renamed())
                    if (try? move(join(folder, done.to), join(folder, done.from))) != nil { current[done.item] = done.from }
                }
                // A name that was only a step on the way must not stay.
                for index in items.indices where current[index].hasPrefix(".pathbar-renaming-") {
                    let folder = BatchRename.moved(items[index].folder, renamed()), (stem, ending) = split(items[index].old)
                    for number in 2...99 {
                        let name = "\(stem) \(number)\(ending)"
                        if (try? move(join(folder, current[index]), join(folder, name))) != nil {
                            current[index] = name
                            break
                        }
                    }
                }
            }

            let names = renamed()
            for (index, item) in items.enumerated() where !current[index].unicodeScalars.elementsEqual(item.old.unicodeScalars) {
                let now = BatchRename.moved(item.path, names)
                if let identity = identity(now) { result.done.append(Done(from: item.path, to: now, identity: identity)) }
            }
            return result
        }
    }

    /// Gives what was renamed together its old names back, in one go or not at all. What is gone, or is another file now, is
    /// left out and named in `left`.
    public static func undoRenames(_ done: [Done], isStopped: () -> Bool = { false }) -> (renamed: Renamed, left: [String]) {
        var wanted: [(path: String, name: String)] = [], left: [String] = []
        for item in done {
            if identity(item.to) == item.identity { wanted.append((item.to, (item.from as NSString).lastPathComponent)) } else { left.append(item.to) }
        }
        return (renameAll(wanted, isStopped: isStopped), left)
    }

    // MARK: Moving and copying

    /// To another disk: copied first, checked, and only then is the original put in the Trash. `trash` returns where it went.
    public static func move(
        _ paths: [String], into folder: String, trash: @escaping @Sendable (String) throws -> String, progress: @Sendable (Int64, Int64) -> Void, isStopped: @Sendable () -> Bool
    ) -> Result {
        withDownloads(allowed: false) {
            var result = Result()
            var others: [String] = []
            for path in outermost(paths) {
                do throws(Problem) {
                    if isStopped() { throw .stopped }
                    let target = try target(path, folder)
                    do throws(Problem) {
                        try place(path, target)
                    } catch .otherDisk {
                        others.append(path)
                        continue
                    }
                    guard let identity = identity(target) else { throw .gone }
                    result.done.append(Done(from: path, to: target, identity: identity))
                } catch {
                    result.refused.append((path, error))
                }
            }
            copy(others, folder, trash, progress, isStopped, &result)
            return result
        }
    }

    public static func copy(_ paths: [String], into folder: String, progress: @Sendable (Int64, Int64) -> Void, isStopped: @Sendable () -> Bool) -> Result {
        withDownloads(allowed: false) {
            var result = Result()
            copy(outermost(paths), folder, nil, progress, isStopped, &result)
            return result
        }
    }

    /// Puts a copy of a file in a folder, under its own name or else with a number behind it, and returns its path.
    /// What is in the folder stays as it is.
    public static func save(_ path: String, into folder: String, isProgram: Bool = false) throws(Problem) -> String {
        var place = stat()
        guard stat(folder, &place) == 0, place.st_mode & S_IFMT == S_IFDIR else { throw .folderGone }
        let (name, ending) = split((path as NSString).lastPathComponent)
        for number in 1...999 {
            let new = join(folder, number == 1 ? name + ending : "\(name) \(number)\(ending)")
            if copyfile(path, new, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_EXCL)) == 0 {
                chmod(new, isProgram ? 0o755 : 0o644)
                return new
            }
            let reason = errno
            if reason == EEXIST { continue }
            // Only what was made here, which is not whole.
            if reason == ENOSPC || reason == EDQUOT || reason == EIO { unlink(new) }
            throw problem(reason, path)
        }
        throw .taken
    }

    /// An item inside another one of them goes along with that.
    public static func outermost(_ paths: [String]) -> [String] {
        let all = Set(paths)
        var seen: Set<String> = []
        return paths.filter { path in
            guard seen.insert(path).inserted else { return false }
            var above = path
            while let parent = PathForms.parent(above), parent != above {
                if all.contains(parent) { return false }
                above = parent
            }
            return true
        }
    }

    // MARK: The Trash

    /// `trash` returns where it went.
    public static func trash(_ paths: [String], trash: (String) throws -> String) -> Result {
        // What is only in the cloud comes down first, or the Trash would hold nothing of it.
        withDownloads(allowed: true) {
            var result = Result()
            for path in outermost(paths) {
                do throws(Problem) {
                    guard identity(path) != nil else { throw .gone }
                    let place: String
                    do { place = try trash(path) } catch {
                        let code = (error as? CocoaError)?.code
                        throw code == .fileWriteNoPermission || code == .fileReadNoPermission ? .notAllowed : code == .fileNoSuchFile ? .gone : .other(error.localizedDescription.trimmingCharacters(in: .punctuationCharacters))
                    }
                    guard let identity = identity(place) else { throw .notInTrash }
                    result.done.append(Done(from: path, to: place, identity: identity))
                } catch {
                    result.refused.append((path, error))
                }
            }
            return result
        }
    }

    /// Out of the Trash again. Where something else took the name meanwhile, it comes back beside it.
    /// Unlike elsewhere, those refused are named by where they were.
    public static func putBack(_ done: [Done]) -> Result {
        withDownloads(allowed: false) {
            var result = Result()
            for item in done.reversed() {
                do throws(Problem) {
                    guard identity(item.to) == item.identity else { throw .notInTrash }
                    let folder = PathForms.parent(item.from) ?? "/", (name, ending) = split((item.from as NSString).lastPathComponent)
                    var (target, number) = (item.from, 2)
                    while true {
                        do throws(Problem) {
                            try place(item.to, target)
                            break
                        } catch .taken where number < 1000 {
                            target = join(folder, "\(name) \(number)\(ending)")
                            number += 1
                        }
                    }
                    guard let identity = identity(target) else { throw .gone }
                    result.done.append(Done(from: item.to, to: target, identity: identity))
                } catch {
                    result.refused.append((item.from, error))
                }
            }
            return result
        }
    }

    /// A folder such as `.build` has no ending.
    static func split(_ name: String) -> (name: String, ending: String) {
        let ending = (name as NSString).pathExtension
        return ending.isEmpty || name.dropLast(ending.count + 1).isEmpty ? (name, "") : (String(name.dropLast(ending.count + 1)), "." + ending)
    }

    // MARK: Undoing

    /// The last one first. Refused for each that has changed since.
    public static func undo(_ done: [Done], trash: @Sendable (String) throws -> String) -> Result {
        withDownloads(allowed: false) {
            var result = Result()
            for item in done.reversed() {
                do throws(Problem) {
                    guard let now = identity(item.to) else { throw .gone }
                    if now != item.identity { throw .changed }
                    if let trashed = item.trashed {
                        if try Tree(item.to).stamp != item.stamp { throw .changed }
                        guard identity(trashed) != nil else { throw .other("the original is no longer in the Trash") }
                        try place(trashed, item.from)
                        // The original is back. Should this fail, there is one copy too many, which harms nothing.
                        _ = try? trash(item.to)
                    } else {
                        try place(item.to, item.from)
                    }
                    guard let identity = identity(item.from) else { throw .gone }
                    result.done.append(Done(from: item.to, to: item.from, identity: identity))
                } catch {
                    result.refused.append((item.to, error))
                }
            }
            return result
        }
    }

    // MARK: Parts

    static func join(_ folder: String, _ name: String) -> String { (folder == "/" ? "" : folder) + "/" + name }

    static func identity(_ path: String) -> Identity? {
        var info = stat()
        return lstat(path, &info) == 0 ? Identity(device: info.st_dev, number: info.st_ino) : nil
    }

    private static func target(_ path: String, _ folder: String) throws(Problem) -> String {
        var (item, place) = (stat(), stat())
        guard stat(folder, &place) == 0, place.st_mode & S_IFMT == S_IFDIR else { throw .folderGone }
        guard lstat(path, &item) == 0 else { throw .gone }
        // It is there already. Giving it its own place again would only look like work.
        if identity(PathForms.parent(path) ?? "/") == Identity(device: place.st_dev, number: place.st_ino) { throw .taken }
        if item.st_mode & S_IFMT == S_IFDIR {
            // By what the folders are, not what they are called: there may be several ways to one.
            var above = IndexRules.realPath(folder)
            while let current = above {
                if identity(current) == Identity(device: item.st_dev, number: item.st_ino) { throw .insideItself }
                let parent = PathForms.parent(current)
                above = parent == current ? nil : parent
            }
        }
        return join(folder, (path as NSString).lastPathComponent)
    }

    /// Gives an item another path on the same disk, if nothing is there.
    static func place(_ from: String, _ to: String) throws(Problem) {
        if renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 { return }
        let reason = errno
        switch reason {
        case EEXIST where isCaseOnly(from, to):
            if Darwin.rename(from, to) != 0 { throw problem(errno, from) }
        case ENOTSUP, EINVAL: try placeByHolding(from, to)
        default: throw problem(reason, from)
        }
    }

    /// The same item under the same name in other letters, on a disk that takes both for one.
    private static func isCaseOnly(_ from: String, _ to: String) -> Bool {
        let (old, new) = (from as NSString, to as NSString)
        return old.deletingLastPathComponent == new.deletingLastPathComponent
            && old.lastPathComponent.compare(new.lastPathComponent, options: [.caseInsensitive]) == .orderedSame && identity(from) == identity(to)
    }

    /// For disks that cannot refuse to overwrite: takes the name with an empty item first, which fails when there is one,
    /// and then replaces only that.
    private static func placeByHolding(_ from: String, _ to: String) throws(Problem) {
        if isCaseOnly(from, to) {
            if Darwin.rename(from, to) != 0 { throw problem(errno, from) }
            return
        }
        var info = stat()
        guard lstat(from, &info) == 0 else { throw .gone }
        let isFolder = info.st_mode & S_IFMT == S_IFDIR
        if isFolder {
            if mkdir(to, 0o700) != 0 { throw problem(errno, from) }
        } else {
            let file = Darwin.open(to, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
            if file < 0 { throw problem(errno, from) }
            Darwin.close(file)
        }
        if Darwin.rename(from, to) != 0 {
            let reason = errno
            _ = isFolder ? rmdir(to) : unlink(to)
            throw problem(reason, from)
        }
    }

    static func problem(_ reason: Int32, _ path: String) -> Problem {
        switch reason {
        case EEXIST, ENOTEMPTY: .taken
        case EXDEV: .otherDisk
        case EACCES, EPERM, EROFS: .notAllowed
        case ENOENT, ENOTDIR: identity(path) == nil ? .gone : .folderGone
        case ENAMETOOLONG: .nameTooLong
        case ENOSPC, EDQUOT: .full
        case EDEADLK: .cloudOnly
        case ECANCELED: .stopped
        default: .other(String(cString: strerror(reason)))
        }
    }

    private static func copy(
        _ paths: [String], _ folder: String, _ trash: (@Sendable (String) throws -> String)?, _ progress: @Sendable (Int64, Int64) -> Void,
        _ isStopped: @Sendable () -> Bool, _ result: inout Result
    ) {
        var planned: [(path: String, target: String, tree: Tree)] = []
        for path in paths {
            do throws(Problem) {
                if isStopped() { throw .stopped }
                let target = try target(path, folder)
                if identity(target) != nil { throw .taken }
                planned.append((path, target, try Tree(path)))
            } catch {
                result.refused.append((path, error))
            }
        }
        let total = planned.reduce(0) { $0 + $1.tree.bytes }
        var before: Int64 = 0
        for (path, target, tree) in planned {
            do throws(Problem) {
                if isStopped() { throw .stopped }
                // Hidden until it is whole, so half a copy is never taken for one.
                let held = join(folder, ".pathbar-" + UUID().uuidString)
                do throws(Problem) {
                    let sofar = before
                    try CopyRun.run(path, held, isStopped) { progress(min(sofar + $0, total), total) }
                    try tree.check(held, against: path)
                    // A locked item cannot be given its name.
                    let flags = tree.flags & UInt32(UF_IMMUTABLE | UF_APPEND)
                    if flags != 0 { lchflags(held, 0) }
                    // Neither can one that nobody may remove, which macOS makes of Documents and Downloads.
                    let rules = Rules(takenFrom: held)
                    try place(held, target)
                    rules?.give(to: target)
                    if flags != 0 { lchflags(target, tree.flags) }
                } catch {
                    Tree.discard(held)
                    throw error
                }
                guard let identity = identity(target) else { throw .gone }
                var done = Done(from: path, to: target, identity: identity)
                if let trash {
                    do {
                        done.trashed = try trash(path)
                    } catch {
                        // The copy goes again: this was to be a move, and the original is still there.
                        if self.identity(path) != nil { Tree.discard(target) }
                        throw Problem.other("the original could not be put in the Trash")
                    }
                    done.stamp = try? Tree(target).stamp
                }
                result.done.append(done)
            } catch {
                result.refused.append((path, error))
            }
            before += tree.bytes
            progress(before, total)
        }
    }
}

extension FileWork.Problem {
    /// Never leaves this file: it only means that a copy is needed.
    fileprivate static let otherDisk = FileWork.Problem.other("it is on another disk")
}

/// Who may do what with an item, beyond its plain permissions.
private final class Rules {
    private let list: acl_t

    /// Nil when it has none. They are gone from the item afterwards.
    init?(takenFrom path: String) {
        guard let list = acl_get_link_np(path, ACL_TYPE_EXTENDED) else { return nil }
        self.list = list
        Self.clear(path)
    }

    deinit { acl_free(UnsafeMutableRawPointer(list)) }

    func give(to path: String) { acl_set_link_np(path, ACL_TYPE_EXTENDED, list) }

    static func clear(_ path: String) {
        guard let none = acl_init(0) else { return }
        acl_set_link_np(path, ACL_TYPE_EXTENDED, none)
        acl_free(UnsafeMutableRawPointer(none))
    }
}

/// Everything in an item, without following links.
struct Tree {
    struct Entry: Hashable {
        /// Below the item; empty for itself.
        var path: String
        var kind: mode_t
        var size: Int64
        var changed: Int

        /// `._name`, where disks that are not from a Mac keep what only macOS knows about `name`.
        var isExtra: Bool { path.split(separator: "/").last?.hasPrefix("._") == true }
    }

    private(set) var entries: [Entry] = []
    private(set) var bytes: Int64 = 0
    /// Of the item itself.
    private(set) var flags: UInt32 = 0

    var stamp: Int { Set(entries).hashValue }
    /// The same after looking at it in Finder, which leaves a file of its own in folders and so changes their date.
    var ownStamp: Int {
        Set(entries.lazy.filter { !$0.isExtra && !$0.path.hasSuffix("/.DS_Store") }.map { entry in
            var entry = entry
            if entry.kind == S_IFDIR { entry.changed = 0 }
            return entry
        }).hashValue
    }

    init(_ path: String) throws(FileWork.Problem) {
        var problem: FileWork.Problem?
        Self.walk(path) { found, entry, info in
            if entry.fts_info == UInt16(FTS_DNR) || entry.fts_info == UInt16(FTS_ERR) || entry.fts_info == UInt16(FTS_NS) {
                problem = entry.fts_errno == EACCES || entry.fts_errno == EPERM ? .notAllowed : entry.fts_errno == ENOENT ? .gone : .other(String(cString: strerror(entry.fts_errno)))
                return false
            }
            let kind = info.st_mode & S_IFMT
            guard [S_IFREG, S_IFDIR, S_IFLNK].contains(kind) else {
                problem = .other("it holds something that is not a file")
                return false
            }
            if info.st_flags & UInt32(SF_DATALESS) != 0 {
                problem = .cloudOnly
                return false
            }
            if found.isEmpty { flags = info.st_flags }
            let size = kind == S_IFDIR ? 0 : Int64(info.st_size)
            entries.append(Entry(path: found, kind: kind, size: size, changed: info.st_mtimespec.tv_sec))
            bytes += size
            return true
        }
        if let problem { throw problem }
        if entries.isEmpty { throw .gone }
    }

    /// Whether `copy` has all of it, and the original is still what was copied.
    func check(_ copy: String, against original: String) throws(FileWork.Problem) {
        for entry in entries {
            var info = stat()
            guard lstat(copy + entry.path, &info) == 0, info.st_mode & S_IFMT == entry.kind, entry.kind == S_IFDIR || Int64(info.st_size) == entry.size else {
                throw .other("the copy was not complete")
            }
        }
        if try Tree(original).stamp != stamp { throw .other("it was changed while it was copied") }
    }

    /// Removes a copy made here, also when what was copied is locked or must not be removed.
    static func discard(_ path: String) {
        walk(path) { found, entry, info in
            if entry.fts_info == UInt16(FTS_DP) { return true }
            if info.st_flags != 0 { lchflags(path + found, 0) }
            Rules.clear(path + found)
            if info.st_mode & S_IFMT == S_IFDIR { chmod(path + found, 0o700) }
            return true
        }
        try? FileManager.default.removeItem(atPath: path)
    }

    private static func walk(_ path: String, _ visit: (_ found: String, FTSENT, stat) -> Bool) {
        path.withCString { start in
            var roots: [UnsafeMutablePointer<CChar>?] = [strdup(start), nil]
            defer { free(roots[0]) }
            guard let walk = fts_open(&roots, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { return }
            defer { fts_close(walk) }
            while let entry = fts_read(walk) {
                if entry.pointee.fts_info == UInt16(FTS_DP) { continue }
                let found = String(String(cString: entry.pointee.fts_path).dropFirst(path.count))
                if !visit(found, entry.pointee, entry.pointee.fts_statp?.pointee ?? stat()) { return }
            }
        }
    }
}

/// One run of the system's copying, which keeps dates, permissions and tags, and shares the contents on a disk that can.
private final class CopyRun {
    private let isStopped: () -> Bool
    private let progress: (Int64) -> Void
    private var finished: Int64 = 0
    private var reason: Int32 = 0

    private init(_ isStopped: @escaping () -> Bool, _ progress: @escaping (Int64) -> Void) { (self.isStopped, self.progress) = (isStopped, progress) }

    static func run(_ from: String, _ to: String, _ isStopped: () -> Bool, _ progress: (Int64) -> Void) throws(FileWork.Problem) {
        let reason = withoutActuallyEscaping(isStopped) { isStopped in
            withoutActuallyEscaping(progress) { progress in CopyRun(isStopped, progress).start(from, to) }
        }
        switch reason {
        case 0: return
        case ECANCELED: throw .stopped
        case ENOSPC, EDQUOT: throw .full
        case EACCES, EPERM, EROFS: throw .notAllowed
        case EDEADLK: throw .cloudOnly
        case ENAMETOOLONG: throw .nameTooLong
        default: throw .other(String(cString: strerror(reason)))
        }
    }

    private func start(_ from: String, _ to: String) -> Int32 {
        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }
        let called: copyfile_callback_t = { what, stage, state, source, _, context in
            Unmanaged<CopyRun>.fromOpaque(context!).takeUnretainedValue().step(what, stage, state, source)
        }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(called, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(self).toOpaque())
        let flags = UInt32(COPYFILE_ALL) | UInt32(COPYFILE_RECURSIVE) | UInt32(COPYFILE_NOFOLLOW) | UInt32(COPYFILE_EXCL) | UInt32(COPYFILE_CLONE)
        let answer = copyfile(from, to, state, flags)
        let last = errno
        if reason != 0 { return reason }
        return answer == 0 ? 0 : last == 0 ? EIO : last
    }

    private func step(_ what: Int32, _ stage: Int32, _ state: copyfile_state_t?, _ source: UnsafePointer<CChar>?) -> Int32 {
        if stage == COPYFILE_ERR || what == COPYFILE_RECURSE_ERROR {
            if reason == 0 { reason = errno == 0 ? EIO : errno }
            return COPYFILE_QUIT
        }
        if isStopped() {
            reason = ECANCELED
            return COPYFILE_QUIT
        }
        if what == COPYFILE_COPY_DATA, stage == COPYFILE_PROGRESS {
            var copied: off_t = 0
            copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
            progress(finished + Int64(copied))
        } else if what == COPYFILE_RECURSE_FILE, stage == COPYFILE_FINISH, let source {
            var info = stat()
            if lstat(source, &info) == 0 { finished += Int64(info.st_size) }
            progress(finished)
        }
        return COPYFILE_CONTINUE
    }
}
