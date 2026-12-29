import AppKit
import PathbarCore

/// Handing files to AirDrop, Mail and the other places. What can be handed over is in `Sharing`.
extension LauncherModel {
    private static func isShareable(_ row: LauncherRow) -> Bool { row.isItem || row.kind == .thisFolder }

    /// Whether the button at the bottom is there.
    var offersSharing: Bool {
        let rows = targets
        return (!isAside || shelfPage != nil) && choosing == nil && !rows.isEmpty && rows.allSatisfy(Self.isShareable)
    }

    /// For the button and the key: the page of places at once.
    func startSharing() {
        guard offersSharing else { return }
        perform(.share, targets)
    }

    /// Does this with what would be handed over, or says why nothing can be.
    private func look(at rows: [LauncherRow], _ then: @escaping @MainActor (LauncherModel, [String]) -> Void) {
        act(onAll: rows) { model in
            let (paths, home, hasAccess, isCloudOnly, asked) = (rows.map(\.path), model.home, model.hasFullDiskAccess, model.outside.isCloudOnly, model.session)
            quickly({ Sharing.look(paths, home: home, hasAccess: hasAccess, isCloudOnly: isCloudOnly) }) { [weak model] answer in
                guard let model, asked == model.session else { return }
                switch answer {
                case .success(let found): then(model, found)
                case .failure(let problem):
                    model.closeMenus()
                    model.setNotice(Notice(text: problem.words))
                }
            }
        }
    }

    /// The page of places, in the menu that is open.
    func showPlaces(_ rows: [LauncherRow]) {
        look(at: rows) { model, paths in
            guard model.menu?.rows == rows else { return }
            let places = Sharing.ordered(model.outside.places(paths))
            model.changeMenu { $0.showPlaces(places) }
        }
    }

    /// The same, in a menu of its own.
    func openMenu(_ new: ActionMenu, thenPlaces rows: [LauncherRow]) {
        look(at: rows) { model, paths in
            guard model.targets == rows else { return }
            model.preview.isFocused = false
            model.large = nil
            var menu = new
            menu.showPlaces(Sharing.ordered(model.outside.places(paths)))
            model.open(menu)
        }
    }

    /// Once something is typed among the actions, the places are found there too.
    func learnPlaces() {
        guard let menu, menu.places == nil, menu.offers(.share) else { return }
        let rows = menu.rows
        look(quietly: rows) { model, places in
            guard model.menu?.rows == rows else { return }
            model.changeMenu { $0.learn(places: places) }
        }
    }

    /// Nothing is said when they cannot be shared: it was not asked for.
    private func look(quietly rows: [LauncherRow], _ then: @escaping @MainActor (LauncherModel, [Sharing.Place]) -> Void) {
        let (paths, home, hasAccess, isCloudOnly, asked) = (rows.map(\.path), home, hasFullDiskAccess, outside.isCloudOnly, session)
        quickly(wait: .seconds(0), { try? Sharing.look(paths, home: home, hasAccess: hasAccess, isCloudOnly: isCloudOnly).get() }) { [weak self] found in
            guard let self, asked == self.session, let found else { return }
            then(self, Sharing.ordered(self.outside.places(found)))
        }
    }

    func send(to place: Sharing.Place, _ rows: [LauncherRow]) {
        look(at: rows) { model, paths in
            let name = Self.name(rows)
            guard model.outside.share(place, paths, model.ended(place, name)) else { return model.setNotice(Notice(text: Sharing.cannotTake(place, name))) }
            for row in rows { model.record(row, opened: true) }
            // Also a panel that was kept open: it would lie over the window.
            model.close()
        }
    }

    func pickPlace(_ rows: [LauncherRow]) {
        look(at: rows) { model, paths in
            let asked = model.session
            model.isPicking = true
            model.outside.pick(paths, { [weak model] isChosen in
                guard let model, asked == model.session else { return }
                model.isPicking = false
                if isChosen {
                    for row in rows { model.record(row, opened: true) }
                    model.close()
                } else {
                    model.pickerDismissed()
                }
            }, model.ended(nil, Self.name(rows)))
        }
    }

    /// What goes wrong is told in the panel, the next time it opens if it is closed by then.
    private func ended(_ place: Sharing.Place?, _ name: String) -> @MainActor ((any Error)?) -> Void {
        { [weak self] error in
            guard let self, let words = error.flatMap({ Sharing.failed(place, name, $0) }) else { return }
            let notice = Notice(text: words, lasts: true)
            if isOpen { setNotice(notice) } else { lateNotice = notice }
        }
    }
}
