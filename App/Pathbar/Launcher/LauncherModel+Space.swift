import FileIndex
import PathbarCore

/// The list by the room things take: what is in the folder, the largest files below it, or what builds left behind.
extension LauncherModel {
    /// Said at the bottom while the list is by size.
    struct SpaceBar: Equatable {
        enum Button { case stop, goOn }

        var foot: LauncherList.Foot
        var button: Button?
    }

    /// It is what the list shows now. A search, a kind or a path being written comes before it.
    var listsSpace: Bool { space != nil && choosing == nil && kind == nil && !isInside && !nav.isPath && nav.folder != nil && nav.query.isEmpty }

    /// The three ways one after the other, beginning with what is in the folder.
    func showLargest() {
        if isAskingFinder { return whenSettled { $0.showLargest() } }
        guard choosing == nil, !nav.isPath else { return }
        let isListed = listsSpace
        // Everywhere is no folder, but home is.
        if nav.folder == nil {
            guard nav.text.isEmpty else { return }
            nav.goIn(home)
            contents = nil
        }
        show(space: isListed ? space?.next : .here)
    }

    /// Nil goes back to the order the folder had.
    func show(space view: SpaceView?) {
        guard view != space || view != nil && laidOut.view != view else { return }
        if view != nil, !nav.text.isEmpty {
            _ = nav.edit("")
            focusToken += 1
            selection = nil
        }
        if view != nil { (kind, isInside) = (nil, false) }
        (space, isSpaceUsed) = (view, false)
        listed(anew: true)
    }

    /// From the action list: that folder, by what is in it.
    func showSpace(in row: LauncherRow) {
        dropShelf()
        if row.path != nav.folder {
            record(row, opened: false)
            nav.goIn(row.path)
            contents = nil
        }
        space = nil
        show(space: .here)
    }

    var spaceJob: SpaceJob? {
        guard listsSpace, let folder = nav.folder, let space, hasFullDiskAccess || !ProtectedPlaces.asksPermission(folder, home: home) else { return nil }
        // Only the list that is there can keep its order.
        return SpaceJob(weighing: weighings.weighing(folder), view: space, order: isSpaceUsed && laidOut.view == space && laidOut.this?.path == folder ? rows.map(\.path) : nil)
    }

    /// More is known. Lists that come faster than they can be made are made once.
    func spaceChanged() {
        guard isOpen, listsSpace else { return }
        guard isSettled, spaceListing == nil else { return listsSpaceAgain = true }
        refresh(background: true)
    }

    /// It was made, also when nobody wants it any more.
    func spaceListed(_ listing: Int) {
        if spaceListing == listing {
            spaceListing = nil
            weighMarks()
        }
        guard spaceListing == nil, listsSpaceAgain, isSettled else { return }
        listsSpaceAgain = false
        spaceChanged()
    }

    /// Whether these were read again since they changed here.
    var isSpaceBehind: Bool { listsSpace && nav.folder.flatMap(weighings.known)?.isUpdating == true }

    // MARK: The bottom

    var spaceBar: SpaceBar? {
        _ = laid
        guard listsSpace, let view = laidOut.view, let folder = laidOut.this?.path else { return nil }
        guard let weighing = weighings.known(folder) else { return nil }
        if marks.count > 1 { return SpaceSheet.marked(current(marks), free: freedByMarks).map { SpaceBar(foot: $0) } }
        return laidOut.foot.map { SpaceBar(foot: $0, button: weighing.phase == .stopped ? .goOn : weighing.isUnderWay(view) ? .stop : nil) }
    }

    func press(_ button: SpaceBar.Button) {
        guard let folder = nav.folder, let weighing = weighings.known(folder) else { return }
        switch button {
        case .stop: weighing.stop(.stopped)
        case .goOn: weighings.run(weighing)
        }
        spaceChanged()
    }

    /// What is known about the marked ones together.
    struct MarkedSpace: Sendable {
        var paths: [String]
        var free: Int64?
        /// Of those that are not in the list now.
        var weights: [String: SpaceWeigher.Weight]
    }

    private var freedByMarks: Int64? { markedSpace.flatMap { $0.paths == marks.map(\.path) ? $0.free : nil } }

    /// Adds them up again, which with copies among them is more than a sum.
    func weighMarks() {
        guard marks.count > 1, listsSpace, let folder = nav.folder, let weigher = weighings.known(folder)?.weigher else { return }
        let (paths, listed) = (marks.map(\.path), Set(rows.map(\.path)))
        quickly(wait: .seconds(0), {
            MarkedSpace(paths: paths, free: weigher.free(of: FileWork.outermost(paths)), weights: weigher.weights(of: paths.filter { !listed.contains($0) }))
        }) { [weak self] found in
            guard let self, self.marks.map(\.path) == found.paths else { return }
            self.markedSpace = found
            self.followHighlight()
        }
    }

    /// With what is known of them now. They may have been marked while it was weighed.
    func current(_ marked: [LauncherRow]) -> [LauncherRow] {
        let known = Dictionary(rows.map { ($0.path, $0) }) { first, _ in first }
        return marked.map { row in
            var row = row
            if let facts = known[row.path]?.space { row.space = facts } else if let weight = markedSpace?.weights[row.path] { row.space?.weight = weight }
            return row
        }
    }

    /// "3 folders", and what comes free once the Trash is emptied. Nil where that is not known.
    func freed(by rows: [LauncherRow]) -> LauncherList.Foot? {
        guard listsSpace else { return nil }
        let known = current(rows)
        guard known.allSatisfy({ $0.space?.weight.isDone == true && $0.space?.weight.isFreeKnown == true }) else { return nil }
        let kind = known.allSatisfy(\.isFolder) ? "folders" : known.contains(where: \.isFolder) ? "items" : "files"
        let together = rows.map(\.path) == marks.map(\.path) ? freedByMarks : nil
        let size = known.count == 1 ? known[0].space.map { SpaceWords.size($0.weight.free) } : SpaceSheet.marked(known, free: together)?.strong
        let isNothing = known.allSatisfy { $0.space?.weight.free == 0 } && (together ?? 0) == 0
        return size.map { LauncherList.Foot(rows.count == 1 ? rows[0].name : "\(rows.count) \(kind)", isNothing ? "Emptying it frees nothing" : "\($0) free once emptied") }
    }

    /// What is asked about the highlighted one for the preview.
    var spaceQuestion: SpaceQuestion? {
        guard listsSpace, let view = laidOut.view, let whole = laidOut.this, let weighing = weighings.known(whole.path) else { return nil }
        return SpaceQuestion(weigher: weighing.weigher, whole: whole, view: view, free: freedByMarks)
    }
}

struct SpaceQuestion: Sendable, Equatable {
    let weigher: SpaceWeigher
    let whole: LauncherRow
    let view: SpaceView
    /// Of the marked ones together.
    let free: Int64?

    static func == (one: Self, other: Self) -> Bool { one.weigher === other.weigher && one.whole == other.whole && one.view == other.view && one.free == other.free }

    /// Reads nothing but when it last changed.
    func sheet(_ row: LauncherRow, home: String) -> SpaceSheet {
        // An app is a folder on the disk, though not one to go into.
        let isGroup = row.isFolder || weigher.has(row.path)
        return SpaceSheet(
            row, in: whole, view, parts: isGroup ? weigher.parts(of: row.path, 5) : [], isGroup: isGroup,
            changed: ItemFacts.read(row.path)?.changed, home: home)
    }
}
