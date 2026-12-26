import CoreServices
import Foundation
import Synchronization

public enum IndexStatus: Equatable, Sendable {
    /// Being read for the first time, or again. The number is what has been read so far.
    case reading(Int)
    case ready(Int)
    /// Home could not be read.
    case failed
}

/// For who keeps something about the files too.
public enum IndexChange: Sendable {
    /// Opened, or read again: anything may be another.
    case all
    /// Files and folders that are gone, and then files that came or changed.
    case some(gone: [String], files: [IndexedFile])
}

/// Owns the index: opens the saved one, reads the disk when there is none, and follows changes.
public final class IndexKeeper: @unchecked Sendable {
    /// Past this many changes the side list is folded in, which keeps searches fast.
    static let foldAfter = 2000

    public let index = FileIndex()
    private let rules: IndexRules
    private let file: URL
    private let report: @Sendable (IndexStatus) -> Void
    private let changes: @Sendable (IndexChange, FileIndex) -> Void
    private let crawl = Mutex<(current: Crawl?, stopped: Bool)>((nil, true))

    // Everything below is only touched on `queue`.
    private let queue = DispatchQueue(label: "com.zawalid.pathbar.index", qos: .utility)
    private var streams: [ChangeStream] = []
    private var lastEvent: UInt64 = 0
    private lazy var reader = FolderReader()
    /// Streams still reporting what changed while the app was closed, and how many folders that was.
    private var catchingUp = 0
    private var caughtUp = 0
    private let catchUpLimit: Int

    public convenience init(rules: IndexRules, file: URL, report: @escaping @Sendable (IndexStatus) -> Void = { _ in }, changes: @escaping @Sendable (IndexChange, FileIndex) -> Void = { _, _ in }) {
        self.init(rules: rules, file: file, catchUpLimit: 5000, report: report, changes: changes)
    }

    /// Past `catchUpLimit` changed folders, reading everything again is quicker than visiting them one by one.
    init(rules: IndexRules, file: URL, catchUpLimit: Int, report: @escaping @Sendable (IndexStatus) -> Void, changes: @escaping @Sendable (IndexChange, FileIndex) -> Void = { _, _ in }) {
        (self.rules, self.file, self.catchUpLimit, self.report, self.changes) = (rules, file, catchUpLimit, report, changes)
    }

    public func start() {
        crawl.withLock { $0.stopped = false }
        queue.async { [self] in
            if let snapshot = Snapshot.open(file, rules: rules) { use(snapshot) } else { read() }
        }
    }

    /// Saves what changed. Returns once it is safe to quit.
    public func stop() {
        crawl.withLock {
            $0.stopped = true
            $0.current?.cancel()
        }
        queue.sync {
            streams = []
            if index.changeCount > 0 { fold() }
        }
    }

    /// Reads the disk again. The old index answers until the new one is ready.
    public func rebuild() {
        queue.async { [self] in
            streams = []
            read()
        }
    }

    /// Something in these folders was just changed by the app itself. macOS says so too, but up to a second later.
    public func look(in folders: Set<String>) {
        queue.async { [self] in
            guard !crawl.withLock({ $0.stopped }) else { return }
            update(Dictionary(uniqueKeysWithValues: folders.map { ($0, false) }))
        }
    }

