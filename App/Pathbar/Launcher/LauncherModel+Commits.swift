import FileIndex
import Foundation
import PathbarCore

/// All commits of a folder or a whole project, and the files each of them changed. They are listed where the versions of
/// a file are, so everything said there holds here.
extension LauncherModel {
    struct Commits {
        /// Gone into one of them.
        struct Opened {
            /// Nil for what is not committed yet.
            let hash: String?
            let title: String
            /// What was looked for before, and which row it was.
            let text: String
            let row: String
            /// The file it began with.
            let file: String?
        }

        var log: GitLog
        var pending: PendingFiles
        /// When something in it was changed last, and that is not committed.
        let changed: Date?
        var opened: Opened?
        /// Calls off counting its lines.
        let stopped = Flag()

        mutating func take(_ log: GitLog, _ pending: PendingFiles) { (self.log, self.pending) = (log, pending) }
    }

    // MARK: What it is about

    /// What the button and the key show the history of: the file that is highlighted, and else the folder the person is in.
    /// Where that is in no project it is the folder that is highlighted.
    var historyTarget: LauncherRow? {
        guard marks.count < 2 else { return nil }
        let row = (marks.first ?? selected).flatMap { $0.exists && !$0.isCommand ? $0 : nil }
        if let row, !row.isFolder || !marks.isEmpty { return row }
        return git.here == nil ? row : listedFolder ?? row
    }

    /// The folder the person is in, unless a path is typed.
    private var listedFolder: LauncherRow? {
        guard !nav.isPath, let folder = nav.listed else { return nil }
        return LauncherRow(path: folder, name: builder.title(folder), isFolder: true)
    }

    func showHistoryOfTarget() {
        if marks.count > 1 { return setNotice(Notice(text: "Only one at a time has a history to show.")) }
        guard let row = historyTarget else { return setNotice(Notice(text: "Highlight a file or folder to see its history.")) }
        // Git may not have said yet that this is a project, and the same key must not mean something else until then.
        guard row.isFolder, marks.isEmpty, git.here == nil, let listed = listedFolder else { return showHistory(of: row) }
        let (home, hasAccess, asked) = (home, hasFullDiskAccess, session)
        quickly({ (hasAccess || !ProtectedPlaces.asksPermission(listed.path, home: home)) && GitReader.root(of: listed.path, home: home) != nil }) { [weak self] isProject in
            guard let self, asked == self.session, !self.isAside, self.choosing == nil else { return }
            self.showHistory(of: isProject ? listed : row)
        }
    }

    /// The name of the project, where the history shown is only of a part of it.
    var widerProject: String? {
        guard let history, history.state.inside(history.file.path)?.isEmpty == false else { return nil }
        return builder.title(history.state.root)
    }

    /// From a part of a project to all of it, beginning with the same commit.
    func widenHistory() {
        whenSettled { model in
            guard let history = model.history, let name = model.widerProject else { return }
            let hash = model.selected?.commit?.step?.hash ?? model.selected?.version?.version?.hash
            model.showHistory(of: LauncherRow(path: history.state.root, name: name, isFolder: true), at: hash)
        }
    }

    // MARK: Showing them

    func showCommits(in folder: LauncherRow, at hash: String?) {
        guard var reader = git.reader else { return setNotice(Notice(text: "Git is not on this Mac.")) }
        leavePreview()
        large = nil
        setNotice(nil)
        let stopped = Flag()
        reader.isStopped = { stopped.withLock { $0 } }
        let job = CommitJob(reader: reader, path: folder.path, home: home, hasAccess: hasFullDiskAccess)
        let (asked, number) = (session, awaitAside(stopped))
        quickly(wait: .milliseconds(120), { job.run() }) { [weak self] answer in
            guard let self, asked == self.session, number == self.asideAsked else { return }
            self.haveAside()
            switch answer {
            case .found(let state, let log, let pending, let changed):
                let commits = Commits(log: log, pending: pending, changed: changed)
                let file = LauncherRow(path: folder.path, name: self.builder.title(folder.path), isFolder: true)
                self.show(HistoryView(file: file, state: state, history: GitHistory([]), uncommitted: nil, commits: commits, back: self.history?.back ?? self.here), at: hash)
                self.count(commits, state, job)
            case .gone: self.stay("\(folder.name) is no longer there.")
            case .noProject: self.stay("\(folder.name) is in no Git project, so nothing is known about its past.")
            case .unreadable: self.stay("Git cannot say what became of \(folder.name).")
            }
        }
    }

