import FileIndex
import Foundation
import PathbarCore

/// All versions of a file, listed in place of the files. Nothing here changes the file or its project: what is taken out
/// of the history is always a copy.
extension LauncherModel {
    struct HistoryView {
        /// The one it is about.
        let file: LauncherRow
        let state: GitState
        let history: GitHistory
        let uncommitted: Uncommitted?
        /// What is looked for.
        var text = ""
        var look = VersionLook.changes
        /// The commit on GitHub that the action list offers.
        var page: URL?
        /// Calls off looking for it.
        var pageStop: Flag?
        let back: Back
    }

    // MARK: Showing it

    func toggleHistory() {
        if history != nil { return leaveHistory() }
        whenSettled { model in
            guard !model.isAside, model.choosing == nil else { return }
            guard model.targets.count == 1, let row = model.targets.first, !row.isFolder, !row.isCommand else {
                return model.setNotice(Notice(text: model.marks.count > 1 ? "Only one file at a time has a history to show." : "Highlight a file to see its history."))
            }
            model.showHistory(of: row)
        }
    }

    /// Whether the action list of this offers it.
    func hasHistory(_ row: LauncherRow, _ state: GitState?) -> Bool {
        guard !row.isFolder, let state else { return false }
        return preview.versions(of: row.path).map { !$0.versions.isEmpty } ?? (state.hasCommits && state.mark(for: row.path, isFolder: false) != .file(.new))
    }

    enum Offer { case none, dimmed, ready }

    /// The button is there everywhere in a project with commits, so that it is seen before it is needed. On what has no
    /// history of its own it is dimmed. In a search it comes with the files that have one.
    var historyOffer: Offer {
        guard !isAside, choosing == nil else { return .none }
        if marks.count < 2, let row = selected, row.exists, !row.isFolder, !row.isCommand, hasHistory(row, git.state(for: row.path)) || preview.row?.path == row.path && preview.fileHistory != nil { return .ready }
        return !nav.isPath && nav.listed != nil && git.here?.hasCommits == true ? .dimmed : .none
    }

    /// `hash` is the version to begin with, and else it is the newest.
    func showHistory(of row: LauncherRow, at hash: String? = nil) {
        guard var reader = git.reader else { return setNotice(Notice(text: "Git is not on this Mac.")) }
        if preview.isFocused {
            preview.isFocused = false
            focusField()
        }
        large = nil
        setNotice(nil)
        let stopped = Flag()
        reader.isStopped = { stopped.withLock { $0 } }
        let job = HistoryJob(reader: reader, path: row.path, home: home, hasAccess: hasFullDiskAccess)
        let (asked, number) = (session, awaitAside(stopped))
        // What was listed stays until it is read.
        quickly(wait: .milliseconds(120), { job.run() }) { [weak self] answer in
            guard let self, asked == self.session, number == self.asideAsked else { return }
            self.haveAside()
            switch answer {
            case .found(let state, let history, let uncommitted):
                let view = HistoryView(file: LauncherRow(path: row.path, name: row.name, isFolder: false), state: state, history: history, uncommitted: uncommitted, back: self.here)
                self.show(view, at: hash)
            case .gone: self.stay("\(row.name) is no longer there.")
            case .noProject: self.stay("\(row.name) is in no Git project, so nothing is known about its past.")
            case .unreadable: self.stay("Git cannot say what became of \(row.name).")
            }
        }
    }

    /// The files are listed as before, with the reason.
    private func stay(_ reason: String) {
        // What was pressed since was for the history.
        waiting = []
        keepList()
        setNotice(Notice(text: reason))
    }

    private func show(_ view: HistoryView, at hash: String?) {
        (kind, isInside, space) = (nil, false, nil)
        marks = []
        nav = Navigator(home: home, place: .folder(PathForms.parent(view.file.path) ?? "/"))
        history = view
        contents = nil
        focusToken += 1
        selection = nil
        left = hash.map { "version:" + $0 }
        refresh()
    }

