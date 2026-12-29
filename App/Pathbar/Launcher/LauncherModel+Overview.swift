import FileIndex
import Foundation
import PathbarCore

/// The home of a project, beside the list: the ways to it, and what a click or Return does there.
extension LauncherModel {
    /// The keyboard may go into it: it is shown, and is about what is highlighted or the folder just gone into.
    var offersOverviewKeys: Bool {
        guard layout.isPreviewShown, !isAside, choosing == nil, empty == nil, preview.isProject, let shown = preview.row?.path else { return false }
        return shown == selected?.path || shown == entered && entered == nav.listed
    }

    /// Whether the folder shown is in a project, as far as is known without reading anything.
    var isInProject: Bool { choosing == nil && !nav.isPath && nav.listed != nil && (git.here != nil || offersScripts) }

    /// The key: for what is highlighted, and else for the folder the person is in.
    func showOverviewOfTarget() {
        whenSettled { model in
            guard model.choosing == nil else { return }
            if let row = model.selected, row.exists, !row.isCommand { return model.showOverview(of: row) }
            model.showOverviewOfFolder()
        }
    }

    func showOverviewOfFolder() {
        guard let folder = nav.listed else { return setNotice(Notice(text: "Highlight a project, or something in one.")) }
        showOverview(of: LauncherRow(path: folder, name: builder.title(folder), isFolder: true))
    }

    /// Goes to the top folder of the project something is in, with its home shown.
    func showOverview(of row: LauncherRow) {
        let asked = session, number = revision
        quickly(projectTop(of: row.path, isFolder: row.isFolder)) { [weak self] top in
            // Something else was listed while a slow disk was asked.
            guard let self, asked == self.session, number == self.revision, self.choosing == nil else { return }
            guard let top else { return self.setNotice(Notice(text: "\(row.name) is in no project.")) }
            self.showHome(of: top)
        }
    }

    private func showHome(of folder: String) {
        leavePreview()
        large = nil
        let wasAside = isAside
        dropScripts()
        dropHistory()
        setNotice(nil)
        let isThere = !wasAside && nav.listed == folder && nav.text.isEmpty && kind == nil && space == nil
        (kind, isInside, space) = (nil, false, nil)
        if !isThere {
            nav = Navigator(home: home, place: .folder(folder))
            (contents, waiting, selection) = (nil, [], nil)
            focusToken += 1
        }
        entered = folder
        // Turning it on follows the highlight by itself.
        if !layout.isPreviewShown { layout.isPreviewShown = true }
        if isThere { followHighlight() } else { refresh() }
    }

    // MARK: In it

    /// What a click on it does, and Return.
    func open(_ item: ProjectOverview.Item) {
        whenSettled { model in
            guard model.menu == nil, model.dropMenu == nil, model.asking == nil, model.renaming == nil, model.choosing == nil, model.batch == nil,
                !model.isAside, let project = model.preview.row?.path, model.preview.isProject else { return }
            let folder = LauncherRow(path: project, name: model.builder.title(project), isFolder: true)
            switch item {
            case .heading(.changes): model.showChanges(of: folder)
            case .heading(.scripts): model.showScripts(of: folder)
            case .heading(.history): model.showHistory(of: folder)
            case .commit(let commit): model.showHistory(of: folder, at: commit.hash)
            case .file(let file): model.openFile(LauncherRow(path: file.path, name: file.name, isFolder: false), with: nil)
            case .script(let row):
                guard let script = row.script else { return }
                if !script.wantsWords { return model.run(script: row) }
                // Words are written on the page of the scripts.
                model.showScripts(of: folder) { page in
                    if let row = page.rows.first(where: { $0.script?.script.key == script.script.key }) { page.addWords(to: row) }
                }
            }
        }
    }

    /// The files that are not committed. Without any, the history, and without Git the folder with the newest first.
    private func showChanges(of folder: LauncherRow) {
        if let state = git.states[folder.path] ?? nil, state.hasCommits {
            let isPending = !state.changes.isEmpty
            showHistory(of: folder)
            if isPending { whenSettled { model in if let row = model.rows.first(where: { $0.commit != nil && $0.commit?.step == nil }) { model.goInto(row) } } }
            return
        }
        if preview.isFocused { stepOut() }
        entered = nil
        if nav.listed != folder.path { enter(folder) }
        entered = nil
        if !isNewestFirst { toggleNewest() } else { followHighlight() }
    }

    /// Nil when the key does what it always does.
    func handleOverview(_ key: LauncherKey) -> Bool? {
        switch key {
        case .run: if let item = preview.spotItem { open(item) }
        case .scroll(let step), .move(let step): preview.moveSpot(step)
        case .enter: preview.moveSpot(1)
        case .backTab: preview.moveSpot(-1)
        case .close, .stepOut: stepOut()
        case .page, .stepIn: break
        case .settings, .keepOpen, .preview, .text: return nil
        // Anything else is for the list again.
        default:
            stepOut()
            return nil
        }
        return true
    }

    /// What Return does there, for the footer.
    var overviewReturn: String? {
        guard let item = preview.spotItem else { return nil }
        return switch item {
        case .heading(.changes): git.states[preview.row?.path ?? ""].flatMap { $0 }.map { $0.changes.isEmpty ? "All commits" : "Show changes" } ?? "Newest first"
        case .heading(.scripts): "All scripts"
        case .heading(.history): "All commits"
        case .file: "Open"
        case .script(let row): row.script?.wantsWords == true ? "Add words" : "Run in Warp"
        case .commit: "Show in history"
        }
    }
}
