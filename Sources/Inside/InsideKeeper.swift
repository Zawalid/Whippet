import FileIndex
import Foundation
import WhippetCore
import Synchronization

public enum InsideStatus: Equatable, Sendable {
    /// Turned off in settings.
    case off
    /// Read for the first time, in percent.
    case reading(Int)
    /// The same, but the Mac runs on a battery that is not full enough.
    case waiting(Int)
    /// With how many files were read.
    case ready(Int)
    case failed
}

/// Keeps what the files say current: reads all of them once, quietly, and then each one that changes.
public final class InsideKeeper: @unchecked Sendable {
    /// More files of one kind in one folder were made by a program.
    static let crowd = 3000
    /// Files this large that change all the time, such as logs, are not read every few seconds.
    private static let heavy = 200_000
    /// Seconds for one document. Of a longer one, what was read until then can be found.
    private static let longest = 20.0

    private struct Item {
        var file: IndexedFile
        var kind: InsideKind
        /// Roughly how many milliseconds reading it takes.
        var cost: Int
    }

    private let file: URL
    private let git: GitReader?
    private let hasPower: @Sendable () -> Bool
    private let delay: Double
    private let report: @Sendable (InsideStatus) -> Void
    private let shared: Mutex<(store: InsideStore?, rules: InsideRules, isStopped: Bool)>
    /// Since when a document is being read.
    private let reading = Mutex<ContinuousClock.Instant?>(nil)

    // Everything below is only touched on `queue`.
    private let queue = DispatchQueue(label: "com.zawalid.whippet.inside", qos: .utility)
    private var index: FileIndex?
    private var isBehind = false
    private var gone: Set<String> = []
    private var changed: [String: UInt32] = [:]
    /// The files of the first reading, the last to be read first.
    private var backlog: [Item] = []
    private var (left, whole) = (0, 0)
    private var crowded: Set<String> = []
    private var ignored: [String: [String]] = [:]
    private var lastRead: [String: ContinuousClock.Instant] = [:]
    /// When it works next, if it waits.
    private var due: ContinuousClock.Instant?
    /// Files the app was reading when it ended in the middle, and how often.
    private var strikes: [String: Int] = [:]

    /// The index that answers, unless it is turned off.
    public var store: InsideStore? { shared.withLock { $0.store } }
    public var rules: InsideRules { shared.withLock { $0.rules } }
    private var isStopped: Bool { shared.withLock { $0.isStopped } }

    /// `delay` is how long a changed file waits, in seconds, since most are saved more than once.
    public init(
        file: URL, rules: InsideRules, git: GitReader? = GitReader.find(), delay: Double = 2, hasPower: @escaping @Sendable () -> Bool = { true },
        report: @escaping @Sendable (InsideStatus) -> Void = { _ in }
    ) {
        (self.file, self.git, self.delay, self.hasPower, self.report) = (file, git, delay, hasPower, report)
        shared = Mutex((nil, rules, true))
    }

    public func start() {
        shared.withLock { $0.isStopped = false }
        queue.async { [self] in
            guard !isStopped else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard let store = InsideStore(file: file) else { return report(.failed) }
            shared.withLock { $0.store = store }
            strikes = Self.strikes(marker)
            isBehind = index != nil
            tell()
            schedule(after: 0)
        }
    }

    /// Never waits for a document that is being read, which can take many seconds.
    public func stop() {
        let store = shared.withLock { shared in
            defer { (shared.isStopped, shared.store) = (true, nil) }
            return shared.store
        }
        // It did not end in the middle by itself, unless one document kept it.
        if reading.withLock({ $0.map { $0.duration(to: .now) < .seconds(Self.longest * 2) } ?? true }) { try? FileManager.default.removeItem(at: marker) }
        queue.async { [self] in
            // Closing it writes to the disk, so the last to hold it must be this queue.
            withExtendedLifetime(store) { (isBehind, gone, changed, backlog, left, whole) = (false, [], [:], [], 0, 0) }
        }
    }

    /// Takes it off the disk too, `then` says when.
    public func erase(then done: @escaping @Sendable () -> Void = {}) {
        stop()
        report(.off)
        queue.async { [self] in
            InsideStore.remove(file)
            try? FileManager.default.removeItem(at: marker)
            done()
        }
    }

