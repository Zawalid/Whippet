import AppKit
import FileIndex
import PathbarCore

struct Notice: Equatable {
    enum Action { case fullDiskAccess, automation }
    var text: String
    var action: Action?

    static let finderNotAllowed = Notice(text: "Pathbar needs permission to control Finder.", action: .automation)
}

/// What the panel shows and what each key does.
@MainActor
@Observable
final class LauncherModel {
    /// One line of the list. Heights are fixed, so any position can be worked out without laying out the others.
    struct Line: Identifiable {
        enum Content {
            case header(String, count: String)
            case row(LauncherRow, index: Int)
            case note(String)
        }

        var id: String
        var content: Content
        var y: CGFloat
        var height: CGFloat
    }

    private(set) var nav: Navigator
    private(set) var rows: [LauncherRow] = []
    private(set) var lines: [Line] = []
    private(set) var height: CGFloat = 0
    private(set) var emptyNote: String?
    private(set) var needsAccess = false
    private(set) var highlighted = 0
    /// Changes when the list is a new one, which is shown from its highlighted row.
    private(set) var revision = 0
    private(set) var notice: Notice?
    private(set) var menu: ActionMenu?
    /// Changes when the field should take focus; `selectsAll` says with what selected.
    private(set) var focusToken = 0
    private(set) var selectsAll = false

    @ObservationIgnored private var contents: (folder: String, value: FolderContents)?
    @ObservationIgnored private var generation = 0
    /// False while the shown rows belong to an earlier state. Keys that act on a row then wait in `waiting`.
    @ObservationIgnored private(set) var isSettled = true
    @ObservationIgnored private var waiting: (() -> Void)?
    @ObservationIgnored private var isAskingFinder = false
    /// Set when the panel was opened over Finder and Finder answered.
    @ObservationIgnored private var finder: FinderContext?
    @ObservationIgnored private var goneFromRecent: Set<String> = []
    @ObservationIgnored private var hasFullDiskAccess = true
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?

