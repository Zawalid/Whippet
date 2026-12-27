import AppKit
import PathbarCore

/// The list shown as pictures. The same rows with the same actions, only placed beside each other.
extension LauncherModel {
    // MARK: When

    /// What remembers whether it is shown as pictures: a folder, or every search for pictures. Nil where that is not offered.
    var viewed: String? { choosing != nil || isAside || nav.isPath ? nil : kind == .pictures ? "pictures" : nav.folder }

    /// Chosen for this folder, or else by what is in it.
    var wantsGrid: Bool {
        // Sizes are read one below the other.
        guard let viewed, !listsSpace else { return false }
        return layout.isAsPictures(viewed) ?? (kind == .pictures || suits(viewed))
    }

    var isGrid: Bool { layout.isGrid }

    /// Arrows go to the left and right too, unless they are for a name that is being written or there are only lines to read.
    var goesFourWays: Bool { isGrid && hasTiles && batch == nil && renaming == nil && menu == nil && dropMenu == nil && !rows.isEmpty }

    func show(asPictures isOn: Bool) {
        guard let viewed, isOn != isGrid else { return }
        layout.show(viewed, asPictures: isOn)
        if space != nil { return show(space: nil) }
        setNotice(nil)
        layout.isGrid = isOn
        arrange(always: true)
    }

    func resizePictures(larger: Bool) {
        guard isGrid, let size = PictureGrid.size(after: layout.pictureSize, larger: larger, across: gridWidth, isBeside: layout.isPreviewShown, showsLines: isInside) else { return }
        layout.use(pictureSize: size)
        arrange(always: true)
    }

    // MARK: Places

    /// What is free on each side of the pictures.
    var gridEdges: (left: CGFloat, right: CGFloat) { layout.isPreviewShown ? (12, 8) : (14, 14) }
    var gridWidth: CGFloat { layout.list - gridEdges.left - gridEdges.right }

    // MARK: Moving

    /// By way of the folder itself, as in the list.
    func goSideways(_ step: Int) {
        setNotice(nil)
        column = nil
        let first = this == nil ? 0 : LauncherList.folderItself
        let next = highlighted + step
        highlight(next < first ? rows.count - 1 : next >= rows.count ? first : next)
    }

    /// The nearest picture in the next row, and past the last one the folder itself. A page is a screen of rows, which stops there.
    func goUpOrDown(_ step: Int) {
        let isDown = step > 0
        guard abs(step) > 1 else {
            if let next = neighbour(down: isDown) { return highlight(next) }
            // From the folder itself it goes on at the other end.
            let first = this == nil || isOnFolder ? 0 : LauncherList.folderItself
            let last = this == nil || isOnFolder ? rows.count - 1 : LauncherList.folderItself
            column = nil
            return highlight(isDown ? first : last)
        }
        let rowsInSight = max(Int((layout.size.height - LauncherPanel.stripHeight - Theme.footerInset) / (tile?.height ?? Theme.rowHeight)), 1)
        var index = highlighted
        for _ in 0..<rowsInSight { index = neighbour(of: index, down: isDown) ?? index }
        highlight(isOnFolder ? 0 : index)
    }

    private func neighbour(of index: Int? = nil, down: Bool) -> Int? {
        let index = index ?? highlighted
        guard let line = line(of: index) else { return nil }
        // Kept while going up and down, so that a short row does not lead to another column.
        let across = column ?? line.x + (line.width ?? gridWidth) / 2
        column = across
        // Far enough around it for the next row, since a folder may hold thousands.
        let reach = 2 * (tile?.columns ?? 1) + 1
        let around = max(index - reach, 0)..<min(index + reach + 1, rows.count)
        let places = around.compactMap { self.line(of: $0) }.map { CGRect(x: $0.x, y: $0.y, width: $0.width ?? gridWidth, height: $0.height) }
        return PictureGrid.next(from: index - around.lowerBound, down: down, across: across, in: places).map { $0 + around.lowerBound }
    }

    // MARK: Marking

    func markRun(down: Bool) { markRun(to: neighbour(down: down) ?? highlighted, keepsColumn: true) }

    /// Everything from where Shift was first held to here is marked, and what is left behind on the way back is not any more.
    func markRun(to target: Int, keepsColumn: Bool = false) {
        guard let here = selected, here.isItem, rows.indices.contains(target) else { return }
        setNotice(nil)
        if !keepsColumn { column = nil }
        // Marks may have changed since, or the panel was closed.
        if run?.end != here.id || run?.after != marks { run = (here.id, here.id, marks, marks) }
        guard let started = run, let start = rows.firstIndex(where: { $0.id == started.start }) else { return run = nil }
        let known = Set(started.before.map(\.path))
        marks = started.before + rows[min(start, target)...max(start, target)].filter { $0.isItem && !known.contains($0.path) }
        highlight(target)
        run?.end = rows[target].id
        run?.after = marks
        followHighlight()
    }

    // MARK: What is made

    /// The pictures in sight first, then those one screen further on either side.
    func wantPictures(from top: CGFloat, visible: CGFloat, scale: CGFloat) {
        guard isGrid, isOpen, let tile else { return }
        func rows(_ from: CGFloat, _ to: CGFloat) -> [LauncherRow] {
            lines(from: from, to: to).compactMap { if case .tile(let row, _, _) = $0.content { row } else { nil } }
        }
        pictures.want(rows(top, top + visible), next: rows(top + visible, top + 2 * visible) + rows(top - visible, top), side: SmallPictures.side(for: tile.cell.size, scale: scale), finding: isInside ? finding : nil)
    }

    // MARK: The footer

    /// About the highlighted one, or the marked ones together. Beside the preview that says all of this already.
    var about: (name: String, facts: [String])? {
        guard isGrid, !layout.isPreviewShown, empty == nil else { return nil }
        _ = pictures.arrivals
        func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file, spellsOutZero: false)) }
        if marks.count > 1 {
            let files = marks.filter { !$0.isFolder }
            let known = files.compactMap { pictures[$0.path]?.bytes }
            // Folders are not counted, so with one among them nothing is said. How many there are is said beside it.
            return files.count == marks.count && known.count == files.count ? (size(known.reduce(0, +)) + " together", []) : nil
        }
        guard let row = marks.first ?? selected, row.isItem else { return nil }
        guard !row.isFolder, let small = pictures[row.path] else { return (row.name, []) }
        return (row.name, [small.isCloudOnly ? "Only in the cloud" : small.dimensions, small.bytes > 0 ? size(small.bytes) : nil].compactMap(\.self))
    }
}
