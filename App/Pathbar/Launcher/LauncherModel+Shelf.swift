import FileIndex
import Foundation
import PathbarCore

/// Files gathered from several places, to be moved, copied or shared together. What is on it is in `Shelf`, and is kept with
/// the other lists. Everything done with it is what is done with marked files.
extension LauncherModel {
    /// The shelf, listed in place of the files.
    struct ShelfPage {
        /// Narrows it by name.
        var text = ""
        /// Marked, but out of sight while typing leaves them out. Nothing is done with what cannot be seen.
        var hidden: [LauncherRow] = []
        var back: Back
        /// Those the disk has not answered for yet, which are marked once it does.
        var awaited: Set<String> = []
    }

    enum ShelfStep {
        case put([String])
        case took(Shelf.Memory)
    }

    // MARK: What is on it

    /// Whether it can be had now. A disk that has not answered counts as not.
    private func isHere(_ item: Shelf.Item) -> Bool { shelfStates[item.path]?.isThere ?? Shelf.disk(of: item.path).isEmpty }

    /// Those that can be had, which are the ones counted and acted on.
    var shelfRows: [LauncherRow] { shelved.filter(isHere).map { LauncherRow(path: $0.path, name: $0.name, isFolder: $0.isFolder) } }

    /// It may have another path for something, since a rename or a move.
    func shelfChanged() {
        let items = usage.value.shelf.items
        if items != shelved {
            shelved = items
            usage.save()
            if shelfPage != nil { refresh(background: true) }
        }
        checkShelf()
    }

    /// Asks the disks what is still there. Each disk answers by itself, so that a slow one holds back only its own rows.
    func checkShelf() {
        guard isOpen, !shelved.isEmpty else { return }
        for (disk, paths) in Dictionary(grouping: shelved.map(\.path), by: Shelf.disk) {
            // Asked already, and maybe about an earlier state: it is asked once more afterwards.
            if disksAsked[disk] != nil {
                disksAsked[disk] = true
                continue
            }
            disksAsked[disk] = false
            let (home, hasAccess) = (home, hasFullDiskAccess)
            quickly(wait: disk.isEmpty ? .milliseconds(40) : .seconds(0), {
                Dictionary(paths.map { ($0, Shelf.look(at: $0, home: home, hasAccess: hasAccess)) }) { first, _ in first }
            }) { [weak self] found in
                guard let self else { return }
                let again = self.disksAsked.removeValue(forKey: disk) == true
                self.learn(found)
                if again { self.checkShelf() }
            }
        }
    }

    private func learn(_ found: [String: Shelf.State]) {
        guard found.contains(where: { shelfStates[$0.key] != $0.value }) else { return }
        shelfStates.merge(found) { _, new in new }
        guard isOpen, let page = shelfPage else { return }
        marks.removeAll { shelfStates[$0.path]?.isThere == false }
        refresh(background: true)
        let arrived = page.awaited.filter { found[$0] != nil }
        shelfPage?.awaited.subtract(arrived)
        marks += rows.filter { arrived.contains($0.path) && $0.exists && !isMarked($0) }
        followHighlight()
    }

    // MARK: Putting on and taking off

    static func canShelve(_ row: LauncherRow) -> Bool { (row.isItem || row.kind == .thisFolder) && row.path != "/" }

    /// Command-B: what is marked or highlighted goes on, or comes off when all of it is on. On the shelf's own page it takes
    /// off the highlighted one.
    func toggleShelved() {
        if shelfPage != nil { return takeOffHighlighted() }
        let rows = targets
        guard !rows.isEmpty, rows.allSatisfy(Self.canShelve) else { return setNotice(Notice(text: "Only files and folders go on the shelf.")) }
        let paths = rows.map(\.path)
        if usage.value.shelf.holds(paths) { takeOff(paths) } else { putOnShelf(rows) }
    }

    func putOnShelf(_ rows: [LauncherRow]) {
        guard rows.allSatisfy(Self.canShelve) else { return setNotice(Notice(text: "Only files and folders go on the shelf.")) }
        act(onAll: rows) { model in
            let isMarked = !model.marks.isEmpty && rows.allSatisfy(model.isMarked)
            model.put(rows.map { Shelf.Item(path: $0.path, isFolder: $0.isFolder) }, named: Self.name(rows))
            if isMarked {
                (model.marks, model.run) = ([], nil)
                model.followHighlight()
            }
        }
    }

