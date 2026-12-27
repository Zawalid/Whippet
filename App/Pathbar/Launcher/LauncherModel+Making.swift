import FileIndex
import Foundation
import PathbarCore

/// New files out of the highlighted or marked ones. The rules about files themselves are in `Making`.
extension LauncherModel {
    // MARK: Before choosing

    /// Works out what the choices in sight would weigh, one after the other, until the list closes.
    func weigh() {
        guard weighing == nil, let menu, let make = menu.wanted else { return }
        let (stop, paths, looks) = (Flag(), menu.rows.map(\.path), menu.look == nil)
        weighing = stop
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if looks {
                let look = Making.look(paths)
                DispatchQueue.main.async { if let self, self.weighing === stop { self.changeMenu { $0.learn(look) } } }
            }
            let weight = Making.weigh(make, paths) { stop.withLock { $0 } }
            DispatchQueue.main.async {
                guard let self, self.weighing === stop else { return }
                self.weighing = nil
                guard let weight else { return }
                self.changeMenu { $0.learn(weight, of: make) }
                self.weigh()
            }
        }
    }

    func stopWeighing() {
        weighing?.withLock { $0 = true }
        weighing = nil
    }

    func countPages() {
        guard let rows = menu?.rows else { return }
        let paths = rows.map(\.path)
        quickly(wait: .seconds(0), { Dictionary(paths.map { ($0, (pages: Making.pages($0), bytes: ItemFacts.read($0)?.size ?? 0)) }) { first, _ in first } }) { [weak self] pages in
            guard let self, self.menu?.rows == rows else { return }
            self.changeMenu { $0.learn(pages) }
        }
    }

    // MARK: Making

    func make(_ make: Make, _ rows: [LauncherRow]) {
        if work != nil { return setNotice(Notice(text: "The last one is not finished yet.")) }
        act(onAll: rows) { model in
            // Two can be asked for before the first has begun.
            guard model.work == nil else { return model.setNotice(Notice(text: "The last one is not finished yet.")) }
            let (paths, asked, place, produce) = (rows.map(\.path), model.session, model.spot, model.outside.produce)
            let name = rows.count == 1 ? rows[0].name : make.isWeighed ? "\(rows.count) pictures" : make == .join ? "\(rows.count) PDFs" : Self.name(rows)
            let (progress, isStopped) = model.begin(Work(title: make.doing(name), unit: make.unit))
            DispatchQueue.global(qos: .userInitiated).async { [weak model] in
                let result = produce(make, paths, progress, isStopped)
                DispatchQueue.main.async { model?.made(make, result, session: asked, place) }
            }
        }
    }

    private func made(_ make: Make, _ result: Making.Result, session asked: Int, _ place: Spot) {
        (work, stopWork) = (nil, nil)
        defer { workEnded?() }
        let paths = result.made.map(\.path)
        filesChanged(paths)
        let notice = if let words = result.words(make) {
            Notice(text: words.title, detail: [words.detail, result.reason].compactMap(\.self).joined(separator: ". "), undoes: isOpen && asked == session, lasts: true)
        } else {
            Notice(text: result.reason == "Stopped." ? "Stopped. Nothing was made." : result.reason ?? "Nothing was made.", lasts: true)
        }
        // Said when the panel is next opened, if it is closed now.
        guard isOpen else { return lateNotice = notice }
        guard asked == session, let last = paths.last else {
            if !paths.isEmpty { look(again: paths) }
            return setNotice(notice)
        }
        undoable = .make(result.made)
        // Someone who went on to something else is not taken away from it.
        guard spot == place, menu == nil, dropMenu == nil, renaming == nil, choosing == nil else {
            look(again: paths)
            return setNotice(notice)
        }
        show(result.made.map { LauncherRow(path: $0.path, name: ($0.path as NSString).lastPathComponent, isFolder: isFolder($0.path)) }, last, isPicture: make.unit == .pictures && make != .convert(.pdf))
        setNotice(notice)
        if make == .join { whenSettled { $0.nameIt(last) } }
    }

    private func look(again paths: [String]) {
        contents = nil
        if nav.query.isEmpty { refresh(background: true) }
    }

    /// In their folder, marked when there are several, so that the next key is for them.
    private func show(_ rows: [LauncherRow], _ last: String, isPicture: Bool) {
        if let kind, !kind.isDate, !(kind == .pictures && isPicture) { self.kind = nil }
        (isInside, showsSoFar) = (false, false)
        marks = rows.count > 1 ? rows : []
        run = nil
        if space != nil { space = .here }
        contents = nil
        nav.goIn(PathForms.parent(last) ?? "/", reveal: last)
        focusToken += 1
        selection = nil
        refresh()
        if rows.count == 1 { usage.value.record(last, isFolder: rows[0].isFolder, opened: true, typed: "") }
    }

    /// The name it got says nothing, so it can be written over at once.
    private func nameIt(_ path: String) {
        guard let row = selected, row.path == path, renaming == nil, menu == nil else { return }
        (newName, renaming) = (row.name, Renaming(row: row))
    }

    /// What the person sees and has chosen.
    struct Spot: Equatable {
        let place: Navigator.Place
        let text: String
        let highlight: String?
        let marks: [String]
        let kind: KindFilter?
        let large: String?
    }

    private var spot: Spot { Spot(place: nav.place, text: nav.text, highlight: selected?.id, marks: marks.map(\.path), kind: kind, large: large) }

    // MARK: Undoing

    /// Whether Command-Z takes back what was just made.
    var undoesMaking: Bool {
        guard case .make? = undoable, work == nil, menu == nil else { return false }
        return renaming.map { newName == $0.row.name } ?? nav.text.isEmpty
    }

    /// By its button too, whatever has been typed or opened since.
    func undoMaking() {
        guard case .make(let made)? = undoable else { return }
        if work != nil { return setNotice(Notice(text: "The last one is not finished yet.")) }
        if renaming != nil { cancelRenaming() }
        closeMenus()
        undoable = nil
        unmake(made)
    }

    func unmake(_ made: [FileWork.Made]) {
        let (asked, unmake) = (session, outside.unmake)
        quickly(wait: .seconds(0), { unmake(made) }) { [weak self] result in
            guard let self else { return }
            let gone = Set(result.done.map(\.from))
            for path in gone { self.usage.value.forget(path) }
            self.marks.removeAll { gone.contains($0.path) }
            self.dropRows(gone)
            guard asked == self.session else { return }
            if let first = result.refused.first {
                let what = gone.isEmpty ? "Nothing was undone." : "Moved \(gone.count) of \(made.count) to the Trash."
                return self.setNotice(Notice(text: "\(first.problem.words((first.path as NSString).lastPathComponent)) \(what)", lasts: true))
            }
            let name = made.count == 1 ? (made[0].path as NSString).lastPathComponent : "\(made.count) new files"
            self.setNotice(Notice(text: "Moved \(name) to the Trash."))
        }
    }
}
