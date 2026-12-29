import FileIndex
import Foundation
import WhippetCore

/// Renaming all that is marked. The new names are worked out in `BatchRename`, and `FileWork.renameAll` gives them.
extension LauncherModel {
    struct Batch {
        /// What the keyboard is on.
        enum Focus: Equatable {
            case mode, find, replacement, place, name

            var isText: Bool { self == .find || self == .replacement || self == .name }
        }

        var items: [BatchRename.Item]
        var mode = BatchRename.Mode.replace
        var find = ""
        var replacement = ""
        var name = ""
        var numberPlace = BatchRename.NumberPlace.after
        var datePlace = BatchRename.DatePlace.before
        var focus = Focus.find
        /// What is in the folders they are in, once that is read.
        var taken: [String: [String]] = [:]
        var changes: [BatchRename.Change] = []
        var highlighted = 0
        /// Grows when the highlighted row is to be brought into sight.
        var scrolls = 0
        var hasDates = false
        var isReadingDates = false
        var isBusy = false
        /// Grows with every change to what the names are made from.
        var version = 0

        var way: BatchRename.Way {
            switch mode {
            case .replace: .replace(find: find, with: replacement)
            case .number: .number(numberPlace, name: name)
            // Until the dates are read, the names stay as they are.
            case .date: hasDates ? .date(datePlace) : .replace(find: "", with: "")
            }
        }

        /// What Tab goes through.
        var controls: [Focus] {
            switch mode {
            case .replace: [.mode, .find, .replacement]
            case .number: numberPlace == .newName ? [.mode, .place, .name] : [.mode, .place]
            case .date: [.mode, .place]
            }
        }
    }

    /// Above this many, names are worked out away from the main thread, so that typing never waits.
    private static let atOnce = 800

    func startBatch(_ rows: [LauncherRow]) {
        guard rows.allSatisfy({ $0.isItem }) else { return setNotice(Notice(text: "Mark files or folders first.")) }
        if work != nil { return setNotice(Notice(text: "The last one is not finished yet.")) }
        if let row = rows.first(where: { ProtectedPlaces.mustStay($0.path, home: home) }) { return setNotice(Notice(text: "macOS needs \(row.name) to keep its name.")) }
        act(onAll: rows) { model in
            guard model.batch == nil, model.choosing == nil, model.scripts == nil, model.history == nil else { return }
            model.closeMenus()
            model.large = nil
            if model.preview.isFocused { model.preview.isFocused = false }
            model.setNotice(nil)
            var batch = Batch(items: rows.map { BatchRename.Item(path: $0.path, isFolder: $0.isFolder) })
            batch.changes = BatchRename.changes(batch.items, batch.way)
            model.batch = batch
            model.lookAround()
        }
    }

    /// Reads what else is in their folders, so that names that are taken show while they are typed.
    private func lookAround() {
        guard let items = batch?.items else { return }
        let (paths, asked, skips) = (items.map(\.path), session, skipsFolder)
        quickly(wait: .seconds(0), { BatchRename.look(at: paths, skips: skips) }) { [weak self] found in
            guard let self, asked == self.session, self.batch?.items.map(\.path) == paths else { return }
            for index in found.folders.indices { self.batch?.items[index].folder = found.folders[index] }
            self.batch?.taken = found.taken
            self.replan()
        }
    }

    /// Folders macOS would ask about are left alone without Full Disk Access.
    private var skipsFolder: @Sendable (String) -> Bool {
        let (home, hasAccess) = (home, preview.hasAccess)
        return { !hasAccess && ProtectedPlaces.asksPermission($0, home: home) }
    }

    /// Works out the names again, and drops an answer that comes after a later change.
    private func replan() {
        guard batch != nil else { return }
        batch?.version += 1
        guard let now = batch else { return }
        let (items, way, taken) = (now.items, now.way, now.taken)
        if items.count <= Self.atOnce {
            batch?.changes = BatchRename.changes(items, way, taken: taken)
            return
        }
        let (asked, version) = (session, now.version)
        quickly(wait: .seconds(0), { BatchRename.changes(items, way, taken: taken) }) { [weak self] changes in
            guard let self, asked == self.session, self.batch?.version == version else { return }
            self.batch?.changes = changes
        }
    }