    /// The names say that something changed.
    public func follow(_ change: IndexChange, of index: FileIndex) {
        queue.async { [self] in
            self.index = index
            // It compares everything when it starts.
            guard !isStopped else { return }
            switch change {
            case .all:
                isBehind = true
                (gone, changed) = ([], [:])
                schedule(after: 0)
            case .some(let gone, let files):
                for path in gone {
                    self.gone.insert(path)
                    if !changed.isEmpty { changed = changed.filter { $0.key != path && !$0.key.hasPrefix(path + "/") } }
                }
                for file in files where rules.kind(file.path) != nil { changed[file.path] = file.changed }
                if !self.gone.isEmpty || !changed.isEmpty { schedule(after: delay) }
            }
        }
    }

    // MARK: Working

    private func schedule(after seconds: Double) {
        guard seconds > 0 else { return queue.async { [weak self] in self?.work() } }
        let new = ContinuousClock.now + .seconds(seconds)
        // Waiting for power must not hold up a file that was just saved.
        if let due, due <= new { return }
        due = new
        queue.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, due == new else { return }
            due = nil
            work()
        }
    }

    /// A little at a time, so that what changes meanwhile does not wait for the rest.
    private func work() {
        guard !isStopped, let store else { return }
        if isBehind, let index {
            isBehind = false
            compare(index, store)
        }
        if !gone.isEmpty || !changed.isEmpty, !catchUp(store) { return failed() }
        guard !backlog.isEmpty else { return tell() }
        guard hasPower() else {
            report(store.isComplete ? .ready(store.count) : .waiting(percent))
            return schedule(after: 30)
        }
        var (batch, cost, taken): ([InsideStore.Entry], Int, [Item]) = ([], 0, [])
        let start = ContinuousClock.now
        while let item = backlog.popLast(), !isStopped {
            batch += entry(item).map { [$0] } ?? []
            cost += item.cost
            taken.append(item)
            if batch.count >= 200 || start.duration(to: .now) > .milliseconds(200) { break }
        }
        // What was being read when it was turned off is not whole.
        guard !isStopped else { return }
        guard store.put(batch) else {
            // Most likely there is no room left on the disk.
            backlog += taken.reversed()
            return failed()
        }
        left -= cost
        if backlog.isEmpty, !isStopped {
            store.tidy()
            store.isComplete = true
        }
        tell()
        if !backlog.isEmpty { schedule(after: 0) }
    }

    private func failed() {
        guard !isStopped else { return }
        report(.failed)
        schedule(after: 60)
    }

    private var percent: Int { whole == 0 ? 0 : min(max(100 - left * 100 / whole, 0), 99) }

    private func tell() {
        guard !isStopped, let store else { return }
        report(store.isComplete || backlog.isEmpty && index != nil && !isBehind ? .ready(store.count) : .reading(percent))
    }

    private static func cost(_ path: String, _ kind: InsideKind) -> Int {
        kind == .screenshot ? 400 : InsideKind.packed.contains((path as NSString).pathExtension.lowercased()) ? 20 : 2
    }

    /// Everything there is against everything that was read.
    private func compare(_ index: FileIndex, _ store: InsideStore) {
        findIgnored(index)
        let rules = rules
        var wanted: [(file: IndexedFile, kind: InsideKind)] = []
        var folders: [String: [Int]] = [:]
        for file in index.files(endingIn: InsideKind.textEndings.union(InsideKind.packed).union(InsideKind.pictures), omits: rules.omits) {
            guard let kind = rules.kind(file.path), !InsideRules.isSecret(file.path) else { continue }
            wanted.append((file, kind))
            folders[PathForms.parent(file.path) ?? "/", default: [0, 0, 0]][kind.rawValue] += 1
        }
        crowded = Set(folders.flatMap { folder, counts in counts.indices.filter { counts[$0] > Self.crowd }.map { "\($0):" + folder } })
        wanted.removeAll { crowded.contains("\($0.kind.rawValue):" + (PathForms.parent($0.file.path) ?? "/")) }
        var known = store.all()
        whole = 0
        backlog = []
        left = 0
        for (file, kind) in wanted {
            let cost = Self.cost(file.path, kind)
            whole += cost
            if known.removeValue(forKey: file.path) == file.changed { continue }
            left += cost
            backlog.append(Item(file: file, kind: kind, cost: cost))
        }
        // What is quick to read first, and of that the last changed.
        backlog.sort { ($0.cost, $1.file.changed) > ($1.cost, $0.file.changed) }
        if !known.isEmpty { store.remove(Array(known.keys)) }
        if backlog.isEmpty { store.isComplete = true }
    }

    private func findIgnored(_ index: FileIndex) {
        guard let git else { return }
        let roots = index.folders(holding: ".git").filter { !InsideRules.isSecondCopy($0) }
        let found = Mutex<[String: [String]]>([:])
        let next = Mutex(0)
        // More at once would take the whole Mac for a moment.
        DispatchQueue.concurrentPerform(iterations: 2) { _ in
            while !isStopped, let root = next.withLock({ next in
                defer { next += 1 }
                return next < roots.count ? roots[next] : nil
            }) {
                let folders = git.ignoredFolders(in: root)
                if !folders.isEmpty { found.withLock { $0[root] = folders } }
            }
        }
        use(found.withLock { $0 })
    }

    private func use(_ new: [String: [String]]) {
        ignored = new
        shared.withLock { $0.rules.ignored = Set(new.values.joined()) }
    }

    /// Files that were just made, saved, moved or thrown away.
    /// False when it could not be saved, to be tried again.
    private func catchUp(_ store: InsideStore) -> Bool {
        if !gone.isEmpty {
            store.remove(Array(gone))
            backlog.removeAll { item in
                guard gone.contains(where: { item.file.path == $0 || item.file.path.hasPrefix($0 + "/") }) else { return false }
                left -= item.cost
                return true
            }
            gone = []
        }
        guard !changed.isEmpty else { return true }
        let home = rules.home
        let files = changed
        func failed() -> Bool {
            changed.merge(files) { new, _ in new }
            return false
        }
        changed = [:]
        // A project may have begun to leave out more.
        if let git {
            let some = files.keys.filter { !isOmitted($0) }
            let roots = Set(Set(some.compactMap { PathForms.parent($0) }).compactMap { GitReader.root(of: $0, home: home) })
            if !roots.isEmpty, roots.count <= 20 {
                var new = ignored
                for root in roots { new[root] = git.ignoredFolders(in: root) }
                if new != ignored { use(new) }
            }
        }
        var batch: [InsideStore.Entry] = []
        var out: [String] = []
        var isLater = false
        for (path, date) in files.sorted(by: { $0.value > $1.value }) {
            guard !isStopped, let kind = rules.kind(path) else { continue }
            if InsideRules.isSecret(path) || isOmitted(path) || crowded.contains("\(kind.rawValue):" + (PathForms.parent(path) ?? "/")) {
                out.append(path)
                continue
            }
            if let last = lastRead[path], last.duration(to: .now) < .seconds(60), (ItemFacts.read(path)?.size ?? 0) > Self.heavy {
                changed[path] = date
                isLater = true
                continue
            }
            batch += entry(Item(file: IndexedFile(path: path, changed: date), kind: kind, cost: 0)).map { [$0] } ?? []
            guard !isStopped else { return true }
            lastRead[path] = .now
            if batch.count >= 200 {
                guard store.put(batch) else { return failed() }
                batch = []
            }
        }
        guard store.put(batch) else { return failed() }
        if !out.isEmpty { store.remove(out) }
        if lastRead.count > 1000 { lastRead = lastRead.filter { $0.value.duration(to: .now) < .seconds(60) } }
        if isLater { schedule(after: 15) }
        return true
    }

    private func isOmitted(_ path: String) -> Bool { rules.leavesOut(PathForms.parent(path) ?? "/") }

    private func entry(_ item: Item) -> InsideStore.Entry? {
        let path = item.file.path
        var info = stat()
        // What a link leads to is read where it is.
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
        let isSlow = item.kind == .screenshot || InsideKind.packed.contains((path as NSString).pathExtension.lowercased())
        var text = ""
        if isSlow {
            // A damaged document can end the app. The same one must not do that each time it starts.
            let strike = (strikes[path] ?? 0) + 1
            guard strike <= 2 else {
                // At once: the next one may end the app too, and then this would be forgotten.
                store?.put([InsideStore.Entry(path: path, changed: item.file.changed, kind: item.kind, text: "", isKept: false)])
                return nil
            }
            do {
                try? Data("\(strike) \(path)".utf8).write(to: marker)
                reading.withLock { $0 = .now }
                defer { reading.withLock { $0 = nil } }
                // One that takes longer is known by how it begins.
                let start = ContinuousClock.now
                text = FileText.read(path) { [self] in isStopped || start.duration(to: .now) > .seconds(Self.longest) } ?? ""
                try? FileManager.default.removeItem(at: marker)
            }
        } else {
            text = FileText.read(path) ?? ""
        }
        if InsideRules.holdsKey(text) { text = "" }
        return InsideStore.Entry(path: path, changed: item.file.changed, kind: item.kind, text: text, isKept: isSlow)
    }

    private var marker: URL { file.appendingPathExtension("now") }

    private static func strikes(_ marker: URL) -> [String: Int] {
        guard let text = try? String(contentsOf: marker, encoding: .utf8), let space = text.firstIndex(of: " "), let count = Int(text[..<space]) else { return [:] }
        return [String(text[text.index(after: space)...]): count]
    }
}
