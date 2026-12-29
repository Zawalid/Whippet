import FileIndex
import Foundation
import WhippetCore

/// What the home of a project is read from.
struct ProjectSources: Sendable {
    var index: FileIndex
    var rules: IndexRules
    var runs: ScriptRuns
}

/// The home of a project: what was read of it, and going through it with the keyboard.
extension PreviewModel {
    struct Kept {
        var overview: ProjectOverview
        var epoch: Int
        var at: ContinuousClock.Instant
    }

    /// It is the home of a project that is shown.
    var isProject: Bool { if case .project = content { true } else { false } }

    /// What is known of the project shown, with its commits.
    var project: ProjectOverview {
        guard case .project(_, _, _, let hasGit) = content, let row else { return ProjectOverview() }
        var project = overview.flatMap { $0.path == row.path ? $0.value : nil } ?? ProjectOverview()
        if !hasGit || git.reader == nil {
            project.commits = []
        } else if let log, log.path == row.path {
            project.commits = ProjectOverview.commits(log.value)
        } else if logRead == row.path {
            project.commits = []
        }
        return project.fitting(ProjectOverview.rows(in: height()))
    }

    /// The thing the keyboard is on.
    var spotItem: ProjectOverview.Item? {
        guard isFocused, isProject else { return nil }
        let items = project.items
        return items.indices.contains(spot) ? items[spot] : nil
    }

    /// The keyboard goes into it. False when there is nothing to go through yet.
    func takeKeys() -> Bool {
        guard isProject, let start = ProjectOverview.start(project.items) else { return false }
        (spot, isFocused) = (start, true)
        return true
    }

    func moveSpot(_ step: Int) { spot = ProjectOverview.step(spot, by: step, count: project.items.count) }

    /// Read after the folder itself is shown. What was read a moment ago is there at once, and is not read again.
    func askProject(of row: LauncherRow) {
        projectStop?.withLock { $0 = true }
        projectStop = nil
        guard isProject, let sources = sources?() else { return }
        let path = row.path, kept = keptProjects[path]
        overview = (path, kept?.overview ?? ProjectOverview())
        if let kept, kept.epoch == git.epoch, kept.at.duration(to: .now) < .seconds(10) { return }
        let stopped = Flag()
        projectStop = stopped
        var reader = git.reader
        reader?.isStopped = { stopped.withLock { $0 } }
        let job = ProjectJob(path: path, home: home, hasAccess: hasAccess, git: reader, sources: sources, stopped: stopped)
        let epoch = git.epoch
        Self.projects.async { [weak self] in
            if stopped.withLock({ $0 }) { return }
            let start = ContinuousClock.now
            let files = job.files()
            let middle = ContinuousClock.now
            DispatchQueue.main.async { self?.take(path, stopped) { $0.files = files ?? [] } }
            if stopped.withLock({ $0 }) { return }
            let scripts = job.scripts()
            let end = ContinuousClock.now
            DispatchQueue.main.async {
                guard let self, self.projectStop === stopped else { return }
                self.take(path, stopped) { $0.scripts = scripts }
                self.projectTook = (start.duration(to: middle), middle.duration(to: end))
                // Without the names of this folder in the index, it is asked again the next time.
                if files != nil, let read = self.overview?.value { self.keptProjects[path] = Kept(overview: read, epoch: epoch, at: .now) }
            }
        }
    }

    private func take(_ path: String, _ stopped: Flag, _ change: (inout ProjectOverview) -> Void) {
        guard projectStop === stopped, var value = overview.flatMap({ $0.path == path ? $0.value : nil }) else { return }
        change(&value)
        overview = (path, value)
    }

    /// Something was run or changed there, so it is read again.
    func forgetProject(_ path: String) {
        keptProjects[path] = nil
        if let row, row.path == path { askProject(of: row) }
    }

    /// One after the other, like the histories.
    private static let projects = DispatchQueue(label: "com.zawalid.whippet.projects", qos: .userInitiated)
}

/// Reads the files changed last and the scripts of a project, away from the main thread. It only reads.
struct ProjectJob: Sendable {
    /// More than are shown, since some may be gone.
    private static let candidates = 40

    let path: String
    let home: String
    let hasAccess: Bool
    let git: GitReader?
    let sources: ProjectSources
    let stopped: Flag

    private var isGit: Bool { GitReader.isProject(path, home: home) }

    /// Nil when the index does not have what is in this folder.
    func files() -> [ProjectOverview.File]? {
        withDownloads(allowed: false) {
            guard sources.index.searches(path) else { return nil }
            let isGit = isGit, mayAsk = git.map { _ in hasAccess || !GitReader.asksPermission(path, home: home) } ?? false
            let left = Set(isGit && mayAsk ? git?.leftOutByGit(in: path) ?? [] : [])
            let found = sources.index.latest(under: path, limit: Self.candidates) { item, isFolder in
                guard isFolder else { return left.contains(item) }
                // A project inside is another one, as for the scripts.
                return left.contains(item + "/") || access(item + "/.git", F_OK) == 0 || !isGit && ScriptFinder.foreign.contains((item as NSString).lastPathComponent)
                    || !hasAccess && ProtectedPlaces.asksPermission(item, home: home)
            }
            // The index has the dates a moment behind the disk.
            return ProjectOverview.files(found.compactMap { file in ItemFacts.read(file.path).map { (file.path, $0.changed) } }, root: path)
        }
    }

    func scripts() -> [LauncherRow] {
        let finder = ScriptFinder(home: home, rules: sources.rules, git: git, hasAccess: hasAccess)
        var found = finder.find(in: path, isWhole: false) { stopped.withLock { $0 } }
        if found.scripts.isEmpty { found = finder.find(in: path, isWhole: true) { stopped.withLock { $0 } } }
        return ProjectOverview.scripts(found, runs: sources.runs, builder: ListBuilder(home: home, rules: sources.rules))
    }
}
