import FileIndex
import Foundation
import WhippetCore

/// Knows where projects are with Git. The list never waits for it: what Git said last is shown at once, and the rest when
/// it answers.
@MainActor
@Observable
final class GitService {
    /// The project the folder shown is in.
    private(set) var here: GitState?
    /// Every project searched, for the word `git`. Nil until they were looked at once.
    private(set) var projects: [GitProject]?

    /// What Git said about each project. Nil inside when it could not read it.
    private(set) var states: [String: GitState?] = [:]

    /// Folders that were shown and of which nothing was ever committed.
    private var uncommitted: Set<String> = []

    @ObservationIgnored let reader: GitReader?
    @ObservationIgnored let home: String
    /// Folders macOS would ask about are left alone without Full Disk Access.
    @ObservationIgnored var hasAccess = false
    /// The rows say something else now.
    @ObservationIgnored var changed: () -> Void = {}
    /// All projects were looked at.
    @ObservationIgnored var surveyed: () -> Void = {}
    /// When each was asked.
    @ObservationIgnored private var read: [String: ContinuousClock.Instant] = [:]
    /// What was known of the project when Git was asked whether anything in a folder was committed.
    @ObservationIgnored private var askedOf: [String: GitState] = [:]
    /// Being asked now.
    @ObservationIgnored private var asking: Set<String> = []
    /// Waiting to be asked, in the order of the list.
    @ObservationIgnored private var queue: [String] = []
    /// Counts the times anything may have happened to files.
    @ObservationIgnored private(set) var epoch = 0
    @ObservationIgnored private var folder: String?
    @ObservationIgnored private var root: String?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var rest: Task<Void, Never>?
    @ObservationIgnored private var isSurveying = false
    @ObservationIgnored private var lastSurvey: ContinuousClock.Instant?

    /// More at once would take the whole Mac for a moment.
    nonisolated private static let together = 4
    /// What Git said is taken as true for this long.
    private static let fresh = Duration.seconds(10)
    /// A folder can hold very many others.
    private static let mostRows = 2000

    init(home: String, reader: GitReader? = GitReader.find()) { (self.home, self.reader) = (home, reader) }

    // MARK: What the list shows

