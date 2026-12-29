import FileIndex
import Foundation
import WhippetCore
import Synchronization

/// One folder being weighed, or weighed. Shared with the threads that do it.
final class Weighing: Sendable {
    enum Phase { case weighing, asking, done, paused, stopped }

    private struct State {
        var phase = Phase.weighing
        var stop = Flag()
        var free: String?
        var began = ContinuousClock.now
        /// How often it is being read again after something changed.
        var updates = 0
    }

    let weigher: SpaceWeigher
    let folder: String
    private let state = Mutex(State())
    /// Left once all is weighed.
    private let ended = DispatchSemaphore(value: 0)

    init(_ folder: String, leavingOut: Set<String>) { (self.folder, weigher) = (folder, SpaceWeigher(folder, leavingOut: leavingOut)) }

    var phase: Phase { state.withLock(\.phase) }
    /// "170 GB free on this Mac".
    var free: String? { state.withLock(\.free) }
    var isUpdating: Bool { state.withLock { $0.updates > 0 } }
    /// Long enough to say so.
    var isSlow: Bool { state.withLock { ContinuousClock.now - $0.began > .milliseconds(300) } }

    /// Whether more is to come for this view.
    func isUnderWay(_ view: SpaceView) -> Bool { switch phase { case .weighing: true; case .asking: view == .builds; default: false } }

    /// Most folders are weighed before anyone could see them half done.
    func wait(_ time: DispatchTimeInterval) { if phase == .weighing, ended.wait(timeout: .now() + time) == .success { ended.signal() } }

    func stop(_ phase: Phase) {
        state.withLock {
            guard $0.phase == .weighing || $0.phase == .asking || phase == .stopped && $0.phase == .paused else { return }
            $0.stop.withLock { $0 = true }
            $0.phase = phase
        }
    }

    /// Weighs what is left. `ask` finds what Git leaves out.
    func run(_ ask: @escaping @Sendable ([String]) -> [String], _ changed: @escaping @Sendable () -> Void) {
        let stop = Flag()
        state.withLock { ($0.phase, $0.stop, $0.began) = (.weighing, stop, .now) }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            lookForRoom()
            guard weigher.weigh(changed, isCancelled: { stop.withLock { $0 } }), go(on: stop, .asking) else { return }
            ended.signal()
            changed()
            askGit(ask)
            if go(on: stop, .done) { changed() }
        }
    }

    /// Unless it was stopped, or begun anew.
    private func go(on stop: Flag, _ phase: Phase) -> Bool {
        state.withLock {
            guard $0.stop === stop, !stop.withLock({ $0 }) else { return false }
            $0.phase = phase
            return true
        }
    }

    private func askGit(_ ask: ([String]) -> [String]) {
        let unsure = weigher.unsureOfGit()
        if !unsure.isEmpty { weigher.leftOut(ask(unsure), of: unsure) }
    }

    func beginUpdate() { state.withLock { $0.updates += 1 } }

    /// These folders changed. `changed` is called when that is known, and once more after Git was asked about what is new.
    func update(_ folders: Set<String>, _ ask: ([String]) -> [String], _ changed: () -> Void) {
        // One that was stopped on the way is not weighed further.
        let wasDone = weigher.isDone
        weigher.refresh(folders) { [self] in !wasDone && (phase == .stopped || phase == .paused) }
        lookForRoom()
        state.withLock { $0.updates -= 1 }
        changed()
        guard phase == .done, !weigher.unsureOfGit().isEmpty else { return }
        askGit(ask)
        changed()
    }

    private func lookForRoom() {
        let words = Self.room(on: folder)
        state.withLock { $0.free = words }
    }

    /// How much is free on the disk a folder is on.
    private static func room(on folder: String) -> String? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeIsInternalKey, .volumeLocalizedNameKey]
        guard let facts = try? URL(filePath: folder).resourceValues(forKeys: keys) else { return nil }
        // Some disks only know the plain number.
        let bytes = max(facts.volumeAvailableCapacityForImportantUsage ?? 0, Int64(facts.volumeAvailableCapacity ?? 0))
        guard bytes > 0 else { return nil }
        let isElsewhere = folder.hasPrefix("/Volumes/") && facts.volumeIsInternal != true
        return "\(SpaceWords.size(bytes)) free on \(isElsewhere ? facts.volumeLocalizedName ?? "this disk" : "this Mac")"
    }
}

