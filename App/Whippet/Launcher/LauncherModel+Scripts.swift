import FileIndex
import Foundation
import WhippetCore

/// What a project can run, listed in place of its files. Nothing runs before Return, and then in Warp, where it can be seen.
extension LauncherModel {
    /// Where the person was before something was listed in place of the files.
    struct Back {
        var nav: Navigator
        var highlight: String?
        var kind: KindFilter?
        var isInside: Bool
        var space: SpaceView?
        var marks: [LauncherRow]
    }

    var here: Back { shelfPage?.back ?? Back(nav: nav, highlight: selected?.id, kind: kind, isInside: isInside, space: space, marks: marks) }

    struct ScriptsView {
        /// Writing what goes behind one of them.
        struct Words {
            var row: ScriptRow
            /// Which one in the list.
            var id: String
            var text: String
        }

        /// Nil when it is what was run in all projects, which are `known`.
        var found: ScriptFinder.Found?
        var known: [Script] = []
        /// The folder the person was in or on.
        var here: String?
        /// Part of a name.
        var text = ""
        var words: Words?
        /// What opens the script the action list is for.
        var editor: URL?
        let back: Back
        /// Set to true to stop reading the project.
        let stopped: Flag
    }

    /// Asks once more before running it.
    struct Asking {
        var script: Script
        var words: String
        var reason: String
        var isOnYes = true

        var command: String { script.command(words) }
    }

    /// What the field holds.
    var fieldText: String { scripts.map { $0.words?.text ?? $0.text } ?? history?.text ?? shelfPage?.text ?? nav.text }

    /// Something else is listed in place of the files.
    var isAside: Bool { scripts != nil || history != nil || shelfPage != nil }

    // MARK: Showing them

    func toggleScripts() {
        if scripts != nil { return leaveScripts() }
        whenSettled { model in
            guard !model.isAside, model.choosing == nil else { return }
            let (row, isSearch) = (model.selected.flatMap { $0.exists ? $0 : nil }, !model.nav.query.isEmpty)
            // A file is only on the way to its project when it was looked for.
            let chosen = row.flatMap { $0.isFolder ? $0.path : isSearch ? PathForms.parent($0.path) : nil }
            model.look(chosen: chosen, isSure: false, onlyItself: model.nav.listed == nil && !isSearch)
        }
    }

    /// From the action list.
    func showScripts(of row: LauncherRow, then: (@MainActor (LauncherModel) -> Void)? = nil) {
        look(chosen: row.isFolder ? row.path : PathForms.parent(row.path), file: row.isFolder ? nil : row.path, isSure: true, onlyItself: false, then: then)
    }

    /// The button is there wherever there is something to run.
    var offersScripts: Bool {
        guard !isAside, choosing == nil, !nav.isPath, var folder = nav.listed else { return false }
        // Until it is known for this folder it is as in the one around it, so that the button stays where it is.
        while runnable[folder] == nil, let above = PathForms.parent(folder) { folder = above }
        return runnable[folder] ?? false
    }

    /// Once for each folder one goes to.
    func askWhatRuns(in folder: String) {
        guard runnableAsked?.folder != folder else { return }
        runnableAsked?.stopped.withLock { $0 = true }
        let (finder, stopped) = (finder, Flag())
        runnableAsked = (folder, stopped)
        quickly(wait: .seconds(0), { finder.canRun(in: folder) { stopped.withLock { $0 } } }) { [weak self] canRun in
            guard let self, !stopped.withLock({ $0 }), self.runnable[folder] != canRun else { return }
            self.runnable[folder] = canRun
        }
    }

    /// Whether the action list of this offers them.
    func mayRun(_ row: LauncherRow) -> @Sendable () -> Bool {
        let (finder, path, isFolder) = (finder, row.path, row.isFolder)
        let known = PathForms.parent(path).flatMap { runnable[$0] }
        return { isFolder && ScriptFinder.isProject(path, home: finder.home) || (known ?? finder.isLikely(path)) }
    }

    func projectTop(of path: String, isFolder: Bool) -> @Sendable () -> String? {
        let finder = finder
        return { finder.top(of: path, isFolder: isFolder) }
    }

    private var finder: ScriptFinder { ScriptFinder(home: home, rules: search.rules, git: git.reader, hasAccess: hasFullDiskAccess) }

