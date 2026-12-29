import AppKit
import FileIndex
import WhippetCore
import Synchronization

/// Marking, renaming, moving and copying. The rules about files themselves are in `FileWork`.
extension LauncherModel {
    struct Renaming: Equatable {
        var row: LauncherRow
        /// The disk was asked, and has not answered.
        var isBusy = false
    }

    /// The list shows folders to put these items in.
    struct Choosing {
        var rows: [LauncherRow]
        var isCopy: Bool
        /// Where the person was, and on which row.
        var back: Navigator
        var highlight: String?
        var kind: KindFilter?
        /// It is a copy of an old version, and these are the others.
        var history: HistoryView?
        /// They are on the shelf, and its page is what was listed.
        var shelf: ShelfPage?

        var title: String { history != nil ? "Save \(LauncherModel.name(rows)) to" : "\(isCopy ? "Copy" : "Move") \(LauncherModel.name(rows)) to" }
    }

    /// Something that takes long under way. It goes on when the panel closes.
    struct Work: Equatable {
        var title: String
        var unit = Make.Unit.bytes
        /// How much is done and how much there is, once that is known.
        var done: Int64 = 0
        var all: Int64 = 0
        /// Short ones end before there is anything to say.
        var isShown = false

        var share: Double? { all > 0 ? min(Double(done) / Double(all), 1) : nil }
        var amount: String? {
            guard all > 0 else { return nil }
            return switch unit {
            case .bytes: Making.progress(done, of: all)
            case .pictures: "\(done.formatted()) of \(all.formatted())"
            }
        }
    }

    indirect enum Undo {
        /// With what left the shelf.
        case shelf(ShelfStep, then: Undo?)
        case rename(FileWork.Done)
        /// Several at once, whose names may have passed between them.
        case renames([FileWork.Done])
        case move([FileWork.Done], Shelf.Memory)
        case make([FileWork.Made])
        /// With what was known about them.
        case trash([FileWork.Done], [Usage.Memory])
    }

    nonisolated static func name(_ rows: [LauncherRow]) -> String { rows.count == 1 ? rows[0].name : "\(rows.count) items" }

    // MARK: Marks

    /// What an action is for: the marked items, or else the highlighted one.
    var targets: [LauncherRow] { marks.isEmpty ? item.map { [$0] } ?? [] : marks }

    func isMarked(_ row: LauncherRow) -> Bool { row.isItem && markedPaths.contains(row.path) }

    private func toggleMark(_ row: LauncherRow) {
        guard row.isItem else { return }
        if let index = marks.firstIndex(where: { $0.path == row.path }) { marks.remove(at: index) } else { marks.append(row) }
    }

    /// Marks the highlighted item, or takes its mark away, and goes on to the next.
    func mark(_ step: Int, isHeld: Bool) {
        setNotice(nil)
        guard let row = selected else { return }
        let next = highlighted + step
        // Held down at the end of the list it would mark and unmark the last one in turn.
        if isHeld, !rows.indices.contains(next), isMarked(row) { return }
        toggleMark(row)
        if rows.indices.contains(next) { highlight(next) }
        followHighlight()
    }

    func clearMarks() {
        (marks, run) = ([], nil)
        setNotice(nil)
        followHighlight()
    }

    /// A click with Command marks one, and with Shift everything up to there.
    func markClicked(_ index: Int, through: Bool) {
        setNotice(nil)
        run = nil
        if through {
            let from = anchor.flatMap { id in rows.firstIndex { $0.id == id } } ?? index
            // At once: thousands added one by one would take seconds.
            marks += rows[min(index, from)...max(index, from)].filter { $0.isItem && !isMarked($0) }
        } else {
            toggleMark(rows[index])
            anchor = rows[index].id
        }
        highlight(index, isPointer: true)
        followHighlight()
    }

    /// What is dragged when a drag starts on this row.
    func dragged(_ index: Int) -> [LauncherRow] {
        guard rows.indices.contains(index), rows[index].exists, !rows[index].isCommand else { return [] }
        return isMarked(rows[index]) ? marks : [rows[index]]
    }

    // MARK: Several at once