    /// Back to where the person was.
    func leaveHistory() {
        guard let back = dropHistory() else { return }
        (kind, isInside, space) = (back.kind, back.isInside, back.space)
        go(to: back.nav, highlight: back.highlight)
    }

    /// Without it, but still in the folder.
    @discardableResult
    func dropHistory() -> Back? {
        guard let old = history else { return nil }
        old.pageStop?.withLock { $0 = true }
        if preview.isFocused {
            preview.isFocused = false
            focusField()
        }
        (history, contents) = (nil, nil)
        marks = old.back.marks
        return old.back
    }

    var versionList: LauncherList {
        guard let history else { return LauncherList() }
        return builder.history(history.history, of: history.file.name, uncommitted: history.uncommitted, named: history.text.trimmingCharacters(in: .whitespaces))
    }

    /// The right side.
    var versionQuestion: VersionQuestion? {
        guard let history, let reader = git.reader, let selected, let row = selected.version else { return nil }
        return VersionQuestion(reader: reader, state: history.state, file: history.file.path, history: history.history, row: row, title: selected.name, look: row.version == nil ? .changes : history.look)
    }

    func look(_ look: VersionLook) {
        guard history != nil, history?.look != look, selected?.version?.version != nil else { return }
        history?.look = look
        followHighlight()
    }

    // MARK: Keys

    /// Nil when the key does what it always does.
    func handleHistory(_ key: LauncherKey) -> Bool? {
        switch key {
        case .close, .up, .history: leaveHistory()
        case .erase(let isHeld):
            if !fieldText.isEmpty { return false }
            if !isHeld { leaveHistory() }
        case .run: whenSettled { model in if model.choice != nil { model.choose(at: model.choiceIndex) } else if let row = model.selected { model.open(version: row) } }
        case .changes: whenSettled { model in if model.versionQuestion?.hasLooks == true, let look = model.history?.look { model.look(look.next) } }
        case .copyPath: whenSettled { model in if let row = model.selected { model.copyText(ofVersion: row) } }
        case .moveTo: whenSettled { model in if let row = model.selected { model.save(version: row) } }
        case .finder: whenSettled { model in if let file = model.history?.file { model.showInFinder([file]) } }
        case .actions: whenSettled { model in if let row = model.selected { model.openVersionMenu(for: row) } }
        // These are for the files.
        case .editPath, .newest, .largest, .inside, .showAs, .scripts:
            dropHistory()
            refresh()
            return nil
        case .selectAll, .paste, .undo, .other: return false
        case .move, .text, .settings, .keepOpen, .preview, .stepIn, .stepOut, .scroll, .page: return nil
        case .enter, .mark, .markSide, .side, .reorder, .resize, .rename, .copyItem, .quickLook, .previousFind: break
        }
        return true
    }

    /// False when the key does what it does in every action list.
    func handleInHistoryMenu(_ key: LauncherKey, _ rows: [LauncherRow]) -> Bool {
        switch key {
        case .copyPath: perform(rows.first?.version == nil ? .copyPath(.plain) : .copyVersion, rows)
        case .moveTo where rows.first?.version != nil: perform(.saveVersion, rows)
        case .finder: if let file = history?.file { perform(.showInFinder, [file]) }
        case .copyItem, .rename, .moveTo, .newest, .largest, .quickLook, .scripts, .history: break
        default: return false
        }
        return true
    }

    /// Returns what the field should hold.
    func editedHistory(_ new: String) -> String {
        history?.text = new
        refresh()
        return new
    }

    // MARK: Actions

