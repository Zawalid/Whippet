import FileIndex
import Foundation
import Synchronization

/// Makes new files out of others. Each has a hidden name until it is complete, and nothing is ever written over.
/// All of it can take long, so never on the main thread.
public enum Making {
    public typealias Problem = FileWork.Problem

    public struct Result: Sendable {
        public var made: [FileWork.Made] = []
        public var refused: [(path: String, problem: Problem)] = []
        /// What was made weighs this, and what it was made from weighs that.
        public var bytes: Int64 = 0
        public var before: Int64 = 0
        /// Pages of a PDF, or files that were unzipped.
        public var count = 0

        public init() {}

        /// What happened, in a few words, and what else there is to say. Nil when nothing was made.
        public func words(_ make: Make) -> (title: String, detail: String)? {
            guard let first = made.first else { return nil }
            let name = (first.path as NSString).lastPathComponent
            let size = Making.size(bytes)
            func many(_ word: String) -> String { count == 1 ? "1 \(word)" : "\(count.formatted()) \(word)s" }
            return switch make {
            case .smaller: (made.count == 1 ? "Made \(name)" : "\(made.count) smaller pictures", "\(size), \(made.count == 1 ? "was" : "were") \(Making.size(before))")
            case .convert(.pdf): ("Made \(name)", "\(many("page")), \(size)")
            case .convert, .zip: (made.count == 1 ? "Made \(name)" : "Made \(made.count) new pictures", size)
            case .join: ("Joined \(sources) PDFs", "\(many("page")), \(size)")
            case .unzip: (made.count == 1 ? "Unzipped into \(name)" : "Unzipped \(made.count) files", "\(many("file")), \(size)")
            }
        }

        /// How many files it was made from.
        var sources = 0

        /// Why something was left out, or nothing was made.
        public var reason: String? {
            let reasons = refused.filter { $0.problem != .stopped }
            guard let first = reasons.first else { return refused.isEmpty ? nil : "Stopped." }
            let words = first.problem.words((first.path as NSString).lastPathComponent)
            return reasons.count == 1 ? words : words + (reasons.count == 2 ? " 1 more was left out." : " \(reasons.count - 1) more were left out.")
        }
    }

    /// What is in a ZIP file, without unpacking it. Nil when it cannot be read.
    public static func contents(of path: String) -> ArchiveList? { withDownloads(allowed: false) { Archive.list(path, patience: 2) } }

