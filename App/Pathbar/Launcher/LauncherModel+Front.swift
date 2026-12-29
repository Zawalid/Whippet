import FileIndex
import Foundation
import PathbarCore

/// The projects open in the app in front. They are looked for as the panel opens, offered when known, and gone with it.
extension LauncherModel {
    struct FrontQuestion {
        /// Which one was asked. The answer to an earlier one is dropped.
        var asked = 0
        var isLooking = false
        /// To go to it at once, where settings ask for that.
        var isForOpening = false
        /// Why nothing was looked for.
        var isOverFinder = false
        /// The person has done something, so the list stays theirs.
        var isTouched = false
        /// What was shown and typed when it was asked.
        var place: Navigator.Place = .start
        var edits = 0
        var isInside = false
        /// The key was pressed before the answer, while this was shown.
        var wantedAt: Navigator.Place?
    }

    /// Returns at once. `isForOpening` is false where a folder was asked for by name, or the panel was already open.
    func lookFront(isForOpening: Bool, isOverFinder: Bool = false) {
        front = nil
        frontQuestion = FrontQuestion(
            asked: frontQuestion.asked + 1, isLooking: !isOverFinder, isForOpening: isForOpening, isOverFinder: isOverFinder,
            place: nav.place, edits: edits, isInside: isInside)
        if !isOverFinder, !findFront(frontQuestion.asked), front == nil { frontQuestion.isLooking = false }
    }

    /// The shortcut brought the keyboard back to a panel that was kept open, maybe from another app.
    func lookFrontAgain(isOverFinder: Bool) {
        lookFront(isForOpening: false, isOverFinder: isOverFinder)
        showFrontOnStart()
    }

    func frontFound(_ found: FrontFound, asked: Int) {
        guard isOpen, asked == frontQuestion.asked else { return }
        let question = frontQuestion
        (frontQuestion.isLooking, frontQuestion.wantedAt) = (false, nil)
        front = found
        if notice == .stillLooking { setNotice(nil) }
        if question.isForOpening, opensInFront(), isUntouched(since: question), let first = found.projects.first, !first.holds(nav.folder), !nav.isPath {
            return open(straight: first, typed: edits == question.edits ? "" : nav.text)
        }
        if question.wantedAt == nav.place { goToFront() }
        showFrontOnStart()
    }

    private func isUntouched(since question: FrontQuestion) -> Bool {
        !question.isTouched && nav.place == question.place && isInside == question.isInside && kind == nil && !isAside && choosing == nil
            && menu == nil && dropMenu == nil && renaming == nil && batch == nil && marks.isEmpty
    }

    /// As over Finder. What was typed meanwhile is meant for it.
    private func open(straight project: FrontProject, typed: String) {
        nav.goIn(project.path)
        if !typed.isEmpty { _ = nav.edit(typed) }
        forgetStart()
        refresh()
    }

    /// The offer comes at the top of the start screen, and what was highlighted stays so.
    private func showFrontOnStart() {
        if nav.listed == nil, nav.query.isEmpty, kind == nil, !isAside, choosing == nil, isSettled { refresh(background: true) }
    }

    /// Where the button and the key lead from here.
    var frontTarget: FrontProject? { batch == nil && !isAside && !nav.isPath ? front?.next(after: nav.folder) : nil }

    /// The key, the button and the action list. Says why when there is nowhere to go.
    func goToFront(_ path: String? = nil) {
        guard let front else {
            if frontQuestion.isLooking {
                frontQuestion.wantedAt = nav.place
                return setNotice(.stillLooking)
            }
            return setNotice(Notice(text: frontQuestion.isOverFinder ? "Over Finder, the panel starts in Finder's folder." : "There is no other app in front."))
        }
        guard let path = path ?? front.next(after: nav.folder)?.path else {
            guard let only = front.projects.first else { return setNotice(Notice(text: "No project was found in \(front.app).")) }
            return setNotice(Notice(text: "You are in \(builder.title(only.path)), the only project open in \(front.app)."))
        }
        closeMenus()
        large = nil
        if preview.isFocused {
            preview.isFocused = false
            focusField()
        }
        dropShelf()
        dropScripts()
        dropHistory()
        let row = LauncherRow(path: path, name: builder.title(path), isFolder: true)
        whenSettled { model in model.act(on: row) { $0.enter(row) } }
    }
}

extension Notice {
    static let stillLooking = Notice(text: "Still looking at the app in front.")
}
