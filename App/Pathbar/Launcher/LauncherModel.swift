import AppKit
import FileIndex
import PathbarCore
import Synchronization

struct Notice: Equatable {
    enum Action { case fullDiskAccess, automation }
    var text: String
    var action: Action?
    /// Stays until something else is done.
    var lasts = false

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
    /// What the button under an empty list does.
    private(set) var help: ListJob.Help?
    private(set) var highlighted = 0
    /// Changes when the list is a new one, which is shown from its highlighted row.
    private(set) var revision = 0
    private(set) var notice: Notice?
    private(set) var menu: ActionMenu?
    /// Clicking elsewhere and opening files leave the panel open. Only for this showing.
    private(set) var isKept = false
    /// Changes when the field should take focus; `selection` says with what selected, and nil means nothing.
    private(set) var focusToken = 0
    private(set) var selection: NSRange?

    @ObservationIgnored private var contents: (folder: String, value: FolderContents)?
    @ObservationIgnored private var generation = 0
    /// False while the shown rows belong to an earlier state. Keys that act on a row then wait in `waiting`.
    @ObservationIgnored private(set) var isSettled = true
    @ObservationIgnored private var waiting: [@MainActor (LauncherModel) -> Void] = []
    /// One showing of the panel. What was asked for in an earlier one is no longer wanted.
    @ObservationIgnored private var session = 0
    /// Until the first list is shown: where the highlight was when the panel closed.
    @ObservationIgnored private var isReopening = false
    @ObservationIgnored private var left: String?
    @ObservationIgnored private var isAskingFinder = false
    /// Set when the panel was opened over Finder and Finder answered.
    @ObservationIgnored private var finder: FinderContext?
    /// The template picked after typing `new`, and the folder it is for.
    @ObservationIgnored private var template: (folder: String?, value: NewFile.Template?)?
    @ObservationIgnored private var goneFromRecent: Set<String> = []
    @ObservationIgnored private var arrived: [LauncherRow] = []
    @ObservationIgnored private var hasFullDiskAccess = true
    /// Set to true to stop counting a folder's size. Whatever changes the message stops it.
    @ObservationIgnored private var counting: Flag?
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?