    public static func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file, spellsOutZero: false)) }

    /// `1.2 of 3.4 GB`, both in the unit of the second.
    public static func progress(_ done: Int64, of all: Int64) -> String {
        let units: [(Int64, String)] = [(1_000_000_000_000, "TB"), (1_000_000_000, "GB"), (1_000_000, "MB"), (1000, "kB")]
        guard let (unit, name) = units.first(where: { all >= $0.0 }) else { return "\(done) of \(all) bytes" }
        func number(_ bytes: Int64) -> String {
            let value = Double(bytes) / Double(unit)
            return value.formatted(.number.precision(.fractionLength(unit >= 1_000_000_000 ? 1 : 0)))
        }
        return "\(number(min(done, all))) of \(number(all)) \(name)"
    }

    // MARK: Making

    /// `progress` counts what `Make.unit` says, and `all` is 0 when it is not known.
    public static func run(_ make: Make, _ paths: [String], progress: @escaping @Sendable (_ done: Int64, _ all: Int64) -> Void, isStopped: @escaping @Sendable () -> Bool) -> Result {
        withDownloads(allowed: false) {
            switch make {
            case .smaller, .convert(.jpeg), .convert(.png), .convert(.heic): pictures(make, paths, progress, isStopped)
            case .convert(.pdf): bind(paths, progress, isStopped)
            case .join: join(paths, isStopped)
            case .zip: zip(paths, progress, isStopped)
            case .unzip: unzip(paths, progress, isStopped)
            }
        }
    }

    /// Where it goes, and what its name is before it gets a number.
    static func place(_ path: String, adding word: String = "", ending: String) -> (folder: String, stem: String, ending: String) {
        let name = (path as NSString).lastPathComponent
        let own = NewFile.ending(of: name)
        let stem = own.isEmpty ? name : (name as NSString).deletingPathExtension
        return (PathForms.parent(path) ?? "/", stem + word, ending)
    }

    private static func pictures(_ make: Make, _ paths: [String], _ progress: @escaping @Sendable (Int64, Int64) -> Void, _ isStopped: @escaping @Sendable () -> Bool) -> Result {
        typealias One = Swift.Result<(FileWork.Made, bytes: Int64, before: Int64), Problem>
        let done = Mutex(0)
        progress(0, Int64(paths.count))
        let all = inParallel(paths) { path -> One in
            defer {
                let count = done.withLock { $0 += 1; return $0 }
                progress(Int64(count), Int64(paths.count))
            }
            do throws(Problem) {
                if isStopped() { throw .stopped }
                let picture = try Picture(path)
                let new = try picture.make(make, isStopped)
                // A JPEG that ends in `jpeg` goes on doing so.
                let ending = Make.Format(path) == new.format ? (path as NSString).pathExtension : new.format.ending
                let word = if case .smaller = make { " small" } else { "" }
                let place = place(path, adding: word, ending: ending)
                let made = try FileWork.keep(new.data, in: place.folder, as: place.stem, ending: place.ending)
                return .success((made, Int64(new.data.count), picture.bytes))
            } catch {
                return .failure(error)
            }
        }
        var result = Result()
        for (path, one) in Swift.zip(paths, all) {
            switch one {
            case .success(let (made, bytes, before)):
                result.made.append(made)
                result.bytes += bytes
                result.before += before
            case .failure(let problem): result.refused.append((path, problem))
            }
        }
        result.sources = result.made.count
        return result
    }

    /// Several at once, but not so many that nothing else gets on. The answers are in the order asked.
    static func inParallel<T: Sendable>(_ paths: [String], _ work: @escaping @Sendable (String) -> T) -> [T] {
        let next = Mutex(0)
        let answers = Mutex([Int: T]())
        DispatchQueue.concurrentPerform(iterations: min(4, paths.count)) { _ in
            withDownloads(allowed: false) {
                while true {
                    let index = next.withLock { index in defer { index += 1 }; return index }
                    guard index < paths.count else { return }
                    let answer = autoreleasepool { work(paths[index]) }
                    answers.withLock { $0[index] = answer }
                }
            }
        }
        return answers.withLock { answers in paths.indices.compactMap { answers[$0] } }
    }

    private static func zip(_ paths: [String], _ progress: @Sendable (Int64, Int64) -> Void, _ isStopped: @Sendable () -> Bool) -> Result {
        var result = Result()
        // What is inside another one of them goes along with that.
        let paths = FileWork.outermost(paths)
        guard let first = paths.first else { return result }
        do throws(Problem) {
            let folder = PathForms.parent(first) ?? "/"
            let name = paths.count == 1 ? (first as NSString).lastPathComponent : "Archive"
            let held = FileWork.held(in: folder)
            do throws(Problem) {
                try Archive.zip(paths, to: held, progress, isStopped)
                result.made = [try FileWork.keep(held, in: folder, as: name, ending: "zip")]
            } catch {
                Tree.discard(held)
                throw error
            }
            result.bytes = ItemFacts.read(result.made[0].path)?.size ?? 0
            result.sources = paths.count
        } catch {
            result.refused.append((first, error))
        }
        return result
    }

    private static func unzip(_ paths: [String], _ progress: @Sendable (Int64, Int64) -> Void, _ isStopped: @Sendable () -> Bool) -> Result {
        var result = Result()
        for path in paths {
            let held = FileWork.held(in: PathForms.parent(path) ?? "/")
            do throws(Problem) {
                if isStopped() { throw .stopped }
                let made = try Archive.unzip(path, by: held, progress, isStopped)
                result.made.append(made)
                if let tree = try? Tree(made.path) {
                    for entry in tree.entries where entry.kind != S_IFDIR && !entry.isExtra {
                        result.count += 1
                        result.bytes += entry.size
                    }
                }
            } catch {
                Tree.discard(held)
                result.refused.append((path, error))
            }
        }
        result.sources = result.made.count
        return result
    }
}

