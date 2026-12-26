import PathbarCore
import SwiftUI

/// The Command-K list. Typing filters it.
struct ActionsView: View {
    let model: LauncherModel
    let menu: ActionMenu

    private static let rowHeight: CGFloat = 34
    private static let most: CGFloat = 9.5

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
            .font(.system(size: 12.5))
            .padding(.horizontal, 10)
            .frame(height: 28)
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, entry in
                            row(entry, isSelected: index == menu.highlighted)
                                .onHover { if $0 { model.highlightInMenu(index) } }
                        }
                        if shown.isEmpty {
                            Text("No action matches.").font(.system(size: 13)).foregroundStyle(Theme.text3).frame(height: Self.rowHeight)
                        }
                    }
                }
                .frame(height: min(CGFloat(max(shown.count, 1)), Self.most) * Self.rowHeight)
                .onChange(of: menu.highlighted) { if let id = menu.selected?.id { proxy.scrollTo(id) } }
            }
        }
        .padding(6)
        .frame(width: 268)
        .background(Theme.menuFill)
        .glassSurface(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 24, y: 10)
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
                HStack(spacing: 4) { ForEach(keys(entry), id: \.self) { KeyCap(text: $0, small: true) } }
                if case .action(.openWith) = entry.kind {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.text3)
                }
            }
            .font(.system(size: 13.5))
            .foregroundStyle(isTrash(entry) && menu.isConfirming ? Theme.cautionText : Theme.text)
            .padding(.horizontal, 10)
            .frame(height: Self.rowHeight)
            .background(isSelected ? Theme.highlight : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
        case .action(.openInFinder), .action(.showInFinder):
            if let icon = Icons.app("com.apple.finder") { Image(nsImage: icon).resizable().interpolation(.high) }
        case .action(let action):
            Image(systemName: symbol(action)).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text2)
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
        case .copyPath(.fromProject): "arrow.triangle.branch"
        case .copyItem: "square.on.square"
        case .pin(let on): on ? "pin" : "pin.slash"
        case .rename: "pencil"
        case .moveTo: "folder"
        case .copyTo: "folder.badge.plus"
        case .trash: "trash"
        case .openInFinder, .showInFinder, .run: "circle"
        }
    }
}