    /// Does it only when all of them are still there.
    func act(onAll rows: [LauncherRow], _ work: @escaping @MainActor (LauncherModel) -> Void) {
        let (paths, asked) = (rows.map(\.path), session)
        quickly({ Set(paths.filter { !exists($0) }) }) { [weak self] gone in
            guard let self, asked == self.session else { return }
            if gone.isEmpty { return work(self) }
            self.marks.removeAll { gone.contains($0.path) }
            self.contents = nil
            self.refresh(background: true)
            let missing = rows.filter { gone.contains($0.path) }
            self.setNotice(Notice(text: missing.count == 1 ? "\(missing[0].name) is no longer there." : "\(missing.count) items are no longer there."))
        }
    }

    /// Opening many by mistake is hard to take back, so it takes a second Return.
    func openAll(_ rows: [LauncherRow], isConfirmed: Bool) {
        if rows.count > 10, !isConfirmed {
            asksToOpen = true
            return setNotice(Notice(text: "Open \(rows.count) items? Press Return again.", lasts: true))
        }
        leave(rows) { for row in rows { try await $0.open(row.path, nil) } }
    }

    func copyPaths(_ form: CopyForm, _ rows: [LauncherRow]) {
        act(onAll: rows) { model in
            let text = rows.map { model.path($0, form) }.joined(separator: "\n")
            for row in rows { model.record(row, opened: true) }
            model.outside.copy(.text(text))
            model.setNotice(Notice(text: "Copied \(rows.count) paths."))
        }
    }

    func copyItems(_ rows: [LauncherRow]) {
        act(onAll: rows) { model in
            for row in rows { model.record(row, opened: true) }
            model.outside.copy(.items(rows.map(\.path)))
            model.setNotice(Notice(text: "Copied \(Self.name(rows)), ready to paste."))
        }
    }

    func trash(_ rows: [LauncherRow]) {
        // Whatever is inside another one goes with it.
        let paths = FileWork.outermost(rows.map(\.path))
        act(onAll: rows) { model in
            let (asked, trash, foot) = (model.session, model.outside.trash, model.freed(by: rows))
            // The Trash of another disk can take a moment.
            quickly(wait: .seconds(0), { trash(paths) }) { [weak model] result in
                guard let model else { return }
                let gone = Set(result.done.map(\.from))
                let memories = result.done.map { model.usage.value.forget($0.from) }
                model.marks.removeAll { row in gone.contains { row.path == $0 || row.path.hasPrefix($0 + "/") } }
                model.dropRows(gone)
                // They are in the Trash now, which may be listed too.
                model.weighings.filesChanged(result.done.map(\.to))
                guard asked == model.session else { return }
                if !gone.isEmpty { model.undoable = .trash(result.done, memories) }
                if let first = result.refused.first {
                    let words = first.problem.words((first.path as NSString).lastPathComponent)
                    if paths.count == 1 { return model.setNotice(Notice(text: words)) }
                    return model.setNotice(Notice(text: "Moved \(gone.count) of \(paths.count) to the Trash. \(words)", undoes: !gone.isEmpty, lasts: true))
                }
                let notice = foot.map { Notice(text: "\($0.strong) in the Trash", detail: $0.rest, undoes: true, lasts: true) }
                model.setNotice(notice ?? Notice(text: "Moved \(Self.name(rows)) to the Trash.", undoes: true, lasts: true))
            }
        }
    }

    /// These are no longer where the list shows them. The index hears of it a moment later.
    func dropRows(_ paths: Set<String>) {
        guard !paths.isEmpty else { return }
        filesChanged(Array(paths))
        staysAsIs = false
        change { $0.remove(paths) }
        contents = nil
        if nav.query.isEmpty { refresh(background: true) } else if self.rows.isEmpty { showNothingLeft() }
    }

    // MARK: Renaming

    func startRenaming(_ rows: [LauncherRow]) {
        if rows.count > 1 { return startBatch(rows) }
        guard rows.count == 1, let row = rows.first, row.path == selected?.path, row.isItem else {
            return setNotice(Notice(text: "Highlight the file to rename it."))
        }
        guard !ProtectedPlaces.mustStay(row.path, home: home) else { return setNotice(Notice(text: "macOS needs \(row.name) to keep its name.")) }
        act(on: row) { model in
            guard model.selected?.path == row.path else { return }
            model.setNotice(nil)
            (model.newName, model.renaming) = (row.name, Renaming(row: row))
        }
    }