    /// Removes the index from memory and disk.
    public func erase() {
        stop()
        queue.sync {
            index.replace(with: nil)
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func use(_ snapshot: Snapshot) {
        index.replace(with: snapshot)
        lastEvent = snapshot.eventID
        report(.ready(index.count))
        changes(.all, index)
        follow()
    }

    private func read() {
        let crawl = Crawl(rules: rules)
        let go = self.crawl.withLock { state in
            if !state.stopped { state.current = crawl }
            return !state.stopped
        }
        guard go else { return }
        report(.reading(0))
        let finished = Mutex(false)
        let first = index.count == 0
        let progress = DispatchQueue(label: "com.zawalid.pathbar.index.progress", qos: .userInitiated)
        @Sendable func showProgress(after delay: Double) {
            progress.asyncAfter(deadline: .now() + delay) { [self] in
                guard !finished.withLock({ $0 }) else { return }
                report(.reading(crawl.count))
                // Until there is an index, what has been read so far can be searched.
                if first, let partial = crawl.partial() {
                    finished.withLock { if !$0 { index.replace(with: partial) } }
                }
                showProgress(after: delay * 1.5)
            }
        }
        showProgress(after: 0.5)
        var snapshot: Snapshot?
        DispatchQueue.global(qos: .userInitiated).sync { snapshot = crawl.run() }
        finished.withLock { $0 = true }
        self.crawl.withLock { $0.current = nil }
        guard let snapshot else {
            if !self.crawl.withLock({ $0.stopped }) { report(.failed) }
            return
        }
        use(saved(snapshot))
    }

    /// The same index mapped from disk, which the system can drop from memory; the one given when it cannot be saved.
    private func saved(_ snapshot: Snapshot) -> Snapshot {
        do {
            try snapshot.write(to: file)
        } catch {
            return snapshot
        }
        return Snapshot.open(file, rules: rules) ?? snapshot
    }

    private func fold() {
        guard let snapshot = index.compacted(rules: rules, eventID: lastEvent) else { return }
        index.replace(with: saved(snapshot))
    }

    private func follow() {
        let handler: @Sendable ([ChangeStream.Change], UInt64) -> Void = { [weak self] in self?.apply($0, $1) }
        let library = rules.home + "/Library"
        // Library changes all the time and only its cloud drives matter, so they are followed on their own.
        streams = [ChangeStream([rules.home], except: [library, rules.home + "/.Trash"], since: lastEvent, queue: queue, handler: handler)].compactMap { $0 }
        let cloud = ["/Mobile Documents", "/CloudStorage"].map { library + $0 }.filter { rules.covers($0) && FileManager.default.fileExists(atPath: $0) }
        if !cloud.isEmpty, let stream = ChangeStream(cloud, since: lastEvent, queue: queue, handler: handler) { streams.append(stream) }
        (catchingUp, caughtUp) = (streams.count, 0)
    }

    private func apply(_ changes: [ChangeStream.Change], _ last: UInt64) {
        guard !crawl.withLock({ $0.stopped }) else { return }
        var folders: [String: Bool] = [:]
        for change in changes {
            if change.has(kFSEventStreamEventFlagHistoryDone) {
                catchingUp -= 1
                continue
            }
            let lost = change.has(kFSEventStreamEventFlagMustScanSubDirs)
            if change.has(kFSEventStreamEventFlagEventIdsWrapped) || (lost && (rules.home + "/").hasPrefix(change.folder == "/" ? "/" : change.folder + "/")) {
                streams = []
                read()
                return
            }
            folders[change.folder] = (folders[change.folder] ?? false) || lost
        }
        folders = folders.filter { rules.covers($0.key) }
        if catchingUp > 0 { caughtUp += folders.count }
        if max(folders.count, caughtUp) > catchUpLimit {
            streams = []
            read()
            return
        }
        lastEvent = max(lastEvent, last)
        update(folders)
    }

    /// Each folder, and whether everything under it is looked at too.
    private func update(_ folders: [String: Bool]) {
        let before = (index.count, index.changeCount)
        var all: (gone: [String], files: [IndexedFile]) = ([], [])
        for (folder, deep) in folders {
            let found = index.refresh(folder: folder, deep: deep, rules: rules, reader: reader)
            all = (all.gone + found.gone, all.files + found.files)
        }
        // One that moved or was renamed leaves the count as it was.
        let isChanged = (index.count, index.changeCount) != before
        if index.changeCount > Self.foldAfter { fold() }
        if isChanged { report(.ready(index.count)) }
        if !all.gone.isEmpty || !all.files.isEmpty { changes(.some(gone: all.gone, files: all.files), index) }
    }
}