    /// Rows of the list, or files from another app, let go on the button.
    func dropOnShelf(_ paths: [String]) {
        isDraggingRows = false
        let paths = paths.filter { $0 != "/" }, asked = session
        guard !paths.isEmpty else { return }
        quickly(wait: .milliseconds(120), {
            paths.filter { exists($0) }.map { Shelf.Item(path: $0, isFolder: isFolder($0)) }
        }) { [weak self] items in
            guard let self, asked == self.session, !items.isEmpty else { return }
            let isMarked = self.shelfPage == nil && Set(items.map(\.path)) == self.markedPaths
            self.put(items, named: items.count == 1 ? items[0].name : "\(items.count) items")
            if isMarked { (self.marks, self.run) = ([], nil) }
            self.followHighlight()
        }
    }

    private func put(_ items: [Shelf.Item], named name: String) {
        var shelf = usage.value.shelf
        let added = shelf.add(items)
        usage.value.shelf = shelf
        shelfChanged()
        let words = shelf.words(added, of: name), isNew = !added.paths.isEmpty
        if isNew { undoable = .shelf(.put(added.paths), then: undoable) }
        setNotice(Notice(text: words.text, detail: words.detail, undoes: isNew, lasts: isNew))
    }

    /// Off the shelf. The files stay where they are.
    func takeOff(_ paths: [String], isClearing: Bool = false) {
        var shelf = usage.value.shelf
        let memory = shelf.take(paths)
        guard !memory.isEmpty else { return }
        usage.value.shelf = shelf
        if shelfPage != nil {
            let gone = Set(memory.paths)
            marks.removeAll { gone.contains($0.path) }
        }
        shelfChanged()
        undoable = .shelf(.took(memory), then: undoable)
        let words = shelf.words(taken: memory)
        setNotice(Notice(text: isClearing ? "Cleared the shelf." : words.text, detail: isClearing ? nil : words.detail, undoes: true, lasts: true))
        followHighlight()
    }

    func clearShelf() { takeOff(shelved.map(\.path), isClearing: true) }

    func takeOffHighlighted() {
        if let row = selected, row.takesOff { takeOff([row.path]) }
    }

    /// The small sign at the end of a row.
    func clickSign(_ index: Int) {
        if menu != nil || dropMenu != nil || asking != nil { return closeMenus() }
        if renaming != nil { return cancelRenaming() }
        if isSettled, rows.indices.contains(index) { takeOff([rows[index].path]) }
    }

    func undo(_ step: ShelfStep, then before: Undo?) {
        closeMenus()
        undoable = before
        var shelf = usage.value.shelf
        let words: String
        switch step {
        case .put(let paths):
            shelf.take(paths)
            words = "Took \(paths.count == 1 ? (paths[0] as NSString).lastPathComponent : "\(paths.count)") off the shelf again."
        case .took(let memory):
            shelf.restore(memory)
            let paths = memory.paths
            words = "Put \(paths.count == 1 ? (paths[0] as NSString).lastPathComponent : "\(paths.count)") back on the shelf."
        }
        usage.value.shelf = shelf
        if shelfPage != nil, case .put(let paths) = step { marks.removeAll { paths.contains($0.path) } }
        shelfChanged()
        if shelfPage != nil, case .took(let memory) = step {
            let back = Set(memory.paths)
            marks += rows.filter { back.contains($0.path) && $0.exists && !isMarked($0) }
        }
        setNotice(Notice(text: words))
        followHighlight()
    }

    // MARK: The page

    func toggleShelf() {
        if shelfPage != nil { return leaveShelf() }
        whenSettled { $0.showShelf() }
    }

    func showShelf() {
        guard shelfPage == nil, choosing == nil, batch == nil else { return }
        closeMenus()
        large = nil
        if preview.isFocused { stepOut() }
        setNotice(nil)
        // From the scripts or the history, back leads to where those were opened from.
        var back = here
        if let old = dropScripts() ?? dropHistory() {
            back = old
            (nav, kind, isInside, space) = (old.nav, old.kind, old.isInside, old.space)
        }
        (kind, isInside, space) = (nil, false, nil)
        nav = Navigator(home: home)
        contents = nil
        marks = []
        shelfPage = ShelfPage(back: back, awaited: Set(shelved.map(\.path).filter { shelfStates[$0] == nil }))
        focusToken += 1
        selection = nil
        forgetStart()
        refresh()
        marks = rows.filter(\.exists)
        followHighlight()
        checkShelf()
    }

    /// Without it: the caller says where to go.
    @discardableResult
    func dropShelf() -> Back? {
        guard let old = shelfPage else { return nil }
        if preview.isFocused { stepOut() }
        (shelfPage, contents) = (nil, nil)
        marks = old.back.marks
        (nav, kind, isInside, space) = (old.back.nav, old.back.kind, old.back.isInside, old.back.space)
        return old.back
    }

