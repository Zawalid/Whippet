import PathbarCore
import SwiftUI

/// A small menu that hangs from a button of the panel: All types, the order, or the panel's own.
struct DropMenu: Equatable {
    enum Which { case kinds, view, order, panel, shelf }

    var which: Which
    var highlighted: Int
    /// What the shelf's menu offered when it opened. Its lines stay as they are while it is open, whatever a disk says since.
    var bring: [ItemAction] = []
}

/// One line of it.
struct DropEntry: Identifiable {
    var title: String
    var symbol: String?
    /// What to type or press for the same.
    var hint = ""
    var isOn = false
    /// A line is drawn above it.
    var isApart = false
    var act: @MainActor (LauncherModel) -> Void

    var id: String { title }
}

extension LauncherModel {
    func entries(_ which: DropMenu.Which) -> [DropEntry] {
        switch which {
        case .kinds:
            [DropEntry(title: "All types", isOn: kind == nil) { $0.show(only: nil) }] + KindFilter.allCases.map { kind in
                DropEntry(title: kind.title, hint: kind.word, isOn: self.kind == kind, isApart: kind == .folders || kind == .today) { $0.show(only: kind) }
            }
        case .view:
            [
                DropEntry(title: "As pictures", hint: "⌘ 1", isOn: isGrid) { $0.show(asPictures: true) },
                DropEntry(title: "As a list", hint: "⌘ 2", isOn: !isGrid) { $0.show(asPictures: false) },
            ] + (isGrid ? [
                DropEntry(title: "Larger", hint: "⌘ +", isApart: true) { $0.resizePictures(larger: true) },
                DropEntry(title: "Smaller", hint: "⌘ -") { $0.resizePictures(larger: false) },
            ] : [])
        case .order:
            [
                DropEntry(title: "By name", isOn: space == nil && !isNewestFirst) { $0.order(newest: false) },
                DropEntry(title: "Newest first", hint: "⌘ D", isOn: space == nil && isNewestFirst) { $0.order(newest: true) },
                DropEntry(title: "Largest first", hint: "⌘ S", isOn: space != nil) { if $0.space == nil { $0.showLargest() } },
            ]
        case .shelf:
            [DropEntry(title: shelfPage == nil ? "Show the shelf" : "Back to the files", symbol: ShelfButton.symbol, hint: "⇧ ⌘ B") { $0.toggleShelf() }]
            + (dropMenu?.bring ?? bringActions).map { action in
                let isCopy = if case .shelfHere(let isCopy, _, _) = action { isCopy } else { false }
                return DropEntry(title: action.title, symbol: isCopy ? "folder.badge.plus" : "folder") { $0.bringFromShelf(isCopy: isCopy) }
            }
            + [DropEntry(title: "Clear the shelf", symbol: "xmark.circle", isApart: true) { $0.clearShelf() }]
        case .panel:
            (this.map { this in [DropEntry(title: "Actions for \(this.name)", symbol: "folder") { $0.openFolderMenu() }] } ?? [])
            + (isInProject ? [DropEntry(title: "Project overview", symbol: "rectangle.grid.1x2", hint: "⌘ I") { $0.showOverviewOfFolder() }] : []) + [
                DropEntry(title: "Shelf", symbol: ShelfButton.symbol, hint: "⇧ ⌘ B", isOn: shelfPage != nil) { $0.toggleShelf() },
                DropEntry(title: "Keep open", symbol: "pin", hint: "⌘ P", isOn: isKept, isApart: true) { $0.toggleKept() },
                DropEntry(title: layout.isPreviewShown ? "Hide preview" : "Show preview", symbol: "sidebar.right", hint: "⌘ Y") { $0.togglePreview() },
                DropEntry(title: "Settings", symbol: "gearshape", hint: "⌘ ,", isApart: true) { $0.openSettings() },
            ]
        }
    }

    func toggle(_ which: DropMenu.Which) {
        if renaming != nil { return }
        let isShown = dropMenu?.which == which
        closeMenus()
        if !isShown { dropMenu = DropMenu(which: which, highlighted: which == .panel ? 0 : entries(which).firstIndex(where: \.isOn) ?? 0, bring: which == .shelf ? bringActions : []) }
    }

    func choose(_ entry: DropEntry) {
        dropMenu = nil
        entry.act(self)
    }

    /// False when the key goes on to what is behind the menu, which it closes.
    func handleInDropMenu(_ key: LauncherKey) -> Bool {
        guard let menu = dropMenu else { return false }
        let entries = entries(menu.which)
        switch key {
        case .close: dropMenu = nil
        case .move(let step): dropMenu?.highlighted = min(max(abs(step) == 1 ? (menu.highlighted + step + entries.count) % entries.count : menu.highlighted + step, 0), entries.count - 1)
        case .run: if entries.indices.contains(menu.highlighted) { choose(entries[menu.highlighted]) }
        default:
            dropMenu = nil
            return false
        }
        return true
    }
}

struct DropMenuView: View {
    let model: LauncherModel
    let menu: DropMenu

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.entries(menu.which).enumerated()), id: \.element.id) { index, entry in
                if entry.isApart { MenuLine() }
                Button { model.choose(entry) } label: {
                    HStack(spacing: 10) {
                        if menu.which == .order {
                            Image(systemName: "checkmark").font(.system(size: 10.5, weight: .bold)).foregroundStyle(Theme.accentText).frame(width: 14).opacity(entry.isOn ? 1 : 0)
                        }
                        if let symbol = entry.symbol { Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text2).frame(width: 18) }
                        Text(entry.title).lineLimit(1).truncationMode(.middle).foregroundStyle(entry.isOn && menu.which != .order ? Theme.accentText : Theme.text)
                        Spacer(minLength: 18)
                        Text(entry.hint).font(.system(size: 12.5)).foregroundStyle(Theme.text3)
                    }
                    .modifier(MenuRow(isSelected: index == menu.highlighted))
                }
                .buttonStyle(.plain)
                .modifier(PointerMoved { if model.dropMenu?.highlighted != index { model.dropMenu?.highlighted = index } })
                .accessibilityAddTraits(entry.isOn ? .isSelected : [])
            }
        }
        .frame(width: menu.which == .shelf ? 300 : menu.which == .panel ? 236 : menu.which == .order ? 232 : 204)
        .modifier(MenuSurface())
    }
}

struct MenuRow: ViewModifier {
    static let height: CGFloat = 33
    let isSelected: Bool
    var height = MenuRow.height

    func body(content: Content) -> some View {
        content
            .font(.system(size: 13.5))
            .padding(.horizontal, 10)
            .frame(height: height)
            .background(isSelected ? Theme.highlight : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// The pointer moved over it. One that already rests where a menu or a question opens has not chosen anything.
struct PointerMoved: ViewModifier {
    let action: () -> Void
    @State private var pointer = Resting()

    func body(content: Content) -> some View {
        content.onContinuousHover { phase in
            guard case .active = phase, NSEvent.mouseLocation != pointer.location, !Unseen.isOn else { return }
            pointer.location = NSEvent.mouseLocation
            action()
        }
    }

    /// Not observed: nothing drawn depends on it.
    private final class Resting { var location = NSEvent.mouseLocation }
}

struct MenuLine: View {
    static let height: CGFloat = 11

    var body: some View { Theme.divider.frame(height: 1).padding(.horizontal, 10).frame(height: Self.height).accessibilityHidden(true) }
}

struct MenuSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(6)
            .background(Theme.menuFill)
            .glassSurface(in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 24, y: 10)
    }
}