    private func look(chosen: String?, file: String? = nil, isSure: Bool, onlyItself: Bool, then: (@MainActor (LauncherModel) -> Void)? = nil) {
        if preview.isFocused {
            preview.isFocused = false
            focusField()
        }
        large = nil
        setNotice(nil)
        let stopped = Flag()
        let job = ScriptsJob(finder: finder, home: home, chosen: chosen, isSure: isSure, onlyItself: onlyItself, folder: nav.listed, runs: usage.value.runs, stopped: stopped)
        let (asked, number) = (session, awaitAside(stopped))
        // Most projects are read within this. What was listed stays until then.
        quickly(wait: .milliseconds(120), { job.run() }) { [weak self] answer in
            guard let self, asked == self.session, number == self.asideAsked else { return }
            self.haveAside()
            self.show(answer, of: file, stopped)
            if let then { self.whenSettled(then) }
        }
    }

    private func show(_ answer: ScriptsJob.Answer, of file: String?, _ stopped: Flag) {
        var view = ScriptsView(back: here, stopped: stopped)
        shelfPage = nil
        (kind, isInside, space) = (nil, false, nil)
        marks = []
        switch answer {
        case .project(let found, let here):
            (view.found, view.here) = (found, here)
            nav = Navigator(home: home, place: .folder(found.project))
        case .all(let known):
            view.known = known
            nav = Navigator(home: home, place: .folder(home))
        }
        scripts = view
        contents = nil
        focusToken += 1
        selection = nil
        setNotice(nil)
        left = file.flatMap { file in scriptList.rows.first { $0.script?.script.key.file == file }?.id }
        refresh()
        if let found = view.found, !found.isWhole { readAll(of: found.project, stopped) }
    }

    /// What is further down is counted, and found by typing.
    private func readAll(of project: String, _ stopped: Flag) {
        let (finder, here) = (finder, scripts?.here)
        quickly(wait: .seconds(0), { finder.find(in: project, here: here, isWhole: true) { stopped.withLock { $0 } } }) { [weak self] found in
            guard let self, found.isWhole, self.scripts?.stopped === stopped else { return }
            self.scripts?.found = found
            if self.scripts?.words == nil { self.refresh(background: true) }
        }
    }

    /// Back to where the person was.
    func leaveScripts() {
        guard let back = dropScripts() else { return }
        (kind, isInside, space) = (back.kind, back.isInside, back.space)
        go(to: back.nav, highlight: back.highlight)
    }

    /// Without them, but still in the project.
    @discardableResult
    func dropScripts() -> Back? {
        guard let old = scripts else { return nil }
        old.stopped.withLock { $0 = true }
        (scripts, asking, contents) = (nil, nil, nil)
        marks = old.back.marks
        return old.back
    }

    var scriptList: LauncherList {
        guard let scripts else { return LauncherList() }
        let runs = usage.value.runs, query = scripts.text.trimmingCharacters(in: .whitespaces)
        if let words = scripts.words { return builder.words(for: words.row.script, runs: runs) }
        guard let found = scripts.found else { return builder.runBefore(scripts.known, runs: runs, named: query) }
        return query.isEmpty ? builder.scripts(found, runs: runs, here: scripts.here) : builder.scripts(found, named: query)
    }

    /// The right side.
    var scriptSheet: ScriptSheet? {
        guard let scripts else { return nil }
        let runs = usage.value.runs
        if let words = scripts.words { return ScriptSheet(words.row.script, words: words.text, isTyping: true, run: runs[words.row.script.key], home: home) }
        return selected?.script.map { ScriptSheet($0.script, words: $0.words, isTyping: false, run: runs[$0.script.key], home: home) }
    }

    /// Said at the bottom: how many there are.
    var asideBar: SpaceBar? {
        _ = laid
        guard isAside, scripts?.words == nil, asking == nil else { return nil }
        return laidOut.foot.map { SpaceBar(foot: $0) }
    }

    // MARK: Keys

    /// Nil when the key does what it always does.
    func handleScripts(_ key: LauncherKey) -> Bool? {
        let isWriting = scripts?.words != nil
        switch key {
        case .close, .up: isWriting ? leaveWords() : leaveScripts()
        case .scripts: leaveScripts()
        case .erase(let isHeld):
            if !fieldText.isEmpty { return false }
            if !isHeld { isWriting ? leaveWords() : leaveScripts() }
        case .run: whenSettled { $0.runHighlighted() }
        case .enter: whenSettled { model in if model.scripts?.words == nil, let row = model.selected { model.addWords(to: row) } }
        case .move(let step):
            whenSettled { model in
                model.move(step)
                model.fill()
            }
        case .copyPath: whenSettled { $0.copyCommand() }
        case .finder: whenSettled { model in if let one = model.highlightedScript { model.showFile(of: one.script) } }
        case .actions: whenSettled { model in if model.scripts?.words == nil, let row = model.selected { model.openScriptMenu(for: row) } }
        // These are for the files of the project.
        // Of the project whose scripts these are.
        case .overview where scripts?.found != nil:
            if let project = scripts?.found?.project { showOverview(of: LauncherRow(path: project, name: builder.title(project), isFolder: true)) }
        case .editPath, .newest, .largest, .inside, .showAs, .overview:
            dropScripts()
            refresh()
            return nil
        case .selectAll, .paste, .pasteAsFile, .text, .undo, .backTab, .other: return false
        case .settings, .keepOpen, .preview: return nil
        case .third, .mark, .markSide, .side, .reorder, .resize, .rename, .moveTo, .copyItem, .quickLook, .changes, .previousFind, .stepIn, .stepOut, .scroll, .page, .history, .front, .share, .shelve, .shelfPage: break
        }
        return true
    }