    private func readDates() {
        guard let now = batch, !now.hasDates, !now.isReadingDates else { return }
        batch?.isReadingDates = true
        let (paths, asked) = (now.items.map(\.path), session)
        quickly(wait: .seconds(0), { paths.map { BatchRename.date(of: $0) } }) { [weak self] dates in
            guard let self, asked == self.session, self.batch?.items.map(\.path) == paths else { return }
            for index in dates.indices { self.batch?.items[index].date = dates[index] }
            self.batch?.hasDates = true
            self.batch?.isReadingDates = false
            self.replan()
        }
    }

    /// What was typed or chosen. The bottom no longer says what stood in the way.
    private func changeBatch(_ work: (inout Batch) -> Void) {
        guard var now = batch, !now.isBusy else { return }
        work(&now)
        batch = now
        setNotice(nil)
        replan()
    }

    func typeInBatch(_ text: String, _ field: Batch.Focus) {
        changeBatch { batch in
            switch field {
            case .find: batch.find = text
            case .replacement: batch.replacement = text
            case .name: batch.name = text
            case .mode, .place: break
            }
        }
    }

    /// With the mouse, or ⌘1 to ⌘3, the keyboard goes to what is typed or chosen next.
    func chooseBatch(_ mode: BatchRename.Mode, keepsFocus: Bool = false) {
        changeBatch { batch in
            batch.mode = mode
            if mode == .date, !batch.hasDates { batch.highlighted = 0 }
        }
        if mode == .date { readDates() }
        if !keepsFocus, let batch { focusBatch(mode == .replace ? .find : mode == .number && batch.numberPlace == .newName ? .name : .place) }
    }

    func chooseBatch(_ place: BatchRename.NumberPlace, keepsFocus: Bool = false) {
        changeBatch { $0.numberPlace = place }
        if !keepsFocus { focusBatch(place == .newName ? .name : .place) }
    }

    func chooseBatch(_ place: BatchRename.DatePlace) {
        changeBatch { $0.datePlace = place }
        focusBatch(.place)
    }

    func focusBatch(_ focus: Batch.Focus) {
        guard batch != nil else { return }
        batch?.focus = focus
        if !focus.isText { releaseField() }
    }

    func highlightInBatch(_ index: Int, scrolls: Bool = false) {
        guard let count = batch?.items.count, count > 0 else { return }
        batch?.highlighted = min(max(index, 0), count - 1)
        if scrolls { batch?.scrolls += 1 }
    }

    /// Back to the list, with the marks as they were.
    func leaveBatch() {
        guard batch != nil else { return }
        batch = nil
        grabBatchField = {}
        selection = nil
        focusToken += 1
        focusField()
        refresh(background: true)
    }

    /// False when the key belongs to the field that is being typed in.
    func handleBatch(_ key: LauncherKey) -> Bool {
        guard let now = batch else { return false }
        // It is being renamed, and nothing changes until that is over.
        if now.isBusy { return true }
        switch key {
        case .close: leaveBatch()
        case .run: finishBatch()
        case .enter, .backTab:
            let controls = now.controls, step = key == .enter ? 1 : controls.count - 1
            focusBatch(controls[((controls.firstIndex(of: now.focus) ?? 0) + step) % controls.count])
        case .showAs(let isGrid): chooseBatch(isGrid ? BatchRename.Mode.replace : .number)
        case .third: chooseBatch(BatchRename.Mode.date)
        case .move(let step): highlightInBatch(now.highlighted + step, scrolls: true)
        case .side(let step):
            func next<T: Equatable>(_ value: T, in all: [T]) -> T { all[min(max((all.firstIndex(of: value) ?? 0) + step, 0), all.count - 1)] }
            if now.focus == .mode {
                chooseBatch(next(now.mode, in: BatchRename.Mode.allCases), keepsFocus: true)
            } else if now.mode == .number {
                chooseBatch(next(now.numberPlace, in: BatchRename.NumberPlace.allCases), keepsFocus: true)
            } else {
                changeBatch { $0.datePlace = next($0.datePlace, in: BatchRename.DatePlace.allCases) }
            }
        case .keepOpen: toggleKept()
        case .settings: openSettings()
        case .erase, .text, .other, .selectAll, .undo, .paste, .copyPath, .stepIn, .stepOut, .markSide:
            guard now.focus.isText else { return true }
            // A click elsewhere may have taken the keyboard from it, and typing must not go to the search.
            grabBatchField()
            return false
        default: break
        }
        return true
    }

