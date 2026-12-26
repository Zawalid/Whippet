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
                Text(menu.filter.isEmpty ? menu.isOpenWith ? "Open \(menu.name) with" : menu.name : menu.filter)
                    .foregroundStyle(menu.filter.isEmpty ? Theme.text3 : Theme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                if !menu.filter.isEmpty || menu.isOpenWith { KeyCap(text: "esc", small: true) }
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(height: 28)
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, entry in
                            if startsGroup(index, shown) { MenuLine() }
                            row(entry, isSelected: index == menu.highlighted)
                                .onHover { if $0 { model.highlightInMenu(index) } }
                        }
                        if shown.isEmpty {
                            Text("No action matches.").font(.system(size: 13)).foregroundStyle(Theme.text3).frame(height: MenuRow.height)
                        }
                    }
                }
                .frame(height: height(shown))
                .onChange(of: menu.highlighted) { if let id = menu.selected?.id { proxy.scrollTo(id) } }
            }
        }
        .frame(width: 278)
        .modifier(MenuSurface())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions for \(menu.name)")
    }

    private func row(_ entry: ActionMenu.Entry, isSelected: Bool) -> some View {
        Button {
            // The second click of a double-click is not a confirmation.
            if menu.isConfirming, let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount > 1 { return }
            model.choose(entry)
        } label: {
            HStack(spacing: 10) {
                icon(entry).frame(width: 18, height: 18)
                Text(title(entry)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                HStack(spacing: 3) { ForEach(keys(entry), id: \.self) { Text($0) } }.font(.system(size: 12.5)).foregroundStyle(Theme.text3)
                if case .action(.openWith) = entry.kind {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.text3)
                }
            }
            .fontWeight(isTrash(entry) && menu.isConfirming ? .semibold : .regular)
            .foregroundStyle(isTrash(entry) ? Theme.dangerText : Theme.text)
            .modifier(MenuRow(isSelected: isSelected))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// All of it when there is room. Otherwise it ends halfway a row, which says that there is more.
    private func height(_ shown: [ActionMenu.Entry]) -> CGFloat {
        let most = room - 40
        var (all, cut): (CGFloat, CGFloat) = (0, 0)
        for index in shown.indices {
            if startsGroup(index, shown) { all += MenuLine.height }
            if all + MenuRow.height / 2 <= most { cut = all + MenuRow.height / 2 }
            all += MenuRow.height
        }
        return shown.isEmpty ? MenuRow.height : all <= most ? all : cut
    }

    private func startsGroup(_ index: Int, _ shown: [ActionMenu.Entry]) -> Bool {
        guard index > 0, case .action(let before) = shown[index - 1].kind, case .action(let action) = shown[index].kind else { return false }
        return before.group != action.group
    }

    private func isTrash(_ entry: ActionMenu.Entry) -> Bool {
        if case .action(.trash) = entry.kind { true } else { false }
    }

    private func title(_ entry: ActionMenu.Entry) -> String {
        isTrash(entry) && menu.isConfirming ? "Trash \(menu.rows.count > 1 ? menu.name : "\u{201C}\(menu.name)\u{201D}")?" : entry.title
    }

    private func keys(_ entry: ActionMenu.Entry) -> [String] {
        guard case .action(let action) = entry.kind else { return [] }
        return switch action {
        case .goIn, .open: ["↩"]
        case .openInFinder, .showInFinder: ["⌘", "↩"]
        case .quickLook: ["⇧", "⌘", "Y"]
        case .copyPath(let form) where form == model.form(isOther: false): ["⌘", "C"]
        case .copyPath(let form) where form == model.form(isOther: true): ["⌥", "⌘", "C"]
        case .copyItem: ["⇧", "⌘", "C"]
        case .rename: ["⌘", "R"]
        case .moveTo: ["⌘", "M"]
        case .trash: menu.isConfirming ? ["↩"] : []
        default: []
        }
    }

    @ViewBuilder
    private func icon(_ entry: ActionMenu.Entry) -> some View {
        switch entry.kind {
        case .app(let url): ItemIcon(path: url.path(percentEncoded: false), name: url.lastPathComponent, isFolder: false, size: 18)
        case .action(.run(let command)): CommandIcon(command: command, size: 18)
        case .action(let action):
            Image(systemName: symbol(action)).font(.system(size: 13, weight: .medium)).foregroundStyle(isTrash(entry) ? Theme.dangerText : Theme.text2)
        }
    }

    private func symbol(_ action: ItemAction) -> String {
        switch action {
        case .goIn, .open: "arrow.right"
        case .openWith: "square.grid.2x2"
        case .quickLook: "eye"
        case .folderSize: "scalemass"
        case .copyPath(.plain): "link"
        case .copyPath(.quoted): "terminal"
        case .copyPath(.fromProject): "folder.badge.gearshape"
        case .copyItem: "square.on.square"
        case .copyText: "text.viewfinder"
        case .pin(let on): on ? "pin" : "pin.slash"
        case .openOnGitHub: "arrow.up.right.square"
        case .copyGitHubLink: "link.badge.plus"
        case .copyBranch: "arrow.triangle.branch"
        case .rename: "pencil"
        case .moveTo: "folder"
        case .copyTo: "folder.badge.plus"
        case .trash: "trash"
        case .openInFinder, .showInFinder: "macwindow"
        case .run: "circle"
        }
    }
}