    /// How many lines came and went takes much longer to find out than what was committed. It is filled in when it is known.
    private func count(_ commits: Commits, _ state: GitState, _ job: CommitJob) {
        guard !commits.log.steps.isEmpty else { return }
        let stopped = commits.stopped
        var reader = job.reader
        reader.isStopped = { stopped.withLock { $0 } }
        let counting = CommitJob(reader: reader, path: job.path, home: job.home, hasAccess: job.hasAccess)
        quickly(wait: .seconds(0), { counting.count(state, commits.log) }) { [weak self] log, pending in
            guard let self, !stopped.withLock({ $0 }) else { return }
            if self.history?.commits?.stopped === stopped {
                self.history?.commits?.take(log, pending)
                self.refresh(background: true)
            } else if self.choosing?.history?.commits?.stopped === stopped {
                self.choosing?.history?.commits?.take(log, pending)
            }
        }
    }

    func list(_ commits: Commits, _ history: HistoryView) -> LauncherList {
        let words = history.text.trimmingCharacters(in: .whitespaces)
        guard let opened = commits.opened else { return builder.commits(commits.log, of: history.file.name, pending: commits.pending, changed: commits.changed, named: words) }
        return opened.hash.map { builder.files(of: $0, in: commits.log, root: history.state.root, first: opened.file, named: words) } ?? builder.files(pending: commits.pending, root: history.state.root, named: words)
    }

    // MARK: Into one, and back

    /// Lists the files of a commit. `file` is the one to begin with, and else it is the first that was looked for.
    func goInto(_ row: LauncherRow, at file: String? = nil) {
        guard let commit = row.commit, let history, let commits = history.commits else { return }
        let file = file ?? commit.step.flatMap { commits.log.found(history.text, in: $0.hash) }.map { history.state.root + "/" + $0.path }
        self.history?.commits?.opened = .init(hash: commit.step?.hash, title: row.name, text: history.text, row: row.id, file: file)
        self.history?.text = ""
        listAnew(at: file.map { LauncherRow.id(ofFile: $0, in: commit.step?.hash) })
    }

    /// One step back: from the files of a commit to all commits, and from there to where the person was.
    func stepBack() {
        guard let opened = history?.commits?.opened else { return leaveHistory() }
        history?.commits?.opened = nil
        history?.text = opened.text
        listAnew(at: opened.row)
    }

    private func listAnew(at row: String?) {
        leavePreview()
        focusToken += 1
        (waiting, selection, left) = ([], nil, row)
        setNotice(nil)
        refresh()
    }

    func leavePreview() {
        guard preview.isFocused else { return }
        preview.isFocused = false
        focusField()
    }

    // MARK: Actions

    func openCommitMenu(for row: LauncherRow) {
        guard let history, let commit = row.commit else { return }
        let project = widerProject
        guard let step = commit.step else { return open(ActionMenu(rows: [row], actions: [.showFiles] + (project.map { [.wholeHistory($0)] } ?? []), title: row.name)) }
        open(ActionMenu(rows: [row], actions: ItemAction.available(forCommit: false, in: project), title: row.name))
        findPage(of: step.hash, history.state, for: row) { ItemAction.available(forCommit: true, in: project) }
    }

    func copyMessage(of row: LauncherRow) {
        guard let commit = row.commit else { return }
        guard let step = commit.step else { return setNotice(Notice(text: "This is not committed yet, so it says nothing.")) }
        outside.copy(.text(step.message))
        setNotice(Notice(text: "Copied what the commit says."))
    }
}

/// Reads the commits of a folder. Never on the main thread.
struct CommitJob: Sendable {
    enum Answer: Sendable {
        case found(GitState, GitLog, PendingFiles, Date?)
        case gone, noProject, unreadable
    }

    let reader: GitReader
    let path: String
    let home: String
    let hasAccess: Bool

    private var root: String? {
        guard hasAccess || !ProtectedPlaces.asksPermission(path, home: home), let root = GitReader.root(of: path, home: home), hasAccess || !GitReader.asksPermission(root, home: home) else { return nil }
        return root
    }

    /// Git is asked again: what was said of the project a moment ago may have been committed since.
    func run() -> Answer {
        withDownloads(allowed: false) {
            guard let root else { return .noProject }
            guard ItemFacts.read(path) != nil else { return .gone }
            guard let state = reader.state(of: root), let log = reader.log(state, folder: path, countsLines: false) else { return .unreadable }
            let pending = reader.pending(state, folder: path, countsLines: false)
            return .found(state, log, PendingFiles(pending), pending.prefix(200).compactMap { ItemFacts.read(root + "/" + $0.change.path)?.changed }.max())
        }
    }

    func count(_ state: GitState, _ log: GitLog) -> (GitLog, PendingFiles) {
        withDownloads(allowed: false) {
            let pending = PendingFiles(reader.pending(state, folder: path, countsLines: true))
            return (reader.log(state, folder: path, countsLines: true).map(log.filled) ?? log, pending)
        }
    }

    /// Only the commits, for the preview.
    func log(_ known: GitState?) -> GitLog? {
        withDownloads(allowed: false) {
            guard let root, let state = known?.root == root ? known : reader.quickState(of: root) else { return nil }
            return reader.log(state, folder: path, countsLines: false)
        }
    }
}