/// Everything weighed while the panel is open. What was weighed once is not weighed again for a folder in it.
@MainActor
final class SpaceService {
    private let git: GitService
    private var all: [Weighing] = []
    /// The last one asked for, which is asked for again with every key.
    private var last: (folder: String, one: Weighing)?
    /// More is known. Called often while weighing.
    var changed: () -> Void = {}
    /// One after the other.
    private let updates = DispatchQueue(label: "com.zawalid.whippet.space", qos: .userInitiated)

    init(git: GitService) { self.git = git }

    /// What knows about a folder, begun now if there is none yet.
    func weighing(_ folder: String) -> Weighing {
        if let known = known(folder) {
            if known.phase == .paused { run(known) }
            return known
        }
        // Two at once would only wait for each other.
        for other in all { other.stop(.paused) }
        let new = Weighing(folder, leavingOut: git.hasAccess ? [] : Set(ProtectedPlaces.asking(home: git.home)))
        all.append(new)
        run(new)
        return new
    }

    /// The same, but never begins it.
    func known(_ folder: String) -> Weighing? {
        if let last, last.folder == folder { return last.one }
        let one = all.first { covers($0, folder) }
        // While it is weighed it may still turn out not to be in there.
        last = one.flatMap { $0.folder == folder || $0.phase != .weighing ? (folder, $0) : nil }
        return one
    }

    private func covers(_ one: Weighing, _ folder: String) -> Bool {
        if one.folder == folder { return true }
        guard folder.hasPrefix(one.folder == "/" ? "/" : one.folder + "/") else { return false }
        // Until all is weighed it may just not have come to that one yet. A link leads elsewhere.
        return one.phase == .weighing ? !Self.isLink(folder) : one.weigher.has(folder)
    }

    private static func isLink(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFLNK
    }

    func run(_ one: Weighing) {
        one.run(ask) { [weak self] in DispatchQueue.main.async { self?.tell(one) } }
    }

    private func tell(_ one: Weighing) { if all.contains(where: { $0 === one }) { changed() } }

    /// Runs away from the main thread.
    private var ask: @Sendable ([String]) -> [String] {
        let (reader, home, hasAccess) = (git.reader, git.home, git.hasAccess)
        return { folders in reader?.leftOut(folders, home: home) { !hasAccess && GitReader.asksPermission($0, home: home) } ?? [] }
    }

    /// Something came, went or has another name now.
    func filesChanged(_ paths: [String]) {
        let folders = Set(paths.compactMap(PathForms.parent)), ask = ask
        last = nil
        for one in all where folders.contains(where: { $0 == one.folder || $0.hasPrefix(one.folder + "/") || one.folder == "/" }) {
            one.beginUpdate()
            updates.async { [weak self] in
                one.update(folders, ask) { DispatchQueue.main.async { self?.tell(one) } }
            }
        }
    }

    /// The panel closed. The memory it took is given back.
    func forget() {
        for one in all { one.stop(.stopped) }
        (all, last) = ([], nil)
    }
}

/// Makes the list of what takes up space, away from the main thread.
struct SpaceJob: Sendable {
    let weighing: Weighing
    let view: SpaceView
    /// The rows as they are, once the person began to use them.
    var order: [String]?
    /// Nobody pressed a key and waits for it.
    var isBackground = false

    func list(_ contents: FolderContents, _ builder: ListBuilder, reveal: String?) -> LauncherList {
        if !isBackground { weighing.wait(.milliseconds(12)) }
        let isUnderWay = weighing.isUnderWay(view), weigher = weighing.weigher
        let state = SpaceState(isDone: !isUnderWay && weighing.phase != .stopped, free: weighing.free, order: isUnderWay ? order : nil)
        let folder = contents.path
        let level = view == .here ? weigher.level(of: folder) : weigher.weight(of: folder).map { SpaceWeigher.Level(total: $0) }
        var list = switch view {
        case .here: builder.space(in: contents, level, state, reveal: reveal)
        case .files: builder.space(weigher.largest(in: folder), in: folder, level?.total, state)
        case .builds: builder.space(weigher.buildFolders(in: folder) ?? [], in: folder, level?.total, state)
        }
        if isUnderWay {
            let sofar = (weighing.folder == folder ? level?.total : weigher.weight(of: weighing.folder))?.bytes ?? 0
            list.foot = weighing.isSlow ? .init("Weighing \(builder.title(weighing.folder))", SpaceWords.size(sofar) + " so far") : nil
        } else if weighing.phase == .stopped {
            list.foot = .init(SpaceWords.size(level?.total.bytes ?? 0) + " so far", "stopped")
        }
        return list
    }
}