    @ObservationIgnored let home: String
    @ObservationIgnored let search: SearchService
    @ObservationIgnored let usage: UsageStore
    @ObservationIgnored var commands: () -> [Command] = { [] }
    @ObservationIgnored var checksAccess: () -> Bool = { true }
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored var reopen: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}
    /// Shows a file, or hides the preview.
    @ObservationIgnored var showPreview: (String?) -> Void = { _ in }
    /// What reaches outside this app. Replaced in checks.
    @ObservationIgnored var outside = Outside()

    init(home: String, search: SearchService, usage: UsageStore) {
        (self.home, self.search, self.usage) = (home, search, usage)
        nav = Navigator(home: home)
    }

    // MARK: Opening

    /// `overFinder` waits for Finder to say which folder it shows; anything typed or pressed meanwhile is kept.
    func open(overFinder: Bool) {
        nav = Navigator(home: home)
        (contents, menu, finder, waiting) = (nil, nil, nil, nil)
        setNotice(nil)
        preview = nil
        hasFullDiskAccess = checksAccess()
        focusToken += 1
        selectsAll = false
        isAskingFinder = overFinder
        if overFinder { clear() }
        refresh()
        findGone()
    }

    func finderAnswered(_ result: Result<FinderContext, any Error>) {
        guard isAskingFinder else { return }
        isAskingFinder = false
        switch result {
        case .success(let context):
            finder = context
            if let folder = context.folder {
                nav.arrive(in: folder, reveal: context.selection)
            } else {
                setNotice(Notice(text: "This Finder window does not show a folder."))
            }
        case .failure(let error): report(error)
        }
        refresh()
    }

    // MARK: The list

    private var builder: ListBuilder { ListBuilder(home: home, rules: search.rules) }

    /// `background` keeps the highlight and never holds the main thread: nobody pressed anything.
    func refresh(background: Bool = false) {
        generation += 1
        if isAskingFinder {
            isSettled = false
            return
        }
        if nav.listed == nil, nav.query.isEmpty {
            contents = nil
            let recent = usage.value.recent().filter { !goneFromRecent.contains($0.path) }
            return apply(ListJob.Outcome(list: builder.start(pinned: usage.value.pinned, recent: recent)), keepsHighlight: background)
        }
        let folder = nav.listed
        if contents?.folder != folder { contents = nil }
        let job = ListJob(
            nav: nav, builder: builder, index: search.index, usage: usage.value.signal(for: nav.query), commands: commands(),
            known: contents?.value, hasFullDiskAccess: hasFullDiskAccess, status: search.isErased ? .ready(0) : search.status)
        let current = generation
        if !background { isSettled = false }
        quickly(wait: background ? .seconds(0) : .milliseconds(40), { job.run() }) { [weak self] outcome in
            guard let self, current == self.generation else { return }
            if let folder, let value = outcome.contents { self.contents = (folder, value) }
            self.apply(outcome, keepsHighlight: background)
        }
        // A folder that is slow to answer must not look like the one before it.
        if !isSettled, contents == nil, folder != nil, !background { clear() }
    }

    private func clear() {
        (rows, lines, height, emptyNote, highlighted) = ([], [], 0, nil, 0)
    }

    private func apply(_ outcome: ListJob.Outcome, keepsHighlight: Bool) {
        let old = keepsHighlight ? selected?.id : nil
        let list = outcome.list
        rows = list.rows
        needsAccess = outcome.needsAccess
        emptyNote = rows.isEmpty ? list.note : nil
        lay(out: list)
        // When the highlighted item is gone, the next one takes its place.
        highlighted = old.flatMap { id in rows.firstIndex { $0.id == id } } ?? min(old == nil ? list.initial : highlighted, max(rows.count - 1, 0))
        if !keepsHighlight || old == nil { revision += 1 }
        isSettled = true
        if preview != nil { preview = selected?.path }
        if let action = waiting {
            waiting = nil
            action()
        }
    }

    private func lay(out list: LauncherList) {
        lines = []
        var y: CGFloat = 0
        var index = 0
        func add(_ id: String, _ content: Line.Content, _ height: CGFloat) {
            lines.append(Line(id: id, content: content, y: y, height: height))
            y += height
        }
        for section in list.sections {
            if !section.title.isEmpty { add("header:" + section.title, .header(section.title, count: section.count), Theme.sectionHeight) }
            for row in section.rows {
                add(row.id, .row(row, index: index), Theme.rowHeight)
                index += 1
            }
        }
        if !list.rows.isEmpty, let note = list.note { add("note", .note(note), Theme.sectionHeight) }
        height = y
    }

    var selected: LauncherRow? { rows.indices.contains(highlighted) ? rows[highlighted] : nil }

    /// The lines between two positions, and a few around them.
    func lines(from top: CGFloat, to bottom: CGFloat) -> ArraySlice<Line> {
        func first(where isPast: (Line) -> Bool) -> Int {
            var (low, high) = (0, lines.count)
            while low < high {
                let middle = (low + high) / 2
                if isPast(lines[middle]) { high = middle } else { low = middle + 1 }
            }
            return low
        }
        let start = first { $0.y + $0.height > top }, end = first { $0.y >= bottom }
        return lines[start..<max(start, end)]
    }

    func line(of row: Int) -> Line? {
        lines.first { if case .row(_, row) = $0.content { true } else { false } }
    }

    /// The row at a height in the list.
    func row(at y: CGFloat) -> Int? {
        if case .row(_, let index) = lines(from: y, to: y + 0.1).first?.content { index } else { nil }
    }

    /// The index changed while the panel is open. Only a search shows it.
    func indexChanged() {
        if !nav.query.isEmpty, isSettled { refresh(background: true) }
    }

    /// Recent items that no longer exist are left out. Other drives are not asked: they may not answer.
    private func findGone() {
        let paths = usage.value.recent().map(\.path).filter { !$0.hasPrefix("/Volumes/") }
        quickly(wait: .seconds(0), { Set(paths.filter { !exists($0) }) }) { [weak self] gone in
            guard let self, gone != self.goneFromRecent else { return }
            self.goneFromRecent = gone
            if self.nav.place == .start, self.nav.text.isEmpty { self.refresh(background: true) }
        }
    }

    // MARK: Typing and moving

    /// Returns the text the field should hold, which is not always what was typed.
    func edited(_ new: String) -> String {
        guard new != nav.text else { return new }
        setNotice(nil)
        waiting = nil
        if nav.edit(new) == .enter {
            whenSettled { $0.enterHighlighted() }
        } else {
            refresh()
        }
        return nav.text
    }

    func editPath() {
        guard nav.editPath() else { return }
        focusToken += 1
        selectsAll = true
        refresh()
    }

    private func whenSettled(_ action: @escaping @MainActor (LauncherModel) -> Void) {
        if isSettled { return action(self) }
        waiting = { [weak self] in self.map(action) }
    }

    private func enter(_ row: LauncherRow) {
        record(row, opened: false)
        nav.goIn(row.path)
        contents = nil
        setNotice(nil)
        refresh()
    }

    private func enterHighlighted() {
        if let row = selected, row.kind == .item, row.isFolder { enter(row) }
    }

    private func goUp() {
        if isAskingFinder { return }
        guard nav.goUp() else { return }
        waiting = nil
        setNotice(nil)
        refresh()
    }

    func highlight(_ index: Int) {
        guard menu == nil, rows.indices.contains(index), index != highlighted else { return }
        highlighted = index
        if preview != nil { preview = rows[index].path }
    }

    // MARK: Keys

    /// False when the key belongs to the text field.
    func handle(_ key: LauncherKey) -> Bool {
        if menu != nil, let used = handleInMenu(key) { return used }
        switch key {
        case .close:
            if preview != nil { preview = nil } else { close() }
        case .run: whenSettled { $0.run() }
        case .finder: whenSettled { model in model.selected.map(model.showInFinder) }
        case .enter: whenSettled { $0.enterHighlighted() }
        case .up: goUp()
        case .erase:
            if !nav.text.isEmpty { return false }
            goUp()
        case .move(let step):
            setNotice(nil)
            guard !rows.isEmpty else { break }
            // One step wraps around; a page stops at the end.
            let next = highlighted + step
            highlight(abs(step) == 1 ? (next + rows.count) % rows.count : min(max(next, 0), rows.count - 1))
        case .editPath: editPath()
        case .actions: whenSettled { $0.openMenu() }
        case .settings: openSettings()
        case .quickLook: whenSettled { $0.togglePreview() }
        case .copyPath: whenSettled { model in model.selected.map { model.copy(.plain, $0) } }
        case .copyItem: whenSettled { model in model.selected.map(model.copyItem) }
        case .text: return false
        }
        return true
    }

    /// Nil when the key means the same as without the menu.
    private func handleInMenu(_ key: LauncherKey) -> Bool? {
        switch key {
        case .close, .actions: closeMenu()
        case .run: if let entry = menu?.selected { choose(entry) }
        case .erase: if menu?.erase() == false { closeMenu() }
        case .move(let step): menu?.move(step)
        case .text(let text): menu?.type(text)
        case .enter, .up, .editPath: break
        case .finder, .settings, .quickLook, .copyPath, .copyItem:
            menu = nil
            return nil
        }
        return true
    }

    private func run() {
        guard let row = selected else { return }
        switch row.kind {
        case .thisFolder: showInFinder(row)
        case .command(let command): run(command, row)
        case .item: row.isFolder ? enter(row) : openFile(row, with: nil)
        }
    }

    func click(_ index: Int, command: Bool) {
        guard rows.indices.contains(index) else { return }
        menu = nil
        highlighted = index
        if command, let row = selected { showInFinder(row) } else { run() }
    }

    // MARK: Actions

    /// Every action first makes sure the item is still there.
    private func act(on row: LauncherRow, _ work: @escaping @MainActor (LauncherModel) -> Void) {
        let path = row.path
        quickly({ exists(path) }) { [weak self] isThere in
            guard let self else { return }
            if isThere { return work(self) }
            self.contents = nil
            self.refresh(background: true)
            self.setNotice(Notice(text: "\(row.name) is no longer there."))
        }
    }

    private func record(_ row: LauncherRow, opened: Bool) {
        usage.value.record(row.path, isFolder: row.isFolder, opened: opened, typed: nav.query)
        goneFromRecent.remove(row.path)
    }

    /// Closes the panel at once and, if it goes wrong, brings it back saying why.
    private func leave(_ row: LauncherRow, _ work: @escaping @MainActor (Outside) async throws -> Void) {
        act(on: row) { model in
            model.record(row, opened: true)
            model.close()
            let outside = model.outside
            Task {
                do {
                    try await work(outside)
                } catch {
                    model.reopen()
                    model.report(error)
                }
            }
        }
    }

    private func openFile(_ row: LauncherRow, with app: URL?) {
        leave(row) { try await $0.open(row.path, app) }
    }

    private func run(_ command: Command, _ row: LauncherRow) {
        leave(row) { try await $0.run(command, row.path, row.isFolder) }
    }

    /// Over Finder the same window is used; from anywhere else Finder opens one.
    private func showInFinder(_ row: LauncherRow) {
        let context = finder
        leave(row) { try await $0.showInFinder(row.path, row.isFolder, context) }
    }

    func report(_ error: any Error) {
        switch error {
        case FinderError.notAllowed: setNotice(.finderNotAllowed)
        case FinderError.failed(let message): setNotice(Notice(text: message))
        default: setNotice(Notice(text: error.localizedDescription))
        }
    }

    func setNotice(_ new: Notice?) {
        noticeTimer?.cancel()
        if notice != new { notice = new }
        guard let new, new.action == nil else { return }
        noticeTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    private func copy(_ form: CopyForm, _ row: LauncherRow) {
        act(on: row) { model in
            let value: String
            switch form {
            case .plain: value = row.path
            case .quoted: value = PathForms.shellQuoted(row.path)
            case .fromProject:
                guard let relative = PathForms.projectRelative(row.path, hasGit: { exists($0 + "/.git") }) else {
                    return model.setNotice(Notice(text: "No project here: no folder above has .git."))
                }
                value = relative
            }
            model.record(row, opened: true)
            model.outside.copy(.text(value))
            model.setNotice(Notice(text: "Copied \(PathForms.display(value, home: model.home))"))
        }
    }

    private func copyItem(_ row: LauncherRow) {
        act(on: row) { model in
            model.record(row, opened: true)
            model.outside.copy(.item(row.path))
            model.setNotice(Notice(text: "Copied \(row.name), ready to paste."))
        }
    }

    // MARK: Quick Look

    private(set) var preview: String? {
        didSet { if preview != oldValue { showPreview(preview) } }
    }

    private func togglePreview() {
        if preview != nil {
            preview = nil
        } else if let row = selected {
            act(on: row) { $0.preview = row.path }
        }
    }

    // MARK: The action list

    func toggleMenu() { menu == nil ? whenSettled { $0.openMenu() } : (menu = nil) }

    private func openMenu() {
        guard let row = selected else { return }
        preview = nil
        setNotice(nil)
        menu = ActionMenu(row: row, actions: ItemAction.available(
            for: row, commands: commands(), isPinned: usage.value.isPinned(row.path),
            canTrash: row.kind == .item && !ProtectedPlaces.mustStay(row.path, home: home)))
    }

    private func closeMenu() {
        if menu?.isOpenWith == true { openMenu() } else { menu = nil }
    }

    func highlightInMenu(_ index: Int) { menu?.highlight(index) }

    func choose(_ entry: ActionMenu.Entry) {
        guard let row = menu?.row else { return }
        switch entry.kind {
        case .app(let app):
            menu = nil
            openFile(row, with: app)
        case .action(.openWith):
            let url = URL(filePath: row.path)
            quickly({ (NSWorkspace.shared.urlsForApplications(toOpen: url), NSWorkspace.shared.urlForApplication(toOpen: url)) }) { [weak self] apps, standard in
                guard let self, self.menu?.row == row else { return }
                if apps.isEmpty { return self.setNotice(Notice(text: "No app opens \(row.name).")) }
                self.menu?.showApps(apps, standard: standard)
            }
        case .action(.trash):
            if menu?.isConfirming == true {
                menu = nil
                trash(row)
            } else {
                menu?.confirm()
            }
        case .action(let action):
            menu = nil
            perform(action, row)
        }
    }

    private func perform(_ action: ItemAction, _ row: LauncherRow) {
        switch action {
        case .goIn: enter(row)
        case .open: openFile(row, with: nil)
        case .openInFinder, .showInFinder: showInFinder(row)
        case .run(let command): run(command, row)
        case .quickLook: togglePreview()
        case .copyPath(let form): copy(form, row)
        case .copyItem: copyItem(row)
        case .pin(let on):
            usage.value.setPinned(on, .init(path: row.path, isFolder: row.isFolder))
            refresh(background: true)
            setNotice(Notice(text: on ? "Pinned \(row.name) to the start screen." : "Unpinned \(row.name)."))
        case .openWith, .trash: break
        }
    }

    private func trash(_ row: LauncherRow) {
        act(on: row) { model in
            Task {
                do {
                    try await model.outside.trash(row.path)
                } catch {
                    return model.report(error)
                }
                model.usage.value.forget(row.path)
                model.contents = nil
                model.refresh(background: true)
                model.setNotice(Notice(text: "Moved \(row.name) to the Trash."))
            }
        }
    }
}

/// Whether something is at a path, without following a link.
private func exists(_ path: String) -> Bool {
    var info = stat()
    return lstat(path, &info) == 0
}
