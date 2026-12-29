import AppKit
import Inside
import WhippetCore

/// Makes and keeps the small pictures of the grid. Only what was asked for last is made, and never on the main thread.
@MainActor
@Observable
final class SmallPictures {
    /// Changes when one arrives, for what is said about it.
    private(set) var arrivals = 0

    @ObservationIgnored private var kept: [String: Kept] = [:]
    @ObservationIgnored private var cost = 0
    @ObservationIgnored private var uses = 0
    /// Files may be others in another showing of the panel.
    @ObservationIgnored private var showing = 0
    @ObservationIgnored private var waiting: [SmallPictureJob] = []
    /// The side each is made in.
    @ObservationIgnored private var running: [String: Int] = [:]
    /// Taking so long that others go on, as from a drive that does not answer.
    @ObservationIgnored private var stuck: Set<String> = []
    @ObservationIgnored private var inSight: Set<String> = []
    @ObservationIgnored private var givesBack: Task<Void, Never>?

    @ObservationIgnored private var words: [String: Words] = [:]
    @ObservationIgnored private var unread: [String] = []
    @ObservationIgnored private var query: InsideQuery?
    @ObservationIgnored private var isReading = false

    /// The places in the grid, told when theirs arrives.
    @ObservationIgnored private let views = NSHashTable<TileDrawing>.weakObjects()
    @ObservationIgnored var isCloudOnly: @Sendable (String, ItemFacts) -> Bool = { $1.isCloudOnly }

    /// About 300 of them.
    private static let mostKept = 100 << 20
    private static let atOnce = 4
    private static let mostStuck = 8
    private static let lane = PictureLane()

    private struct Kept {
        var small: SmallPicture
        var used: Int
        var showing: Int
    }

    private struct Words {
        var read: PictureWords
        var query: InsideQuery
        var frames: [CGRect]
        var used: Int
    }

    func add(_ view: TileDrawing) { views.add(view) }

    subscript(path: String) -> SmallPicture? {
        guard let small = kept[path]?.small else { return nil }
        uses += 1
        kept[path]?.used = uses
        return small
    }

    /// Where a picture says what is looked for, from its lower left, once that is known.
    func frames(in path: String) -> [CGRect] {
        guard let query, let known = words[path], known.query == query else { return [] }
        return known.frames
    }

    /// The sides pictures are made in, so that a little more room does not make all of them again.
    static func side(for cell: CGSize, scale: CGFloat) -> Int {
        let wanted = max(cell.width, cell.height) * scale
        return [400, 640].first { CGFloat($0) >= wanted } ?? 1024
    }

    /// These are in sight, and the next ones will be soon. Whatever else was still to be made is not needed any more.
    func want(_ sight: [LauncherRow], next: [LauncherRow], side: Int, finding: InsideQuery?) {
        inSight = Set(sight.map(\.path))
        // No more ahead than can be kept beside those in sight. Most pictures are no taller than 4 by 3.
        let room = Self.mostKept / 10 * 9 / (side * side * 3)
        let rows = sight + next.filter { !inSight.contains($0.path) }.prefix(max(room - sight.count, 0))
        waiting = rows.compactMap { row in
            // One that is being made smaller than this is made again after that.
            if let made = running[row.path], made >= side { return nil }
            let known = kept[row.path]
            if let known, known.showing == showing, known.small.side >= side || known.small.image == nil { return nil }
            return SmallPictureJob(path: row.path, name: row.name, isFolder: row.isFolder, side: side, known: known?.small, isCloudOnly: isCloudOnly)
        }
        makeNext()
        query = finding
        unread = finding == nil ? [] : rows.filter { $0.hit != nil && PictureGrid.sort(of: $0.name) == .picture && words[$0.path]?.query != finding }.map(\.path)
        readNext()
    }

    private func makeNext() {
        while running.count - stuck.count < Self.atOnce, let index = waiting.firstIndex(where: { running[$0.path] == nil }) {
            let job = waiting.remove(at: index)
            running[job.path] = job.side
            let asked = showing
            let late = Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { self?.isLate(job.path) }
            }
            Task.detached(executorPreference: Self.lane, priority: .userInitiated) { [weak self] in
                let small = await job.run()
                late.cancel()
                await self?.made(small, job, asked)
            }
        }
    }

    private func isLate(_ path: String) {
        guard running[path] != nil, stuck.count < Self.mostStuck else { return }
        stuck.insert(path)
        makeNext()
    }

    private func made(_ small: SmallPicture?, _ job: SmallPictureJob, _ asked: Int) {
        running[job.path] = nil
        stuck.remove(job.path)
        if let small {
            uses += 1
            if let old = kept[job.path]?.small, old.changed != small.changed { words[job.path] = nil }
            cost += small.cost - (kept[job.path]?.small.cost ?? 0)
            kept[job.path] = Kept(small: small, used: uses, showing: asked)
            if cost > Self.mostKept { drop() }
            tell(job.path)
        } else {
            kept[job.path]?.showing = asked
        }
        makeNext()
    }

    private func tell(_ path: String) {
        arrivals += 1
        for view in views.allObjects where view.path == path { view.needsDisplay = true }
    }

    /// The ones not looked at for longest, a tenth at a time, and never what is in sight.
    private func drop() {
        for (path, one) in kept.sorted(by: { $0.value.used < $1.value.used }) where !inSight.contains(path) {
            guard cost > Self.mostKept / 10 * 9 else { break }
            cost -= one.small.cost
            kept[path] = nil
        }
    }

    // MARK: Words

    /// One at a time: it takes all of a processor for a tenth of a second or more.
    private func readNext() {
        guard !isReading, let query, !unread.isEmpty else { return }
        let path = unread.removeFirst()
        // Reading it would download it.
        guard kept[path]?.small.isCloudOnly != true else { return readNext() }
        isReading = true
        let known = words[path]?.read
        Task.detached(priority: .utility) { [weak self] in
            let read = known ?? PictureWords(path)
            let frames = read.places(of: query)
            await self?.read(path, read, query, frames)
        }
    }

    private func read(_ path: String, _ read: PictureWords, _ asked: InsideQuery, _ frames: [CGRect]) {
        isReading = false
        uses += 1
        words[path] = Words(read: read, query: asked, frames: frames, used: uses)
        if words.count > 200, let oldest = words.min(by: { $0.value.used < $1.value.used })?.key { words[oldest] = nil }
        tell(path)
        readNext()
    }

    // MARK: Showing

    func opened() {
        givesBack?.cancel()
        givesBack = nil
        showing += 1
    }

    /// These are other files now, or were moved.
    func changed(_ paths: [String]) {
        for path in paths {
            kept[path]?.showing = -1
            words[path] = nil
        }
    }

    func closed() {
        (waiting, unread, inSight) = ([], [], [])
        givesBack?.cancel()
        guard !kept.isEmpty || !words.isEmpty || !running.isEmpty else { return }
        givesBack = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            if !Task.isCancelled { self?.giveBack() }
        }
    }

    func giveBack() { (kept, words, cost) = ([:], [:], 0) }

    /// For checks.
    var report: String { "kept \(kept.values.count { $0.small.image != nil }) of \(kept.count), \(cost >> 20) MB, waiting \(waiting.count + running.count + unread.count + (isReading ? 1 : 0))" }
}

/// Threads of its own, so that a drive that does not answer holds up nothing else in the app.
private final class PictureLane: TaskExecutor {
    private let queue = DispatchQueue(label: "pictures", qos: .userInitiated, attributes: .concurrent)

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        queue.async { job.runSynchronously(on: self.asUnownedTaskExecutor()) }
    }
}