    /// Everything is for the question until it is answered.
    func handleAsking(_ key: LauncherKey) -> Bool {
        switch key {
        case .run: answer(asking?.isOnYes == true)
        case .move(let step): if abs(step) == 1 { asking?.isOnYes.toggle() } else { asking?.isOnYes = step < 0 }
        case .close, .up, .scripts: asking = nil
        case .settings: openSettings()
        default: break
        }
        return true
    }

    /// False when the key does what it does in every action list.
    func handleInScriptMenu(_ key: LauncherKey, _ row: LauncherRow) -> Bool {
        switch key {
        case .copyPath: perform(.copyCommand, [row])
        case .finder: perform(.showScript, [row])
        case .enter: perform(.addWords, [row])
        case .copyItem, .rename, .moveTo, .newest, .largest, .quickLook, .scripts, .history, .share: break
        default: return false
        }
        return true
    }

    /// Returns what the field should hold.
    func editedScripts(_ new: String) -> String {
        // Several lines come from pasting, and would be several commands.
        let new = new.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline).joined(separator: " ")
        if scripts?.words != nil {
            scripts?.words?.text = new
            followHighlight()
        } else if new != scripts?.text {
            scripts?.text = new
            refresh()
        }
        return new
    }

    func clickScript(_ index: Int) {
        highlighted = index
        followHighlight()
        // Running takes a Return, or the button that says so.
        fill()
    }

    // MARK: Words behind it

    func addWords(to row: LauncherRow) {
        guard let script = row.script, scripts != nil else { return }
        scripts?.words = .init(row: script, id: row.id, text: script.words)
        focusToken += 1
        selection = Script.blank(in: script.words)
        listed(anew: true)
        if script.lostWords { setNotice(Notice(text: "Its last words were not kept: they looked like a key or a password.")) }
    }

    private func leaveWords() {
        guard let words = scripts?.words else { return }
        scripts?.words = nil
        focusToken += 1
        (selection, left) = (nil, words.id)
        setNotice(nil)
        refresh()
    }

    /// The words that were chosen in the list, ready to be changed.
    private func fill() {
        guard scripts?.words != nil, let row = selected?.words else { return }
        scripts?.words?.text = row.start
        focusToken += 1
        selection = Script.blank(in: row.start)
        setNotice(nil)
        followHighlight()
    }

    // MARK: Running it

    /// The one the keys are for, with its words.
    private var highlightedScript: (script: Script, words: String)? {
        if let words = scripts?.words { return (words.row.script, words.text) }
        return selected?.script.map { ($0.script, $0.words) }
    }

    private func runHighlighted() {
        if choice != nil { return choose(at: choiceIndex) }
        if let words = scripts?.words { return start(words.row.script, words.text) }
        if let row = selected { run(script: row) }
    }

    func run(script row: LauncherRow) {
        guard let script = row.script else { return }
        if script.wantsWords { addWords(to: row) } else { start(script.script, script.words) }
    }

    private func start(_ script: Script, _ words: String) {
        if let blank = Script.blank(in: words) {
            focusToken += 1
            selection = blank
            return setNotice(Notice(text: "Fill in \((words as NSString).substring(with: blank)) first."))
        }
        if script.needsWords, words.trimmingCharacters(in: .whitespaces).isEmpty { return setNotice(Notice(text: "\(script.name) needs to be told more. Its ways are in the list.")) }
        // Warp asks for what is between them.
        if script.command(words).contains("{{") { return setNotice(Notice(text: "Warp cannot run a command that has {{ in it.")) }
        if let reason = script.asks(words) { asking = Asking(script: script, words: words, reason: reason.hasSuffix(".") ? reason : reason + ".") } else { launch(script, words) }
    }

    func answer(_ isYes: Bool) {
        guard let asked = asking else { return }
        asking = nil
        if isYes { launch(asked.script, asked.words) }
    }

    private func launch(_ script: Script, _ words: String) {
        let (finder, asked, isListed) = (finder, session, scripts != nil)
        // It may be gone since it was read.
        quickly({ finder.script(script.key, project: script.project) != nil }) { [weak self] isThere in
            guard let self, asked == self.session, !isListed || self.scripts != nil else { return }
            guard isThere else { return self.setNotice(Notice(text: "\(script.name) is no longer there.")) }
            self.usage.value.runs.record(script, words: words)
            if self.isKept {
                if self.scripts?.words != nil { self.leaveWords() }
                if self.scripts?.text.isEmpty == true { self.listed(anew: true) }
                self.setNotice(Notice(text: "Started \(script.name) in Warp."))
                if !isListed { self.preview.forgetProject(script.project) }
            } else {
                self.close()
            }
            let (outside, closed) = (self.outside, self.session)
            Task {
                do {
                    try await outside.runScript(script.command(words), script.folder, script.name)
                } catch {
                    if closed == self.session, !self.isOpen {
                        self.reopen()
                        self.refresh()
                    }
                    self.report(error)
                }
            }
        }
    }

    // MARK: The other actions

    private func openScriptMenu(for row: LauncherRow) {
        guard let script = row.script else { return }
        let (editor, path, asked) = (outside.editor, row.path, session)
        quickly({ editor(path) }) { [weak self] app in
            guard let self, asked == self.session, self.scripts?.words == nil, self.selected?.id == row.id, self.asking == nil else { return }
            self.scripts?.editor = app?.url
            self.open(ActionMenu(rows: [row], actions: ItemAction.available(forScriptIn: app?.name, wasRun: self.usage.value.runs[script.script.key] != nil)))
        }
    }

    func copyCommand() {
        guard let (script, words) = highlightedScript else { return }
        outside.copy(.text(script.copied(words)))
        setNotice(Notice(text: "Copied the command for \(script.name)."))
    }

    private func file(_ script: Script) -> LauncherRow { LauncherRow(path: script.key.file, name: (script.key.file as NSString).lastPathComponent, isFolder: false) }

    func showFile(of script: Script) { showInFinder([file(script)]) }

    func edit(_ row: LauncherRow) {
        guard let script = row.script?.script, let app = scripts?.editor else { return }
        leave([file(script)]) { try await $0.edit(script.key.file, script.line, app) }
    }

    func showFolder(of row: LauncherRow) {
        guard let folder = PathForms.parent(row.path) else { return }
        dropScripts()
        nav.goIn(folder, reveal: row.path)
        focusToken += 1
        selection = nil
        listed(anew: true)
    }

    func forgetRun(of row: LauncherRow) {
        guard let script = row.script?.script else { return }
        usage.value.runs.forget(script.key)
        refresh(background: true)
        setNotice(Notice(text: "Forgot that \(script.name) was run."))
    }
}

