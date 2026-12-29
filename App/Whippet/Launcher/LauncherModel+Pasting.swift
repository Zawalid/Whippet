import Foundation
import WhippetCore

/// What was copied, as a new file in a folder. The rules about what it becomes are in `Pasted`.
extension LauncherModel {
    // MARK: What there is to paste

    /// While the panel is open, since something may be copied elsewhere while it is kept open.
    func watchClipboard() {
        forgetClipboard()
        copiedWatch = Task { [weak self] in
            while !Task.isCancelled {
                self?.lookAtClipboard()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    func forgetClipboard() {
        copiedWatch?.cancel()
        (copiedWatch, copiedSeen, copiedOffer) = (nil, nil, nil)
    }

    /// Only asks what kind of thing was copied, never what it is.
    func lookAtClipboard() {
        guard isOpen else { return }
        let count = outside.clipboard.count()
        guard count != copiedSeen else { return }
        copiedSeen = count
        offer(Pasted.offer(outside.clipboard.types(), isLink: false))
        guard copiedOffer?.kind == .text else { return }
        let isLink = outside.clipboard.isLink
        Task { [weak self] in
            guard await isLink(), let self, self.copiedSeen == count else { return }
            self.offer(Pasted.offer(self.outside.clipboard.types(), isLink: true))
        }
    }

    private func offer(_ new: Pasted.Offer?) {
        if copiedOffer != new { copiedOffer = new }
        offerOnScreen()
    }

    /// The panel has the keyboard again, or a choice was made: something else may have been copied meanwhile.
    func offerAgain() {
        lookAtClipboard()
        offerOnScreen()
    }

    private func offerOnScreen() {
        guard isOpen, isSettled, let empty = shown.empty, rows.isEmpty, empty.takesFiles else { return }
        show(offeringCopied(empty))
    }

    func offeringCopied(_ screen: EmptyScreen) -> EmptyScreen {
        screen.takesFiles ? screen.offering(copied: outside.clipboard.files(), or: copiedOffer) : screen
    }

    /// The folder a paste goes into. Nil outside of one, and while something else is listed.
    var pasteFolder: String? { choosing == nil && !isAside && batch == nil ? nav.listed : nil }

    /// What the button at the bottom says. Nil when there is none, or the screen offers it already.
    var pasteButton: String? {
        // Marked files and a list by size have the bottom to themselves.
        guard let folder = pasteFolder, renaming == nil, marks.isEmpty, spaceBar == nil, empty?.choices.contains(where: { $0.action == .pasteAsFile }) != true else { return nil }
        // Something is nearly always copied, so it is offered once, and not when it was only a path from here.
        if let used = copiedUsed, used.count == copiedSeen, used.folder == folder { return nil }
        return copiedOffer?.isOurs == true ? nil : copiedOffer?.kind.title
    }

    // MARK: Pasting

    /// For a key, a click or a choice, which is when it may be read.
    func pasteAsFile(into chosen: String? = nil) {
        guard let folder = chosen ?? pasteFolder else {
            return setNotice(Notice(text: choosing != nil ? "Choose the folder first, or press Escape." : "Go into a folder to paste there."))
        }
        lookAtClipboard()
        let types = outside.clipboard.types()
        guard let offer = Pasted.offer(types, isLink: false) else {
            return setNotice(Notice(text: Pasted.isPrivate(types) ? "What was copied is marked private, so it is not written to a file." : "Nothing copied can become a file."))
        }
        if offer.kind == .files {
            if empty?.takesFiles == true, folder == this?.path { return pasteFiles() }
            return setNotice(Notice(text: "Copied files are only pasted into an empty folder. Use Copy to."))
        }
        guard hasFullDiskAccess || !ProtectedPlaces.asksPermission(folder, home: home) else { return setNotice(Notice(text: "macOS keeps \(builder.title(folder)) closed.")) }
        if work != nil { return setNotice(Notice(text: "The last one is not finished yet.")) }
        let copied: Pasted.Copied? = if offer.kind == .picture {
            Pasted.pictureType(types).flatMap { type in outside.clipboard.picture(type).map { .picture($0, type: type) } }
        } else {
            outside.clipboard.text().map { .text($0) }
        }
        guard let copied else { return setNotice(Notice(text: Pasted.Failure.unreadable.words)) }
        let (asked, place, paste, date, seen) = (session, spot, outside.paste, outside.now(), copiedSeen)
        setNotice(nil)
        let (progress, isStopped) = begin(Work(title: offer.kind == .picture ? "Pasting the picture" : "Pasting the text"))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = paste(copied, folder, date, progress, isStopped)
            DispatchQueue.main.async { self?.pasted(result, of: seen, session: asked, place) }
        }
    }

    private func pasted(_ result: Result<Pasted.Made, Pasted.Failure>, of seen: Int?, session asked: Int, _ place: Spot) {
        (work, stopWork) = (nil, nil)
        defer { workEnded?() }
        switch result {
        case .failure(let failure):
            let notice = Notice(text: failure.words, lasts: true)
            if isOpen { setNotice(notice) } else { lateNotice = notice }
        case .success(let made):
            let path = made.file.path, name = (path as NSString).lastPathComponent
            filesChanged([path])
            copiedUsed = seen.map { ($0, (path as NSString).deletingLastPathComponent) }
            let notice = Notice(text: "Made \(name)", detail: Making.size(made.bytes), undoes: isOpen && asked == session, lasts: true)
            // Said when the panel is next opened, if it is closed now.
            guard isOpen else { return lateNotice = notice }
            guard asked == session else {
                look(again: [path])
                return setNotice(notice)
            }
            undoable = .make([made.file])
            // Someone who went on to something else is not taken away from it.
            guard spot == place, menu == nil, dropMenu == nil, renaming == nil, choosing == nil else {
                look(again: [path])
                return setNotice(notice)
            }
            show([LauncherRow(path: path, name: name, isFolder: false)], path, isPicture: false)
            setNotice(notice)
            whenSettled { $0.nameIt(path) }
        }
    }
}