    func cancelRenaming() {
        guard renaming != nil else { return }
        renaming = nil
        setNotice(nil)
        focusField()
        catchUp()
    }

    private func finishRenaming() {
        guard let current = renaming, !current.isBusy else { return }
        let (row, name) = (current.row, newName.trimmingCharacters(in: .newlines))
        if name == row.name { return cancelRenaming() }
        renaming?.isBusy = true
        let (asked, rename) = (session, outside.rename)
        quickly({ () -> Result<FileWork.Done, FileWork.Problem> in rename(row.path, name) }) { [weak self] result in
            guard let self else { return }
            if case .success(let done) = result { self.follow(done.from, to: done.to) }
            guard asked == self.session else { return }
            switch result {
            case .success(let done):
                self.renaming = nil
                // Naming what was just made is part of making it.
                if case .make(var made)? = self.undoable, let index = made.firstIndex(where: { $0.path == done.from }) {
                    made[index] = made[index].renamed(done.to)
                    self.undoable = .make(made)
                } else {
                    self.undoable = .rename(done)
                }
                self.focusField()
                self.staysAsIs = !self.nav.query.isEmpty
                self.catchUp()
                self.setNotice(Notice(text: "Renamed to \(name)."))
            case .failure(let problem):
                self.renaming?.isBusy = false
                self.setNotice(Notice(text: problem.words(problem == .taken ? name : row.name), lasts: true))
            }
        }
    }

    /// Everything that knew an item by its old path.
    private func follow(_ old: String, to new: String) {
        usage.value.moved(from: old, to: new)
        filesChanged([old, new])
        for index in marks.indices where marks[index].path == old { (marks[index].path, marks[index].name) = (new, (new as NSString).lastPathComponent) }
        change { $0.rename(old, to: new) }
        contents = nil
    }

    /// What changed while the list had to keep still.
    private func catchUp() {
        if nav.query.isEmpty && kind == nil || isHeldBack { refresh(background: true) }
    }

    /// False when the key belongs to the name being written.
    func handleRenaming(_ key: LauncherKey) -> Bool {
        switch key {
        case .run: finishRenaming()
        case .close: cancelRenaming()
        // Nothing was typed into the new name yet, so there is nothing else to undo.
        case .undo where undoesMaking: undoMaking()
        case .erase, .text, .other, .selectAll, .undo, .stepIn, .side, .markSide, .paste: return false
        default: break
        }
        return true
    }

    // MARK: Choosing a folder

    func startChoosing(_ rows: [LauncherRow], isCopy: Bool) {
        guard !rows.isEmpty, rows.allSatisfy({ $0.isItem }) else { return setNotice(Notice(text: "Highlight a file or folder first.")) }
        if work != nil { return setNotice(Notice(text: "The last one is not finished yet.")) }
        if !isCopy, let row = rows.first(where: { ProtectedPlaces.mustStay($0.path, home: home) }) {
            return setNotice(Notice(text: "macOS needs \(row.name) where it is."))
        }
        choosing = Choosing(rows: rows, isCopy: isCopy, back: nav, highlight: selected?.id, kind: kind, history: history, shelf: shelfPage)
        (kind, history, shelfPage) = (nil, nil, nil)
        go(to: Navigator(home: home), highlight: nil)
    }

    /// Back to where the person was.
    func stopChoosing() {
        guard let was = choosing else { return }
        (choosing, kind, history, shelfPage) = (nil, was.kind, was.history, was.shelf)
        go(to: was.back, highlight: was.highlight)
    }

    func go(to place: Navigator, highlight: String?) {
        nav = place
        (contents, left, isReopening, waiting) = (nil, highlight, false, [])
        large = nil
        setNotice(nil)
        focusToken += 1
        selection = nil
        refresh()
    }