    // MARK: Return

    private enum Outcome: Sendable {
        case refused([BatchRename.Item], [String: [String]], [BatchRename.Change])
        case nothing
        case renamed(FileWork.Renamed, unchanged: Int)
    }

    /// Looks at the disk again, and renames all of them or says why not.
    func finishBatch() {
        guard let now = batch, !now.isBusy else { return }
        if work != nil { return setNotice(Notice(text: "The last one is not finished yet.")) }
        if now.mode == .date, !now.hasDates {
            readDates()
            return setNotice(Notice(text: "Still reading the dates. Press Return again in a moment."))
        }
        batch?.isBusy = true
        setNotice(nil)
        let (items, way, asked, skips, rename) = (now.items, now.way, session, skipsFolder, outside.renameAll)
        let (_, isStopped) = begin(Work(title: "Renaming \(items.count.formatted()) items"))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = BatchRename.look(at: items.map(\.path), skips: skips)
            var items = items
            for index in items.indices { items[index].folder = found.folders[index] }
            var changes = BatchRename.changes(items, way, taken: found.taken)
            for index in items.indices where changes[index].isRenamed && !exists(items[index].path) { changes[index].problem = .gone }
            let renamed = changes.filter(\.isRenamed)
            let outcome: Outcome = changes.contains { $0.problem != nil }
                ? .refused(items, found.taken, changes) : renamed.isEmpty
                ? .nothing : .renamed(rename(zip(items, changes).filter { $1.isRenamed }.map { ($0.path, $1.name) }, isStopped), unchanged: items.count - renamed.count)
            DispatchQueue.main.async { self?.batchFinished(outcome, session: asked) }
        }
    }

    private func batchFinished(_ outcome: Outcome, session asked: Int) {
        (work, stopWork) = (nil, nil)
        defer { workEnded?() }
        let isHere = asked == session && batch != nil
        if isHere { batch?.isBusy = false }
        switch outcome {
        case .refused(let items, let taken, let changes):
            guard isHere, let first = changes.firstIndex(where: { $0.problem != nil }), let problem = changes[first].problem else { return }
            batch?.items = items
            batch?.taken = taken
            batch?.changes = changes
            batch?.version += 1
            highlightInBatch(first, scrolls: true)
            setNotice(Notice(text: problem.words(count: changes.count { $0.problem == problem }), lasts: true))
        case .nothing:
            if isHere { setNotice(Notice(text: "Nothing to change yet.")) }
        case .renamed(let renamed, let unchanged):
            follow(renamed.done)
            if let refused = renamed.refused {
                let why = refused.problem.words((refused.path as NSString).lastPathComponent)
                if renamed.done.isEmpty {
                    let notice = Notice(text: "\(why) Nothing was renamed.", lasts: true)
                    if isHere { lookAround() }
                    return isOpen ? setNotice(notice) : (lateNotice = notice)
                }
                // Some could not be given their old names back, so it says which have new ones.
                let kept = renamed.done.count <= 2
                    ? renamed.done.map { "\(($0.from as NSString).lastPathComponent) is now \(($0.to as NSString).lastPathComponent)" }.joined(separator: ", ")
                    : "\(renamed.done.count.formatted()) keep their new names"
                if isHere {
                    leaveBatch()
                    undoable = .renames(renamed.done)
                }
                let notice = Notice(text: "\(why) \(kept).", undoes: isHere, lasts: true)
                return isOpen ? setNotice(notice) : (lateNotice = notice)
            }
            let count = renamed.done.count
            if isHere {
                staysAsIs = !nav.query.isEmpty
                leaveBatch()
                undoable = .renames(renamed.done)
            }
            let words = "Renamed \(count == 1 ? "1 item" : "\(count.formatted()) items")."
            let notice = Notice(text: words, detail: unchanged == 0 ? nil : unchanged == 1 ? "1 kept its name" : "\(unchanged.formatted()) kept their names", undoes: isHere, lasts: isHere)
            // Said when the panel is next opened, if it is closed now.
            if isOpen { setNotice(notice) } else { lateNotice = notice }
        }
    }

    /// Everything that knew these by their old paths, all at once, since names may have passed between them.
    private func follow(_ done: [FileWork.Done]) {
        guard !done.isEmpty else { return }
        let names = Dictionary(done.map { ($0.from, ($0.to as NSString).lastPathComponent) }) { first, _ in first }
        let now: (String) -> String = { BatchRename.moved($0, names) }
        usage.value.moved(now)
        filesChanged(done.flatMap { [$0.from, $0.to] })
        marks = marks.map { row in
            var row = row
            row.path = now(row.path)
            row.name = (row.path as NSString).lastPathComponent
            return row
        }
        (anchor, run) = (anchor.map(now), nil)
        nav.follow(now)
        change { $0.rename(now) }
        contents = nil
        if nav.query.isEmpty && kind == nil || isHeldBack { refresh(background: true) }
    }

    // MARK: Undoing

    func undoBatch(_ done: [FileWork.Done]) {
        guard work == nil else { return }
        closeMenus()
        let (asked, undo) = (session, outside.undoRenames)
        _ = begin(Work(title: "Putting back \(done.count.formatted()) names"))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = undo(done)
            DispatchQueue.main.async { self?.batchUndone(result, of: done, session: asked) }
        }
    }

    private func batchUndone(_ result: (renamed: FileWork.Renamed, left: [String]), of done: [FileWork.Done], session asked: Int) {
        (work, stopWork) = (nil, nil)
        defer { workEnded?() }
        follow(result.renamed.done)
        guard asked == session else { return }
        let (back, left) = (result.renamed.done, result.left)
        if let refused = result.renamed.refused {
            // Nothing changed, so it can be tried again once what is in the way is gone.
            let why = refused.problem.words((refused.path as NSString).lastPathComponent)
            if back.isEmpty { return setNotice(Notice(text: "\(why) Nothing was undone.", lasts: true)) }
            undoable = nil
            return setNotice(Notice(text: "\(why) Put back \(back.count.formatted()) of \(done.count.formatted()).", lasts: true))
        }
        undoable = nil
        if let first = left.first {
            let why = FileWork.Problem.changed.words((first as NSString).lastPathComponent)
            return setNotice(Notice(text: back.isEmpty ? "\(why) Nothing was undone." : "Put back \(back.count.formatted()) of \(done.count.formatted()). \(why)", lasts: true))
        }
        setNotice(Notice(text: back.count == 1 ? "Put back 1 name." : "Put back \(back.count.formatted()) names."))
    }

    // MARK: At the bottom

    var batchBar: SpaceBar? {
        guard let batch else { return nil }
        if batch.mode == .date, !batch.hasDates { return SpaceBar(foot: .init("Reading the dates\u{2026}", "")) }
        let changing = batch.changes.count { $0.isRenamed }, wrong = batch.changes.count { $0.problem != nil }
        let strong = changing == 0 ? "No name changes yet" : "\(changing.formatted()) of \(batch.changes.count.formatted()) change"
        return SpaceBar(foot: .init(strong, wrong == 0 ? "" : "\(wrong.formatted()) cannot be renamed"))
    }
}