    /// Back to where the person was.
    func leaveShelf() {
        guard let back = dropShelf() else { return }
        go(to: back.nav, highlight: back.highlight)
    }

    var shelfList: LauncherList {
        guard let page = shelfPage else { return LauncherList() }
        return builder.shelf(usage.value.shelf, states: shelfStates, typed: page.text.trimmingCharacters(in: .whitespaces))
    }

    /// Returns what the field should hold.
    func editedShelf(_ new: String) -> String {
        let marked = Set((marks + (shelfPage?.hidden ?? [])).map(\.path))
        shelfPage?.text = new
        refresh()
        let seen = Set(rows.map(\.path))
        marks = rows.filter { marked.contains($0.path) && $0.exists }
        shelfPage?.hidden = shelfRows.filter { marked.contains($0.path) && !seen.contains($0.path) }
        run = nil
        followHighlight()
        return new
    }

    /// Nil when the key does what it always does.
    func handleShelf(_ key: LauncherKey) -> Bool? {
        switch key {
        case .close: if large != nil { large = nil } else { leaveShelf() }
        case .up: leaveShelf()
        case .erase(let isHeld):
            if !fieldText.isEmpty { return false }
            if !isHeld { leaveShelf() }
        // These are for the files.
        case .editPath, .newest, .largest, .inside, .showAs, .scripts:
            leaveShelf()
            return nil
        case .history, .overview, .resize: break
        case .actions:
            whenSettled { model in
                if !model.targets.isEmpty { return model.openMenu(for: model.targets) }
                // One that is gone can only be taken off.
                if let row = model.selected { model.open(ActionMenu(rows: [row], actions: model.offeringShelf([], for: [row]))) }
            }
        default: return nil
        }
        return true
    }

    // MARK: Bringing it somewhere

    /// The folder what is on the shelf can be brought to: the one shown, or on its page the one it was opened from.
    var shelfDestination: String? {
        guard choosing == nil, batch == nil, scripts == nil, history == nil else { return nil }
        let place = shelfPage?.back.nav ?? nav
        return place.isPath ? nil : place.folder
    }

    /// `the 3`, or the name of the only one.
    private var shelfWords: String {
        let rows = shelfRows
        return rows.count == 1 ? rows[0].name : "the \(rows.count)"
    }

    var bringActions: [ItemAction] {
        guard let folder = shelfDestination, !shelfRows.isEmpty else { return [] }
        let name = shelfPage == nil ? nil : builder.title(folder)
        return [false, true].map { .shelfHere(isCopy: $0, what: shelfWords, folder: name) }
    }

    func bringFromShelf(isCopy: Bool) {
        let rows = shelfRows
        guard let folder = shelfDestination else { return }
        if rows.isEmpty { return setNotice(Notice(text: "Nothing on the shelf can be reached now.")) }
        if work != nil { return setNotice(Notice(text: "The last one is not finished yet.")) }
        if !isCopy, let row = rows.first(where: { ProtectedPlaces.mustStay($0.path, home: home) }) {
            return setNotice(Notice(text: "macOS needs \(row.name) where it is."))
        }
        closeMenus()
        setNotice(nil)
        transfer(rows, into: LauncherRow(kind: .thisFolder, path: folder, name: builder.title(folder), isFolder: true), isCopy: isCopy, isFromShelf: true)
    }

    // MARK: The action list

    /// What the list says about the shelf, among the other actions.
    func offeringShelf(_ actions: [ItemAction], for rows: [LauncherRow]) -> [ItemAction] {
        var all = actions
        let middle = { all.firstIndex { if case .copyPath = $0 { true } else { false } } ?? all.count }
        if shelfPage != nil {
            var off: [ItemAction] = []
            if let row = selected, row.takesOff { off.append(.takeOff(row.name)) }
            // Some of them, and not only the highlighted one.
            if rows.count < shelved.count, rows.count > 1 || rows.first?.path != selected?.path { off.append(.shelve(false)) }
            all.insert(contentsOf: off + [.clearShelf], at: middle())
            all.insert(contentsOf: bringActions, at: all.firstIndex(of: .trash) ?? all.count)
        } else {
            if rows.count == 1, rows[0].kind == .thisFolder { all.insert(contentsOf: bringActions, at: min(1, all.count)) }
            if !shelved.isEmpty, rows.allSatisfy(Self.canShelve) { all.insert(.showShelf, at: middle()) }
        }
        return all
    }
}