/// Which project it is for, and what that can run. Never on the main thread.
struct ScriptsJob: Sendable {
    enum Answer: Sendable {
        case project(ScriptFinder.Found, here: String?)
        /// There is no project here: what was run in all of them.
        case all([Script])
    }

    /// Each is read again to see whether it is still there.
    private static let most = 60

    let finder: ScriptFinder
    let home: String
    /// The highlighted folder.
    let chosen: String?
    /// It was asked for by name, so no other will do.
    let isSure: Bool
    /// The highlighted folder only counts when it is a project itself, since nobody went to it.
    let onlyItself: Bool
    /// The folder shown.
    let folder: String?
    let runs: ScriptRuns
    let stopped: Flag

    func run() -> Answer {
        if let chosen, !onlyItself || ScriptFinder.isProject(chosen, home: home), let project = project(of: chosen) {
            // The first folder of a list is highlighted without being chosen.
            let isIn = folder.map { ($0 + "/").hasPrefix(project + "/") } ?? false
            return read(project, here: isIn && !isSure ? folder : chosen)
        }
        if !isSure, let folder, let project = project(of: folder) { return read(project, here: folder) }
        let known = isSure ? [] : runs.all.prefix(Self.most).filter { !$0.key.file.hasPrefix("/Volumes/") }.compactMap { finder.script($0.key, project: $0.project) }
        guard known.isEmpty, let bare = chosen ?? folder, bare != home, bare != "/", !onlyItself else { return .all(known) }
        return .project(ScriptFinder.Found(project: bare, scripts: [], isWhole: true), here: nil)
    }

    private func project(of path: String) -> String? { finder.project(of: path) ?? (finder.hasScripts(path) ? path : nil) }

    private func read(_ project: String, here: String?) -> Answer {
        let near = finder.find(in: project, here: here, isWhole: false) { stopped.withLock { $0 } }
        // Before saying that there is nothing, everything is looked at.
        return .project(near.scripts.isEmpty ? finder.find(in: project, here: here, isWhole: true) { stopped.withLock { $0 } } : near, here: here)
    }
}