    private func openVersionMenu(for row: LauncherRow) {
        guard let history, let shown = row.version, var reader = git.reader else { return }
        guard let version = shown.version else {
            return open(ActionMenu(rows: [history.file], actions: [.open, .showInFinder, .copyPath(.plain)]))
        }
        let (state, asked, stopped) = (history.state, session, Flag())
        reader.isStopped = { stopped.withLock { $0 } }
        let title = "\(history.file.name), \(DateGroups.day(version.date))"
        func menu(_ page: URL?) -> [ItemAction] { ItemAction.available(for: version, isText: isText(version), isPushed: page != nil) }
        open(ActionMenu(rows: [row], actions: menu(nil), title: title))
        history.pageStop?.withLock { $0 = true }
        self.history?.page = nil
        self.history?.pageStop = stopped
        // Nearly always within a moment. Until then only that is left out.
        quickly({ [reader] in reader.page(state, version) }) { [weak self] page in
            guard let self, asked == self.session, let page, self.menu?.rows == [row] else { return }
            self.history?.page = page
            self.changeMenu { $0.offer(menu(page)) }
        }
    }

    private func isText(_ version: GitVersion) -> Bool { version.added != nil || PreviewKind.of(version.name) == .text }

    /// Hands over what was in a version once it is read, or says why not.
    private func read(_ version: GitVersion, limit: Int, _ then: @escaping @MainActor (LauncherModel, Data) -> Void) {
        guard let state = history?.state, let reader = git.reader else { return }
        guard version.content != nil else { return setNotice(Notice(text: "The file was deleted in this version.")) }
        let asked = session
        quickly(wait: .milliseconds(120), { reader.content(state, version, limit: limit) }) { [weak self] found in
            guard let self, asked == self.session, self.history != nil else { return }
            guard let found else { return self.setNotice(Notice(text: "Git cannot read this version. It may not be on this Mac.")) }
            if found.isCut { return self.setNotice(Notice(text: "This version is too large.")) }
            if GitVersion.isElsewhere(found.data) { return self.setNotice(Notice(text: "This version is kept with Git LFS and is not on this Mac.")) }
            then(self, found.data)
        }
    }

    /// Writes a copy that nobody can change by mistake, and hands over its path.
    private func copy(_ version: GitVersion, _ then: @escaping @MainActor (LauncherModel, String) -> Void) {
        // Two files of one commit often have the same name.
        let (folder, asked) = (versionsFolder + "/" + version.short + "-" + (version.content ?? "").prefix(12), session)
        read(version, limit: 256 << 20) { model, data in
            quickly(wait: .milliseconds(120), { VersionCopy.write(data, version.copyName(), in: folder) }) { [weak model] path in
                guard let model, asked == model.session, model.history != nil else { return }
                if let path { then(model, path) } else { model.setNotice(Notice(text: "The copy could not be made.")) }
            }
        }
    }

    func open(version row: LauncherRow) {
        guard let file = history?.file, let shown = row.version else { return }
        guard let version = shown.version else { return perform(.open, [file]) }
        copy(version) { model, path in
            model.record(file, opened: true)
            // Some of them belong to a terminal, which would run it.
            let isScript = version.isProgram || VersionCopy.scripts.contains((version.name as NSString).pathExtension.lowercased())
            let editor = isScript ? model.outside.editor(path)?.url : nil
            if isScript, editor == nil { return model.setNotice(Notice(text: "No editor was found for it.")) }
            model.leave { outside in
                if let editor { try await outside.edit(path, nil, editor) } else { try await outside.open(path, nil) }
            }
        }
    }

    func copyText(ofVersion row: LauncherRow) {
        guard let shown = row.version else { return }
        guard let version = shown.version else { return setNotice(Notice(text: "This is the file as it is now. Open it to copy its text.")) }
        guard isText(version) else { return setNotice(Notice(text: "There is no text in it to copy.")) }
        read(version, limit: 16 << 20) { model, data in
            guard let text = TextFile.string(data) else { return model.setNotice(Notice(text: "There is no text in it to copy.")) }
            model.outside.copy(.text(text))
            model.setNotice(Notice(text: "Copied the text of \(DateGroups.moment(version.date))."))
        }
    }

    func save(version row: LauncherRow) {
        guard let version = row.version?.version else { return setNotice(Notice(text: "This is the file as it is now. Only older versions are saved as copies.")) }
        copy(version) { model, path in
            model.startChoosing([LauncherRow(path: path, name: (path as NSString).lastPathComponent, isFolder: false)], isCopy: true)
        }
    }

