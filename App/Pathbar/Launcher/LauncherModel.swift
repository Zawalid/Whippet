import AppKit
import FileIndex
import Inside
import PathbarCore
import Synchronization

struct Notice: Equatable {
    enum Action { case fullDiskAccess, automation }
    var text: String
    /// Beside it, less strongly.
    var detail: String?
    var action: Action?
    /// Command-Z takes back what it tells of.
    var undoes = false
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
            /// One of several beside each other, with what is written below the picture.
            case tile(LauncherRow, index: Int, caption: String)
            case note(String)
            /// The three ways to look at what takes up space.
            case views
        }

        var id: String
        var content: Content
        var y: CGFloat
        var height: CGFloat
        var x: CGFloat = 0
        /// Nil is all of it.
        var width: CGFloat?

        var index: Int? {
            switch content {
            case .row(_, let index), .tile(_, let index, _): index
            case .header, .note, .views: nil
            }
        }
    }

    var nav: Navigator
    private(set) var rows: [LauncherRow] = []
    private(set) var lines: [Line] = []
    private(set) var height: CGFloat = 0
    /// What `lines` were made from.
    @ObservationIgnored private(set) var laidOut = LauncherList()
    /// Which line each row is.
    @ObservationIgnored private var places: [Int] = []
    /// How the pictures are placed. Nil while this is a list.
    private(set) var tile: PictureGrid.Tile?
    /// Changes when the same rows were placed otherwise.
    private(set) var arranged = 0
    /// Changes whenever the rows were placed, also when they are as many as before.
    private(set) var laid = 0
    @ObservationIgnored private(set) var hasTiles = false
    /// Whether the folder last read is best shown as pictures.
    @ObservationIgnored private var suited: (folder: String, value: Bool)?
    /// Where up and down lead across shorter rows.
    @ObservationIgnored var column: CGFloat?
    /// Marked with Shift and the arrows: from where to where, what was marked before, and what that left marked.
    @ObservationIgnored var run: (start: String, end: String, before: [LauncherRow], after: [LauncherRow])?
    // What was copied: see LauncherModel+Pasting.
    /// What kind of thing it is, told without reading it. Nil while the panel is closed.
    var copiedOffer: Pasted.Offer?
    /// How often the clipboard had changed when it was looked at.
    var copiedSeen: Int?
    /// What was last made into a file, and where. It is not offered there again.
    var copiedUsed: (count: Int, folder: String)?
    @ObservationIgnored var copiedWatch: Task<Void, Never>?

    /// Shown in place of the list and the preview when there are no rows.
    private(set) var empty: EmptyScreen?
    /// The highlighted one of its choices.
    private(set) var choiceIndex = 0
    /// What was searched for in place of what was typed: the same keys on another keyboard.
    private(set) var reading: String?
    var highlighted = 0
    /// Changes when the list is a new one, which is shown from its highlighted row.
    private(set) var revision = 0
    private(set) var notice: Notice?
    private(set) var menu: ActionMenu? { didSet { if menu == nil { stopWeighing() } } }
    /// Set to true to stop working out what the choices of the menu would weigh.
    @ObservationIgnored var weighing: Flag?
    /// One of the small menus of the top bar and the footer.
    var dropMenu: DropMenu?
    /// Chosen in the All types menu. Only for this showing.
    var kind: KindFilter?
    /// Only what files say is listed.
    var isInside = false
    /// What was found so far was asked for, before everything is read.
    @ObservationIgnored var showsSoFar = false
    /// What files are looked into for. Nil when they are not.
    @ObservationIgnored var finding: InsideQuery?
    @ObservationIgnored var beside = BesideNames()
    /// The list of only what files say is being made.
    @ObservationIgnored var isLookingInside = false
    /// Something changed meanwhile.
    @ObservationIgnored var looksInsideAgain = false
    /// Whether what opens files with this ending goes to a line.
    var endingsWithLines: [String: Bool] = [:]
    /// Looking inside files was left on when the panel closed, with this typed.
    @ObservationIgnored private var insideBefore: String?
    /// The folder is listed by the room things take, this way. Only for this showing.
    var space: SpaceView?
    /// The folder that was just gone into. If it is a project, its home is beside the list until the highlight moves.
    @ObservationIgnored var entered: String?
    /// The pointer went to another row. The home stays a moment, so that the pointer can cross the list to reach it.
    @ObservationIgnored private var leaving: Task<Void, Never>?
    /// Where the pointer was then. One that rests where the pane appears has not moved to it.
    @ObservationIgnored private var pointedAt = NSPoint.zero
    @ObservationIgnored let weighings: SpaceService
    /// What a project can run is listed in place of its files.
    var scripts: ScriptsView?
    /// All versions of a file are listed in place of the files.
    var history: HistoryView?
    /// Where copies of old versions go: outside of every project.
    @ObservationIgnored var versionsFolder = URL.temporaryDirectory.appending(path: "Pathbar versions").path(percentEncoded: false)
    /// Before one is run that may send something out or lose something.
    var asking: Asking?
    /// They are being looked for. Any other list that is asked for calls it off.
    @ObservationIgnored private(set) var asideAsked: Int?
    /// Set to true when nobody waits for them any more.
    @ObservationIgnored private var asideStop: Flag?
    /// For each folder one was in, whether there is something to run.
    var runnable: [String: Bool] = [:]
    @ObservationIgnored var runnableAsked: (folder: String, stopped: Flag)?
    /// Where the highlight was before them, for the next time the panel opens.
    @ObservationIgnored private var leftBefore: String?
    /// The person began to use the list, so it stays still until all is weighed.
    @ObservationIgnored var isSpaceUsed = false
    /// Which list by size is being made, and whether more was known since.
    @ObservationIgnored var spaceListing: Int?
    @ObservationIgnored var listsSpaceAgain = false
    /// The folder shown, highlighted when `highlighted` is `LauncherList.folderItself`.
    private(set) var this: LauncherRow?
    /// Clicking elsewhere and opening files leave the panel open. Only for this showing.
    private(set) var isKept = false
    /// Changes when the field should take focus; `selection` says with what selected, and nil means nothing.
    var focusToken = 0
    /// How often the field was typed in.
    private(set) var edits = 0
    var selection: NSRange?

    // The project in front: see LauncherModel+Front.
    /// Nil until it is known.
    var front: FrontFound?
    @ObservationIgnored var frontQuestion = FrontQuestion()
    /// Looks for them and answers with `frontFound`. False when there is nothing to look at.
    @ObservationIgnored var findFront: (_ asked: Int) -> Bool = { _ in false }
    /// Settings ask to open in the project in front straight away.
    @ObservationIgnored var opensInFront: () -> Bool = { false }

    // The shelf: see LauncherModel+Shelf.
    /// What is on it, as it is kept.
    var shelved: [Shelf.Item] = []
    /// What the disks said about it.
    var shelfStates: [String: Shelf.State] = [:]
    /// Those still to answer, and whether to ask again then.
    @ObservationIgnored var disksAsked: [String: Bool] = [:]
    var shelfPage: ShelfPage?
    /// Rows are being dragged, which the shelf's button shows itself for.
    var isDraggingRows = false
    /// Where that button starts, for its menu.
    var shelfButtonX: CGFloat = 14

    // Several files, renaming and moving: see LauncherModel+Files.
    /// Marked items, in the order they were marked. They stay while typing and walking to other folders.
    var marks: [LauncherRow] = [] {
        didSet {
            markedPaths = Set(marks.map(\.path))
            if space != nil { weighMarks() }
        }
    }
    /// What the marked ones take together, in a list by size.
    var markedSpace: MarkedSpace?
    private(set) var markedPaths: Set<String> = []
    /// Where a Shift-click starts from: the last row chosen by a click or a key. Pointing at a row does not count.
    @ObservationIgnored var anchor: String?
    var renaming: Renaming?
    @ObservationIgnored var newName = ""
    var choosing: Choosing?
    /// Several are being renamed, which takes the place of the list: see LauncherModel+Batch.
    var batch: Batch?
    /// Takes the keyboard out of whatever field has it.
    @ObservationIgnored var releaseField: () -> Void = {}
    /// Gives it back to the field of the batch that is to have it.
    @ObservationIgnored var grabBatchField: () -> Void = {}
    var work: Work?
    @ObservationIgnored var stopWork: (() -> Void)?
    /// Which one is under way.
    @ObservationIgnored var working: Flag?
    /// Something waits for the work to end, such as quitting.
    @ObservationIgnored var workEnded: (() -> Void)?
    /// The last rename or move, until the panel closes.
    @ObservationIgnored var undoable: Undo?
    @ObservationIgnored var asksToOpen = false
    @ObservationIgnored private(set) var isOpen = false
    /// What there was to say while the panel was closed.
    @ObservationIgnored var lateNotice: Notice?

    @ObservationIgnored var contents: (folder: String, value: FolderContents)?
    @ObservationIgnored private var generation = 0
    /// False while the shown rows belong to an earlier state. Keys that act on a row then wait in `waiting`.
    @ObservationIgnored private(set) var isSettled = true
    @ObservationIgnored var waiting: [@MainActor (LauncherModel) -> Void] = []
    /// One showing of the panel. What was asked for in an earlier one is no longer wanted.
    @ObservationIgnored private(set) var session = 0
    /// Until the first list is shown: where the highlight was when the panel closed.
    @ObservationIgnored var isReopening = false
    @ObservationIgnored var left: String?
    /// The names alone, without what files say.
    @ObservationIgnored private(set) var shown = LauncherList()
    /// The list was to be made again while a name was being written in it.
    @ObservationIgnored private(set) var isHeldBack = false
    /// A file renamed in a search stays in sight until the next key, though its new name may not fit what was typed.
    @ObservationIgnored var staysAsIs = false
    @ObservationIgnored var isAskingFinder = false
    /// Set when the panel was opened over Finder and Finder answered.
    @ObservationIgnored private var finder: FinderContext?
    /// The template picked after typing `new`, and the folder it is for.
    @ObservationIgnored private var template: (folder: String?, value: NewFile.Template?)?
    @ObservationIgnored private var goneFromRecent: Set<String> = []
    @ObservationIgnored private var arrived: [LauncherRow] = []
    @ObservationIgnored private(set) var hasFullDiskAccess = true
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
    @ObservationIgnored var keyboards: () -> [Keyboard] = { Keyboards.enabled() }
    /// Asked for right after the panel opens, so that neither opening nor a key press waits for it.
    @ObservationIgnored private var known: [Keyboard] = []
    /// Tells the search under way that it is no longer needed.
    @ObservationIgnored private var outdated = Flag()
    /// Puts the text that was copied in the field.
    @ObservationIgnored var pasteText: () -> Void = {}
    @ObservationIgnored var close: () -> Void = {}
    @ObservationIgnored var pickerDismissed: () -> Void = {}
    @ObservationIgnored var reopen: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}
    /// Shows an item large, or nothing.
    @ObservationIgnored var showLarge: (String?) -> Void = { _ in }
    @ObservationIgnored var focusField: () -> Void = {}
    @ObservationIgnored var focusPreview: () -> Void = {}
    /// The picker of macOS is up, which may take the keyboard. The panel stays for it to point at.
    @ObservationIgnored var isPicking = false
    /// What reaches outside this app. Replaced in checks.
    @ObservationIgnored var outside = Outside()

    @ObservationIgnored let layout: PanelLayout
    /// What is shown beside the list.
    let preview: PreviewModel
    let git: GitService
    let inside: InsideService
    let pictures = SmallPictures()

    init(home: String, search: SearchService, inside: InsideService, usage: UsageStore, templatesFolder: String, layout: PanelLayout, hasAccess: Bool) {
        (self.home, self.search, self.inside, self.usage, self.templatesFolder, self.layout) = (home, search, inside, usage, templatesFolder, layout)
        git = GitService(home: home)
        preview = PreviewModel(home: home, git: git)
        weighings = SpaceService(git: git)
        nav = Navigator(home: home)
        shelved = usage.value.shelf.items
        preview.downloaded = { [weak self] path in
            self?.pictures.changed([path])
            self?.laid += 1
        }
        preview.openHistory = { [weak self] row, hash in
            self?.whenSettled { model in if !model.isAside, model.choosing == nil { model.showHistory(of: row, at: hash) } }
        }
        preview.chooseLook = { [weak self] in self?.look($0) }
        preview.openFile = { [weak self] file in
            self?.whenSettled { model in if model.menu == nil, let row = model.selected, row.commit != nil { model.goInto(row, at: file) } }
        }
        preview.isOnKey = { [weak self] row in self?.historyTarget?.path == row.path }
        preview.height = { [layout] in layout.size.height - LauncherPanel.stripHeight }
        preview.openItem = { [weak self] in self?.open($0) }
        preview.pointerCame = { [weak self] in if let self, NSEvent.mouseLocation != pointedAt { leaving?.cancel() } }
        preview.sources = { [search, usage] in ProjectSources(index: search.index, rules: search.rules, runs: usage.value.runs) }
        git.changed = { [weak self] in self?.preview.marksChanged() }
        git.surveyed = { [weak self] in
            guard let self, self.isOpen, self.listsProjects else { return }
            // The list comes in two parts. Until the person moves, the first row is the chosen one.
            self.refresh(background: self.isSettled && (self.highlighted != 0 || self.renaming != nil || self.menu != nil))
        }
        weighings.changed = { [weak self] in self?.spaceChanged() }
        layout.resized = { [weak self] in self?.arrange() }
        use(hasAccess: hasAccess)
    }

    // MARK: Opening

    /// Opens where the person left off. `overFinder` starts in the folder Finder shows instead, and waits for it to say
    /// which; anything typed or pressed meanwhile is kept.
    /// Returns the number to give back with Finder's answer.
    @discardableResult
    func open(overFinder: Bool, in folder: String? = nil) -> Int {
        session += 1
        isOpen = true
        pictures.opened()
        forgetFiles()
        if overFinder { nav = Navigator(home: home) }
        if let folder { nav = Navigator(home: home, place: .folder(folder)) }
        if nav.text.isEmpty { isInside = false }
        endingsWithLines = [:]
        insideBefore = isInside ? nav.text : nil
        // The start screen lists the last thing used first, so there it begins at the top.
        left = folder != nil || nav.listed == nil && nav.text.isEmpty ? nil : leftBefore ?? selected?.id
        leftBefore = nil
        isReopening = true
        (contents, menu, dropMenu, finder, waiting) = (nil, nil, nil, nil, [])
        entered = nil
        // Before the list is made: one from an earlier showing must not be in it.
        front = nil
        setNotice(nil)
        large = nil
        use(hasAccess: checksAccess())
        git.forget()
        focusToken += 1
        // Typing replaces what was typed last time.
        selection = nav.text.isEmpty ? nil : everything
        isAskingFinder = overFinder
        if overFinder { clear() }
        watchClipboard()
        refresh()
        shelfChanged()
        findGone()
        findArrived()
        if let late = lateNotice { setNotice(late) }
        lateNotice = nil
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let new = self.keyboards()
            guard new != self.known else { return }
            self.known = new
            // Something typed at once was searched without them.
            if !self.nav.query.isEmpty { self.refresh(background: self.isSettled) }
        }
        lookFront(isForOpening: folder == nil, isOverFinder: overFinder)
        return session
    }

    /// Before anything is read, also while the panel is still being made.
    private func use(hasAccess: Bool) { (hasFullDiskAccess, preview.hasAccess, git.hasAccess) = (hasAccess, hasAccess, hasAccess) }

    /// The panel went away, so nothing still pending may act any more.
    func closed() {
        session += 1
        waiting = []
        (isAskingFinder, isPicking) = (false, false)
        isOpen = false
        forgetClipboard()
        forgetFiles()
        (menu, dropMenu, kind) = (nil, nil, nil)
        isDraggingRows = false
        // What is still on its way is not for the next showing.
        (front, frontQuestion) = (nil, FrontQuestion(asked: frontQuestion.asked + 1))
        large = nil
        isKept = false
        preview.clear()
        pictures.closed()
        git.stop()
        beside.outdated.withLock { $0 = true }
        beside.start?.cancel()
        (beside.isAwaited, beside.held) = (false, nil)
        (space, listsSpaceAgain) = (nil, false)
        weighings.forget()
        setNotice(nil)
    }

    /// A panel that opens again starts without marks, and where the person was, not where they were choosing a folder.
    private func forgetFiles() {
        if let was = choosing {
            (nav, contents) = (was.back, nil)
            was.history?.callOff()
            if let back = was.history?.back { (nav, isInside, leftBefore) = (back.nav, back.isInside, back.highlight) }
            if let back = was.shelf?.back { (nav, isInside, leftBefore) = (back.nav, back.isInside, back.highlight) }
            // The highlight is looked for again when it opens.
            rows = []
        }
        callOffAside()
        // The next time it is asked again.
        runnableAsked?.stopped.withLock { $0 = true }
        runnableAsked = nil
        if let back = dropScripts() ?? dropHistory() ?? dropShelf() {
            (nav, isInside, leftBefore) = (back.nav, back.isInside, back.highlight)
            rows = []
        }
        (marks, renaming, batch, choosing, undoable, asksToOpen) = ([], nil, nil, nil, nil, false)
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

    var builder: ListBuilder { ListBuilder(home: home, rules: search.rules) }

    /// The word `git`, on a Mac that has it.
    var listsProjects: Bool { nav.asksForGit && choosing == nil && kind == nil && git.reader != nil && !search.isErased && search.status != .failed }

    /// `background` keeps the highlight and never holds the main thread: nobody pressed anything.
    func refresh(background: Bool = false) {
        // The row being renamed must not move away.
        if background, renaming != nil { return isHeldBack = true }
        if background, staysAsIs { return }
        // What was thrown away here would come back for a moment. It is told when that is read again.
        if background, isSpaceBehind || asideAsked != nil { return }
        callOffAside()
        (isHeldBack, staysAsIs) = (false, false)
        generation += 1
        outdated.withLock { $0 = true }
        beside.held = nil
        if isAskingFinder {
            isSettled = false
            return
        }
        if isAside { return refreshAside(background: background) }
        if isInside, canFilter { return refreshInside(background: background) }
        lookBesideNames(background: background)
        if nav.listed == nil, nav.query.isEmpty, kind == nil {
            contents = nil
            if choosing == nil, showsReading, front?.projects.isEmpty != false, case .reading(let count) = search.status {
                var list = LauncherList()
                list.empty = builder.reading(count)
                return apply(ListJob.Outcome(list: list), keepsHighlight: background)
            }
            if choosing != nil {
                let places = usage.value.folders()
                return apply(ListJob.Outcome(list: builder.folders(places)), keepsHighlight: background)
            }
            let recent = usage.value.recent().filter { !goneFromRecent.contains($0.path) }
            return apply(ListJob.Outcome(list: builder.start(pinned: usage.value.pinned, recent: recent, arrived: arrived, front: front)), keepsHighlight: background)
        }
        let folder = nav.listed
        if contents?.folder != folder { contents = nil }
        if let folder, choosing == nil { askWhatRuns(in: folder) }
        outdated = Flag()
        var isReady: Bool { if case .ready = search.status { true } else { false } }
        if listsProjects, isReady { git.survey(search.index) }
        var space = spaceJob
        space?.isBackground = background
        let job = ListJob(
            nav: nav, builder: builder, index: search.index, usage: usage.value.signal(for: nav.query), commands: commands(),
            templatesFolder: templatesFolder, chosen: template.flatMap { $0.folder == folder ? $0.value : nil }, known: contents?.value,
            hasFullDiskAccess: hasFullDiskAccess, status: search.status, isErased: search.isErased,
            isNewest: isNewestFirst && choosing == nil, kind: choosing == nil ? kind : nil,
            projects: isReady ? git.projects : nil, listsProjects: listsProjects,
            putting: choosing.map { Putting(name: Self.name($0.rows), isCopy: $0.isCopy) }, space: space, keyboards: known, outdated: outdated)
        let current = generation
        if space != nil { spaceListing = current }
        if !background { isSettled = false }
        quickly(wait: background ? .seconds(0) : .milliseconds(40), { job.run() }) { [weak self] outcome in
            guard let self else { return }
            defer { self.spaceListed(current) }
            guard current == self.generation else { return }
            if let folder, let value = outcome.contents {
                if self.contents == nil { self.suited = (folder, PictureGrid.suits(value)) }
                self.contents = (folder, value)
            }
            guard outcome.list.rows.isEmpty, self.beside.isAwaited, self.beside.found?.hits.isEmpty != false else { return self.apply(outcome, keepsHighlight: background) }
            // Saying that there is nothing, only to list something a moment later, would be a flash.
            self.beside.held = outcome
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                if current == self.generation, let held = self.beside.held { self.apply(held, keepsHighlight: background) }
            }
        }
        // A folder that is slow to answer must not look like the one before it.
        if !isSettled, contents == nil, folder != nil, !background { clear() }
    }

    private func refreshAside(background: Bool) {
        beside.outdated.withLock { $0 = true }
        beside.start?.cancel()
        (beside.found, beside.isAwaited, contents, finding) = (nil, false, nil, nil)
        apply(ListJob.Outcome(list: shelfPage != nil ? shelfList : history == nil ? scriptList : versionList), keepsHighlight: background)
    }

    /// Keys that act on a row wait for what is listed in place of the files from now on. Returns the number of this question.
    func awaitAside(_ stopped: Flag) -> Int {
        callOffAside()
        asideStop = stopped
        generation += 1
        outdated.withLock { $0 = true }
        (isSettled, asideAsked) = (false, generation)
        return generation
    }

    /// They came, and the rest of the project is still read.
    func haveAside() { (asideAsked, asideStop) = (nil, nil) }

    /// Nothing comes in place of what is listed, which is brought up to date where it may move.
    func keepList() {
        haveAside()
        isSettled = true
        refresh(background: true)
    }

    private func callOffAside() {
        asideStop?.withLock { $0 = true }
        haveAside()
    }

    private func refreshInside(background: Bool) {
        beside.outdated.withLock { $0 = true }
        beside.start?.cancel()
        (beside.found, beside.isAwaited) = (nil, false)
        let new = Flag()
        outdated = new
        let isElsewhere = contents?.folder != nav.folder
        contents = nil
        finding = nil
        let (current, list) = (generation, insideList(outdated: new))
        if !background { isSettled = false }
        // Files are read for it, which can take longer than a key press may. What is listed stays until then.
        (isLookingInside, looksInsideAgain) = (true, false)
        quickly(wait: .seconds(0), { list() }) { [weak self] list in
            self?.isLookingInside = false
            guard let self, current == self.generation else { return }
            self.apply(ListJob.Outcome(list: list), keepsHighlight: background)
            if self.looksInsideAgain { self.insideChanged() }
        }
        if !isSettled, isElsewhere, !background, rows.contains(where: { $0.hit == nil }) { clear() }
    }

    /// The list is another one, shown from its start.
    func listed(anew: Bool) {
        (left, isReopening) = (nil, false)
        setNotice(nil)
        refresh()
    }

    /// Files that say it were found, below the names that are already there or in place of saying that there are none.
    func showBesideNames() {
        if let held = beside.held {
            beside.held = nil
            return apply(held, keepsHighlight: false)
        }
        guard isSettled, renaming == nil, !staysAsIs else { return }
        let list = builder.with(beside.found, after: shown, keeping: selected?.hit?.path)
        guard list.rows != rows else { return }
        let (old, index) = (selected?.id, highlighted)
        rows = list.rows
        show(rows.isEmpty ? shown.empty : nil)
        lay(out: list)
        highlighted = place(of: old, or: index)
        followHighlight()
    }

    /// The list is one of its own now, not the one that was left.
    func forgetStart() {
        (contents, left, isReopening, isInside, showsSoFar, insideBefore, selection) = (nil, nil, false, false, false, nil, nil)
    }

    private func clear() {
        (rows, empty, reading, highlighted, this) = ([], nil, nil, 0, nil)
        lay(out: LauncherList())
    }

    private func apply(_ outcome: ListJob.Outcome, keepsHighlight: Bool) {
        // Where nothing was, nothing was chosen: what comes there is highlighted as in a new list.
        // A list by size moves until it is used, and its first row stays the chosen one.
        let isMoving = keepsHighlight && !isSpaceUsed && outcome.list.view != nil && outcome.list.view == laidOut.view && outcome.list.this?.path == laidOut.this?.path
        let old = isMoving ? nil : keepsHighlight ? empty == nil ? selected?.id : nil : left
        (isReopening, left) = (false, nil)
        beside.held = nil
        layout.isGrid = wantsGrid
        shown = outcome.list
        let list = isInside ? shown : builder.with(beside.found, after: shown, keeping: keepsHighlight ? selected?.hit?.path : nil)
        (rows, this) = (list.rows, list.this)
        reading = outcome.reading
        show(rows.isEmpty ? list.empty.map(offeringCopied) : nil)
        lay(out: list)
        // When the highlighted item is gone, the next one takes its place.
        highlighted = place(of: old, or: old == nil ? list.initial : highlighted)
        if !isMoving, !keepsHighlight || old == nil {
            revision += 1
            anchor = selected?.id
        }
        isSettled = true
        followHighlight()
        git.look(at: rows, in: nav.listed)
        // In the order the keys were pressed. One of them may start another list, and the rest wait for that.
        while isSettled, !waiting.isEmpty { waiting.removeFirst()(self) }
    }

    /// The highlight stays on a choice that is still offered.
    func show(_ new: EmptyScreen?) {
        guard new != empty else { return }
        let chosen = choice?.action
        empty = new
        choiceIndex = new?.choices.firstIndex { $0.action == chosen } ?? 0
    }

    /// The only things found are gone. The index hears of it a moment later, or never, outside of what it covers.
    func showNothingLeft() {
        var miss = Miss(query: nav.query)
        miss.putting = choosing.map { Putting(name: Self.name($0.rows), isCopy: $0.isCopy) }
        show(builder.nothingFound(miss))
    }

    private func lay(out list: LauncherList) {
        (laidOut, lines, places, column) = (list, [], [], nil)
        laid += 1
        tile = layout.isGrid ? PictureGrid.tile(size: layout.pictureSize, across: gridWidth, isBeside: layout.isPreviewShown, showsLines: isInside) : nil
        var y: CGFloat = 0
        if list.view != nil { (lines, y) = ([Line(id: "views", content: .views, y: 0, height: Theme.viewsHeight)], Theme.viewsHeight) }
        func add(_ id: String, _ content: Line.Content, _ height: CGFloat) {
            lines.append(Line(id: id, content: content, y: y, height: height))
            y += height
        }
        // Commands, new files and the way to all of what files say are lines to read, also among pictures.
        let isTiled = list.sections.map { section in tile != nil && section.rows.allSatisfy { $0.kind == .item || isInside && $0.hit != nil } }
        hasTiles = isTiled.contains(true)
        let captions = tile?.isBare == false ? PictureGrid.captions(zip(list.sections, isTiled).map { $1 ? $0.rows.map(\.name) : [] }) : []
        for (number, section) in list.sections.enumerated() {
            if !section.title.isEmpty { add("header:" + section.title, .header(section.title, count: section.count), Theme.sectionHeight) }
            guard let tile, isTiled[number] else {
                for row in section.rows {
                    places.append(lines.count)
                    add(row.id, .row(row, index: places.count - 1), row.isTall ? Theme.insideHeight : Theme.rowHeight)
                }
                continue
            }
            for (index, row) in section.rows.enumerated() {
                let place = index % tile.columns
                places.append(lines.count)
                let content = Line.Content.tile(row, index: places.count - 1, caption: captions.isEmpty ? row.name : captions[number][index])
                lines.append(Line(id: row.id, content: content, y: y, height: tile.height, x: CGFloat(place) * (tile.width + PictureGrid.gap), width: tile.width))
                if place == tile.columns - 1 || index == section.rows.count - 1 { y += tile.height + PictureGrid.gap }
            }
            y += 2
        }
        if !list.rows.isEmpty || list.view != nil || list.empty == nil, let note = list.note { add("note", .note(note), Theme.sectionHeight) }
        height = y
    }

    func suits(_ folder: String) -> Bool { suited.map { $0.folder == folder && $0.value } ?? false }

    /// The same rows in other places, where the width, the size or the way they are shown is another.
    func arrange(always: Bool = false) {
        guard always || tile.map({ $0 != PictureGrid.tile(size: layout.pictureSize, across: gridWidth, isBeside: layout.isPreviewShown, showsLines: isInside) }) == true else { return }
        lay(out: laidOut)
        arranged += 1
    }

    /// These were just made, renamed, moved or thrown away here.
    func filesChanged(_ paths: [String]) {
        search.changed(paths)
        pictures.changed(paths)
        weighings.filesChanged(paths)
        git.forget()
        if isOpen { git.look(at: rows, in: nav.listed) }
        if !shelved.isEmpty || !usage.value.shelf.isEmpty { shelfChanged() }
    }

    /// Changes the list shown without making it anew.
    func change(_ work: (inout LauncherList) -> Void) {
        // An answer from before this would bring the old names back.
        if isSettled {
            generation += 1
            outdated.withLock { $0 = true }
        }
        beside.outdated.withLock { $0 = true }
        beside.isAwaited = false
        let old = selected?.id
        let index = highlighted
        work(&shown)
        var list = shown
        if !isInside, let found = beside.found {
            // They are among what files say too.
            beside.found?.hits = found.hits.compactMap { hit in
                var one = LauncherList()
                one.sections = builder.with(InsideFound(hits: [hit]), after: LauncherList()).sections
                work(&one)
                return one.rows.first?.hit
            }
            list = builder.with(beside.found, after: shown, keeping: selected?.hit?.path)
        }
        guard list.rows != rows else { return }
        rows = list.rows
        if !rows.isEmpty { empty = nil }
        lay(out: list)
        highlighted = place(of: old, or: index)
        followHighlight()
        git.look(at: rows, in: nav.listed)
    }

    /// Where an item is in the list now, or else the nearest there is to a number.
    private func place(of id: String?, or index: Int) -> Int {
        if let id {
            if id == this?.id { return LauncherList.folderItself }
            if let row = rows.firstIndex(where: { $0.id == id }) { return row }
        }
        // Nothing is chosen until the person does.
        if index == LauncherList.folderItself, scripts?.words != nil { return index }
        if this != nil, rows.isEmpty || index == LauncherList.folderItself { return LauncherList.folderItself }
        return max(min(index, rows.count - 1), 0)
    }

    var selected: LauncherRow? { isOnFolder ? this : rows.indices.contains(highlighted) ? rows[highlighted] : nil }
    var isOnFolder: Bool { highlighted == LauncherList.folderItself }

    /// The highlighted item, for actions that need one on the disk.
    var item: LauncherRow? { selected.flatMap { $0.exists ? $0 : nil } }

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

    func line(of row: Int) -> Line? { places.indices.contains(row) ? lines[places[row]] : nil }

    /// The row at a place in the list.
    func row(at point: CGPoint) -> Int? {
        lines(from: point.y, to: point.y + 0.1).first { line in line.width.map { point.x >= line.x && point.x < line.x + $0 } ?? true }?.index
    }

    /// The index changed while the panel is open. Only a search shows it, and how far the first reading is.
    func indexChanged() {
        let showedReading = empty == builder.reading(0) || empty?.isCount == true
        checkShelf()
        if isOpen, !nav.query.isEmpty || kind != nil || showsReading || showedReading, isSettled { refresh(background: true) }
    }

    /// Reading everything again later on must not hide what was opened before.
    private var showsReading: Bool { search.isFirstReading && usage.value.recent().isEmpty }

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
    var showsOrder: Bool { orderedFolder != nil && choosing == nil && !isAside }
    var isNewestFirst: Bool { orderedFolder.map(isNewest) ?? false }

    func toggleNewest() {
        guard let folder = orderedFolder else { return }
        if space != nil { return order(newest: true) }
        setNewest(!isNewestFirst, folder)
        setNotice(nil)
        left = nil
        refresh()
    }

    func order(newest: Bool) {
        if space != nil {
            if let folder = orderedFolder, newest != isNewestFirst { setNewest(newest, folder) }
            show(space: nil)
        } else if newest != isNewestFirst {
            toggleNewest()
        }
    }

    // MARK: One kind only

    func show(only new: KindFilter?) {
        guard new != kind else { return }
        kind = new
        (left, isReopening) = (nil, false)
        setNotice(nil)
        refresh()
    }

    /// Whether the menu has any use here: not among folders to move to, nor in a path being written.
    var canFilter: Bool { choosing == nil && !nav.isPath && !isAside }

    // MARK: Typing and moving

    /// Returns the text the field should hold, which is not always what was typed.
    func edited(_ new: String) -> String {
        edits += 1
        guard new != fieldText else { return new }
        setNotice(nil)
        waiting = []
        entered = nil
        (menu, dropMenu, left, isReopening) = (nil, nil, nil, false)
        (asksToOpen, asking) = (false, nil)
        if scripts != nil { return editedScripts(new) }
        if shelfPage != nil { return editedShelf(new) }
        if history != nil { return editedHistory(new) }
        // Something new typed over what was there is a new search, for names first.
        if let insideBefore, !new.hasPrefix(insideBefore), !insideBefore.hasPrefix(new) || new.count < 2 { (isInside, showsSoFar) = (false, false) }
        insideBefore = nil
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
        dropScripts()
        dropHistory()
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
    var words: String {
        if let scripts { return scripts.words == nil ? scripts.text.trimmingCharacters(in: .whitespaces) : "" }
        if let shelfPage { return shelfPage.text.trimmingCharacters(in: .whitespaces) }
        if let history { return history.text.trimmingCharacters(in: .whitespaces) }
        if let reading { return TypedSearch(reading).words }
        return typed.flatMap { $0.filter == nil ? nil : $0.words } ?? nav.query
    }

    private var everything: NSRange { NSRange(location: 0, length: (nav.text as NSString).length) }

    func whenSettled(_ action: @escaping @MainActor (LauncherModel) -> Void) {
        if isSettled { action(self) } else { waiting.append(action) }
    }

    func enter(_ row: LauncherRow) {
        dropShelf()
        entered = row.path
        record(row, opened: false)
        nav.goIn(row.path)
        contents = nil
        // The order stays, but what is in a build folder is no build folder.
        if space != nil { (space, isSpaceUsed) = (.here, false) }
        setNotice(nil)
        refresh()
    }

    private func enterHighlighted() {
        if let row = selected, row.kind == .item, row.isFolder { enter(row) }
    }

    private func goUp() {
        if shelfPage != nil { return leaveShelf() }
        if scripts != nil { return leaveScripts() }
        if history != nil { return stepBack() }
        if isAskingFinder { return whenSettled { $0.goUp() } }
        guard nav.goUp() else { return }
        entered = nil
        (waiting, left, isReopening, isSpaceUsed) = ([], nil, false, false)
        setNotice(nil)
        refresh()
    }

    func highlight(_ index: Int, isPointer: Bool = false) {
        guard menu == nil, dropMenu == nil, asking == nil, rows.indices.contains(index) || index == LauncherList.folderItself && this != nil else { return }
        if !isPointer { anchor = rows.indices.contains(index) ? rows[index].id : nil }
        guard index != highlighted else { return }
        leaving?.cancel()
        if !isPointer { entered = nil }
        if entered != nil {
            pointedAt = NSEvent.mouseLocation
            leaving = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self else { return }
                entered = nil
                followHighlight()
            }
        }
        (highlighted, isSpaceUsed) = (index, true)
        if isPointer { column = nil }
        followHighlight()
    }

    // MARK: Keys

    /// False when the key belongs to the text field.
    func handle(_ key: LauncherKey) -> Bool {
        (isSpaceUsed, isPicking) = (true, false)
        // Typing goes along to where the panel opens; any other key is for what is listed now.
        switch key {
        case .text: break
        case .erase where !nav.text.isEmpty: break
        default: frontQuestion.isTouched = true
        }
        if renaming != nil { return handleRenaming(key) }
        if let menu {
            handleInMenu(key, menu.rows)
            return true
        }
        if key == .front, batch == nil, asking == nil {
            goToFront()
            return true
        }
        if key == .shelfPage, batch == nil, asking == nil, choosing == nil {
            toggleShelf()
            return true
        }
        if dropMenu != nil, handleInDropMenu(key) { return true }
        if batch != nil { return handleBatch(key) }
        if choosing != nil, let isUsed = handleChoosing(key) { return isUsed }
        if asking != nil { return handleAsking(key) }
        if preview.isFocused, preview.isProject, let isUsed = handleOverview(key) { return isUsed }
        if key == .shelve, isAside, shelfPage == nil {
            setNotice(Notice(text: "Only files and folders go on the shelf."))
            return true
        }
        if scripts != nil, let isUsed = handleScripts(key) { return isUsed }
        if history != nil, let isUsed = handleHistory(key) { return isUsed }
        if shelfPage != nil, let isUsed = handleShelf(key) { return isUsed }
        // What is pressed while something else is about to be listed is for that.
        if asideAsked != nil {
            switch key {
            case .actions, .changes, .finder, .moveTo, .copyPath, .copyItem, .quickLook, .rename, .stepIn, .enter, .run:
                whenSettled { _ = $0.handle(key) }
                return true
            default: break
            }
        }
        let isConfirmed = asksToOpen
        asksToOpen = false
        switch key {
        case .close:
            if large != nil { large = nil } else if !marks.isEmpty { clearMarks() } else if kind != nil, canFilter { show(only: nil) } else { close() }
        case .run: whenSettled { $0.run(isConfirmed: isConfirmed) }
        case .finder:
            whenSettled { model in
                // A folder that cannot be read has no item to stand for it, only this.
                if model.targets.isEmpty, let index = model.empty?.choices.firstIndex(where: { if case .openInFinder = $0.action { true } else { false } }) {
                    return model.choose(at: index)
                }
                model.showInFinder(model.targets)
            }
        case .mark(let step, let isHeld):
            entered = nil
            whenSettled { $0.goesFourWays ? $0.markRun(down: step > 0) : $0.mark(step, isHeld: isHeld) }
        case .side(let step): whenSettled { $0.goSideways(step) }
        case .reorder, .third: break
        case .backTab: return offersOverviewKeys && preview.takeKeys()
        case .markSide(let step): whenSettled { $0.markRun(to: $0.highlighted + step) }
        case .showAs(let isGrid): show(asPictures: isGrid)
        case .resize(let larger): resizePictures(larger: larger)
        case .rename: whenSettled { $0.startRenaming($0.targets) }
        case .moveTo: whenSettled { $0.startChoosing($0.targets, isCopy: false) }
        case .undo: return undo()
        case .enter:
            if offersOverviewKeys, selected.map({ $0.kind != .item || !$0.isFolder }) == true, preview.takeKeys() { break }
            whenSettled { $0.enterHighlighted() }
        case .overview: showOverviewOfTarget()
        case .front: break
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
        case .actions: whenSettled { model in if !model.targets.isEmpty { model.openMenu(for: model.targets) } }
        case .settings: openSettings()
        case .keepOpen: toggleKept()
        case .newest: toggleNewest()
        case .pasteAsFile: whenSettled { $0.pasteAsFile() }
        case .largest: showLargest()
        case .scripts: toggleScripts()
        case .history: toggleHistory()
        case .quickLook: whenSettled { model in model.item.map(model.toggleLarge) }
        case .preview: togglePreview()
        case .changes: return preview.finds != nil ? preview.step(1) : preview.toggleChanges()
        case .previousFind: return preview.step(-1)
        case .inside: toggleInside()
        case .stepIn: whenSettled { $0.stepIn() }
        case .stepOut: stepOut()
        case .scroll(let step): return scroll { $0.scroll(by: CGFloat(step) * 40) }
        case .page(let step): return scroll { $0.page(step) }
        case .copyPath(let isOther): whenSettled { $0.copy($0.form(isOther: isOther), $0.targets) }
        case .copyItem: whenSettled { $0.copyItem($0.targets) }
        case .share: whenSettled { $0.startSharing() }
        case .shelve: whenSettled { $0.toggleShelved() }
        case .shelfPage: break
        case .paste:
            // A picture cannot go into the field, so it becomes a file.
            lookAtClipboard()
            if choosing == nil, let offer = copiedOffer, offer.kind == .picture, !offer.hasWords {
                whenSettled { $0.pasteAsFile() }
                return true
            }
            // Files go into an empty folder. Anything else is text for the field.
            guard nav.text.isEmpty, choosing == nil, !isSettled || empty?.takesFiles == true, outside.clipboard.files() > 0 else { return false }
            // Finder may still have to say which folder this is.
            whenSettled { if $0.nav.text.isEmpty, $0.empty?.takesFiles == true { $0.pasteFiles() } else { $0.pasteText() } }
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

    func move(_ step: Int) {
        setNotice(nil)
        if choice != nil, let count = empty?.choices.count {
            let next = choiceIndex + step
            choiceIndex = abs(step) == 1 ? (next + count) % count : min(max(next, 0), count - 1)
            return
        }
        guard !rows.isEmpty else { return }
        if goesFourWays { return goUpOrDown(step) }
        // One step goes around, by way of the folder itself; a page stops at the end.
        let next = highlighted + step
        guard abs(step) == 1 else { return highlight(min(max(next, 0), rows.count - 1)) }
        let first = this == nil ? 0 : LauncherList.folderItself
        highlight(next < first ? rows.count - 1 : next >= rows.count ? first : next)
    }

    /// While the action list is open every key is for it, and acts on the item it was opened for.
    private func handleInMenu(_ key: LauncherKey, _ rows: [LauncherRow]) {
        if let row = rows.first, row.script != nil, handleInScriptMenu(key, row) { return }
        if history != nil, handleInHistoryMenu(key, rows) { return }
        switch key {
        case .close, .actions: closeMenu()
        case .run: if let entry = menu?.selected { choose(entry) }
        case .erase: if menu?.erase() == false { closeMenu() } else { weigh() }
        case .move(let step): menu?.move(step)
        case .reorder(let step): menu?.reorder(step)
        // Into a page, and back out of it.
        case .side(let step): if step < 0 { _ = menu?.back() } else if let entry = menu?.selected, entry.page != nil { choose(entry) }
        case .text(let text):
            menu?.type(text)
            weigh()
            learnPlaces()
        case .preview: togglePreview()
        case .pasteAsFile: if let row = rows.first, let kind = copiedOffer?.kind, menu?.offers(.paste(kind)) == true { perform(.paste(kind), [row]) }
        case .enter, .up, .editPath, .selectAll, .stepIn, .stepOut, .scroll, .page, .mark, .undo, .paste, .changes, .previousFind, .inside, .markSide, .showAs, .resize, .backTab, .third, .other: break
        case .settings: openSettings()
        case .front: goToFront()
        case .keepOpen: toggleKept()
        case .newest: toggleNewest()
        case .largest: if rows.count == 1, rows[0].isFolder { perform(.space, rows) }
        case .scripts: if menu?.offers(.scripts) == true { perform(.scripts, rows) }
        case .overview: if menu?.offers(.overview) == true { perform(.overview, rows) }
        case .history: if menu?.offers(.history) == true { perform(.history, rows) }
        case .finder: perform(.showInFinder, rows)
        case .quickLook: if rows.count == 1, rows[0].isItem, !rows[0].isFolder { perform(.quickLook, rows) }
        case .copyPath(let isOther): perform(.copyPath(form(isOther: isOther)), rows)
        case .copyItem: perform(.copyItem(isFolder: false), rows)
        case .rename: perform(.rename, rows)
        case .moveTo: perform(.moveTo, rows)
        // To the page of the menu that is open, so that Escape comes back.
        case .share: if menu?.offers(.share) == true { showPlaces(rows) }
        case .shelve:
            if let off = menu?.shown.compactMap(\.action).first(where: { if case .takeOff = $0 { true } else { false } }) { perform(off, rows) }
            else if menu?.offers(.shelve(true)) == true { perform(.shelve(true), rows) }
            else if menu?.offers(.shelve(false)) == true { perform(.shelve(false), rows) }
        case .shelfPage:
            menu = nil
            toggleShelf()
        }
    }

    private func run(isConfirmed: Bool) {
        if choice != nil { return choose(at: choiceIndex) }
        if marks.count > 1 { return openAll(marks, isConfirmed: isConfirmed) }
        if let row = marks.first ?? selected { run(row) }
    }

    private func run(_ row: LauncherRow) {
        switch row.kind {
        case .thisFolder: showInFinder([row])
        case .command(let command): run(command, row)
        case .newKind(let template, let name): write(name, template)
        case .create(let template): create(row, template)
        case .item: row.isFolder ? enter(row) : openFile(row, with: nil)
        case .inside: openInside(row)
        case .allInside: toggleInside()
        case .script: run(script: row)
        case .lost(let why): setNotice(Notice(text: "\(row.name): \(why.prefix(1).lowercased() + why.dropFirst()). \u{2318}B takes it off the shelf."))
        case .version: open(version: row)
        case .commit: goInto(row)
        case .words: break
        }
    }

    func click(_ index: Int, flags: NSEvent.ModifierFlags = []) {
        // A click beside the action list only closes it, and one beside a name being written leaves that as it was.
        if menu != nil || dropMenu != nil || asking != nil { return closeMenus() }
        if renaming != nil { return cancelRenaming() }
        guard isSettled, rows.indices.contains(index) else { return }
        frontQuestion.isTouched = true
        entered = nil
        if preview.isFocused { stepOut() }
        if scripts != nil { return clickScript(index) }
        if history != nil {
            highlight(index)
            // Going into a commit changes nothing, so a click does it. Opening an old version takes a second thought.
            if rows[index].commit != nil { goInto(rows[index]) }
            return
        }
        (asksToOpen, isSpaceUsed) = (false, true)
        if choosing == nil, flags.contains(.command) || flags.contains(.shift) { return markClicked(index, through: flags.contains(.shift)) }
        (highlighted, anchor, column) = (index, rows[index].id, nil)
        followHighlight()
        let row = rows[index]
        // A click must not move files at once.
        if choosing != nil { enter(row) } else { run(row) }
    }

    // MARK: Nothing to list

    /// What Return does on an empty screen. Marked files come first, unless they are being moved.
    var choice: EmptyScreen.Choice? {
        guard let empty, empty.choices.indices.contains(choiceIndex), marks.isEmpty || choosing != nil else { return nil }
        return empty.choices[choiceIndex]
    }

    func highlightChoice(_ index: Int) {
        if menu == nil, dropMenu == nil, asking == nil, choice != nil, empty?.choices.indices.contains(index) == true { choiceIndex = index }
    }

    func choose(at index: Int) {
        guard isSettled, let empty, empty.choices.indices.contains(index) else { return }
        frontQuestion.isTouched = true
        choiceIndex = index
        asksToOpen = false
        switch empty.choices[index].action {
        case .searchInFinder(let words):
            if !isKept { close() }
            outside.searchInFinder(words)
        case .type(let text): type(text)
        case .showAllTypes: show(only: nil)
        // The space lets the name follow.
        case .newFile: type(NewFile.word + " ")
        case .paste:
            // Others were copied since: say how many first.
            offerAgain()
            if self.empty == empty { pasteFiles() }
        case .pasteAsFile:
            offerAgain()
            if self.empty == empty { pasteAsFile() }
        case .openInFinder(let folder): showInFinder([LauncherRow(kind: .thisFolder, path: folder, name: builder.title(folder), isFolder: true)])
        case .putHere: choose()
        case .goUp: goUp()
        case .goTo(let folder): go { $0.goIn(folder) }
        case .searchEverywhere: go { [home] in $0 = Navigator(home: home) }
        case .systemSettings: outside.openAccessSettings()
        case .settings: openSettings()
        case .toggleInside: toggleInside()
        case .showSoFar: showSoFar()
        case .openInWarp(let folder): run(CommandList.warp, LauncherRow(kind: .thisFolder, path: folder, name: builder.title(folder), isFolder: true))
        }
    }

    private func type(_ text: String) {
        if scripts != nil { scripts?.text = text } else if history != nil { history?.text = text } else { _ = nav.edit(text) }
        focusToken += 1
        selection = nil
        setNotice(nil)
        refresh()
    }

    private func go(_ change: (inout Navigator) -> Void) {
        change(&nav)
        (contents, left, isReopening) = (nil, nil, false)
        setNotice(nil)
        refresh()
    }

    func pasteFiles() {
        guard let this, empty?.takesFiles == true else { return }
        if work != nil { return setNotice(Notice(text: "The last one is not finished yet.")) }
        let paths = outside.clipboard.paths()
        guard !paths.isEmpty else { return setNotice(Notice(text: "The copied files could not be read.")) }
        transfer(paths.map { LauncherRow(path: $0, name: ($0 as NSString).lastPathComponent, isFolder: false) }, into: this, isCopy: true)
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
            if failure == nil { self?.filesChanged([path]) }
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
    func act(on row: LauncherRow, _ work: @escaping @MainActor (LauncherModel) -> Void) {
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

    func record(_ row: LauncherRow, opened: Bool) {
        usage.value.record(row.path, isFolder: row.isFolder, opened: opened, typed: row.hit == nil ? nav.query : "")
        goneFromRecent.remove(row.path)
    }

    /// Closes the panel at once, unless it is kept open, and says what goes wrong in it.
    func leave(_ rows: [LauncherRow], _ work: @escaping @MainActor (Outside) async throws -> Void) {
        act(onAll: rows) { model in
            for row in rows { model.record(row, opened: true) }
            model.leave(work)
        }
    }

    func leave(_ work: @escaping @MainActor (Outside) async throws -> Void) {
        if !isKept { close() }
        let (outside, closed) = (outside, session)
        Task {
            do {
                try await work(outside)
            } catch {
                if closed == session { reopen() }
                report(error)
            }
        }
    }

    func openFile(_ row: LauncherRow, with app: URL?) {
        leave([row]) { try await $0.open(row.path, app) }
    }

    private func run(_ command: Command, _ row: LauncherRow) {
        leave([row]) { try await $0.run(command, row.path, row.isFolder) }
    }

    private func run(_ command: Command, _ rows: [LauncherRow]) {
        guard rows.count > 1, case .app(let id) = command.target else { return run(command, rows[0]) }
        leave(rows) { try await $0.openAll(rows.map(\.path), id) }
    }

    /// Over Finder the same window is used; from anywhere else Finder opens one.
    func showInFinder(_ rows: [LauncherRow]) {
        guard let row = rows.first else { return }
        if rows.count > 1 { return leave(rows) { $0.showAll(rows.map(\.path)) } }
        let context = finder
        leave([row]) { try await $0.showInFinder(row.path, row.isFolder, context) }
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

    func path(_ row: LauncherRow, _ form: CopyForm) -> String {
        switch form {
        case .plain: row.path
        case .quoted: PathForms.shellQuoted(row.path)
        case .fromProject: PathForms.copied(row.path, fromProject: true, home: home) { exists($0 + "/.git") }
        }
    }

    private func copy(_ form: CopyForm, _ rows: [LauncherRow]) {
        guard let row = rows.first else { return }
        if rows.count > 1 { return copyPaths(form, rows) }
        act(on: row) { model in
            let value = model.path(row, form)
            model.record(row, opened: true)
            model.outside.copy(.text(value))
            model.setNotice(Notice(text: "Copied \(PathForms.display(value, home: model.home))"))
        }
    }

    private func copyItem(_ rows: [LauncherRow]) {
        guard let row = rows.first else { return }
        if rows.count > 1 { return copyItems(rows) }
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
    var large: String? {
        didSet { if large != oldValue { showLarge(large) } }
    }

    private func toggleLarge(_ row: LauncherRow) {
        if large != nil { large = nil } else { act(on: row) { $0.enlarge(row) } }
    }

    /// Quick Look reads the file, which would download one that is only in the cloud.
    private func enlarge(_ row: LauncherRow) {
        let (path, asked) = (row.path, session)
        quickly({ ItemFacts.read(path)?.isCloudOnly == true }) { [weak self] isCloudOnly in
            guard let self, asked == self.session, self.selected?.path == path else { return }
            self.large = isCloudOnly ? nil : path
            if isCloudOnly { self.setNotice(Notice(text: "\(row.name) is only in the cloud. Download it from the preview first.")) }
        }
    }

    // MARK: The preview

    func followHighlight() {
        if scripts != nil {
            if layout.isPreviewShown { preview.show(empty == nil ? scriptSheet : nil) }
            return
        }
        if history != nil {
            if layout.isPreviewShown { if empty == nil, let sheet = commitSheet { preview.show(sheet) } else { preview.show(empty == nil ? versionQuestion : nil) } }
            return
        }
        if let selected { lookForEditor(of: selected) }
        if large != nil, large != selected?.path { if let selected, selected.exists { enlarge(selected) } else { large = nil } }
        let arriving = empty == nil && entered != nil && entered == nav.listed && nav.query.isEmpty && kind == nil && space == nil ? this : nil
        if layout.isPreviewShown { preview.follow(empty == nil ? selected : nil, among: marks.contains { $0.space != nil } ? current(marks) : marks, finding: selected?.hit == nil ? nil : finding, space: spaceQuestion, arriving: arriving) }
    }

    func togglePreview() {
        if preview.isFocused { stepOut() }
        layout.isPreviewShown.toggle()
        if layout.isPreviewShown { followHighlight() } else { preview.clear() }
    }

    /// A folder is gone into; anything that can be read takes the keyboard.
    private func stepIn() {
        if history != nil {
            if let selected, selected.commit != nil { goInto(selected) } else if layout.isPreviewShown, preview.canStepIn { focusPreview() }
            return
        }
        if let row = selected, row.kind == .item, row.isFolder { return enter(row) }
        if offersOverviewKeys, preview.takeKeys() { return }
        if layout.isPreviewShown, preview.canStepIn, preview.row?.path == selected?.path { focusPreview() }
    }

    func stepOut() {
        preview.isFocused = false
        focusField()
    }

    // MARK: The action list

    func openMenu(for rows: [LauncherRow]) {
        if preview.isFocused { stepOut() }
        dropMenu = nil
        large = nil
        setNotice(nil)
        stopWeighing()
        let canChange = rows.allSatisfy { !ProtectedPlaces.mustStay($0.path, home: home) }
        if rows.count > 1 {
            let shelved = shelfPage == nil && rows.allSatisfy(Self.canShelve) ? usage.value.shelf.holds(rows.map(\.path)) : nil
            menu = ActionMenu(rows: rows, actions: offeringShelf(offeringFront(ItemAction.available(forSeveral: rows, commands: commands(), canChange: canChange, shelved: shelved)), for: rows))
            return
        }
        let (row, home, asked, number) = (rows[0], home, session, generation)
        guard row.exists, !row.isCommand, hasFullDiskAccess || !ProtectedPlaces.asksPermission(row.path, home: home) else { return openMenu(for: row, isProject: false) }
        let mayRun = mayRun(row), top = projectTop(of: row.path, isFolder: row.isFolder)
        quickly({ (mayRun(), top() != nil) }) { [weak self] isProject, hasOverview in
            // Something else was typed or chosen while a slow disk was asked.
            guard let self, asked == self.session, number == self.generation, self.menu == nil, self.dropMenu == nil, self.targets == rows else { return }
            self.openMenu(for: row, isProject: isProject, hasOverview: hasOverview)
        }
    }

    private func openMenu(for row: LauncherRow, isProject: Bool, hasOverview: Bool = false) {
        let (rows, canChange) = ([row], !ProtectedPlaces.mustStay(row.path, home: home))
        func actions(_ state: GitState?) -> [ItemAction] {
            let shelved = shelfPage == nil && Self.canShelve(row) ? usage.value.shelf.contains(row.path) : nil
            return offeringShelf(offeringFront(ItemAction.available(for: row, commands: commands(), isPinned: usage.value.isPinned(row.path), canChange: canChange, git: state, isProject: isProject, hasHistory: hasHistory(row, state), hasOverview: hasOverview, copied: choosing == nil && (row.isFolder || pasteFolder != nil) ? copiedOffer?.kind : nil, shelved: shelved)), for: rows)
        }
        lookAtClipboard()
        menu = ActionMenu(rows: rows, actions: actions(git.state(for: row.path)))
        askGit(about: row) { [weak self] state in
            guard let self, self.menu?.rows == rows else { return }
            self.menu?.offer(actions(state))
        }
    }

    private func offeringFront(_ actions: [ItemAction]) -> [ItemAction] {
        front.map { ItemAction.offering($0, in: nav.folder, among: actions, title: builder.title) } ?? actions
    }

    func open(_ new: ActionMenu) {
        dropMenu = nil
        setNotice(nil)
        stopWeighing()
        menu = new
    }

    /// What Git said a moment ago, or says now. Nothing when it is in no project.
    private func askGit(about row: LauncherRow, _ then: @escaping @MainActor (GitState) -> Void) {
        if let state = git.freshState(for: row.path) { return then(state) }
        guard let reader = git.reader, !row.isCommand else { return }
        let (path, home, hasAccess, asked) = (row.path, home, hasFullDiskAccess, git.epoch)
        quickly(wait: .seconds(0), { GitService.state(for: path, home: home, hasAccess: hasAccess, reader: reader) }) { [weak self] state in
            guard let state else { return }
            self?.git.learn(state, asked: asked)
            then(state)
        }
    }

    /// Its page on GitHub, unless GitHub does not have it yet.
    private func onGitHub(_ row: LauncherRow, _ then: @escaping @MainActor (LauncherModel, URL) -> Void) {
        act(on: row) { model in
            let asked = model.session
            model.askGit(about: row) { [weak model] state in
                guard let reader = model?.git.reader else { return }
                quickly(wait: .seconds(0), { reader.page(state, path: row.path, isFolder: row.isFolder) }) { page in
                    guard let model, asked == model.session else { return }
                    if let page { then(model, page) } else { model.setNotice(Notice(text: "\(row.name) is not on GitHub yet. Push it first.")) }
                }
            }
        }
    }

    /// For the mouse, which cannot reach the folder shown with the arrow keys.
    func openFolderMenu() {
        whenSettled { model in
            guard let this = model.this else { return }
            model.highlight(LauncherList.folderItself)
            model.openMenu(for: [this])
        }
    }

    func closeMenus() { (menu, dropMenu, asking) = (nil, nil, nil) }

    private func closeMenu() {
        if menu?.back() != true { menu = nil }
    }

    func changeMenu(_ work: (inout ActionMenu) -> Void) { if menu != nil { work(&menu!) } }

    func highlightInMenu(_ index: Int) { menu?.highlight(index) }

    func choose(_ entry: ActionMenu.Entry) {
        guard let rows = menu?.rows, let row = rows.first else { return }
        switch entry.kind {
        case .app(let app):
            menu = nil
            openFile(row, with: app)
        case .part: joinParts()
        case .place(let place):
            menu = nil
            if let place { send(to: place, rows) } else { pickPlace(rows) }
        case .action(.share): showPlaces(rows)
        case .action(.smaller), .action(.convert), .action(.join):
            guard let page = entry.page else { return }
            menu?.open(page)
            if page == .join { countPages() } else { weigh() }
        case .action(.openWith):
            let url = URL(filePath: row.path)
            quickly({ (NSWorkspace.shared.urlsForApplications(toOpen: url), NSWorkspace.shared.urlForApplication(toOpen: url)) }) { [weak self] apps, standard in
                guard let self, self.menu?.rows == rows else { return }
                if apps.isEmpty { return self.setNotice(Notice(text: "No app opens \(row.name).")) }
                self.menu?.showApps(apps, standard: standard)
            }
        case .action(.trash):
            if menu?.isConfirming == true {
                menu = nil
                trash(rows)
            } else {
                menu?.confirm()
            }
        case .action(let action):
            menu = nil
            perform(action, rows)
        }
    }

    /// In the order the menu has them now, without those that cannot be.
    func joinParts() {
        guard let menu, menu.page == .join else { return }
        // With only one left, making it says why.
        let rows = menu.joined.count > 1 ? menu.joined : menu.parts
        self.menu = nil
        make(.join, rows)
    }

    func perform(_ action: ItemAction, _ rows: [LauncherRow]) {
        menu = nil
        guard let row = rows.first else { return }
        switch action {
        case .goIn: enter(row)
        case .front(let path, _, _): goToFront(path)
        case .open: if rows.count > 1 { openAll(rows, isConfirmed: false) } else if row.hit != nil { openInside(row) } else { openFile(row, with: nil) }
        case .openInFinder, .showInFinder: showInFinder(rows)
        case .airDrop: send(to: .airDrop, rows)
        // From a key, over the list it is on.
        case .share: openMenu(ActionMenu(rows: rows, actions: []), thenPlaces: rows)
        case .run(let command): run(command, rows)
        case .rename: startRenaming(rows)
        case .moveTo: startChoosing(rows, isCopy: false)
        case .copyTo: startChoosing(rows, isCopy: true)
        case .quickLook: toggleLarge(row)
        case .folderSize: countSize(row)
        case .space: showSpace(in: row)
        case .scripts: showScripts(of: row)
        case .overview: showOverview(of: row)
        case .history: showHistory(of: row)
        case .wholeHistory: widenHistory()
        case .showFiles: goInto(row)
        case .copyMessage: copyMessage(of: row)
        case .openVersion: open(version: row)
        case .copyVersion: copyText(ofVersion: row)
        case .saveVersion: save(version: row)
        case .openCommit: openCommit()
        case .copyCommit: copyCommit(of: row)
        case .runScript: run(script: row)
        case .addWords: addWords(to: row)
        case .copyCommand: copyCommand()
        case .editScript: edit(row)
        case .showScript: if let script = row.script { showFile(of: script.script) }
        case .scriptFolder: showFolder(of: row)
        case .forgetRun: forgetRun(of: row)
        case .copyPath(let form): copy(form, rows)
        case .copyItem: copyItem(rows)
        case .copyText: copyText(of: row)
        case .openOnGitHub:
            onGitHub(row) { model, page in
                model.record(row, opened: true)
                if !model.isKept { model.close() }
                model.outside.browse(page)
            }
        case .copyGitHubLink:
            onGitHub(row) { model, page in
                model.outside.copy(.text(page.absoluteString))
                model.setNotice(Notice(text: "Copied the GitHub link to \(row.name)."))
            }
        case .copyBranch(let branch):
            outside.copy(.text(branch))
            setNotice(Notice(text: "Copied \(branch)"))
        case .pin(let on):
            usage.value.setPinned(on, .init(path: row.path, isFolder: row.isFolder))
            refresh(background: true)
            setNotice(Notice(text: on ? "Pinned \(row.name) to the start screen." : "Unpinned \(row.name)."))
        case .make(let make): self.make(make, rows)
        case .paste: pasteAsFile(into: row.isFolder ? row.path : nil)
        case .shelve(let on): if on { putOnShelf(rows) } else { takeOff(rows.map(\.path)) }
        case .takeOff: takeOffHighlighted()
        case .showShelf: showShelf()
        case .clearShelf: clearShelf()
        case .shelfHere(let isCopy, _, _): bringFromShelf(isCopy: isCopy)
        case .openWith, .smaller, .convert, .join, .trash: break
        }
    }
}

/// A yes or no that several threads share.
final class Flag: Sendable {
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