    @ObservationIgnored let home: String
    @ObservationIgnored let search: SearchService
    @ObservationIgnored let usage: UsageStore
    @ObservationIgnored var commands: () -> [Command] = { [] }
    /// What Command-C copies: the path from the project, or the whole one.
    @ObservationIgnored var copiesFromProject: () -> Bool = { false }
    /// Whether a folder shows what changed last first, and changing that.
    @ObservationIgnored var isNewest: (String) -> Bool = { _ in false }
    @ObservationIgnored var setNewest: (Bool, String) -> Void = { _, _ in }
    /// Where new things are put.
    @ObservationIgnored lazy var arrivalFolders: () -> [String] = { [home] in ["Desktop", "Documents", "Downloads"].map { home + "/" + $0 } }
    /// Where the owner keeps files to start new ones from.
    @ObservationIgnored let templatesFolder: String
    @ObservationIgnored var checksAccess: () -> Bool = { true }
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored var reopen: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}
    /// Shows an item large, or nothing.
    @ObservationIgnored var showLarge: (String?) -> Void = { _ in }
    @ObservationIgnored var focusField: () -> Void = {}
    @ObservationIgnored var focusPreview: () -> Void = {}
    /// What reaches outside this app. Replaced in checks.
    @ObservationIgnored var outside = Outside()

    @ObservationIgnored let layout: PanelLayout
    /// What is shown beside the list.
    let preview: PreviewModel

    init(home: String, search: SearchService, usage: UsageStore, templatesFolder: String, layout: PanelLayout) {
        (self.home, self.search, self.usage, self.templatesFolder, self.layout) = (home, search, usage, templatesFolder, layout)
        preview = PreviewModel(home: home)
        nav = Navigator(home: home)
    }

    // MARK: Opening

    /// Opens where the person left off. `overFinder` starts in the folder Finder shows instead, and waits for it to say
    /// which; anything typed or pressed meanwhile is kept.
    /// Returns the number to give back with Finder's answer.
    @discardableResult
    func open(overFinder: Bool, in folder: String? = nil) -> Int {
        session += 1
        if overFinder { nav = Navigator(home: home) }
        if let folder { nav = Navigator(home: home, place: .folder(folder)) }
        // The start screen lists the last thing used first, so there it begins at the top.
        left = folder != nil || nav.listed == nil && nav.text.isEmpty ? nil : selected?.id
        isReopening = true
        (contents, menu, finder, waiting) = (nil, nil, nil, [])
        setNotice(nil)
        large = nil
        hasFullDiskAccess = checksAccess()
        preview.hasAccess = hasFullDiskAccess
        focusToken += 1
        // Typing replaces what was typed last time.
        selection = nav.text.isEmpty ? nil : everything
        isAskingFinder = overFinder
        if overFinder { clear() }
        refresh()
        findGone()
        findArrived()
        return session
    }

    /// The panel went away, so nothing still pending may act any more.
    func closed() {
        session += 1
        waiting = []
        isAskingFinder = false
        menu = nil
        large = nil
        isKept = false
        preview.clear()
        setNotice(nil)
    }

    func toggleKept() { isKept.toggle() }

    func finderAnswered(_ result: Result<FinderContext, any Error>, session asked: Int) {
        guard isAskingFinder, asked == session else { return }
        isAskingFinder = false
        let pending = waiting
        // Without a folder the list is another one than the person was typing for, so their keys must not act on it.
        waiting = []
        switch result {
        case .success(let context):
            finder = context
            if let folder = context.folder {
                nav.arrive(in: folder, reveal: context.selection)
                waiting = pending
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
            return apply(ListJob.Outcome(list: builder.start(pinned: usage.value.pinned, recent: recent, arrived: arrived)), keepsHighlight: background)
        }
        let folder = nav.listed
        if contents?.folder != folder { contents = nil }
        let job = ListJob(
            nav: nav, builder: builder, index: search.index, usage: usage.value.signal(for: nav.query), commands: commands(),
            templatesFolder: templatesFolder, chosen: template.flatMap { $0.folder == folder ? $0.value : nil }, known: contents?.value, hasFullDiskAccess: hasFullDiskAccess, status: search.status, isErased: search.isErased, isNewest: isNewestFirst)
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
        (rows, lines, height, emptyNote, help, highlighted) = ([], [], 0, nil, nil, 0)
    }

    private func apply(_ outcome: ListJob.Outcome, keepsHighlight: Bool) {
        if isReopening, outcome.isMissing, !nav.isPath {
            // The folder is gone since last time.
            let gone = nav.folder.map { PathForms.display($0, home: home) }
            nav = Navigator(home: home)
            (left, waiting) = (nil, [])
            refresh()
            return setNotice(gone.map { Notice(text: "\($0) is no longer there.") })
        }
        let old = keepsHighlight ? selected?.id : left
        (isReopening, left) = (false, nil)
        let list = outcome.list
        rows = list.rows
        help = outcome.help
        emptyNote = rows.isEmpty ? list.note : nil
        lay(out: list)
        // When the highlighted item is gone, the next one takes its place.
        highlighted = old.flatMap { id in rows.firstIndex { $0.id == id } } ?? min(old == nil ? list.initial : highlighted, max(rows.count - 1, 0))
        if !keepsHighlight || old == nil { revision += 1 }
        isSettled = true
        followHighlight()
        // In the order the keys were pressed. One of them may start another list, and the rest wait for that.
        while isSettled, !waiting.isEmpty { waiting.removeFirst()(self) }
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

    /// The highlighted item, for actions that need one on the disk.
    private var item: LauncherRow? { selected.flatMap { $0.exists ? $0 : nil } }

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

    /// What just came in, read each time the panel opens. The last answer is shown until then.
    private func findArrived() {
        let folders = arrivalFolders().filter { hasFullDiskAccess || !ProtectedPlaces.asksPermission($0, home: home) }
        quickly(wait: .seconds(0), { Arrivals.pick(folders.compactMap { try? FolderContents.read($0, downloads: false) }) }) { [weak self] found in
            guard let self, found != self.arrived else { return }
            self.arrived = found
            if self.nav.place == .start, self.nav.text.isEmpty, !self.isAskingFinder { self.refresh(background: true) }
        }
    }

    // MARK: Newest first

    /// The folder shown whose order can be chosen.
    var orderedFolder: String? { nav.isPath ? nil : nav.folder }
    var isNewestFirst: Bool { orderedFolder.map(isNewest) ?? false }

    func toggleNewest() {
        guard let folder = orderedFolder else { return }
        setNewest(!isNewestFirst, folder)
        setNotice(nil)
        left = nil
        refresh()
    }

    // MARK: Typing and moving

    /// Returns the text the field should hold, which is not always what was typed.
    func edited(_ new: String) -> String {
        guard new != nav.text else { return new }
        setNotice(nil)
        waiting = []
        (menu, left, isReopening) = (nil, nil, false)
        let edit = nav.edit(new)
        if NewFile.request(nav.query) == nil { template = nil }
        if edit == .enter {
            whenSettled { $0.enterHighlighted() }
        } else {
            refresh()
        }
        return nav.text
    }

    func editPath(withText: Bool = false) {
        menu = nil
        if isAskingFinder { return whenSettled { $0.editPath(withText: withText) } }
        guard nav.editPath(withText: withText) else { return }
        (left, isReopening) = (nil, false)
        focusToken += 1
        selection = everything
        refresh()
    }

    /// What was typed, taken apart. A path or `./name` is taken as it is.
    private var typed: TypedSearch? { nav.asksForFile ? TypedSearch(nav.text) : nil }
    /// The words that filter, for the field to colour.
    var filterRanges: [NSRange] { typed?.ranges ?? [] }
    /// The words that are looked for in names, for the rows to colour.
    var words: String { typed.flatMap { $0.filter == nil ? nil : $0.words } ?? nav.query }

    private var everything: NSRange { NSRange(location: 0, length: (nav.text as NSString).length) }

    private func whenSettled(_ action: @escaping @MainActor (LauncherModel) -> Void) {
        if isSettled { action(self) } else { waiting.append(action) }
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
        if isAskingFinder { return whenSettled { $0.goUp() } }
        guard nav.goUp() else { return }
        (waiting, left, isReopening) = ([], nil, false)
        setNotice(nil)
        refresh()
    }

    func highlight(_ index: Int) {
        guard menu == nil, rows.indices.contains(index), index != highlighted else { return }
        highlighted = index
        followHighlight()
    }

    // MARK: Keys

    /// False when the key belongs to the text field.
    func handle(_ key: LauncherKey) -> Bool {
        if let menu {
            handleInMenu(key, menu.row)
            return true
        }
        switch key {
        case .close:
            if large != nil { large = nil } else { close() }
        case .run: whenSettled { $0.run() }
        case .finder: whenSettled { model in model.item.map(model.showInFinder) }
        case .enter: whenSettled { $0.enterHighlighted() }
        case .up: goUp()
        case .erase(let isHeld):
            if !nav.text.isEmpty { return false }
            // Holding the key to clear the text must not walk out of the folder too.
            if !isHeld { goUp() }
        case .move(let step): whenSettled { $0.move(step) }
        case .editPath: editPath()
        case .selectAll(let again):
            // The dimmed path is not text. Once what was typed is selected, or nothing was, it joins in.
            // Which path that is may still have to come from Finder.
            guard again, isAskingFinder || !nav.isPath && nav.folder != nil else { return false }
            editPath(withText: true)
        case .actions: whenSettled { model in model.item.map(model.openMenu) }
        case .settings: openSettings()
        case .keepOpen: toggleKept()
        case .newest: toggleNewest()
        case .quickLook: whenSettled { model in model.item.map(model.toggleLarge) }
        case .preview: togglePreview()
        case .stepIn: whenSettled { $0.stepIn() }
        case .stepOut: stepOut()
        case .scroll(let step): return scroll { $0.scroll(by: CGFloat(step) * 40) }
        case .page(let step): return scroll { $0.page(step) }
        case .copyPath(let isOther): whenSettled { model in model.item.map { model.copy(model.form(isOther: isOther), $0) } }
        case .copyItem: whenSettled { model in model.item.map(model.copyItem) }
        case .text:
            // Typing goes on in the field, wherever the keyboard is.
            if preview.isFocused { stepOut() }
            return false
        case .other: return false
        }
        return true
    }

    private func scroll(_ work: (any PreviewScroller) -> Void) -> Bool {
        guard preview.canStepIn, let scroller = preview.scroller else { return false }
        work(scroller)
        return true
    }

    private func move(_ step: Int) {
        setNotice(nil)
        guard !rows.isEmpty else { return }
        // One step wraps around; a page stops at the end.
        let next = highlighted + step
        highlight(abs(step) == 1 ? (next + rows.count) % rows.count : min(max(next, 0), rows.count - 1))
    }

    /// While the action list is open every key is for it, and acts on the item it was opened for.
    private func handleInMenu(_ key: LauncherKey, _ row: LauncherRow) {
        switch key {
        case .close, .actions: closeMenu()
        case .run: if let entry = menu?.selected { choose(entry) }
        case .erase: if menu?.erase() == false { closeMenu() }
        case .move(let step): menu?.move(step)
        case .text(let text): menu?.type(text)
        case .preview: togglePreview()
        case .enter, .up, .editPath, .selectAll, .stepIn, .stepOut, .scroll, .page, .other: break
        case .settings: openSettings()
        case .keepOpen: toggleKept()
        case .newest: toggleNewest()
        case .finder: perform(.showInFinder, row)
        case .quickLook: if row.kind == .item, !row.isFolder { perform(.quickLook, row) }
        case .copyPath(let isOther): perform(.copyPath(form(isOther: isOther)), row)
        case .copyItem: perform(.copyItem(isFolder: row.isFolder), row)
        }
    }

    private func run() {
        guard let row = selected else { return }
        switch row.kind {
        case .thisFolder: showInFinder(row)
        case .command(let command): run(command, row)
        case .newKind(let template, let name): write(name, template)
        case .create(let template): create(row, template)
        case .item: row.isFolder ? enter(row) : openFile(row, with: nil)
        }
    }

    func click(_ index: Int, command: Bool) {
        // A click beside the action list only closes it.
        if menu != nil { return menu = nil }
        guard rows.indices.contains(index) else { return }
        highlighted = index
        followHighlight()
        if command, let row = item { showInFinder(row) } else { run() }
    }

    // MARK: New files

    /// Puts `new name.ending` in the field with the name selected.
    private func write(_ name: String, _ template: NewFile.Template?) {
        let start = NewFile.word + " "
        _ = nav.edit(start + name)
        self.template = (nav.listed, template)
        focusToken += 1
        let ending = NewFile.ending(of: name)
        let stem = (name as NSString).length - (ending.isEmpty ? 0 : (ending as NSString).length + 1)
        selection = NSRange(location: (start as NSString).length, length: stem)
        setNotice(nil)
        refresh()
    }

    private func create(_ row: LauncherRow, _ template: NewFile.Template?) {
        guard let folder = nav.folder else { return }
        let (path, asked, make) = (row.path, session, outside.make)
        let name = (path as NSString).lastPathComponent
        // Keys pressed until it is made belong to the new list.
        isSettled = false
        quickly({ () -> NewFile.Failure? in
            do throws(NewFile.Failure) { try make(path, template) } catch { return error }
            return nil
        }) { [weak self] failure in
            guard let self, asked == self.session else { return }
            self.contents = nil
            if failure == nil {
                self.template = nil
                self.record(LauncherRow(path: path, name: name, isFolder: false), opened: true)
                self.nav.goIn(folder, reveal: path)
            }
            self.refresh()
            self.setNotice(Notice(text: failure.map { Self.reason($0, name) } ?? "Created \(name)."))
        }
    }

    static func reason(_ failure: NewFile.Failure, _ name: String) -> String {
        switch failure {
        case .taken: "\(name) is already there. Nothing was changed."
        case .notAllowed: "macOS does not allow a new file in this folder."
        case .nameTooLong: "That name is too long."
        case .folderGone: "This folder or the template is no longer there."
        case .other(let reason): "\(name) was not made: \(reason)."
        }
    }

    // MARK: Actions

    /// Every action first makes sure the item is still there.
    private func act(on row: LauncherRow, _ work: @escaping @MainActor (LauncherModel) -> Void) {
        let (path, asked) = (row.path, session)
        quickly({ exists(path) }) { [weak self] isThere in
            // On a slow drive the answer can come after the panel was closed.
            guard let self, asked == self.session else { return }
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

    /// Closes the panel at once, unless it is kept open, and says what goes wrong in it.
    private func leave(_ row: LauncherRow, _ work: @escaping @MainActor (Outside) async throws -> Void) {
        act(on: row) { model in
            model.record(row, opened: true)
            if !model.isKept { model.close() }
            let (outside, closed) = (model.outside, model.session)
            Task {
                do {
                    try await work(outside)
                } catch {
                    if closed == model.session { model.reopen() }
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
        counting?.withLock { $0 = true }
        counting = nil
        if notice != new { notice = new }
        guard let new, new.action == nil, !new.lasts else { return }
        noticeTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    /// What Command-C copies, or Option-Command-C, which is the other one.
    func form(isOther: Bool) -> CopyForm { copiesFromProject() != isOther ? .fromProject : .plain }

    private func copy(_ form: CopyForm, _ row: LauncherRow) {
        let home = home
        act(on: row) { model in
            let value = switch form {
            case .plain: row.path
            case .quoted: PathForms.shellQuoted(row.path)
            case .fromProject: PathForms.copied(row.path, fromProject: true, home: home) { exists($0 + "/.git") }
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

    // MARK: Folder size

    private func countSize(_ row: LauncherRow) {
        act(on: row) { model in
            model.setNotice(Notice(text: "Counting \(row.name)\u{2026}", lasts: true))
            let stop = Flag()
            model.counting = stop
            let show: @Sendable (FolderSize.Total, Bool) -> Void = { [weak model] total, isDone in
                Task { @MainActor in
                    guard let model, model.counting === stop else { return }
                    if isDone { model.counting = nil }
                    model.notice = Notice(text: Self.words(total, row.name, isDone: isDone), lasts: true)
                }
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let isStopped: @Sendable () -> Bool = { stop.withLock { $0 } }
                if let total = FolderSize.count(row.path, progress: { show($0, false) }, isCancelled: isStopped) { show(total, true) }
            }
        }
    }

    private static func words(_ total: FolderSize.Total, _ name: String, isDone: Bool) -> String {
        let size = total.bytes.formatted(.byteCount(style: .file, spellsOutZero: false))
        let files = total.files == 1 ? "1 file" : "\(total.files.formatted()) files"
        if !isDone { return "\(name): \(size) so far, \(files)" }
        let unread = total.unread == 0 ? "" : total.unread == 1 ? ", 1 folder could not be read" : ", \(total.unread.formatted()) folders could not be read"
        return "\(name): \(size), \(files)\(unread)"
    }

    // MARK: Quick Look

    /// The item shown large over the panel.
    private(set) var large: String? {
        didSet { if large != oldValue { showLarge(large) } }
    }

    private func toggleLarge(_ row: LauncherRow) {
        if large != nil { large = nil } else { act(on: row) { $0.large = row.path } }
    }

    // MARK: The preview

    private func followHighlight() {
        if large != nil { large = selected?.path }
        if layout.isPreviewShown { preview.follow(selected) }
    }

    func togglePreview() {
        if preview.isFocused { stepOut() }
        layout.isPreviewShown.toggle()
        if layout.isPreviewShown { preview.follow(selected) } else { preview.clear() }
    }

    /// A folder is gone into; anything that can be read takes the keyboard.
    private func stepIn() {
        if let row = selected, row.kind == .item, row.isFolder { return enter(row) }
        if layout.isPreviewShown, preview.canStepIn, preview.row?.path == selected?.path { focusPreview() }
    }

    private func stepOut() {
        preview.isFocused = false
        focusField()
    }

    // MARK: The action list

    private func openMenu(for row: LauncherRow) {
        large = nil
        setNotice(nil)
        menu = ActionMenu(row: row, actions: ItemAction.available(
            for: row, commands: commands(), isPinned: usage.value.isPinned(row.path),
            canTrash: row.kind == .item && !ProtectedPlaces.mustStay(row.path, home: home)))
    }

    private func closeMenu() {
        if let menu, menu.isOpenWith { openMenu(for: menu.row) } else { menu = nil }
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
        menu = nil
        switch action {
        case .goIn: enter(row)
        case .open: openFile(row, with: nil)
        case .openInFinder, .showInFinder: showInFinder(row)
        case .run(let command): run(command, row)
        case .quickLook: toggleLarge(row)
        case .folderSize: countSize(row)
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

/// A yes or no that several threads share.
private final class Flag: Sendable {
    private let value = Mutex(false)
    func withLock<T: Sendable>(_ work: (inout sending Bool) -> sending T) -> T { value.withLock(work) }
}

/// Whether something is at a path, without following a link.
func exists(_ path: String) -> Bool {
    var info = stat()
    return lstat(path, &info) == 0
}

/// Whether there is something to go into. Apps and other packages are not.
func isFolder(_ path: String) -> Bool {
    var info = stat()
    return stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR && !IndexRules.isPackage((path as NSString).lastPathComponent)
}