    /// The folder was chosen.
    func save(_ row: LauncherRow, into folder: LauncherRow) {
        let (save, asked) = (outside.save, session)
        let isProgram = selected?.version?.version?.isProgram ?? false
        quickly(wait: .seconds(0), { save(row.path, folder.path, isProgram) }) { [weak self] result in
            guard let self else { return }
            let title = self.builder.title(folder.path)
            let notice: Notice
            switch result {
            case .success(let path):
                self.usage.value.record(folder.path, isFolder: true, opened: false, typed: "")
                self.filesChanged([path])
                notice = Notice(text: "Saved \((path as NSString).lastPathComponent) to \(title).")
            case .failure(let problem): notice = Notice(text: problem.words(problem == .folderGone ? "it" : row.name), lasts: true)
            }
            if asked == self.session { self.setNotice(notice) } else { self.lateNotice = notice }
        }
    }

    func openCommit() {
        guard let history, let page = history.page else { return }
        record(history.file, opened: true)
        if !isKept { close() }
        outside.browse(page)
    }

    func copyCommit(of row: LauncherRow) {
        guard let version = row.version?.version else { return }
        outside.copy(.text(version.hash))
        setNotice(Notice(text: "Copied the number of the commit, \(version.short)."))
    }
}

/// Reads the history of a file. Never on the main thread.
struct HistoryJob: Sendable {
    enum Answer: Sendable {
        case found(GitState, GitHistory, Uncommitted?)
        case gone, noProject, unreadable
    }

    let reader: GitReader
    let path: String
    let home: String
    let hasAccess: Bool

    func run() -> Answer {
        withDownloads(allowed: false) {
            guard hasAccess || !ProtectedPlaces.asksPermission(path, home: home), let root = GitReader.root(of: PathForms.parent(path) ?? "/", home: home) else { return .noProject }
            guard hasAccess || !GitReader.asksPermission(root, home: home), var state = reader.state(of: root, for: path) else { return .unreadable }
            guard let facts = ItemFacts.read(path) else { return .gone }
            guard var history = reader.history(state, path: path) else { return .unreadable }
            // It may have been given another name since the last commit.
            if history.versions.isEmpty, state.hasCommits, let whole = reader.state(of: root), whole.change(at: path)?.from != nil, let before = reader.history(whole, path: path) { (state, history) = (whole, before) }
            guard !history.versions.isEmpty, let change = state.change(at: path), [.changed, .renamed, .conflict].contains(change.kind) else { return .found(state, history, nil) }
            let diff = reader.diff(state, path: path)
            return .found(state, history, Uncommitted(changed: facts.changed, added: diff?.count(.added), removed: diff?.count(.removed)))
        }
    }

    /// Only the versions, for the preview. `known` is what Git said about the project before.
    func versions(_ known: GitState?) -> GitHistory? {
        withDownloads(allowed: false) {
            guard hasAccess || !ProtectedPlaces.asksPermission(path, home: home), let root = GitReader.root(of: PathForms.parent(path) ?? "/", home: home),
                hasAccess || !GitReader.asksPermission(root, home: home), let state = known?.root == root ? known : reader.quickState(of: root) else { return nil }
            return reader.history(state, path: path)
        }
    }
}

enum VersionCopy {
    /// Endings of what could be run by opening it.
    static let scripts: Set<String> = ["command", "tool", "sh", "bash", "zsh", "fish", "ksh", "csh", "terminal"]

    /// The same version always has the same place, so that opening it twice shows one file.
    static func write(_ data: Data, _ name: String, in folder: String) -> String? {
        let (files, path) = (FileManager.default, folder + "/" + name)
        do {
            try files.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            // Put in place in one step, whatever was there.
            try data.write(to: URL(filePath: path), options: .atomic)
            try files.setAttributes([.posixPermissions: 0o444], ofItemAtPath: path)
            return path
        } catch {
            return nil
        }
    }
}
