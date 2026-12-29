import FileIndex
import Foundation
import Inside
import WhippetCore

/// Looking inside files: a few of them below the names, or nothing else after Command-F.
extension LauncherModel {
    /// The folder that is looked in. Home is everything.
    private var insideFolder: String? { nav.folder.flatMap { $0 == home ? nil : $0 } }

    private func job(_ outdated: Flag) -> InsideJob {
        InsideJob(home: home, folder: insideFolder, store: inside.keeper.store, rules: inside.keeper.rules, names: search.rules, kind: kind, outdated: outdated)
    }

    /// macOS would ask before it is looked into.
    private var isClosed: Bool { insideFolder.map { !hasFullDiskAccess && ProtectedPlaces.asksPermission($0, home: home) } ?? false }

    // MARK: Below the names

    /// What to look for inside files, where names are listed too.
    var besideNames: InsideQuery? {
        guard inside.isOn, !isInside, choosing == nil, nav.asksForFile, !listsProjects, !isClosed, NewFile.request(nav.query) == nil else { return nil }
        return InsideQuery(InsideTyped(nav.query).words)
    }

    /// Starts looking. The names never wait for it.
    func lookBesideNames(background: Bool) {
        let query = besideNames
        let typed = InsideTyped(nav.query).filter
        let isSame = query != nil && query == finding && beside.folder == insideFolder && beside.kind == kind && beside.filter == typed
        // What was found for other letters stays while the line shown says these too.
        if !isSame { beside.found = beside.folder == insideFolder && beside.kind == kind && beside.filter == typed ? query.flatMap { query in beside.found.map { InsideFound(hits: $0.hits.compactMap { $0.says(query) }, isMore: $0.isMore) } } : nil }
        (finding, beside.folder, beside.kind, beside.filter) = (query, insideFolder, kind, typed)
        beside.outdated.withLock { $0 = true }
        beside.start?.cancel()
        beside.isAwaited = query != nil
        guard let query else { return beside.found = nil }
        let outdated = Flag()
        beside.outdated = outdated
        let job = job(outdated)
        beside.start = Task { [weak self] in
            // Someone who types on needs the Mac for the next letter.
            try? await Task.sleep(for: .milliseconds(background ? 0 : 50))
            guard !Task.isCancelled else { return }
            quickly(wait: .seconds(0), { job.find(query, typed) }) { found in
                guard let self, self.beside.outdated === outdated, !outdated.withLock({ $0 }) else { return }
                (self.beside.found, self.beside.isAwaited) = (found, false)
                self.showBesideNames()
            }
        }
    }

    // MARK: Nothing else

    func toggleInside() {
        guard canFilter else { return }
        isInside.toggle()
        listed(anew: true)
    }

    /// The person wants to see what there is, though not everything is read.
    func showSoFar() {
        showsSoFar = true
        listed(anew: true)
    }

    /// The list for what was typed, made away from the main thread.
    func insideList(outdated: Flag) -> (@Sendable () -> LauncherList) {
        let (builder, folder, progress, text, showsSoFar) = (builder, insideFolder, inside.progress, nav.query, showsSoFar)
        if isClosed, let folder {
            return {
                var list = LauncherList()
                list.empty = builder.closed(folder)
                return list
            }
        }
        guard let query = InsideQuery(InsideTyped(text).words) else {
            return {
                var list = LauncherList()
                list.empty = builder.insideStart(in: folder, progress: progress)
                return list
            }
        }
        finding = query
        var job = job(outdated)
        // Nothing else is waited for here.
        job.patience = .milliseconds(150)
        return { [job] in builder.inside(job.answer(text, query, progress: progress, showsSoFar: showsSoFar)) }
    }

    /// Files were read that may say it.
    func insideChanged() {
        // One look at a time is enough.
        if isInside, isLookingInside { return looksInsideAgain = true }
        guard isOpen, isSettled, !staysAsIs, renaming == nil else { return }
        // A folder is read itself, so what the first reading finds is nothing new there.
        if insideFolder != nil, inside.progress != .ready { return }
        if isInside, canFilter { refresh(background: true) } else if besideNames != nil, !beside.isAwaited { lookBesideNames(background: true) }
    }

    // MARK: Opening

    /// The line Return goes to, when the app that opens this file can.
    func line(for row: LauncherRow) -> Int? {
        guard let hit = row.hit else { return nil }
        let ending = (row.path as NSString).pathExtension.lowercased()
        guard InsideKind.textEndings.contains(ending), endingsWithLines[ending] == true else { return nil }
        // Command-G may have gone on to another.
        return preview.row == row ? preview.line ?? hit.line : hit.line
    }

    /// Asked once for each ending while the panel is open, and not while it is drawn.
    func lookForEditor(of row: LauncherRow) {
        let ending = (row.path as NSString).pathExtension.lowercased()
        guard row.hit != nil, InsideKind.textEndings.contains(ending), endingsWithLines[ending] == nil else { return }
        endingsWithLines[ending] = false
        let (goes, path) = (outside.goesToLine, row.path)
        quickly(wait: .seconds(0), { goes(path) }) { [weak self] in self?.endingsWithLines[ending] = $0 }
    }

    func openInside(_ row: LauncherRow) {
        if let line = line(for: row) { leave([row]) { try await $0.openAt(row.path, line) } } else { leave([row]) { try await $0.open(row.path, nil) } }
    }

    /// Every word in a picture.
    func copyText(of row: LauncherRow) {
        act(on: row) { model in
            model.setNotice(Notice(text: "Reading \(row.name)\u{2026}", lasts: true))
            let (path, asked) = (row.path, model.session)
            quickly(wait: .seconds(0), { FileText.read(path) ?? "" }) { [weak model] text in
                guard let model, asked == model.session else { return }
                guard !text.isEmpty else { return model.setNotice(Notice(text: "No text was found in \(row.name).")) }
                model.record(row, opened: true)
                model.outside.copy(.text(text))
                model.setNotice(Notice(text: "Copied the text in \(row.name)."))
            }
        }
    }
}

/// What is known of the files that say it, while names are listed.
struct BesideNames {
    var found: InsideFound?
    var folder: String?
    var kind: KindFilter?
    var filter: SearchFilter?
    /// Still being looked for.
    var isAwaited = false
    var outdated = Flag()
    var start: Task<Void, Never>?
    /// Names were not found, and what files say is waited for before saying so.
    var held: ListJob.Outcome?
}