    /// `folder` is the one shown, if any.
    func look(at rows: [LauncherRow], in folder: String?) {
        guard reader != nil else { return }
        generation += 1
        rest?.cancel()
        queue = []
        if folder != self.folder { root = folder.flatMap(knownRoot) }
        self.folder = folder
        tell()
        let (asked, home, folders) = (generation, home, rows.lazy.filter { $0.isFolder && $0.kind == .item }.prefix(Self.mostRows).map(\.path) + [])
        guard folder != nil || !folders.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self, hasAccess] in
            func isOpen(_ path: String) -> Bool { hasAccess || !ProtectedPlaces.asksPermission(path, home: home) }
            let root = folder.flatMap { isOpen($0) ? GitReader.root(of: $0, home: home) : nil }
            let projects = folders.filter { isOpen($0) && GitReader.isProject($0, home: home) && (hasAccess || !GitReader.asksPermission($0, home: home)) }
            let isReadable = root.map { hasAccess || !GitReader.asksPermission($0, home: home) } ?? false
            DispatchQueue.main.async {
                guard let self, asked == self.generation else { return }
                // Some may have been projects before.
                let gone = Set(folders).subtracting(projects).union(self.root.map { $0 == root ? [] : [$0] } ?? []).filter { self.states[$0] != nil }
                for old in gone { self.states[old] = nil }
                let root = isReadable ? root : nil
                self.root = root
                self.tell(!gone.isEmpty)
                let wanted = (root.map { [$0] } ?? []) + projects.filter { $0 != root }
                guard wanted.contains(where: self.isOld) else { return }
                // While someone types, every key brings another list.
                self.rest = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(80))
                    guard !Task.isCancelled, let self, asked == self.generation else { return }
                    self.queue = wanted.filter(self.isOld)
                    self.askNext()
                }
            }
        }
    }

    /// The panel opened again, and anything may have happened since.
    func forget() {
        epoch += 1
        (read, askedOf) = ([:], [:])
        lastSurvey = nil
    }

    /// Nobody is looking any more.
    func stop() {
        generation += 1
        rest?.cancel()
        queue = []
    }

    private func isOld(_ root: String) -> Bool { read[root].map { $0.duration(to: .now) > Self.fresh } ?? true }

    private func knownRoot(_ path: String) -> String? {
        var folder = path
        while folder != "/", folder != home, !folder.isEmpty {
            if known(folder) != nil { return folder }
            folder = PathForms.parent(folder) ?? "/"
        }
        return nil
    }

    /// What a row says.
    func mark(for path: String, isFolder: Bool) -> GitMark? {
        if isFolder, let own = known(path) { return own.mark }
        return here?.mark(for: path, isFolder: isFolder)
    }

    private func tell(_ isNews: Bool = false) {
        let new = root.flatMap(known)
        let isNews = isNews || new != here
        if new != here { here = new }
        if isNews { changed() }
        askOfFolder()
    }

    /// Git does not list what it leaves out, so that has to be asked for the folder shown.
    private func askOfFolder() {
        guard let reader, let folder, let state = here, state.hasCommits, state.inside(folder)?.isEmpty == false, askedOf[folder] != state else { return }
        askedOf[folder] = state
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let was = reader.wasCommitted(state, folder: folder)
            DispatchQueue.main.async {
                // Anything may have been committed since, and then it is asked again.
                guard let self, let was, self.askedOf[folder] == state else { return }
                if was { self.uncommitted.remove(folder) } else { self.uncommitted.insert(folder) }
            }
        }
    }

    /// Whether it is, or is in, a folder of which nothing was ever committed. A project of its own in there is another matter.
    func isUncommitted(_ path: String, in state: GitState) -> Bool {
        uncommitted.contains { $0.hasPrefix(state.root + "/") && (path == $0 || path.hasPrefix($0 + "/")) }
    }

    private func askNext() {
        while asking.count < Self.together, let next = queue.first {
            queue.removeFirst()
            if !asking.contains(next) { ask(next) }
        }
    }

    private func ask(_ root: String) {
        guard let reader else { return }
        asking.insert(root)
        let asked = epoch
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let state = reader.state(of: root)
            DispatchQueue.main.async {
                guard let self else { return }
                self.asking.remove(root)
                self.take(root, state, asked: asked)
                self.tell()
                self.askNext()
            }
        }
    }

    private func take(_ root: String, _ state: GitState?, asked: Int) {
        // Asked before something happened, it is shown, but not trusted for long.
        read[root] = asked == epoch ? .now : nil
        if states[root] != .some(state) { states[root] = .some(state) }
    }

    private func known(_ root: String) -> GitState? { states[root] ?? nil }

    // MARK: One item

    /// What is known already about the project something is in.
    func state(for path: String) -> GitState? { knownRoot(path).flatMap(known) }

    /// Only what was read a moment ago.
    func freshState(for path: String) -> GitState? { knownRoot(path).flatMap { isOld($0) ? nil : known($0) } }

    func learn(_ state: GitState, asked: Int) {
        take(state.root, state, asked: asked)
        tell()
    }

    /// Reads it now when it is not known. Never on the main thread.
    nonisolated static func state(for path: String, home: String, hasAccess: Bool, reader: GitReader) -> GitState? {
        guard hasAccess || !ProtectedPlaces.asksPermission(path, home: home) else { return nil }
        guard let root = GitReader.root(of: path, home: home), hasAccess || !GitReader.asksPermission(root, home: home) else { return nil }
        return reader.state(of: root)
    }

    // MARK: All projects

    /// Looks at every project in the index, unless that was done a moment ago.
    func survey(_ index: FileIndex) {
        guard let reader, !isSurveying, lastSurvey.map({ $0.duration(to: .now) > Self.fresh }) ?? true else { return }
        isSurveying = true
        let (hasAccess, home, asked) = (hasAccess, home, epoch)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let roots = index.folders(holding: ".git").filter { GitReader.isProject($0, home: home) && (hasAccess || !GitReader.asksPermission($0, home: home)) }
            let found = Found(count: roots.count)
            let work = OperationQueue()
            (work.maxConcurrentOperationCount, work.qualityOfService) = (Self.together, .userInitiated)
            for (index, root) in roots.enumerated() { work.addOperation { if let state = reader.state(of: root) { found.set(index, reader.project(state)) } } }
            // One slow project must not keep the others from being shown.
            let isDone = Self.wait(work, for: 1)
            if !isDone {
                let some = found.all
                DispatchQueue.main.async { if self?.projects == nil, some.contains(where: \.isUnfinished) { self?.take(some, asked: asked, isDone: false) } }
                work.waitUntilAllOperationsAreFinished()
            }
            let all = found.all
            DispatchQueue.main.async { self?.take(all, asked: asked, isDone: true) }
        }
    }

    nonisolated private static func wait(_ work: OperationQueue, for seconds: Double) -> Bool {
        let done = DispatchSemaphore(value: 0)
        work.addBarrierBlock { done.signal() }
        return done.wait(timeout: .now() + seconds) == .success
    }

    private func take(_ found: [GitProject], asked: Int, isDone: Bool) {
        if isDone { (isSurveying, lastSurvey) = (false, asked == epoch ? .now : nil) }
        for project in found { take(project.state.root, project.state, asked: asked) }
        projects = found
        tell()
        surveyed()
    }

    /// Filled in by several threads, kept in order.
    private final class Found: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [GitProject?]
        init(count: Int) { list = Array(repeating: nil, count: count) }
        func set(_ index: Int, _ project: GitProject) { lock.withLock { list[index] = project } }
        var all: [GitProject] { lock.withLock { list.compactMap(\.self) } }
    }
}
