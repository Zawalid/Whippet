import PathbarCore
import SwiftUI

/// The Command-K list. Typing filters it.
struct ActionsView: View {
    let model: LauncherModel
    let menu: ActionMenu
    /// How high it can be.
    let room: CGFloat

    var body: some View {
        let shown = menu.shown
        VStack(spacing: 0) {
            // Always says which item this is about.
            HStack(spacing: 6) {
                if menu.canGoBack { Image(systemName: "chevron.left").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.text3) }
                Text(menu.heading)
                    .foregroundStyle(menu.filter.isEmpty ? Theme.text3 : Theme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                if !menu.filter.isEmpty || menu.page != .actions { KeyCap(text: "esc", small: true) }
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .contentShape(Rectangle())
            .onTapGesture { if menu.canGoBack { _ = model.handle(.side(-1)) } }
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, entry in
                            if startsGroup(index, shown) { MenuLine() }
                            row(entry, isSelected: index == menu.highlighted)
                                .modifier(PointerMoved { model.highlightInMenu(index) })
                        }
                        if shown.isEmpty {
                            Text("No action matches.").font(.system(size: 13)).foregroundStyle(Theme.text3).frame(height: MenuRow.height)
                        }
                    }
                }
                .frame(height: height(shown))
                .onChange(of: menu.highlighted) { if let id = menu.selected?.id { proxy.scrollTo(id) } }
            }
            if let foot = menu.foot, menu.filter.isEmpty || menu.page == .share {
                MenuLine()
                Text(foot).font(.system(size: 12)).foregroundStyle(Theme.text3).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.top, 1).padding(.bottom, 6)
            }
            if menu.page == .join { JoinView(words: menu.joinedWords) { model.joinParts() } }
        }
        .frame(width: width(shown))
        .modifier(MenuSurface())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions for \(menu.name)")
    }

    private func width(_ shown: [ActionMenu.Entry]) -> CGFloat {
        switch menu.page {
        case .smaller, .join: 330
        case .convert: 300
        case .openWith, .share: 278
        case .actions: shown.contains { menu.weight($0) != nil } ? 330 : menu.rows.first?.script != nil ? 290 : 278
        }
    }

    private func row(_ entry: ActionMenu.Entry, isSelected: Bool) -> some View {
        Button {
            // The second click of a double-click is not a confirmation.
            if menu.isConfirming, let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount > 1 { return }
            // A click on one of the PDFs to join is for moving it.
            if case .part(_, let index) = entry.kind { return model.highlightInMenu(index) }
            model.choose(entry)
        } label: {
            HStack(spacing: 10) {
                icon(entry).frame(width: 18, height: 18)
                let title = Text(title(entry)).lineLimit(1).truncationMode(.middle)
                // Each view more in a row makes the whole list open later.
                if let detail = menu.detail(entry) {
                    VStack(alignment: .leading, spacing: 1) {
                        title
                        Text(detail).font(.system(size: 12)).foregroundStyle(Theme.text3).monospacedDigit().lineLimit(1)
                    }
                } else {
                    title
                }
                Spacer(minLength: 0)
                if let weight = menu.weight(entry) {
                    Text(weight).font(.system(size: 13, weight: isSelected ? .medium : .regular)).monospacedDigit()
                        .foregroundStyle(isSelected && entry.make.flatMap { menu.weights[$0]?.bytes } != nil ? Theme.accentText : Theme.text2).fixedSize()
                }
                if case .part(let part, _) = entry.kind, let pages = menu.pages[part.path]?.pages {
                    switch pages {
                    case .count(let count): Text(count == 1 ? "1 page" : "\(count.formatted()) pages").font(.system(size: 13)).monospacedDigit().foregroundStyle(isSelected ? Theme.accentText : Theme.text2).fixedSize()
                    case .none(let why, _): Text(why).font(.system(size: 13)).foregroundStyle(Theme.text3).fixedSize()
                    }
                }
                if let keys = keys(entry) { Text(keys).tracking(3).font(.system(size: 12.5)).foregroundStyle(Theme.text3).padding(.trailing, -3) }
                if entry.page != nil {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.text3)
                }
            }
            .fontWeight(isTrash(entry) && menu.isConfirming ? .semibold : .regular)
            .foregroundStyle(isTrash(entry) ? Theme.dangerText : Theme.text)
            .modifier(MenuRow(isSelected: isSelected, height: height(entry)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// All of it when there is room. Otherwise it ends halfway a row, which says that there is more.
    private func height(_ shown: [ActionMenu.Entry]) -> CGFloat {
        let below: CGFloat = menu.page == .join ? 90 : menu.foot == nil || !menu.filter.isEmpty && menu.page != .share ? 0 : 52
        let most = room - 40 - below
        var (all, cut): (CGFloat, CGFloat) = (0, 0)
        for index in shown.indices {
            if startsGroup(index, shown) { all += MenuLine.height }
            let height = height(shown[index])
            if all + height / 2 <= most { cut = all + height / 2 }
            all += height
        }
        return shown.isEmpty ? MenuRow.height : all <= most ? all : cut
    }

    private func height(_ entry: ActionMenu.Entry) -> CGFloat { menu.detail(entry) == nil ? MenuRow.height : 46 }

    private func startsGroup(_ index: Int, _ shown: [ActionMenu.Entry]) -> Bool {
        guard index > 0, menu.page == .actions, case .action(let before) = shown[index - 1].kind, case .action(let action) = shown[index].kind else { return false }
        return before.group != action.group
    }

    private func isTrash(_ entry: ActionMenu.Entry) -> Bool {
        if case .action(.trash) = entry.kind { true } else { false }
    }

    private func title(_ entry: ActionMenu.Entry) -> String {
        isTrash(entry) && menu.isConfirming ? "Trash \(menu.rows.count > 1 ? menu.kindName : "\u{201C}\(menu.name)\u{201D}")?" : entry.title
    }

    private func keys(_ entry: ActionMenu.Entry) -> String? {
        guard case .action(let action) = entry.kind else { return nil }
        return switch action {
        case .goIn, .open: "↩"
        case .openInFinder, .showInFinder: "⌘↩"
        case .quickLook: "⇧⌘Y"
        case .space: "⌘S"
        case .scripts: "⌘E"
        case .share: "⇧⌘S"
        case .history: "⌘T"
        case .front(let path, _, _): path == model.frontTarget?.path ? "⌘J" : nil
        case .openVersion, .showFiles: "↩"
        case .copyMessage: "⌘C"
        case .copyVersion: "⌘C"
        case .saveVersion: "⌘M"
        case .runScript: "↩"
        case .addWords: "⇥"
        case .copyCommand: "⌘C"
        case .showScript: "⌘↩"
        case .copyPath(let form) where form == model.form(isOther: false): "⌘C"
        case .copyPath(let form) where form == model.form(isOther: true): "⌥⌘C"
        case .copyItem: "⇧⌘C"
        case .rename: "⌘R"
        case .moveTo: "⌘M"
        case .trash: menu.isConfirming ? "↩" : nil
        // On the shelf's page the key is for the highlighted one.
        case .shelve: model.shelfPage == nil ? "⌘B" : nil
        case .takeOff: "⌘B"
        case .showShelf: "⇧⌘B"
        default: nil
        }
    }

    @ViewBuilder
    private func icon(_ entry: ActionMenu.Entry) -> some View {
        switch entry.kind {
        case .place(let place): if let place { PlaceIcon(place: place) } else { Image(systemName: "ellipsis.circle").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text2) }
        case .action(.airDrop): PlaceIcon(place: .airDrop)
        case .app(let url): ItemIcon(path: url.path(percentEncoded: false), name: url.lastPathComponent, isFolder: false, size: 18)
        case .part(_, let index): Text("\(index + 1)").font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.text3)
        case .action(.run(let command)): CommandIcon(command: command, size: 18)
        case .action(.space): LargestSign().foregroundStyle(Theme.text2)
        case .action(.scripts), .action(.runScript): PromptSign().foregroundStyle(Theme.text2)
        case .action(let action):
            Image(systemName: symbol(action)).font(.system(size: 13, weight: .medium)).foregroundStyle(isTrash(entry) ? Theme.dangerText : Theme.text2)
        }
    }

    private func symbol(_ action: ItemAction) -> String {
        switch action {
        case .goIn, .open: "arrow.right"
        case .front: FrontButton.symbol
        case .openWith: "square.grid.2x2"
        case .airDrop, .share: "square.and.arrow.up"
        case .quickLook: "eye"
        case .folderSize: "scalemass"
        case .space: "chart.bar.doc.horizontal"
        case .smaller: "arrow.down.right.and.arrow.up.left"
        case .convert: "arrow.left.arrow.right"
        case .join: "doc.on.doc"
        case .make(let make):
            switch make {
            case .smaller(.message): "bubble.left"
            case .smaller(.half): "rectangle.bottomhalf.inset.filled"
            case .smaller(.megabyte): "arrow.down.to.line"
            case .convert(.pdf): "doc.richtext"
            case .convert: "photo"
            case .join: "doc.on.doc"
            case .zip: "archivebox"
            case .unzip: "tray.and.arrow.up"
            }
        case .copyPath(.plain): "link"
        case .copyPath(.quoted): "terminal"
        case .copyPath(.fromProject): "folder.badge.gearshape"
        case .copyItem: "square.on.square"
        case .copyText: "text.viewfinder"
        case .paste: "doc.on.clipboard"
        case .pin(let on): on ? "pin" : "pin.slash"
        case .openOnGitHub: "arrow.up.right.square"
        case .copyGitHubLink: "link.badge.plus"
        case .copyBranch: "arrow.triangle.branch"
        case .rename: "pencil"
        case .moveTo: "folder"
        case .copyTo: "folder.badge.plus"
        case .trash: "trash"
        case .shelve(let on): on ? "tray.and.arrow.down" : "tray.and.arrow.up"
        case .takeOff: "tray.and.arrow.up"
        case .showShelf: ShelfButton.symbol
        case .clearShelf: "xmark.circle"
        case .shelfHere(let isCopy, _, _): isCopy ? "folder.badge.plus" : "folder"
        case .openInFinder, .showInFinder, .showScript: "macwindow"
        case .scripts, .runScript: "terminal"
        case .addWords: "plus"
        case .copyCommand: "link"
        case .editScript: "square.and.pencil"
        case .scriptFolder: "folder"
        case .forgetRun: "xmark"
        case .history, .wholeHistory: HistoryButton.symbol
        case .overview: "rectangle.grid.1x2"
        case .showFiles: "list.bullet"
        case .copyMessage: "square.on.square"
        case .openVersion: "arrow.right"
        case .copyVersion: "square.on.square"
        case .saveVersion: "square.and.arrow.down"
        case .openCommit: "arrow.up.right.square"
        case .copyCommit: "number"
        case .run: "circle"
        }
    }
}

/// Under the PDFs to join: how to change their order, and doing it.
private struct JoinView: View {
    let words: String
    let join: () -> Void

    var body: some View {
        MenuLine()
        HStack(spacing: 4) {
            ForEach(["⌥", "↑", "↓"], id: \.self) { KeyCap(text: $0, small: true) }
            Text("to change the order").font(.system(size: 12)).foregroundStyle(Theme.text3).padding(.leading, 3)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        Button(action: join) {
            HStack(spacing: 10) {
                Image(systemName: "doc.on.doc").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text2).frame(width: 18, height: 18)
                Text("Join").foregroundStyle(Theme.text)
                Spacer(minLength: 0)
                Text(words).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.text2)
                KeyCap(text: "↩", small: true)
            }
            .modifier(MenuRow(isSelected: false))
        }
        .buttonStyle(.plain)
    }
}