    /// Nil when the key does what it always does.
    func handleChoosing(_ key: LauncherKey) -> Bool? {
        switch key {
        case .close: stopChoosing()
        case .run: whenSettled { if $0.choice != nil { $0.choose(at: $0.choiceIndex) } else { $0.choose() } }
        case .paste, .enter, .up, .erase, .move, .editPath, .selectAll, .text, .other, .preview, .stepIn, .stepOut, .scroll, .page, .keepOpen, .settings: return nil
        default: break
        }
        return true
    }

    func choose() {
        guard let choosing, let row = selected, row.isFolder, row.exists else { return }
        if work != nil { return setNotice(Notice(text: "The last one is not finished yet.")) }
        stopChoosing()
        marks = []
        if choosing.history != nil { return save(choosing.rows[0], into: row) }
        transfer(choosing.rows, into: row, isCopy: choosing.isCopy, isFromShelf: choosing.shelf != nil)
    }

    // MARK: Moving and copying

    /// `isFromShelf` takes what is moved off the shelf, since it is where it should be.
    func transfer(_ rows: [LauncherRow], into folder: LauncherRow, isCopy: Bool, isFromShelf: Bool = false) {
        let (paths, asked, transfer) = (rows.map(\.path), session, outside.transfer)
        let (progress, isStopped) = begin(Work(title: "\(isCopy ? "Copying" : "Moving") \(Self.name(rows))"))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = transfer(paths, folder.path, isCopy, progress, isStopped)
            DispatchQueue.main.async { self?.finished(result, folder, isCopy: isCopy, isFromShelf: isFromShelf, session: asked) }
        }
    }

    /// Shows it once it takes a moment. What it returns is for the thread that does the work.
    func begin(_ new: Work) -> (progress: @Sendable (Int64, Int64) -> Void, isStopped: @Sendable () -> Bool) {
        let stop = Flag()
        stopWork = { stop.withLock { $0 = true } }
        work = new
        // Said a few times a second, and not for each of thousands of files.
        let last = Mutex(ContinuousClock.Instant?.none)
        let progress: @Sendable (Int64, Int64) -> Void = { [weak self] done, all in
            let now = ContinuousClock.now
            guard last.withLock({ before in
                if let before, now - before < .milliseconds(80) { return false }
                before = now
                return true
            }) else { return }
            DispatchQueue.main.async {
                guard let self, self.isUnderWay(stop) else { return }
                self.work?.done = done
                self.work?.all = all
            }
        }
        working = stop
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if let self, self.isUnderWay(stop) { self.work?.isShown = true }
        }
        return (progress, { stop.withLock { $0 } })
    }

    /// Not when that one ended and another began since.
    private func isUnderWay(_ stop: Flag) -> Bool { work != nil && working === stop }

    private func finished(_ result: FileWork.Result, _ folder: LauncherRow, isCopy: Bool, isFromShelf: Bool, session asked: Int) {
        (work, stopWork) = (nil, nil)
        // Before the rest follows its new path.
        let left = !isCopy && isFromShelf ? usage.value.shelf.leave(result.done.map(\.from)) : Shelf.Memory()
        if !isCopy { for done in result.done { usage.value.moved(from: done.from, to: done.to) } }
        if !result.done.isEmpty { usage.value.record(folder.path, isFolder: true, opened: false, typed: "") }
        filesChanged(result.done.flatMap { [$0.from, $0.to] })
        if !isCopy, asked == session, !result.done.isEmpty { undoable = .move(result.done, left) }
        if isCopy { contents = nil } else { dropRows(Set(result.done.map(\.from))) }
        if isCopy, nav.query.isEmpty { refresh(background: true) }
        let title = folder.path == home ? "Home" : (folder.path as NSString).lastPathComponent
        let notice = Notice(text: result.words(isCopy: isCopy, into: title), lasts: !result.refused.isEmpty)
        // Said when the panel is next opened, if it is closed now.
        if isOpen { setNotice(notice) } else { lateNotice = notice }
        workEnded?()
    }

    // MARK: Undoing

    /// False when there is nothing to undo, or the field has text of its own to undo.
    func undo() -> Bool {
        guard fieldText.isEmpty, let last = undoable else { return false }
        if case .shelf(let step, let before) = last {
            undo(step, then: before)
            return true
        }
        if case .trash = last {
            undoByButton()
            return true
        }
        guard work == nil else { return false }
        if case .make = last {
            undoMaking()
            return true
        }
        if case .renames(let all) = last {
            undoBatch(all)
            return true
        }
        undoable = nil
        let done: [FileWork.Done] = switch last {
        case .rename(let one): [one]
        case .move(let all, _): all
        case .renames, .make, .trash, .shelf: []
        }
        let (asked, undo) = (session, outside.undo)
        quickly({ undo(done) }) { [weak self] result in
            guard let self else { return }
            for item in result.done { self.follow(item.from, to: item.to) }
            if case .move(_, let left) = last, !left.isEmpty {
                self.usage.value.shelf.restore(left.only(result.done.map(\.to)))
                self.shelfChanged()
            }
            guard asked == self.session else { return }
            if case .move = last { self.dropRows(Set(result.done.map(\.from))) } else { self.catchUp() }
            if let first = result.refused.first {
                let what = result.done.isEmpty ? "Nothing was undone." : "Put back \(result.done.count) of \(done.count)."
                return self.setNotice(Notice(text: "\(first.problem.words((first.path as NSString).lastPathComponent)) \(what)", lasts: true))
            }
            let name = (done[0].from as NSString).lastPathComponent
            self.setNotice(Notice(text: done.count > 1 ? "Put back \(done.count) items." : { if case .rename = last { "Named \(name) again." } else { "Put back \(name)." } }()))
        }
        return true
    }

    /// Whether Command-Z does what the button at the bottom does. While something is typed, that key is for the text.
    var canUndoByKey: Bool {
        switch undoable {
        case .trash?, .renames?, .shelf?: fieldText.isEmpty && menu == nil && renaming == nil && batch == nil
        default: undoesMaking
        }
    }
    var undoHelp: String {
        switch undoable {
        case .trash?: "Put it back"
        case .renames?: "Give them their old names back"
        case .shelf(.put, _)?: "Take it off the shelf again"
        case .shelf(.took, _)?: "Put it back on the shelf"
        default: "Move it to the Trash"
        }
    }

    /// Whatever has been typed or opened since.
    func undoByButton() {
        if case .renames(let all)? = undoable { return undoBatch(all) }
        if case .shelf(let step, let before)? = undoable { return undo(step, then: before) }
        guard case .trash(let done, let memories)? = undoable else { return undoMaking() }
        if renaming != nil { cancelRenaming() }
        closeMenus()
        undoable = nil
        let (asked, putBack) = (session, outside.putBack)
        quickly(wait: .seconds(0), { putBack(done) }) { [weak self] result in
            guard let self else { return }
            // Where another one has the name now, what was known is about that.
            for (item, memory) in zip(done, memories).reversed() {
                if result.done.contains(where: { $0.to == item.from }) {
                    self.usage.value.remember(memory)
                } else if let back = result.done.first(where: { $0.from == item.to }) {
                    // Back beside another one of its name, and on the shelf under the new one.
                    self.usage.value.shelf.restore(memory.shelf.moved { Shelf.isInside($0, item.from) ? back.to + $0.dropFirst(item.from.count) : $0 })
                }
            }
            self.filesChanged(result.done.flatMap { [$0.from, $0.to] })
            self.contents = nil
            guard asked == self.session else { return }
            self.refresh(background: true)
            let named = result.done.first { back in !done.contains { $0.from == back.to } }.map { ($0.to as NSString).lastPathComponent }
            if let first = result.refused.first {
                let what = result.done.isEmpty ? "Nothing was put back." : "Put back \(result.done.count) of \(done.count)."
                return self.setNotice(Notice(text: "\(first.problem.words((first.path as NSString).lastPathComponent)) \(what)", lasts: true))
            }
            let what = done.count == 1 ? (done[0].from as NSString).lastPathComponent : "\(done.count) items"
            self.setNotice(Notice(text: "Put back \(what)\(named.map { done.count == 1 ? " as \($0)" : ", one of them as \($0)" } ?? "")."))
        }
    }
}