// MARK: Keeping what was made

extension FileWork {
    /// A new file, and which one it is, so that undoing never takes another in its place.
    public struct Made: Equatable, Sendable {
        public var path: String
        let identity: Identity
        /// What it was like when it was made. Whatever the person did to it since is theirs.
        let stamp: Int?

        /// The same one under another name.
        public func renamed(_ path: String) -> Made { Made(path: path, identity: identity, stamp: stamp) }
    }

    /// Hidden until it is whole.
    static func held(in folder: String) -> String { join(folder, ".whippet-" + UUID().uuidString) }

    /// Gives it the first free name.
    static func keep(_ held: String, in folder: String, as stem: String, ending: String) throws(Problem) -> Made {
        for number in 1...10_000 {
            let target = join(folder, NewFile.name(stem, number, ending))
            do throws(Problem) { try place(held, target) } catch {
                if error == .taken { continue }
                throw error
            }
            guard let identity = identity(target) else { throw .gone }
            return Made(path: target, identity: identity, stamp: try? Tree(target).ownStamp)
        }
        throw .taken
    }

    static func keep(_ data: Data, in folder: String, as stem: String, ending: String) throws(Problem) -> Made {
        let held = held(in: folder)
        do throws(Problem) {
            try write(data, held)
            return try keep(held, in: folder, as: stem, ending: ending)
        } catch {
            unlink(held)
            throw error
        }
    }

    static func write(_ data: Data, _ path: String) throws(Problem) {
        let file = try create(path)
        var reason = data.withUnsafeBytes { write($0, to: file) }
        // Some disks only say now that they are full.
        if Darwin.close(file) != 0, reason == 0 { reason = errno }
        if reason != 0 { throw problem(reason, path) }
    }

    static func create(_ path: String) throws(Problem) -> Int32 {
        let file = Darwin.open(path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o666)
        if file >= 0 { return file }
        let (reason, folder) = (errno, PathForms.parent(path) ?? "/")
        throw identity(folder) == nil ? .folderGone : problem(reason, folder)
    }

    /// All of it. Returns 0, or the `errno` that says why not.
    static func write(_ bytes: UnsafeRawBufferPointer, to file: Int32) -> Int32 {
        var rest = bytes
        while !rest.isEmpty {
            let count = Darwin.write(file, rest.baseAddress, min(rest.count, 1 << 20))
            if count < 0, errno == EINTR { continue }
            if count <= 0 { return count < 0 ? errno : EIO }
            rest = UnsafeRawBufferPointer(rebasing: rest.dropFirst(count))
        }
        return 0
    }

    /// Puts what was made in the Trash. Whatever has its place by now is left alone.
    public static func unmake(_ made: [Made], trash: @Sendable (String) throws -> String) -> Result {
        withDownloads(allowed: false) {
            var result = Result()
            for item in made {
                do throws(Problem) {
                    guard let now = identity(item.path) else { throw .gone }
                    if now != item.identity { throw .changed }
                    if try Tree(item.path).ownStamp != item.stamp { throw .changed }
                    do {
                        result.done.append(Done(from: item.path, to: try trash(item.path), identity: now))
                    } catch {
                        throw Problem.other("it could not be put in the Trash")
                    }
                } catch {
                    result.refused.append((item.path, error))
                }
            }
            return result
        }
    }
}
